import 'dart:math';

import 'character.dart';
import 'rules_engine.dart';

/// Regras de Casa do PF2e/SF2e (José, 24/12). Ficam em
/// `campaign['houseRules']` = `{id: {on: bool, ...configuração}}`, vão para
/// todos na rede junto com a campanha e o mestre é quem muda.
///
/// - De início ([HouseRuleDef.startOnly]): escolhidas ao criar a mesa e
///   fixas (cadeado). As não escolhidas nem aparecem depois.
/// - Intermitentes: ligam e desligam a qualquer momento.
class HouseRuleDef {
  const HouseRuleDef(this.id, {this.startOnly = false, this.defaults = const {}});
  final String id;
  final bool startOnly;
  final Map<String, Object> defaults;
}

const limbIds = ['head', 'torso', 'armL', 'armR', 'legL', 'legR'];

/// Membros que matam: a 0 PV o personagem cai Morrendo; decepados, morre.
const mortalLimbs = {'head', 'torso'};

const houseRuleDefs = <HouseRuleDef>[
  // threshold: % dos PV máximos que o golpe precisa passar para chegar ao
  // membro (só nos níveis baixos: some até o nível [fade]); dodge: chance
  // (%) de o membro escapar do golpe. Crítico ignora os dois.
  HouseRuleDef('limbs', startOnly: true, defaults: {
    'head': 10, 'torso': 30, 'armL': 15, 'armR': 15, 'legL': 15, 'legR': 15, 'threshold': 15, 'fade': 6, 'dodge': 25,
  }),
  HouseRuleDef('armorHp', startOnly: true, defaults: {'light': 2, 'medium': 4, 'heavy': 6}),
  HouseRuleDef('freeMove', defaults: {'pct': 100, 'creatures': true}),
  HouseRuleDef('soloRest'),
  HouseRuleDef('scars'),
  HouseRuleDef('infiniteAmmo'),
  HouseRuleDef('cheats', defaults: {'mask': false, 'critNat': 15}),
  // Criação de personagem (José, 24/12): ancestralidades acima de comum até
  // a raridade [max] sem liberação do mestre; e ancestralidades banidas por
  // filtros prontos ([ancestryBanPresets]) e escolha a escolha.
  HouseRuleDef('rareAncestries', startOnly: true, defaults: {'max': 'rare'}),
  HouseRuleDef('banAncestries', startOnly: true, defaults: {'presets': <String>[], 'banned': <String>[], 'allowed': <String>[]}),
];

// ---------------------------------------------------------- Ancestralidades

const rarityOrder = ['common', 'uncommon', 'rare', 'unique'];

int _rarityRank(Object? r) => max(0, rarityOrder.indexOf('${r ?? 'common'}'));

/// Ancestralidade ou herança acima de comum liberada pela regra de casa.
bool rarityAllowed(HouseRules h, Map rec) =>
    _rarityRank(rec['rarity']) == 0 || (h.on('rareAncestries') && _rarityRank(rec['rarity']) <= _rarityRank(h.rule('rareAncestries')?['max'] ?? 'rare'));

/// Filtros prontos do banimento.
const ancestryBanPresets = ['monsters', 'nonHumanoid', 'nonBipedal', 'complex'];

/// Povos que costumam ser vilões ou monstros nas aventuras.
const _monsterIds = {
  'goblin', 'hobgoblin', 'bugbear', 'kobold', 'kholo', 'minotaur', 'fleshwarp', 'skeleton', 'gnoll', 'urog',
};
const _monsterTraits = {'aberration', 'undead', 'ooze'};

/// Corpos sem duas pernas (flutuam, rastejam, têm muitas patas ou são
/// colônias e plantas pequenas).
const _nonBipedIds = {
  'centaur', 'merfolk', 'sprite', 'dragonet', 'animal_desperto', 'conrasu', 'gremlin', 'barathu', 'bantrid', 'contemplative', 'entu_colony',
  'fonqugon', 'formian', 'mecenaic', 'novian', 'raxilite', 'gnarefuroid', 'orocoran', 'astrazoan', 'gfolian', 'urog',
};

/// Regras mais trabalhosas na mesa (forma que muda, corpo artificial,
/// tamanho fora de pequeno/médio, colônias, hologramas...).
const _complexIds = {'kitsune', 'anadi', 'barathu', 'entu_colony', 'living_hologram', 'novian', 'sro', 'automaton', 'poppet', 'skeleton', 'yaksha'};
const _complexTraits = {'construct', 'undead', 'spirit', 'ooze', 'tech', 'cosmic'};

Set<String> _traitsOf(Map a) => {for (final t in ((a['creatureTraits'] as List?) ?? const [])) '$t'.toLowerCase()};

bool ancestryInPreset(String preset, Map a) {
  final id = '${a['id']}';
  final traits = _traitsOf(a);
  final size = '${a['size'] ?? 'medium'}'.toLowerCase();
  return switch (preset) {
    'monsters' => _monsterIds.contains(id) || traits.any(_monsterTraits.contains),
    'nonHumanoid' => !traits.contains('humanoid'),
    'nonBipedal' => _nonBipedIds.contains(id),
    'complex' => _complexIds.contains(id) || traits.any(_complexTraits.contains) || !const {'small', 'medium'}.contains(size),
    _ => false,
  };
}

List<String> _strings(Object? v) => [for (final x in ((v as List?) ?? const [])) '$x'];

/// Ancestralidade banida da criação dos jogadores: por um filtro ligado ou
/// escolhida à mão; "allowed" são as exceções que o mestre abriu.
bool ancestryBanned(HouseRules h, Map a) {
  if (!h.on('banAncestries')) return false;
  final r = h.rule('banAncestries')!;
  final id = '${a['id']}';
  if (_strings(r['allowed']).contains(id)) return false;
  if (_strings(r['banned']).contains(id)) return true;
  return _strings(r['presets']).any((p) => ancestryInPreset(p, a));
}

/// Banida só pelos filtros (sem as escolhas à mão), para a tela de configuração.
bool ancestryBannedByPresets(List<String> presets, Map a) => presets.any((p) => ancestryInPreset(p, a));

HouseRuleDef? houseRuleDef(String id) => houseRuleDefs.where((d) => d.id == id).firstOrNull;

class HouseRules {
  const HouseRules(this.data);

  /// O mapa da campanha (vivo: mudanças aparecem na hora).
  final Map data;

  static const none = HouseRules({});

  static HouseRules of(Map campaign) => campaign['houseRules'] is Map ? HouseRules(campaign['houseRules'] as Map) : none;

  /// Sistemas com regras de casa.
  static bool supports(String systemId) => systemId == 'pf2e' || systemId == 'sf2e';

  Map? rule(String id) => data[id] is Map ? data[id] as Map : null;

  /// A regra está na mesa (de início: foi escolhida ao criar).
  bool has(String id) => rule(id) != null;

  bool on(String id) => rule(id)?['on'] == true;

  num n(String id, String key) => (rule(id)?[key] as num?) ?? (houseRuleDef(id)?.defaults[key] as num?) ?? 0;

  bool flag(String id, String key) => (rule(id)?[key] ?? houseRuleDef(id)?.defaults[key]) == true;

  bool get limbs => on('limbs');
  bool get armorHp => on('armorHp');
  bool get freeMove => on('freeMove');
  bool get soloRest => on('soloRest');
  bool get scars => on('scars');
  bool get infiniteAmmo => on('infiniteAmmo');
  bool get cheats => on('cheats');

  /// Munição infinita: arma à distância não gasta munição nem recarrega.
  /// (Gancho para o sistema de munição que ainda vai ser feito.)
  bool consumesAmmo(Map<String, dynamic> weapon) => !(infiniteAmmo && weapon['ranged'] == true);

  /// Movimento grátis no começo do turno, em casas (múltiplo do grid).
  int freeSquares(int speedSquares, {bool creature = false}) {
    if (!freeMove || (creature && !flag('freeMove', 'creatures'))) return 0;
    return (speedSquares * n('freeMove', 'pct') / 100).floor().clamp(0, 999);
  }
}

/// Liga/configura uma regra (mestre). Regra de início ligada não desliga.
void setHouseRule(Map campaign, String id, {bool? on, Map<String, Object?>? config}) {
  final all = campaign['houseRules'] is Map ? campaign['houseRules'] as Map : (campaign['houseRules'] = <String, dynamic>{});
  final cur = Map<String, dynamic>.from((all[id] as Map?) ?? const {});
  final def = houseRuleDef(id);
  if (on != null && !(def?.startOnly == true && cur['on'] == true && on == false)) cur['on'] = on;
  if (config != null) cur.addAll(config);
  all[id] = cur;
}

// ------------------------------------------------------------------ Ficha

/// Dados da regra de casa na ficha (`character.house`): membros, PV da
/// armadura e cicatrizes. Só o mestre muda (a cópia do jogador não desfaz).
Map<String, dynamic> _limbsOf(Character c) =>
    (c.house['limbs'] as Map<String, dynamic>?) ?? (c.house['limbs'] = <String, dynamic>{});

Map<String, dynamic> limbOf(Character c, String id) =>
    (_limbsOf(c)[id] as Map<String, dynamic>?) ?? (_limbsOf(c)[id] = <String, dynamic>{});

int limbMax(RulesEngine e, Character c, String id) =>
    max(1, (e.maxHp(c) * e.house.n('limbs', id) / 100).round());

int limbHp(RulesEngine e, Character c, String id) {
  final l = _limbsOf(c)[id] as Map?;
  if (l?['status'] == 'severed') return 0;
  return (limbMax(e, c, id) - ((l?['dmg'] as num?)?.toInt() ?? 0)).clamp(0, limbMax(e, c, id));
}

/// null (inteiro), 'broken' ou 'severed'.
String? limbStatus(Character c, String id) => (c.house['limbs'] as Map?)?[id] is Map ? ((c.house['limbs'] as Map)[id] as Map)['status'] as String? : null;

bool limbDisabled(Character c, String id) => limbStatus(c, id) != null;

/// Pernas: cada uma fora corta metade do deslocamento (as duas: rastejar).
double limbSpeedFactor(Character c) {
  final legs = ['legL', 'legR'].where((l) => limbDisabled(c, l)).length;
  return switch (legs) { 0 => 1.0, 1 => 0.5, _ => 0.2 };
}

/// Braço direito segura a mão principal; o esquerdo, a secundária.
const handOfArm = {'armR': 'mainHand', 'armL': 'offHand'};

/// Penalidade na carga por braço fora (volumes).
int limbBulkPenalty(Character c) => 2 * ['armL', 'armR'].where((l) => limbDisabled(c, l)).length;

// ------------------------------------------------------------- Armadura

/// PV máximos da armadura vestida (por categoria e nível). 0 sem armadura.
int armorHpMax(RulesEngine e, Character c) {
  final a = e.armorOf(c);
  final cat = '${a?['category'] ?? ''}';
  if (a == null || !const {'light', 'medium', 'heavy'}.contains(cat)) return 0;
  return (e.house.n('armorHp', cat) * max(1, c.level)).round();
}

/// PV restantes da armadura (cheios ao trocar de armadura).
int armorHpNow(RulesEngine e, Character c) {
  final top = armorHpMax(e, c);
  final item = e.armorItemOf(c);
  final key = '${item?['id'] ?? e.armorOf(c)?['id']}';
  if (c.house['armorFor'] != key) {
    c.house['armorFor'] = key;
    c.house['armorHp'] = top;
  }
  return ((c.house['armorHp'] as num?)?.toInt() ?? top).clamp(0, top);
}

/// Descanso e conserto: armadura inteira volta a ter todos os PV.
void refillArmorHp(RulesEngine e, Character c, {bool repair = false}) {
  final item = e.armorItemOf(c);
  if (repair) item?.remove('broken');
  if (item?['broken'] == true) return;
  armorHpNow(e, c);
  c.house['armorHp'] = armorHpMax(e, c);
}

// --------------------------------------------------------- Dano e cura

/// Algo que aconteceu (vira linha no histórico): chave de texto + valores.
class HouseEvent {
  HouseEvent(this.key, [this.args = const {}]);
  final String key;
  final Map<String, String> args;
  @override
  String toString() => '$key $args';
}

/// Estilos de cicatriz (sorteados).
const scarStyles = ['cut', 'burn', 'stain', 'gash', 'puncture', 'bruise', 'lash'];

/// Dano num personagem jogável com as regras de casa: PV da armadura
/// primeiro, depois membro atingido (sorteado pelo tamanho), PV normais e
/// cicatrizes. [by] = quem causou; [source] = o ataque/magia/habilidade.
/// Quanto do golpe os PV seguram antes de chegar ao membro (José, 24/12):
/// nos níveis baixos, [HouseRules] `threshold`% dos PV máximos, caindo até
/// zero no nível `fade` (com mais PV o dano já sobe junto).
int limbThreshold(RulesEngine e, Character c) {
  final h = e.house;
  final fade = max(2, h.n('limbs', 'fade').toInt());
  final level = max(1, c.level);
  if (level >= fade) return 0;
  final share = (fade - level) / (fade - 1);
  return (e.maxHp(c) * h.n('limbs', 'threshold') / 100 * share).round();
}

/// Dano num personagem jogável com as regras de casa. [critical]: o golpe
/// sempre chega ao membro (sem limiar nem esquiva).
List<HouseEvent> houseDamage(RulesEngine e, Character c, int amount, {Random? rng, String? by, String? source, bool critical = false}) {
  final r = rng ?? Random();
  final h = e.house;
  final out = <HouseEvent>[];
  var rest = max(0, amount);
  if (rest == 0) return out;
  // 1. PV da armadura.
  if (h.armorHp && e.armorItemOf(c) != null) {
    final now = armorHpNow(e, c);
    if (now > 0) {
      final absorbed = min(now, rest);
      c.house['armorHp'] = now - rest;
      rest -= absorbed;
      out.add(HouseEvent('house.ev.armorAbsorb', {'n': '$absorbed'}));
      if (now - absorbed <= 0) {
        final item = e.armorItemOf(c)!;
        item['broken'] = true;
        c.house['armorHp'] = 0;
        out.add(HouseEvent('house.ev.armorBroke', {'item': '${item['name'] ?? ''}'}));
      }
    }
  }
  if (rest == 0) return out;
  final wasDying = c.hp <= 0;
  final woundsBefore = e.conditionValue(c, 'wounded');
  final newScars = <Map<String, dynamic>>[];
  var forceDown = false;
  var dead = false;
  // 2. Membro atingido: só o que passa do limiar, e o membro pode escapar.
  final limbDmg = critical ? rest : rest - limbThreshold(e, c);
  final dodge = h.n('limbs', 'dodge').toInt();
  final dodged = h.limbs && !critical && limbDmg > 0 && dodge > 0 && r.nextInt(100) < dodge;
  if (dodged) out.add(HouseEvent('house.ev.limbDodge'));
  if (h.limbs && limbDmg > 0 && !dodged) {
    final alive = [for (final l in limbIds) if (limbStatus(c, l) != 'severed') l];
    if (alive.isNotEmpty) {
      final total = alive.fold<num>(0, (a, l) => a + max(1, h.n('limbs', l)));
      var roll = r.nextDouble() * total;
      var hit = alive.last;
      for (final l in alive) {
        roll -= max(1, h.n('limbs', l));
        if (roll < 0) {
          hit = l;
          break;
        }
      }
      final before = limbHp(e, c, hit);
      final limb = limbOf(c, hit);
      limb['dmg'] = ((limb['dmg'] as num?)?.toInt() ?? 0) + limbDmg;
      out.add(HouseEvent(critical ? 'house.ev.limbCrit' : 'house.ev.limbHit', {'limb': hit, 'n': '$limbDmg'}));
      if (before > 0 && limbHp(e, c, hit) <= 0) {
        e.setConditionValue(c, 'wounded', e.conditionValue(c, 'wounded') + 1);
        limb['wound'] = true;
        final d10 = r.nextInt(10) + 1;
        if (d10 == 10) {
          limb['dmg'] = limbMax(e, c, hit) - 1;
          limb['wound'] = false;
          e.setConditionValue(c, 'wounded', max(0, e.conditionValue(c, 'wounded') - 1));
          out.add(HouseEvent('house.ev.limbHolds', {'limb': hit, 'd10': '$d10'}));
        } else {
          final status = d10 == 1 ? 'severed' : 'broken';
          limb['status'] = status;
          out.add(HouseEvent('house.ev.limb.$status', {'limb': hit, 'd10': '$d10'}));
          _limbPenalties(e, c, hit, out);
          if (mortalLimbs.contains(hit)) {
            forceDown = true;
            if (status == 'severed') dead = true;
          }
          if (h.scars) newScars.add(_scar(r, hit, by, source, rest));
        }
      }
    }
  }
  // 3. PV normais.
  e.damage(c, rest);
  if (forceDown && c.hp > 0) {
    final before = c.hp;
    c.hp = 0;
    e.onHpChanged(c, before);
    out.add(HouseEvent('house.ev.mortal'));
  }
  if (dead) {
    e.setConditionValue(c, 'dying', e.dyingLimit(c));
    out.add(HouseEvent('house.ev.dead'));
  }
  // 4. Cicatrizes: caiu Morrendo agora = cicatriz permanente.
  if (h.scars) {
    final downNow = !wasDying && c.hp <= 0;
    if (downNow) {
      if (newScars.isEmpty) {
        newScars.add(_scar(r, limbIds[r.nextInt(limbIds.length)], by, source, rest));
      }
      for (final s in newScars) {
        s['permanent'] = true;
      }
    }
    if (newScars.isNotEmpty || e.conditionValue(c, 'wounded') > woundsBefore) {
      final list = (c.house['scars'] as List?) ?? (c.house['scars'] = <dynamic>[]);
      list.addAll(newScars);
      for (final s in newScars) {
        out.add(HouseEvent('house.ev.scar', {'limb': '${s['limb']}', 'style': '${s['style']}'}));
      }
    }
  }
  return out;
}

Map<String, dynamic> _scar(Random r, String limb, String? by, String? source, int damage) => {
      'id': '${DateTime.now().microsecondsSinceEpoch}${r.nextInt(999)}',
      'limb': limb,
      'style': scarStyles[r.nextInt(scarStyles.length)],
      'by': ?by,
      'source': ?source,
      'damage': damage,
      'healed': 0,
      'permanent': false,
    };

/// Desvantagens do membro quebrado/decepado.
void _limbPenalties(RulesEngine e, Character c, String limb, List<HouseEvent> out) {
  switch (limb) {
    case 'armL' || 'armR':
      // A mão daquele braço solta o que segurava.
      final slot = handOfArm[limb]!;
      if (c.equipped.remove(slot) != null) out.add(HouseEvent('house.ev.dropHand'));
    case 'head':
      if (e.conditionDef('dazzled') != null) e.setConditionValue(c, 'dazzled', 1);
    case 'torso':
      if (e.conditionDef('sickened') != null) e.setConditionValue(c, 'sickened', max(1, e.conditionValue(c, 'sickened')));
      if (e.conditionDef('drained') != null) e.setConditionValue(c, 'drained', max(1, e.conditionValue(c, 'drained')));
  }
}

/// Cura num personagem jogável: os PV normais e, com as regras, os membros
/// (os mais feridos primeiro; decepado não cura) e as cicatrizes que não são
/// permanentes. [alreadyHealed] = os PV já subiram (descanso, cópia do jogador).
List<HouseEvent> houseHeal(RulesEngine e, Character c, int amount, {bool alreadyHealed = false}) {
  final out = <HouseEvent>[];
  if (amount <= 0) return out;
  if (!alreadyHealed) e.heal(c, amount);
  final h = e.house;
  if (h.limbs) {
    var pool = amount;
    while (pool > 0) {
      final hurt = [
        for (final l in limbIds)
          if (limbStatus(c, l) != 'severed' && limbHp(e, c, l) < limbMax(e, c, l)) l,
      ]..sort((a, b) => (limbHp(e, c, a) / limbMax(e, c, a)).compareTo(limbHp(e, c, b) / limbMax(e, c, b)));
      if (hurt.isEmpty) break;
      final l = hurt.first;
      final limb = limbOf(c, l);
      final wasZero = limbHp(e, c, l) <= 0;
      final give = min(pool, limbMax(e, c, l) - limbHp(e, c, l));
      limb['dmg'] = max(0, ((limb['dmg'] as num?)?.toInt() ?? 0) - give);
      pool -= give;
      if (wasZero && limbHp(e, c, l) > 0) {
        limb.remove('status');
        if (limb.remove('wound') == true) {
          e.setConditionValue(c, 'wounded', max(0, e.conditionValue(c, 'wounded') - 1));
        }
        out.add(HouseEvent('house.ev.limbHealed', {'limb': l}));
      }
    }
  }
  final scars = (c.house['scars'] as List?)?.whereType<Map>().toList() ?? const [];
  for (final s in scars) {
    if (s['permanent'] == true) continue;
    s['healed'] = ((s['healed'] as num?)?.toInt() ?? 0) + amount;
    if ((s['healed'] as int) >= ((s['damage'] as num?)?.toInt() ?? 0)) {
      (c.house['scars'] as List).remove(s);
      out.add(HouseEvent('house.ev.scarGone', {'limb': '${s['limb']}'}));
    }
  }
  return out;
}

/// Mestre: devolve um membro (decepado/quebrado volta inteiro).
void restoreLimb(RulesEngine e, Character c, String limb) {
  final l = limbOf(c, limb);
  if (l.remove('wound') == true) e.setConditionValue(c, 'wounded', max(0, e.conditionValue(c, 'wounded') - 1));
  l
    ..remove('status')
    ..remove('dmg');
}

/// Depois do descanso: os PV recuperados curam os membros e a armadura
/// inteira volta a ter todos os PV.
List<HouseEvent> houseAfterRest(RulesEngine e, Character c, int healed) {
  final out = houseHeal(e, c, healed, alreadyHealed: true);
  if (e.house.armorHp) refillArmorHp(e, c);
  return out;
}

/// Trapaças de jogadores: grau do ataque já com a regra. [pcAttacking] = o
/// atacante é personagem jogável contra criatura; [pcTarget] = criatura
/// contra personagem jogável.
enum CheatSide { none, pcAttacks, pcDefends }
