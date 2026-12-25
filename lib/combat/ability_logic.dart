/// Lógica das habilidades especiais de criaturas e NPCs (José, 24/12): cada
/// habilidade responde perguntas que dizem o que ela faz na mesa.
///
/// Fica em `ability['logic']` (JSON puro, vai pela rede com a criatura):
///
///   {
///     "mode": "active" | "passive",
///     // Ativa:
///     "cost": 1 | 2 | 3 | "free" | "reaction",
///     "trigger": "damaged" | "hit" | "crit" | "turnStart" | "zeroHp",   (reação)
///     "target": "self" | "single" | "area",
///     "shape": "burst" | "cone" | "line" | "emanation", "size": casas, "range": casas,
///     "check": "attack" | "save" | "auto", "save": "fortitude" | "reflex" | "will",
///     "basic": true (metade no sucesso), "dc": 20, "attack": 12, "recharge": true,
///     // Passiva:
///     "passive": "aura" | "trigger" | "pack" | "charges" | "always",
///     "radius": casas (aura), "who": "enemies" | "allies",
///     "pack": {"count": 2, "radius": 1, "same": "any" | "type" | "group", "near": "target" | "self",
///              "targetCondition": "off_guard"},
///     "charges": {"max": 3, "gain": "hit" | "damaged" | "turn"},
///     // Aura: quando age ("pulse": "turnStart" | "turnEnd" | "continuous").
///     // Filtros (frase "se..."): {"all": [...], "any": [...], "none": [...]}
///     // com os fatos de [logicPredicates] ("target.wounded", "strike.melee"...).
///     "when": {"all": ["target.living"], "none": ["target.ally"]},
///     // Limite de usos ("uma vez por atacante por turno").
///     "limit": {"max": 1, "per": "turn" | "round" | "target"},
///     // Imunidade depois de resistir (24 h por origem e alvo).
///     "immunity": {"after": "success" | "criticalSuccess", "hours": 24},
///     // Efeitos (ativa e passiva):
///     "effects": [
///       {"kind": "damage", "dice": "2d6", "type": "fire",
///        "critical": "normal" | "only" | "none", "precision": true},
///       {"kind": "heal", "dice": "2d8"},
///       {"kind": "condition", "id": "frightened", "value": 1},
///       {"kind": "special", "id": "dropTo1" | "drain" | "stayAt1" | "recharge" | "push"},
///       {"kind": "bonus", "stat": "attack" | "damage" | "ac", "value": 2}
///     ]
///   }
///
/// Os números que faltam vêm das tabelas de criação de criaturas da Paizo
/// pelo nível (CD, ataque, dano em área). [autoCompleteLogic] preenche as
/// lacunas com respostas sorteadas e coerentes ("completar automaticamente").
library;

import 'dart:math';

/// Categorias do seletor de habilidades.
const abilityCategories = ['trait', 'sense', 'active', 'passive', 'reaction', 'movement', 'dialogue', 'misc'];

/// Gatilhos (reação ativa ou passiva por gatilho).
const abilityTriggers = ['damaged', 'hit', 'crit', 'miss', 'move', 'spellHit', 'saveSuccess', 'turnStart', 'turnEnd', 'zeroHp'];

/// Quando a aura age: no começo do turno de quem está nela, no fim, ou
/// sempre (contínua: bônus/penalidade enquanto estiver dentro, sem rolagem).
const auraPulses = ['turnStart', 'turnEnd', 'continuous'];

/// Fatos que os filtros (`when`) conhecem.
const logicPredicates = [
  'target.living', 'target.wounded', 'target.offGuard', 'target.enemy', 'target.ally',
  'strike.melee', 'strike.ranged', 'self.ownTurn', 'self.wounded', //
];

/// Efeitos especiais.
const abilitySpecials = ['dropTo1', 'drain', 'stayAt1', 'recharge', 'push', 'pull', 'noMap'];

/// Especiais que levam um número de casas (empurrar e puxar).
const squareSpecials = {'push', 'pull'};

/// Especiais que valem para quem usa a habilidade (não para o alvo).
const selfSpecials = {'recharge', 'noMap'};

/// Atributos que um bônus temporário pode mudar (deslocamento em casas;
/// ações extras no turno).
const logicBonusStats = ['attack', 'damage', 'ac', 'speed', 'actions'];

/// Tipos de criatura (traço de tipo do PF2e/SF2e), na ordem do seletor.
const creatureTypes = [
  'humanoid', 'aberration', 'animal', 'astral', 'beast', 'celestial', 'construct', 'dragon', 'dream', 'elemental',
  'ethereal', 'fey', 'fiend', 'fungus', 'giant', 'monitor', 'ooze', 'petitioner', 'plant', 'spirit', 'time', 'undead', //
];

/// Tipo da criatura: campo `creatureType` ou o primeiro traço de tipo.
String? creatureTypeOf(Map? creature) {
  final own = creature?['creatureType'];
  if (own is String && creatureTypes.contains(own)) return own;
  for (final t in (creature?['traits'] as List?) ?? const []) {
    final id = '$t'.toLowerCase().trim();
    if (creatureTypes.contains(id)) return id;
  }
  return null;
}

/// Quem os efeitos atingem (`affects`): qualquer um no alcance, só o alvo
/// escolhido, quem usa, aliados (com ou sem quem usa) ou inimigos.
const logicAffects = ['any', 'self', 'allies', 'alliesAndSelf', 'enemies'];

/// Quem é um possível afetado, para os filtros.
class LogicTargetInfo {
  const LogicTargetInfo({this.self = false, this.ally = false, this.type, this.group, this.level = 0, this.conditions = const {}});
  final bool self;
  final bool ally;
  final String? type;
  final String? group;
  final num level;
  final Set<String> conditions;
}

/// Os filtros da lógica deixam [t] ser afetado?
///
///     "affects": "allies",
///     "filter": {"types": ["undead"], "groups": ["Bando"], "levelMin": 1,
///                "levelMax": 5, "conditions": ["frightened"],
///                "notConditions": ["fleeing"]}
bool logicAffectsTarget(Map? logic, LogicTargetInfo t) {
  final ok = switch ('${logic?['affects'] ?? 'any'}') {
    'self' => t.self,
    'allies' => t.ally && !t.self,
    'alliesAndSelf' => t.ally || t.self,
    'enemies' => !t.ally && !t.self,
    _ => true,
  };
  if (!ok) return false;
  final f = logic?['filter'];
  if (f is! Map) return true;
  List<String> of(String k) => [for (final x in (f[k] as List?) ?? const []) '$x'];
  final types = of('types'), groups = of('groups'), conds = of('conditions'), notConds = of('notConditions');
  if (types.isNotEmpty && !types.contains(t.type)) return false;
  if (groups.isNotEmpty && !groups.any((g) => g.trim().toLowerCase() == (t.group ?? '').trim().toLowerCase())) return false;
  final lo = f['levelMin'] as num?, hi = f['levelMax'] as num?;
  if (lo != null && t.level < lo) return false;
  if (hi != null && t.level > hi) return false;
  if (conds.isNotEmpty && !conds.any(t.conditions.contains)) return false;
  return !notConds.any(t.conditions.contains);
}

/// A lógica tem algum filtro de afetados?
bool hasLogicFilter(Map? logic) =>
    (logic?['affects'] ?? 'any') != 'any' || (logic?['filter'] is Map && (logic!['filter'] as Map).isNotEmpty);

const abilityShapes = ['burst', 'cone', 'line', 'emanation'];

const abilitySaves = ['fortitude', 'reflex', 'will'];

/// CD de magia/habilidade por nível (tabelas de criação de criaturas):
/// alta e moderada. Ataque = CD - 8.
const _dcHigh = <int, int>{
  -1: 16, 0: 16, 1: 17, 2: 18, 3: 20, 4: 21, 5: 22, 6: 24, 7: 25, 8: 26, 9: 28, 10: 29, 11: 30, 12: 32,
  13: 33, 14: 34, 15: 36, 16: 37, 17: 38, 18: 40, 19: 41, 20: 42, 21: 44, 22: 45, 23: 46, 24: 48,
};
const _dcModerate = <int, int>{
  -1: 13, 0: 13, 1: 14, 2: 15, 3: 17, 4: 18, 5: 19, 6: 21, 7: 22, 8: 23, 9: 25, 10: 26, 11: 27, 12: 29,
  13: 30, 14: 31, 15: 33, 16: 34, 17: 35, 18: 37, 19: 38, 20: 39, 21: 41, 22: 42, 23: 43, 24: 45,
};

int _lv(num level) => level.round().clamp(-1, 24);

int abilityDc(num level, {bool high = true}) => (high ? _dcHigh : _dcModerate)[_lv(level)]!;

int abilityAttack(num level, {bool high = true}) => abilityDc(level, high: high) - 8;

/// Dano em área: de uso limitado (recarga, 1 vez) ou ilimitado.
String areaDamage(num level, {bool limited = true}) {
  final l = _lv(level);
  return limited ? '${max(1, l + 1)}d6' : '${max(1, (l + 2) ~/ 2)}d6';
}

/// Dano de um alvo (como um golpe moderado do nível).
String strikeDamage(num level) {
  final l = _lv(level);
  final mod = max(0, l + 2);
  return '${1 + max(0, l) ~/ 4}d8${mod > 0 ? '+$mod' : ''}';
}

/// Dado extra pequeno (Ataque em Bando, Ataque Furtivo) pelo nível.
String smallExtraDamage(num level) {
  final l = _lv(level);
  return l < 5 ? '1d4' : (l < 10 ? '1d6' : (l < 15 ? '2d6' : '3d6'));
}

/// Cura de uso limitado pelo nível.
String healDice(num level) => '${max(1, _lv(level) + 1)}d8';

List<Map<String, dynamic>> logicEffects(Map? logic) => [
      for (final e in ((logic?['effects'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(e),
    ];

bool isActiveLogic(Map? logic) => logic?['mode'] == 'active';

/// Reação automática (dispara sozinha no gatilho, gasta a reação).
bool isReactionLogic(Map? logic) => isActiveLogic(logic) && logic?['cost'] == 'reaction';

/// Ação que vira botão na barra da criatura (ativa e não é reação).
bool isUsableLogic(Map? logic) => isActiveLogic(logic) && logic?['cost'] != 'reaction';

/// Passiva de um tipo ([kind]: aura, trigger, pack, charges, always).
bool isPassive(Map? logic, String kind) => logic?['mode'] == 'passive' && logic?['passive'] == kind;

/// Gatilho de uma lógica (reação ou passiva por gatilho).
String? triggerOf(Map? logic) =>
    (isReactionLogic(logic) || isPassive(logic, 'trigger')) ? (logic?['trigger'] as String?) : null;

// ----------------------------------------------------------- Completar

/// Preenche as lacunas (respostas que o mestre não deu) com valores
/// sorteados e coerentes; o que já foi respondido não muda. Devolve a
/// lógica completa (cópia) e a lista das chaves preenchidas em `auto`.
Map<String, dynamic> autoCompleteLogic(
  Map? logic, {
  required num level,
  Random? rng,
  List<String> conditions = const ['frightened', 'sickened', 'off_guard', 'prone', 'slowed', 'enfeebled', 'clumsy', 'dazzled'],
  List<String> damageTypes = const ['fire', 'cold', 'acid', 'poison', 'force', 'slashing', 'piercing', 'bludgeoning'],
}) {
  final r = rng ?? Random();
  final out = Map<String, dynamic>.from(logic ?? const {});
  final filled = <String>[];
  T pick<T>(List<T> l) => l[r.nextInt(l.length)];
  void fill(String k, Object? Function() v) {
    if (out[k] != null) return;
    final value = v();
    if (value == null) return;
    out[k] = value;
    filled.add(k);
  }

  String cond() {
    final usable = conditions.where((c) => const {'frightened', 'sickened', 'off_guard', 'prone', 'slowed', 'enfeebled', 'clumsy', 'dazzled', 'stupefied', 'grabbed'}.contains(c)).toList();
    return pick(usable.isEmpty ? conditions : usable);
  }

  Map<String, dynamic> damage({bool limited = true}) => {'kind': 'damage', 'dice': areaDamage(level, limited: limited), 'type': pick(damageTypes)};

  fill('mode', () => r.nextDouble() < 0.6 ? 'active' : 'passive');
  final effects = logicEffects(out);
  if (out['mode'] == 'active') {
    fill('cost', () => r.nextDouble() < 0.12 ? 'reaction' : pick<Object>([1, 2, 2]));
    if (out['cost'] == 'reaction') fill('trigger', () => pick(const ['damaged', 'hit', 'crit']));
    fill('target', () => out['cost'] == 'reaction' ? pick(const ['self', 'single']) : pick(const ['single', 'area', 'area', 'self']));
    final target = out['target'];
    if (target == 'area') {
      fill('shape', () => pick(abilityShapes));
      fill('size', () => switch (out['shape']) {
            'cone' => 3 + r.nextInt(4),
            'line' => 6 + r.nextInt(7),
            'emanation' => 1 + r.nextInt(3),
            _ => 2 + r.nextInt(3),
          });
      fill('range', () => out['shape'] == 'burst' ? 6 + r.nextInt(13) : 0);
    } else if (target == 'single') {
      fill('range', () => r.nextBool() ? 1 : 6 + r.nextInt(7));
    }
    fill('check', () => switch (target) { 'self' => 'auto', 'area' => 'save', _ => r.nextBool() ? 'attack' : 'save' });
    if (out['check'] == 'save') {
      fill('save', () => pick(abilitySaves));
      fill('dc', () => abilityDc(level));
    }
    if (out['check'] == 'attack') fill('attack', () => abilityAttack(level));
    if (effects.isEmpty) {
      if (target == 'self') {
        effects.add(r.nextBool() ? {'kind': 'heal', 'dice': healDice(level)} : {'kind': 'bonus', 'stat': pick(const ['attack', 'ac', 'damage']), 'value': 1 + r.nextInt(2)});
      } else {
        effects.add(damage(limited: target == 'area'));
        if (r.nextDouble() < 0.4) effects.add({'kind': 'condition', 'id': cond(), 'value': 1});
      }
      out['effects'] = effects;
      filled.add('effects');
    }
    if (out['check'] == 'save' && effects.any((e) => e['kind'] == 'damage')) fill('basic', () => true);
    if (target == 'area' && out['cost'] != 'reaction') fill('recharge', () => r.nextBool());
  } else {
    fill('passive', () => pick(const ['aura', 'trigger', 'pack', 'charges', 'always']));
    switch (out['passive']) {
      case 'aura':
        fill('radius', () => 2 + r.nextInt(5));
        fill('who', () => 'enemies');
        fill('check', () => 'save');
        if (out['check'] == 'save') {
          fill('save', () => pick(const ['fortitude', 'will']));
          fill('dc', () => abilityDc(level));
        }
        if (effects.isEmpty) {
          effects.add(r.nextBool() ? {'kind': 'condition', 'id': cond(), 'value': 1} : damage(limited: false));
          out['effects'] = effects;
          filled.add('effects');
        }
      case 'trigger':
        fill('trigger', () => pick(abilityTriggers.where((t) => t != 'zeroHp').toList()));
        if (effects.isEmpty) {
          effects.add(switch (out['trigger']) {
            'turnStart' => {'kind': 'heal', 'dice': '${max(2, _lv(level))}'},
            'hit' || 'crit' => {'kind': 'condition', 'id': cond(), 'value': 1},
            _ => damage(limited: false),
          });
          out['effects'] = effects;
          filled.add('effects');
        }
      case 'pack':
        final p = Map<String, dynamic>.from((out['pack'] as Map?) ?? const {});
        if (p.isEmpty) {
          out['pack'] = {'count': 2, 'radius': 1 + r.nextInt(2), 'same': 'any', 'near': 'target'};
          filled.add('pack');
        }
        if (effects.isEmpty) {
          effects.add(r.nextBool() ? {'kind': 'damage', 'dice': smallExtraDamage(level), 'type': pick(damageTypes)} : {'kind': 'bonus', 'stat': 'attack', 'value': 1 + r.nextInt(2)});
          out['effects'] = effects;
          filled.add('effects');
        }
      case 'charges':
        final c = Map<String, dynamic>.from((out['charges'] as Map?) ?? const {});
        if (c.isEmpty) {
          out['charges'] = {'max': 2 + r.nextInt(3), 'gain': pick(const ['hit', 'damaged', 'turn'])};
          filled.add('charges');
        }
        if (effects.isEmpty) {
          effects.add(r.nextBool() ? damage() : {'kind': 'condition', 'id': cond(), 'value': 1 + r.nextInt(2)});
          out['effects'] = effects;
          filled.add('effects');
        }
      default: // always
        if (effects.isEmpty) {
          effects.add({'kind': 'bonus', 'stat': pick(const ['ac', 'attack']), 'value': 1 + r.nextInt(2)});
          out['effects'] = effects;
          filled.add('effects');
        }
    }
  }
  if (filled.isNotEmpty) out['auto'] = {...((out['auto'] as List?) ?? const []).map((e) => '$e'), ...filled}.toList();
  return out;
}

// --------------------------------------------------------------- Mesa

/// Ação da barra para uma lógica ativa (mesmo formato de `grantedActions`).
Map<String, dynamic> logicAction(Map ability, Map logic, {num level = 1}) {
  final target = '${logic['target'] ?? 'single'}';
  final check = '${logic['check'] ?? 'auto'}';
  final effects = logicEffects(logic);
  final cost = logic['cost'];
  return {
    'id': '${ability['id'] ?? ability['name'] ?? 'ability'}',
    'cost': cost is num ? cost.toInt() : (cost ?? 1),
    'logic': true,
    'target': target,
    'check': check,
    if (check == 'save') 'saveAttribute': '${logic['save'] ?? 'reflex'}',
    if (check == 'save') 'dc': (logic['dc'] as num?)?.toInt() ?? abilityDc(level),
    if (check == 'attack') 'attackBonus': (logic['attack'] as num?)?.toInt() ?? abilityAttack(level),
    'shape': switch (target) { 'self' => 'self', 'single' => 'single', _ => switch (logic['shape']) { 'cone' => 'cone', 'line' => 'line', 'emanation' => 'aura', _ => 'sphere' } },
    if (target == 'area') 'size': ((logic['size'] as num?) ?? 2).toInt(),
    'range': ((logic['range'] as num?) ?? (target == 'single' ? 1 : 0)).toInt(),
    if (logic['basic'] == false) 'halfOnSave': false,
    'damage': [
      for (final e in effects)
        if (e['kind'] == 'damage') {'dice': '${e['dice'] ?? '1d6'}', 'type': '${e['type'] ?? ''}'},
    ],
    'effects': effects,
    if (logic['recharge'] == true) 'recharge': const [5, 6],
    // Filtros de afetados (quem: alvo, aliados...; tipo, grupo, nível, condição).
    if (logic['affects'] != null) 'affects': logic['affects'],
    if (logic['filter'] is Map) 'filter': logic['filter'],
  };
}

/// Posição de um token para as contas de matilha e aura.
class LogicActor {
  const LogicActor({required this.id, required this.x, required this.y, this.size = 1, this.type = '', this.group = '', this.enemy = false});
  final String id;
  final int x, y, size;

  /// Tipo da criatura (nome ou primeiro traço) e grupo de NPCs.
  final String type, group;

  /// Lado oposto ao de quem tem a habilidade.
  final bool enemy;
}

/// Distância em casas entre as bordas de dois tokens (diagonal conta 1).
int logicDistance(LogicActor a, LogicActor b) {
  int gap(int a0, int as, int b0, int bs) => max(0, max(a0 - (b0 + bs - 1), b0 - (a0 + as - 1)));
  return max(gap(a.x, a.size, b.x, b.size), gap(a.y, a.size, b.y, b.size));
}

/// Passiva de matilha satisfeita: aliados suficientes perto do alvo (ou de
/// si) e, se pedir, o alvo com a condição.
bool packSatisfied(Map logic, {required LogicActor self, required LogicActor target, required Iterable<LogicActor> others, Set<String> targetConditions = const {}}) {
  final p = (logic['pack'] as Map?) ?? const {};
  final cond = p['targetCondition'] as String?;
  if (cond != null && cond.isNotEmpty && !targetConditions.contains(cond)) return false;
  final need = ((p['count'] as num?) ?? 0).toInt();
  if (need <= 0) return true;
  final radius = ((p['radius'] as num?) ?? 1).toInt();
  final near = p['near'] == 'self' ? self : target;
  final same = '${p['same'] ?? 'any'}';
  var n = 0;
  for (final o in others) {
    if (o.id == self.id || o.id == target.id || o.enemy) continue;
    if (same == 'type' && o.type != self.type) continue;
    if (same == 'group' && (o.group.isEmpty || o.group != self.group)) continue;
    if (logicDistance(o, near) <= radius) n++;
  }
  return n >= need;
}

/// Soma dos bônus fixos ("sempre ativa") de [stat] nas habilidades.
int alwaysBonus(Iterable<Map> abilities, String stat) {
  var total = 0;
  for (final a in abilities) {
    final l = a['logic'];
    if (l is! Map || !isPassive(l, 'always')) continue;
    for (final e in logicEffects(l)) {
      if (e['kind'] == 'bonus' && e['stat'] == stat) total += ((e['value'] as num?) ?? 0).toInt();
    }
  }
  return total;
}

/// Ganha uma carga em [key]; ao completar, zera e devolve true (efeito sai).
bool gainCharge(Map<String, dynamic> creature, String key, Map logic) {
  final c = (logic['charges'] as Map?) ?? const {};
  final top = max(1, ((c['max'] as num?) ?? 3).toInt());
  final all = Map<String, dynamic>.from((creature['charges'] as Map?) ?? const {});
  final now = ((all[key] as num?) ?? 0).toInt() + 1;
  final full = now >= top;
  all[key] = full ? 0 : now;
  creature['charges'] = all;
  return full;
}

int chargesOf(Map creature, String key) => (((creature['charges'] as Map?)?[key] as num?) ?? 0).toInt();

// ---------------------------------------------------- Habilidades conhecidas

/// Classificação de uma habilidade pelo nome e pelo texto do glossário.
String abilityCategoryOf(String name, {String glossary = '', Map? logic}) {
  final n = name.toLowerCase();
  if (logic != null && logic.isNotEmpty) {
    if (isReactionLogic(logic)) return 'reaction';
    return isActiveLogic(logic) ? 'active' : 'passive';
  }
  bool any(List<String> words) => words.any(n.contains);
  if (any(const ['telepathy', 'comms', 'shortwave', 'radio', 'electrocommunication', 'language', 'tongues', 'speak', 'voice', 'transponder'])) {
    return n.contains('silence') ? 'trait' : 'dialogue';
  }
  if (any(const ['vision', 'sense', 'sight', 'scent', 'echolocation', 'tremor', 'wavesense', 'lifesense', 'thoughtsense', 'painsight', 'see '])) {
    if (!n.contains('blind')) return 'sense';
  }
  if (any(const ['glide', 'tunnel', 'passage', 'gallop', 'speed surge', 'swiftness', 'skip between', 'slip drive', 'swim', 'climb', 'burrow', 'hover', 'scuttle', 'leap', 'jump', 'ride', 'flight', 'fly'])) {
    return 'movement';
  }
  final g = glossary.toLowerCase();
  if (g.startsWith('[reaction]') || any(const ['reactive strike', 'shield block', 'ferocity', 'buck'])) return 'reaction';
  if (RegExp(r'^\[(1|2|3|1-2|one|two|three)[^\]]*action').hasMatch(g) || g.startsWith('[free')) return 'active';
  if (any(const ['breath', 'constrict', 'trample', 'swallow', 'pounce', 'rend', 'throw', 'drink blood', 'grab', 'engulf', 'gaze', 'web trap', 'frenzy', 'spit', 'spray', 'blast'])) {
    if (!any(const ['no breath', 'deep breath', 'hold breath'])) return 'active';
  }
  if (any(const ['aura', 'presence', 'stench', 'pack', 'sneak attack', 'momentum', 'fast healing', 'regeneration', 'venom', 'poison', 'disease', 'mauler', 'resonance'])) {
    return 'passive';
  }
  if (any(const ['no breath', 'construct', 'anatomy', 'healing', 'mind', 'blindness', 'powerless', 'rejuvenation', 'defenses', 'bound', 'adaptation',
    'vulnerab', 'immun', 'amphibious', 'armor', 'swarm', 'troop', 'statue', 'crumble', 'coven', 'dependency', 'remains', 'meltdown', 'covered'])) {
    return 'trait';
  }
  return 'misc';
}

/// Nome que é só um golpe mal lido do compêndio ("jaws +12").
bool isStrikeLikeName(String name) => RegExp(r'^[a-z][\w\s\-]* [+-]\d+$').hasMatch(name.trim());

String _breathType(String n) {
  if (n.contains('frost') || n.contains('cold') || n.contains('ice')) return 'cold';
  if (n.contains('lightning') || n.contains('storm') || n.contains('electric')) return 'lightning';
  if (n.contains('acid')) return 'acid';
  if (n.contains('poison') || n.contains('toxic')) return 'poison';
  if (n.contains('sonic') || n.contains('thunder')) return 'thunder';
  return 'fire';
}

/// Lógica pronta das habilidades mais comuns do compêndio (PF2e/SF2e), com
/// os números pelo nível da criatura. Null = só texto.
Map<String, dynamic>? knownAbilityLogic(String name, num level) {
  final n = name.trim().toLowerCase();
  final dc = abilityDc(level);
  Map<String, dynamic> dmg(String dice, String type) => {'kind': 'damage', 'dice': dice, 'type': type};
  Map<String, dynamic> cond(String id, [int v = 1]) => {'kind': 'condition', 'id': id, 'value': v};
  if (n.contains('breath') && !n.contains('no breath') && !n.contains('deep breath') && !n.contains('hold breath')) {
    return {
      'mode': 'active', 'cost': 2, 'target': 'area', 'shape': 'cone', 'size': level < 8 ? 6 : 12, 'range': 0,
      'check': 'save', 'save': 'reflex', 'basic': true, 'dc': dc, 'recharge': true,
      'effects': [dmg(areaDamage(level), _breathType(n))],
    };
  }
  switch (n) {
    case 'pack attack':
    case 'pack tactics':
    case 'pack hunter':
      return {'mode': 'passive', 'passive': 'pack', 'pack': {'count': 2, 'radius': 1, 'same': 'any', 'near': 'target'}, 'effects': [dmg(smallExtraDamage(level), '')]};
    case 'sneak attack':
      return {'mode': 'passive', 'passive': 'pack', 'pack': {'count': 0, 'targetCondition': 'off_guard'}, 'effects': [{...dmg(smallExtraDamage(level), ''), 'precision': true}]};
    case 'mauler':
      return {'mode': 'passive', 'passive': 'pack', 'pack': {'count': 0, 'targetCondition': 'grabbed'}, 'effects': [{'kind': 'bonus', 'stat': 'attack', 'value': 1}]};
    case 'frightful presence':
      return {
        'mode': 'passive', 'passive': 'aura', 'pulse': 'turnStart', 'radius': 18, 'who': 'enemies', 'check': 'save', 'save': 'will', 'dc': dc,
        'immunity': {'after': 'success', 'hours': 24}, 'effects': [cond('frightened')],
      };
    case 'stench':
      return {
        'mode': 'passive', 'passive': 'aura', 'pulse': 'turnStart', 'radius': 6, 'who': 'enemies', 'check': 'save', 'save': 'fortitude', 'dc': dc,
        'immunity': {'after': 'success', 'hours': 24}, 'when': {'all': ['target.living']}, 'effects': [cond('sickened')],
      };
    case 'radioactive aura':
      return {
        'mode': 'passive', 'passive': 'aura', 'pulse': 'turnStart', 'radius': 2, 'who': 'enemies', 'check': 'save', 'save': 'fortitude', 'basic': true, 'dc': dc,
        'when': {'all': ['target.living']}, 'effects': [dmg(areaDamage(level, limited: false), 'poison')],
      };
    case 'heat':
    case 'heat aura':
    case 'fiery aura':
    case 'cold aura':
    case 'frost aura':
      return {
        'mode': 'passive', 'passive': 'aura', 'pulse': 'turnStart', 'radius': n == 'heat' ? 1 : 2, 'who': 'enemies', 'check': 'save', 'save': 'fortitude', 'basic': true, 'dc': dc,
        'effects': [dmg(smallExtraDamage(level), n.contains('cold') || n.contains('frost') ? 'cold' : 'fire')],
      };
    case 'precise strike':
      return {'mode': 'passive', 'passive': 'pack', 'pack': {'count': 0}, 'limit': {'max': 1, 'per': 'turn'}, 'effects': [{...dmg(smallExtraDamage(level), ''), 'precision': true}]};
    case 'ferocity':
      return {'mode': 'active', 'cost': 'reaction', 'trigger': 'zeroHp', 'target': 'self', 'check': 'auto', 'effects': [{'kind': 'special', 'id': 'stayAt1'}]};
    case 'constrict':
      return {'mode': 'active', 'cost': 1, 'target': 'single', 'range': 1, 'check': 'save', 'save': 'fortitude', 'basic': true, 'dc': dc, 'effects': [dmg(strikeDamage(level), 'bludgeoning')]};
    case 'greater constrict':
      return {
        'mode': 'active', 'cost': 1, 'target': 'single', 'range': 1, 'check': 'save', 'save': 'fortitude', 'basic': true, 'dc': dc,
        'effects': [dmg(strikeDamage(level), 'bludgeoning'), cond('unconscious')],
      };
    case 'trample':
      return {'mode': 'active', 'cost': 3, 'target': 'area', 'shape': 'line', 'size': 8, 'range': 0, 'check': 'save', 'save': 'reflex', 'basic': true, 'dc': dc, 'effects': [dmg(strikeDamage(level), 'bludgeoning')]};
    case 'swallow whole':
    case 'fast swallow':
      return {
        'mode': 'active', 'cost': n == 'fast swallow' ? 'free' : 1, 'target': 'single', 'range': 1, 'check': 'save', 'save': 'reflex', 'dc': dc,
        'effects': [dmg(strikeDamage(level), 'bludgeoning'), cond('grabbed'), cond('slowed')],
      };
    case 'engulf':
      return {
        'mode': 'active', 'cost': 2, 'target': 'area', 'shape': 'line', 'size': 6, 'range': 0, 'check': 'save', 'save': 'reflex', 'dc': dc,
        'effects': [dmg(strikeDamage(level), 'acid'), cond('grabbed'), cond('slowed')],
      };
    case 'swarming bites':
    case 'swarming stings':
      return {'mode': 'active', 'cost': 1, 'target': 'area', 'shape': 'emanation', 'size': 1, 'range': 0, 'check': 'save', 'save': 'reflex', 'basic': true, 'dc': dc, 'effects': [dmg(strikeDamage(level), 'piercing')]};
    case 'throw rock':
      return {'mode': 'active', 'cost': 1, 'target': 'single', 'range': 24, 'check': 'attack', 'attack': abilityAttack(level), 'effects': [dmg(strikeDamage(level), 'bludgeoning')]};
    case 'drink blood':
      return {'mode': 'active', 'cost': 1, 'target': 'single', 'range': 1, 'check': 'auto', 'effects': [dmg(smallExtraDamage(level), 'piercing'), {'kind': 'special', 'id': 'drain'}]};
    case 'grab':
    case 'improved grab':
    case 'tongue grab':
      return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'hit', 'effects': [cond('grabbed')]};
    case 'knockdown':
    case 'improved knockdown':
    case 'buck':
      return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'hit', 'effects': [cond('prone')]};
    case 'push':
    case 'improved push':
      return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'hit', 'effects': [{'kind': 'special', 'id': 'push'}]};
    case 'rend':
      return {'mode': 'passive', 'passive': 'charges', 'charges': {'max': 2, 'gain': 'hit'}, 'effects': [dmg(strikeDamage(level), 'slashing')]};
    case 'draconic momentum':
      return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'crit', 'effects': [{'kind': 'special', 'id': 'recharge'}]};
    case 'fast healing':
      return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'turnStart', 'effects': [{'kind': 'heal', 'dice': '${max(2, _lv(level))}'}]};
    case 'regeneration':
      return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'turnStart', 'effects': [{'kind': 'heal', 'dice': '${max(5, _lv(level) * 2)}'}]};
    case 'web trap':
      return {'mode': 'active', 'cost': 1, 'target': 'single', 'range': 6, 'check': 'attack', 'attack': abilityAttack(level), 'effects': [cond('grabbed')]};
    case 'focus gaze':
      return {'mode': 'active', 'cost': 1, 'target': 'single', 'range': 6, 'check': 'save', 'save': 'will', 'dc': dc, 'effects': [cond('stupefied')]};
    case 'shield block':
      return null; // depende do escudo: só texto
    case 'serpentfolk venom':
    case 'venom':
    case 'poison':
      return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'hit', 'check': 'save', 'save': 'fortitude', 'dc': dc, 'effects': [dmg(areaDamage(level, limited: false), 'poison')]};
    case 'explosion':
    case 'meltdown':
      return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'zeroHp', 'check': 'save', 'save': 'reflex', 'basic': true, 'dc': dc, 'radius': 4, 'effects': [dmg(areaDamage(level), 'fire')]};
  }
  if (n.contains('venom') || (n.contains('poison') && !n.contains('immun'))) {
    return {'mode': 'passive', 'passive': 'trigger', 'trigger': 'hit', 'check': 'save', 'save': 'fortitude', 'dc': dc, 'effects': [dmg(areaDamage(level, limited: false), 'poison')]};
  }
  return null;
}

/// Habilidade com a lógica pronta (a dela ou a conhecida pelo nome).
Map<String, dynamic>? logicOf(Map ability, num level) {
  final own = ability['logic'];
  if (own is Map && own.isNotEmpty) return Map<String, dynamic>.from(own);
  if (ability['rp'] == true) return null;
  final n = ability['name'];
  return knownAbilityLogic('${n is Map ? n['en'] ?? n.values.first : n ?? ''}', level);
}

// ------------------------------------------------- Editor estendido (PDF)

/// Os filtros da frase "Quando [evento], se [condições]..." estão
/// satisfeitos pelos [facts] do momento? Grupos: todos (all), algum (any),
/// nenhum (none). Sem filtros: sempre.
bool logicConditionsMet(Map? logic, Set<String> facts) {
  final w = logic?['when'];
  if (w is! Map) return true;
  List<String> of(String k) => [for (final x in (w[k] as List?) ?? const []) '$x'];
  final all = of('all'), any = of('any'), none = of('none');
  if (!all.every(facts.contains)) return false;
  if (any.isNotEmpty && !any.any(facts.contains)) return false;
  return !none.any(facts.contains);
}

/// Valor dinâmico nos dados: `{level}` e `{halfLevel}` viram o nível da
/// criatura ("{halfLevel}d6" no nível 7 = "3d6"; mínimo 1).
String resolveDice(String dice, num level) {
  final l = level.round();
  return dice.replaceAll('{level}', '${max(1, l)}').replaceAll('{halfLevel}', '${max(1, (l + 1) ~/ 2)}');
}

/// Composição do dano (PDF do editor): no crítico, (partes normais) × 2 +
/// partes só de crítico. Ex.: (7 + 3) × 2 + 4 = 24.
int composeDamage({required List<int> normal, List<int> critOnly = const [], bool crit = false}) {
  final base = normal.fold<int>(0, (a, b) => a + b);
  return crit ? base * 2 + critOnly.fold<int>(0, (a, b) => a + b) : base;
}

/// O efeito de dano entra neste resultado? `critical: only` só no crítico;
/// `precision` some contra quem é imune a precisão.
bool damagePartApplies(Map effect, {required bool crit, Set<String> immunities = const {}}) {
  if (effect['critical'] == 'only' && !crit) return false;
  if (effect['precision'] == true && immunities.any((i) => i.toLowerCase().contains('precision'))) return false;
  return true;
}

/// Chave do limite de usos: por turno, por rodada ou por alvo no turno.
String limitKey(Map logic, {required String turnKey, String? targetId}) {
  final per = '${(logic['limit'] as Map?)?['per'] ?? 'turn'}';
  return switch (per) {
    'round' => turnKey.split('/').first,
    'target' => '$turnKey#${targetId ?? ''}',
    _ => turnKey,
  };
}

/// Ainda pode usar ([holder] guarda os usos em `limits`)? Sem limite: sim.
bool limitAllows(Map holder, String abilityKey, Map logic, {required String turnKey, String? targetId}) {
  final lim = logic['limit'];
  if (lim is! Map) return true;
  final maxUses = max(1, ((lim['max'] as num?) ?? 1).toInt());
  final k = limitKey(logic, turnKey: turnKey, targetId: targetId);
  final used = ((((holder['limits'] as Map?)?[abilityKey] as Map?)?[k] as num?) ?? 0).toInt();
  return used < maxUses;
}

/// Marca um uso no limite (guarda só a janela atual, para não crescer).
void recordLimitUse(Map<String, dynamic> holder, String abilityKey, Map logic, {required String turnKey, String? targetId}) {
  if (logic['limit'] is! Map) return;
  final k = limitKey(logic, turnKey: turnKey, targetId: targetId);
  final all = Map<String, dynamic>.from((holder['limits'] as Map?) ?? const {});
  final mine = Map<String, dynamic>.from((all[abilityKey] as Map?) ?? const {});
  final prefix = turnKey.split('/').first;
  mine.removeWhere((key, _) => !key.startsWith(prefix));
  mine[k] = ((mine[k] as num?) ?? 0).toInt() + 1;
  all[abilityKey] = mine;
  holder['limits'] = all;
}

/// Grau da resistência que dá imunidade ([degreeIndex]: 0 falha crítica … 3
/// sucesso crítico).
bool immunityEarned(Map logic, int degreeIndex) {
  final im = logic['immunity'];
  if (im is! Map) return false;
  return degreeIndex >= (im['after'] == 'criticalSuccess' ? 3 : 2);
}

/// [targetId] está imune a esta habilidade de [holder]?
bool isImmuneTo(Map holder, String abilityKey, String targetId) =>
    (((holder['immuneTo'] as Map?)?[abilityKey] as List?) ?? const []).contains(targetId);

void grantImmunity(Map<String, dynamic> holder, String abilityKey, String targetId) {
  final all = Map<String, dynamic>.from((holder['immuneTo'] as Map?) ?? const {});
  final list = [...((all[abilityKey] as List?) ?? const [])];
  if (!list.contains(targetId)) list.add(targetId);
  all[abilityKey] = list;
  holder['immuneTo'] = all;
}

/// Simulador: o que cada grau de sucesso faz (do pior para o melhor).
/// Dano: fator (2 = dobro, 0.5 = metade); condições: valor extra.
List<({int degree, double damage, bool conditions, int conditionBonus})> simulateLogic(Map logic) {
  final save = logic['check'] == 'save';
  final attack = logic['check'] == 'attack';
  final basic = logic['basic'] != false;
  return [
    for (var d = 0; d < 4; d++)
      if (save)
        (degree: d, damage: const [2.0, 1.0, 0.5, 0.0][d] * (d == 2 && !basic ? 0 : 1), conditions: d <= 1, conditionBonus: d == 0 ? 1 : 0)
      else if (attack)
        (degree: d, damage: const [0.0, 0.0, 1.0, 2.0][d], conditions: d >= 2, conditionBonus: 0)
      else
        (degree: d, damage: 1.0, conditions: true, conditionBonus: 0),
  ];
}

/// Problemas da lógica, como chaves de tradução (mensagens do editor).
List<String> validateLogic(Map? logic) {
  if (logic == null || logic['mode'] == null) return const [];
  final out = <String>[];
  final fx = logicEffects(logic);
  if (fx.isEmpty && !(logic['mode'] == 'passive' && logic['passive'] == 'aura' && logic['pulse'] == 'continuous')) out.add('logic.val.noEffects');
  for (final e in fx) {
    if ((e['kind'] == 'damage' || e['kind'] == 'heal') && '${e['dice'] ?? ''}'.trim().isEmpty) out.add('logic.val.noDice');
    if (e['kind'] == 'damage' && e['critical'] == 'only' && logic['check'] == 'auto') out.add('logic.val.critNoRoll');
  }
  if (logic['mode'] == 'active') {
    if (logic['cost'] == 'reaction' && logic['trigger'] == null) out.add('logic.val.noTrigger');
    if (logic['target'] == null) out.add('logic.val.noTarget');
  } else {
    if (logic['passive'] == 'trigger' && logic['trigger'] == null) out.add('logic.val.noTrigger');
    if (logic['passive'] == 'aura' && logic['pulse'] == 'continuous' && logic['check'] == 'save') out.add('logic.val.continuousSave');
  }
  if (logic['immunity'] is Map && logic['check'] != 'save') out.add('logic.val.immunityNoSave');
  return out.toSet().toList();
}

/// Modelos para começar uma habilidade (PDF do editor).
const logicTemplates = <String, Map<String, dynamic>>{
  'auraContinuous': {
    'mode': 'passive', 'passive': 'aura', 'pulse': 'continuous', 'radius': 3, 'who': 'allies',
    'effects': [{'kind': 'bonus', 'stat': 'ac', 'value': 1}],
  },
  'auraPulse': {
    'mode': 'passive', 'passive': 'aura', 'pulse': 'turnStart', 'radius': 2, 'who': 'enemies',
    'check': 'save', 'save': 'fortitude', 'basic': true,
    'when': {'all': ['target.living']},
    'effects': [{'kind': 'damage', 'dice': '{halfLevel}d6', 'type': 'fire'}],
  },
  'auraImmunity': {
    'mode': 'passive', 'passive': 'aura', 'pulse': 'turnStart', 'radius': 6, 'who': 'enemies',
    'check': 'save', 'save': 'will', 'immunity': {'after': 'success', 'hours': 24},
    'effects': [{'kind': 'condition', 'id': 'frightened', 'value': 1}],
  },
  'extraDamage': {
    'mode': 'passive', 'passive': 'pack', 'pack': {'count': 0, 'targetCondition': 'off_guard'},
    'limit': {'max': 1, 'per': 'turn'},
    'effects': [{'kind': 'damage', 'dice': '1d6', 'type': '', 'precision': true}],
  },
  'onHit': {
    'mode': 'passive', 'passive': 'trigger', 'trigger': 'hit', 'check': 'save', 'save': 'fortitude',
    'when': {'all': ['strike.melee']},
    'effects': [{'kind': 'condition', 'id': 'sickened', 'value': 1}],
  },
  'onCrit': {
    'mode': 'passive', 'passive': 'trigger', 'trigger': 'crit',
    'effects': [{'kind': 'damage', 'dice': '1d10', 'type': 'bleed', 'critical': 'only'}],
  },
  'reaction': {
    'mode': 'active', 'cost': 'reaction', 'trigger': 'damaged', 'target': 'single', 'range': 1, 'check': 'attack',
    'effects': [{'kind': 'damage', 'dice': '{halfLevel}d8', 'type': 'slashing'}],
  },
};
