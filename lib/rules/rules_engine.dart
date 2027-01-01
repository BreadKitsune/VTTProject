import 'dart:math';

import '../games/game_system.dart';
import '../games/translations.dart' show originalText;
import '../combat/ability_actions.dart';
import 'ancestry_rules.dart';
import 'character.dart';
import 'formula.dart';
import 'house_rules.dart';
import 'ammo.dart' show ammoFamilyOfItem;
import 'item_rules.dart' show ammoKindOf;
import 'sync_cache.dart';

/// Modos da mesa. Level up só é permitido em [exploration].
enum TableMode { exploration, turns, combat }

/// Tipos de rolagem/valor que condições podem afetar.
enum RollKind { check, save, attack, ac, dc, initiative }

enum RollMode { normal, advantage, disadvantage }

/// Uma parcela de um valor calculado, para mostrar "de onde veio" cada número.
class Part {
  const Part(this.label, this.amount, {this.fromCondition = false});
  final String label;
  final num amount;
  final bool fromCondition;
}

class StatLine {
  StatLine(this.parts,
      {this.mode = RollMode.normal,
      this.rankIndex,
      this.autoFail,
      this.consumes = const [],
      this.situational = const [],
      this.adv = false,
      this.dis = false});

  final List<Part> parts;
  final RollMode mode;
  final int? rankIndex;

  /// Efeitos "até o próximo teste" que esta rolagem gasta (ids em
  /// [Character.activeEffects]).
  final List<String> consumes;

  /// Benefícios situacionais que podem valer nesta rolagem; quem rola
  /// confirma se a condição acontece (cada um traz `name` da habilidade).
  final List<Map<String, dynamic>> situational;

  /// Fontes de vantagem e desvantagem antes de se anularem.
  final bool adv, dis;

  /// A mesma rolagem com os situacionais confirmados ([chosen]):
  /// vantagem/desvantagem e bônus somam aos que já havia.
  StatLine withSituational(List<Map<String, dynamic>> chosen) {
    var a = adv, d = dis;
    final extra = <Part>[];
    for (final x in chosen) {
      if (x['mode'] == 'advantage') a = true;
      if (x['mode'] == 'disadvantage') d = true;
      final b = x['bonus'] as num?;
      if (b != null && b != 0) extra.add(Part('${x['name'] ?? 'situational'}', b, fromCondition: true));
    }
    return StatLine([...parts, ...extra],
        mode: a == d ? RollMode.normal : (a ? RollMode.advantage : RollMode.disadvantage),
        rankIndex: rankIndex,
        autoFail: autoFail,
        consumes: consumes,
        adv: a,
        dis: d);
  }

  /// Id da condição que faz esta rolagem falhar automaticamente.
  final String? autoFail;

  int get total => parts.fold<num>(0, (a, p) => a + p.amount).round();
  bool get affectedByCondition =>
      parts.any((p) => p.fromCondition) || mode != RollMode.normal || autoFail != null;

  /// Expressão de dados para rolar este valor com o d20 do sistema.
  String rollExpression(String check) {
    final base = switch (mode) {
      RollMode.advantage => '2d20kh1',
      RollMode.disadvantage => '2d20kl1',
      RollMode.normal => check,
    };
    final t = total;
    return t == 0 ? base : (t > 0 ? '$base+$t' : '$base$t');
  }
}

class Rank {
  Rank(this.raw);
  final Map<String, dynamic> raw;
  String get id => raw['id'] as String;
  Object? get name => raw['name'];
  num get bonus => (raw['bonus'] as num?) ?? 0;
  bool get addLevel => raw['addLevel'] == true;
}

class LevelUpResult {
  LevelUpResult(this.newLevel, this.hpGained, this.features);
  final int newLevel;
  final int hpGained;
  final List<Object?> features;
}

/// Calcula a ficha a partir do JSON do sistema: modificadores, proficiência,
/// perícias, salvaguardas, valores derivados (fórmulas), efeitos de condições
/// e progressão de nível, nas regras da Paizo (Pathfinder 2e e Starfinder 2e).
class RulesEngine {
  RulesEngine(this.system);

  final GameSystem system;

  /// Regras de casa da campanha aberta (a mesa liga; fora dela, nenhuma).
  HouseRules Function() houseOf = () => HouseRules.none;
  HouseRules get house => houseOf();

  // ---------- Dados do JSON ----------

  Map<String, dynamic> get _scoreCfg => system.mapOf('attributeScore');
  int get scoreDefault => (_scoreCfg['default'] as num?)?.toInt() ?? 10;
  int get scoreMin => (_scoreCfg['min'] as num?)?.toInt() ?? 1;
  int get scoreMax => (_scoreCfg['max'] as num?)?.toInt() ?? 30;
  String get checkDice => (system.dice['check'] as String?) ?? '1d20';

  List<Rank> get ranks => ((system.proficiency['ranks'] as List?) ?? const [])
      .whereType<Map>()
      .map((r) => Rank(Map<String, dynamic>.from(r)))
      .toList();

  /// Salvaguardas: lista explícita no JSON ou uma por atributo.
  List<Map<String, dynamic>> get saves {
    final explicit = system.listOf('saves');
    if (explicit.isNotEmpty) return explicit;
    return [
      for (final a in system.attributes)
        {'id': a['id'], 'attribute': a['id'], 'name': a['name'], 'abbr': a['abbr']},
    ];
  }

  /// Testes com grau de proficiência que não são perícias (ex.: Percepção no PF2e).
  List<Map<String, dynamic>> get otherChecks => system.listOf('otherChecks');
  List<Map<String, dynamic>> get classes => system.listOf('classes');
  List<Map<String, dynamic>> get ancestries => system.listOf('ancestries');
  List<Map<String, dynamic>> get inputs => system.listOf('inputs');
  List<Map<String, dynamic>> get derivedDefs => system.listOf('derived');

  Map<String, dynamic>? classOf(Character c) =>
      classes.where((k) => k['id'] == c.classId).firstOrNull;
  /// Ancestralidade da ficha (pelo ID ou por um ID antigo em `aliases`).
  Map<String, dynamic>? ancestryOf(Character c) => c.ancestryId == null
      ? null
      : ancestries.where((k) => k['id'] == c.ancestryId || ((k['aliases'] as List?) ?? const []).contains(c.ancestryId)).firstOrNull;

  Map<String, dynamic>? conditionDef(String id) =>
      system.conditions.where((k) => k['id'] == id).firstOrNull;

  // ---------- Criação ----------

  Character createCharacter({
    required String name,
    String owner = 'DM',
    String? classId,
    String? ancestryId,
  }) {
    final c = Character(
      id: Character.newId(),
      name: name,
      owner: owner,
      classId: classId,
      ancestryId: ancestryId,
      scores: {for (final a in system.attributes) a['id'] as String: scoreDefault},
      inputs: {
        for (final i in inputs) i['id'] as String: (i['default'] as num?) ?? 0,
      },
    );
    // Proficiências iniciais da classe (salvaguardas e outros testes).
    final cls = classOf(c);
    for (final e in ((cls?['saveRanks'] as Map?) ?? const {}).entries) {
      c.saveRanks[e.key.toString()] = (e.value as num).toInt();
    }
    for (final e in ((cls?['otherRanks'] as Map?) ?? const {}).entries) {
      c.saveRanks[e.key.toString()] = (e.value as num).toInt();
    }
    for (final e in ((cls?['inputDefaults'] as Map?) ?? const {}).entries) {
      c.inputs[e.key.toString()] = e.value as num;
    }
    c.hp = maxHp(c);
    return c;
  }

  // ---------- Cálculos básicos ----------

  /// Modificador do atributo (o valor guardado já é o modificador).
  int modifier(Character c, String attributeId) => c.scores[attributeId] ?? scoreDefault;

  /// Bônus do grau de proficiência (destreinado 0; treinado+ = bônus + nível).
  int profFor(Character c, int rankIndex) {
    final rs = ranks;
    if (rs.isEmpty || rankIndex <= 0) return 0;
    final r = rs[rankIndex.clamp(0, rs.length - 1)];
    return (r.bonus + (r.addLevel ? c.level : 0)).round();
  }

  /// Variáveis disponíveis para as fórmulas do JSON.
  Map<String, num> variables(Character c) {
    final v = <String, num>{
      'level': c.level,
    };
    for (final a in system.attributes) {
      final id = a['id'] as String;
      v['score.$id'] = c.scores[id] ?? scoreDefault;
      v['mod.$id'] = modifier(c, id);
    }
    final rs = ranks;
    for (var i = 0; i < rs.length; i++) {
      v['prof.${rs[i].id}'] = profFor(c, i);
    }
    for (final i in inputs) {
      final id = i['id'] as String;
      final raw = c.inputs[id] ?? (i['default'] as num?) ?? 0;
      // Campos do tipo "rank" viram o bônus de proficiência daquele grau.
      v[id] = i['type'] == 'rank' ? profFor(c, raw.toInt()) : raw;
    }
    for (final s in system.skills) {
      final id = s['id'] as String;
      v['skill.$id'] = _rankedBase(c, s, c.skillRanks[id] ?? 0);
    }
    if (hasArmorRules) _armorVariables(c, v);
    // Bônus de itens equipados (ex.: anel de proteção) e carga carregada.
    v['items.acBonus'] = c.equippedItems.fold<num>(0, (a, i) => a + ((i['acBonus'] as num?) ?? 0));
    v['items.load'] = carriedLoad(c);
    void fields(String prefix, List<Map<String, dynamic>> list, Map<String, dynamic>? chosen,
        String defaultsKey) {
      final defaults = system.mapOf(defaultsKey);
      for (final k in list) {
        for (final f in ((k['fields'] as Map?) ?? const {}).keys) {
          v['$prefix.$f'] = (defaults[f] as num?) ?? 0;
        }
      }
      defaults.forEach((f, val) => v['$prefix.$f'] = val as num);
      ((chosen?['fields'] as Map?) ?? const {})
          .forEach((f, val) => v['$prefix.$f'] = val as num);
    }

    fields('class', classes, classOf(c), 'classDefaults');
    fields('ancestry', ancestries, ancestryOf(c), 'ancestryDefaults');
    // Ancestralidades estruturadas: PV pelo tamanho, deslocamento pela
    // herança, PV extras e penalidade de armadura das concessões.
    final anc = ancestryOf(c);
    if (isStructuredAncestry(anc)) {
      final hp = ancestryHpFromChoice(c);
      if (hp != null) v['ancestry.hp'] = hp;
      final land = speedsOf(c)['land'];
      if (land != null || anc?['speedFromHeritage'] == true) v['ancestry.speed'] = land ?? 0;
      v['hpBonus'] = (v['hpBonus'] ?? 0) + grantedHp(c);
      if (ignoresArmorSpeedPenalty(c)) v['armor.speedPenalty'] = 0;
    }
    // Salvaguardas e testes extras viram variáveis (ex.: "perception").
    for (final s in [...saves, ...otherChecks]) {
      final id = s['id'] as String;
      v['save.$id'] = _rankedBase(c, s, c.saveRanks[id] ?? 0);
    }
    return v;
  }

  int _rankedBase(Character c, Map<String, dynamic> def, int rank) {
    final attr = def['attribute'] as String?;
    return (attr == null ? 0 : modifier(c, attr)) + profFor(c, rank);
  }

  /// Valores derivados do JSON, na ordem em que aparecem (um pode usar o anterior).
  Map<String, num> derived(Character c) {
    final vars = variables(c);
    final out = <String, num>{};
    final h = house;
    // Armadura com PV: sem PV de classe; metade dos PV da ancestralidade
    // por nível (o Con continua).
    if (h.armorHp) {
      vars['class.hp'] = (((vars['ancestry.hp'] ?? 0)) / 2).ceil();
      vars['ancestry.hp'] = 0;
    }
    for (final d in derivedDefs) {
      final id = d['id'] as String;
      try {
        final value = Formula.eval(d['formula'] as String, vars);
        out[id] = value;
        vars[id] = value;
      } on FormulaException {
        out[id] = 0;
        vars[id] = 0;
      }
    }
    // Membros: perna quebrada/decepada corta o deslocamento.
    if (h.limbs && out['speed'] != null) out['speed'] = out['speed']! * limbSpeedFactor(c);
    return out;
  }

  int maxHp(Character c) => (derived(c)['hp_max'] ?? 0).round().clamp(1, 99999);

  // ---------- Linhas de ficha (com condições) ----------

  StatLine skill(Character c, Map<String, dynamic> def) =>
      _ranked(c, def, c.skillRanks[def['id']] ?? 0, RollKind.check);

  /// Salvaguarda, ou teste extra como Percepção (que conta como teste).
  StatLine save(Character c, Map<String, dynamic> def) {
    final isCheck = otherChecks.any((o) => o['id'] == def['id']);
    return _ranked(c, def, c.saveRanks[def['id']] ?? 0,
        isCheck ? RollKind.check : RollKind.save);
  }

  StatLine attributeCheck(Character c, String attributeId) {
    final parts = <Part>[Part(attributeId, modifier(c, attributeId))];
    return _withConditions(c, parts, RollKind.check, attributeId);
  }

  StatLine _ranked(Character c, Map<String, dynamic> def, int rank, RollKind kind) {
    final attr = def['attribute'] as String?;
    final parts = <Part>[
      if (attr != null) Part(attr, modifier(c, attr)),
      if (rank > 0) Part('prof', profFor(c, rank)),
    ];
    return _withConditions(c, parts, kind, attr, rankIndex: rank, skillId: def['id'] as String?);
  }

  /// Valor derivado com condições aplicadas (ex.: CA com Desprevenido).
  StatLine derivedLine(Character c, Map<String, dynamic> def, Map<String, num> values) {
    final parts = [Part('base', values[def['id']] ?? 0)];
    final kind = switch (def['affectedAs']) {
      'ac' => RollKind.ac,
      'initiative' => RollKind.initiative,
      'check' => RollKind.check,
      'dc' => RollKind.dc,
      _ => null,
    };
    if (kind == null) return StatLine(parts);
    return _withConditions(c, parts, kind, def['attribute'] as String?);
  }

  StatLine _withConditions(Character c, List<Part> parts, RollKind kind, String? attribute,
      {int? rankIndex, String? skillId}) {
    final matched = <String>{};
    final flags = <String>{};
    final mods = conditionModifiers(c, kind, attribute, skillId: skillId, matched: matched, flags: flags);
    // Membros: cabeça quebrada/decepada, -5 nos ataques.
    final head = kind == RollKind.attack && house.limbs && limbDisabled(c, 'head');
    return StatLine([...parts, ...mods.$1, if (head) const Part('house:head', -5)],
        mode: mods.$2,
        rankIndex: rankIndex,
        autoFail: autoFailBy(c, kind, attribute),
        consumes: [
          for (final fx in c.activeEffects)
            if (fx['until'] == 'nextRoll' && matched.contains('fx:${fx['id']}')) '${fx['id']}',
        ],
        situational: situationalFor(c, kind, attribute, skillId: skillId),
        adv: flags.contains('adv'),
        dis: flags.contains('dis'));
  }

  /// Benefícios situacionais das habilidades da ficha que servem para esta
  /// rolagem (o tipo, o atributo e a perícia batem). Cada um volta com o
  /// `name` da habilidade.
  List<Map<String, dynamic>> situationalFor(Character c, RollKind kind, String? attribute, {String? skillId}) {
    final out = <Map<String, dynamic>>[];
    for (final (f, _) in abilitiesOf(c)) {
      for (final x in situationalOf(f)) {
        if (_effectMatches(x, kind, attribute, skillId, 1)) out.add({...x, 'name': f['name']});
      }
    }
    return out;
  }

  /// Gasta os efeitos "até o próximo teste" que [line] usou.
  void consumeRoll(Character c, StatLine line) {
    if (line.consumes.isEmpty) return;
    c.activeEffects.removeWhere((fx) => line.consumes.contains('${fx['id']}'));
  }

  bool _effectMatches(Map e, RollKind kind, String? attribute, String? skillId, int value) {
    if (value < ((e['minValue'] as num?) ?? 0)) return false;
    final to = ((e['to'] as List?) ?? const ['all']).cast<String>();
    final ok = to.contains('all') || to.contains(_kindKey(kind)) ||
        (kind == RollKind.initiative && to.contains('checks'));
    if (!ok) return false;
    final skills = (e['skills'] as List?)?.cast<String>();
    if (skills != null && (skillId == null || !skills.contains(skillId))) return false;
    if (e['skillsOnly'] == true && skillId == null) return false;
    final except = (e['exceptSkills'] as List?)?.cast<String>();
    if (except != null && skillId != null && except.contains(skillId)) return false;
    final attrs = (e['attributes'] as List?)?.cast<String>();
    return attrs == null || (attribute != null && attrs.contains(attribute));
  }

  /// Soma os efeitos das condições ativas para uma rolagem.
  ///
  /// Modificadores com `type` igual não se acumulam: vale o pior (penalidade)
  /// e o melhor (bônus), como as penalidades de status do PF2e. Sem `type`,
  /// tudo se acumula. Vantagem e desvantagem se anulam.
  (List<Part>, RollMode) conditionModifiers(Character c, RollKind kind, String? attribute,
      {String? skillId, Set<String>? matched, Set<String>? flags}) {
    final typedPenalty = <String, Part>{};
    final typedBonus = <String, Part>{};
    final untyped = <Part>[];
    var adv = false, dis = false;

    bool matches(Map e, int value) => _effectMatches(e, kind, attribute, skillId, value);

    // Fontes de efeito: condições ativas + efeitos do equipamento + efeitos
    // de habilidades em uso.
    final sources = <(String, int, Map, String)>[
      for (final active in c.conditions)
        if (conditionDef(active.id) case final def?)
          ('cond:${def['id']}:${active.value}', active.value, (def['effects'] as Map?) ?? const {}, 'cond:${def['id']}'),
      ...equipmentEffects(c).map((e) => ('equip:${e.$1}', 1, e.$2, 'equip:${e.$1}')),
      for (final fx in c.activeEffects)
        if (fx['pending'] != true && fx['effects'] is Map) ('feat:${fx['name']}', 1, fx['effects'] as Map, 'fx:${fx['id']}'),
      // Bônus fixos de talentos e habilidades (catálogos).
      ...grantModifierSources(c),
    ];

    for (final (label, value, effects, key) in sources) {
      for (final m in ((effects['modifiers'] as List?) ?? const []).whereType<Map>()) {
        if (!matches(m, value)) continue;
        matched?.add(key);
        final per = m['per'];
        final amount = ((m['amount'] as num?) ?? 0) *
            (per == 'value' || per == 'stack' ? value : 1);
        if (amount == 0) continue;
        final part = Part(label, amount, fromCondition: true);
        final type = m['type'] as String?;
        if (type == null) {
          untyped.add(part);
        } else if (amount < 0) {
          if ((typedPenalty[type]?.amount ?? 0) > amount) typedPenalty[type] = part;
        } else {
          if ((typedBonus[type]?.amount ?? 0) < amount) typedBonus[type] = part;
        }
      }
      for (final r in ((effects['rollMode'] as List?) ?? const []).whereType<Map>()) {
        if (!matches(r, value)) continue;
        matched?.add(key);
        if (r['mode'] == 'advantage') adv = true;
        if (r['mode'] == 'disadvantage') dis = true;
      }
    }
    if (adv) flags?.add('adv');
    if (dis) flags?.add('dis');
    final mode = adv == dis
        ? RollMode.normal
        : (adv ? RollMode.advantage : RollMode.disadvantage);
    return ([...untyped, ...typedPenalty.values, ...typedBonus.values], mode);
  }

  /// Condição que faz falhar automaticamente (`autoFail` nos efeitos da
  /// condição). Devolve o id da condição, ou null.
  String? autoFailBy(Character c, RollKind kind, String? attribute) {
    for (final active in c.conditions) {
      final def = conditionDef(active.id);
      final list = ((def?['effects'] as Map?)?['autoFail'] as List?) ?? const [];
      for (final e in list.whereType<Map>()) {
        final to = ((e['to'] as List?) ?? const []).cast<String>();
        final attrs = (e['attributes'] as List?)?.cast<String>();
        if (to.contains(_kindKey(kind)) &&
            (attrs == null || (attribute != null && attrs.contains(attribute)))) {
          return active.id;
        }
      }
    }
    return null;
  }

  static String _kindKey(RollKind k) => switch (k) {
        RollKind.check => 'checks',
        RollKind.save => 'saves',
        RollKind.attack => 'attacks',
        RollKind.ac => 'ac',
        RollKind.dc => 'dcs',
        RollKind.initiative => 'initiative',
      };

  // ---------- Condições ----------

  /// Valor máximo. Nas condições sem valor, o número conta os turnos que
  /// faltam (ex.: Cego 3 cai 1 por turno com `endOfTurnDecrease`).
  int maxValue(Map<String, dynamic> def) => ((def['stacks'] ?? def['levels'] ?? def['maxValue']) as num?)?.toInt() ?? 9;

  bool isValued(Map<String, dynamic> def) =>
      def['valued'] == true || def['stacks'] != null || def['levels'] != null;

  void addCondition(Character c, String id, {int value = 1}) {
    final def = conditionDef(id);
    if (def == null) return;
    final existing = c.condition(id);
    final max = maxValue(def);
    if (existing != null) {
      existing.value = (existing.value + (isValued(def) ? value : 0)).clamp(1, max);
    } else {
      c.conditions.add(ActiveCondition(id, value.clamp(1, max)));
    }
    // Condições que removem outras (ex.: Molhado apaga Queimando).
    final removes = ((def['effects'] as Map?)?['removes'] as List?)?.cast<String>() ?? const [];
    c.conditions.removeWhere((x) => removes.contains(x.id));
  }

  void setConditionValue(Character c, String id, int value) {
    final def = conditionDef(id);
    if (def == null) return;
    if (value <= 0) {
      c.conditions.removeWhere((x) => x.id == id);
    } else {
      final existing = c.condition(id);
      if (existing == null) {
        addCondition(c, id, value: value);
      } else {
        existing.value = value.clamp(1, maxValue(def));
      }
    }
  }

  /// Fim do turno da ficha: condições que caem sozinhas (Amedrontado, com
  /// `endOfTurnDecrease` no JSON; concessões como Bravura Anã aumentam a
  /// queda) e efeitos "até o fim do seu turno".
  void endTurn(Character c) {
    for (final cond in [...c.conditions]) {
      final d = conditionDef(cond.id)?['endOfTurnDecrease'];
      if (d is num) setConditionValue(c, cond.id, cond.value - max(d.toInt(), conditionDecay(c, cond.id)));
    }
    expireEffects(c, 'ownTurnEnd');
  }

  /// Remove os efeitos com `until` == [until] (e a condição que eles
  /// aplicaram, ex.: Petrificado da Muralha de Pedra).
  void expireEffects(Character c, String until) {
    final gone = c.activeEffects.where((fx) => fx['until'] == until).toList();
    for (final fx in gone) {
      final cond = fx['condition'];
      if (cond is String) c.conditions.removeWhere((x) => x.id == cond);
    }
    c.activeEffects.removeWhere(gone.contains);
  }

  // ---------- Progressão ----------

  Map<String, dynamic> get _prog => system.progression;
  int get maxLevel => (_prog['maxLevel'] as num?)?.toInt() ?? 20;
  List<String> get progressionModes =>
      ((_prog['modes'] as List?) ?? const ['xp', 'milestone']).cast<String>();

  /// XP necessário para o próximo nível (null no nível máximo ou sem XP).
  int? xpForNextLevel(Character c) {
    if (c.level >= maxLevel || !progressionModes.contains('xp')) return null;
    final table = (_prog['xpTable'] as List?)?.cast<num>();
    if (table != null && c.level < table.length) return table[c.level].toInt();
    final per = (_prog['xpPerLevel'] as num?)?.toInt();
    return per;
  }

  /// XP no início do nível atual (para barras de progresso).
  int xpLevelStart(Character c) {
    final table = (_prog['xpTable'] as List?)?.cast<num>();
    if (table != null && c.level - 1 < table.length) return table[c.level - 1].toInt();
    return 0;
  }

  bool levelUpAvailable(Character c) {
    if (c.level >= maxLevel) return false;
    if (c.pendingMilestones > 0) return true;
    final need = xpForNextLevel(c);
    return need != null && c.xp >= need;
  }

  /// Modos em que o level up fica bloqueado (por padrão: por turnos e combate).
  bool levelUpBlocked(TableMode mode) {
    final blocked = ((_prog['levelUpBlockedDuring'] as List?) ?? const ['combat', 'turnMode'])
        .cast<String>();
    return switch (mode) {
      TableMode.exploration => false,
      TableMode.turns => blocked.contains('turnMode'),
      TableMode.combat => blocked.contains('combat'),
    };
  }

  /// Sobe um nível. Lança [StateError] se não houver level up disponível
  /// ou se a mesa estiver num modo que bloqueia.
  /// [classId]: com multiclasse, em qual classe subir (pode ser nova).
  LevelUpResult levelUp(Character c, TableMode mode, {String? classId}) {
    if (levelUpBlocked(mode)) throw StateError('level up bloqueado no modo ${mode.name}');
    if (!levelUpAvailable(c)) throw StateError('sem level up disponível');
    final before = maxHp(c);
    if (c.pendingMilestones > 0) {
      c.pendingMilestones--;
    } else if (_prog['xpTable'] == null && _prog['xpPerLevel'] != null) {
      c.xp -= (_prog['xpPerLevel'] as num).toInt(); // PF2e: XP volta a contar do zero
    }
    final perClass = c.classLevels.isNotEmpty || (classId != null && classId != c.classId);
    if (perClass) ensureClassLevels(c); // registra a classe atual antes de subir
    c.level++;
    if (perClass) {
      final target = classId ?? c.classLevels.first['classId'];
      final entry = c.classLevels.where((e) => e['classId'] == target).firstOrNull;
      if (entry != null) {
        entry['level'] = ((entry['level'] as num?)?.toInt() ?? 0) + 1;
      } else {
        c.classLevels.add({'classId': target, 'level': 1});
      }
    }
    final gained = maxHp(c) - before;
    c.hp += gained;
    final features = system
        .listOf('levelFeatures')
        .where((f) => ((f['levels'] as List?) ?? const []).contains(c.level))
        .map((f) => f['text'])
        .toList();
    return LevelUpResult(c.level, gained, features);
  }

  // ---------- Armaduras (`armor` no JSON) ----------

  Map<String, dynamic> get armorCfg => system.mapOf('armor');
  bool get hasArmorRules => armorCfg['items'] is List;

  List<Map<String, dynamic>> get armorItems => ((armorCfg['items'] as List?) ?? const [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  /// Item de armadura do inventário equipado no espaço "armor", se houver.
  Map<String, dynamic>? armorItemOf(Character c) {
    final i = c.item(c.equipped['armor']);
    return i != null && i['kind'] == 'armor' ? i : null;
  }

  /// Armadura vestida: a base do item equipado, ou a escolhida direto na ficha.
  Map<String, dynamic>? armorOf(Character c) {
    // Armadura quebrada (regra de casa dos PV da armadura) não protege.
    if (armorItemOf(c)?['broken'] == true) return null;
    final id = armorItemOf(c)?['baseId'] ?? c.armorId;
    return armorItems.where((a) => a['id'] == id).firstOrNull;
  }

  /// Escudo: a caixa "escudo" da ficha ou um item de escudo na mão secundária.
  Map<String, dynamic>? shieldItemOf(Character c) {
    final i = c.item(c.equipped['offHand']);
    return i != null && i['kind'] == 'shield' ? i : null;
  }

  bool hasShield(Character c) => c.shield || shieldItemOf(c) != null;

  /// Runas de propriedade conhecidas que somam dano de energia.
  static const energyRunes = {
    'flaming': 'fire', 'frost': 'cold', 'shock': 'electricity', 'corrosive': 'acid', 'thundering': 'sonic',
    'flamejante': 'fire', 'congelante': 'cold', 'elétrica': 'electricity', 'eletrica': 'electricity', 'corrosiva': 'acid', 'trovejante': 'sonic',
  };

  /// Dano extra das runas de propriedade instaladas (dentro dos espaços).
  List<Map<String, dynamic>> propertyRuneDamage(Map<String, dynamic> item) {
    if (gradeModel) return const [];
    final slots = ((item['potency'] ?? item['enhancement']) as num? ?? 0).toInt();
    final runes = [for (final r in (item['propertyRunes'] as List?) ?? const []) '$r'.toLowerCase().trim()].take(slots);
    return [
      for (final r in runes)
        if (energyRunes[r.split(' ').first] case final t?) {'dice': '1d6', 'type': t, 'rune': r},
    ];
  }

  /// Bônus mágico de um item: runa de potência (PF2e) ou grau (SF2e:
  /// rastreamento em armas, bônus de item na CA em armaduras).
  num magicBonus(Map<String, dynamic>? item) {
    if (item == null) return 0;
    if (gradeModel) {
      final g = gradeOf(item);
      if (g == null || item['kind'] == 'shield') return 0;
      return ((item['kind'] == 'weapon' ? g['tracking'] : g['ac']) as num?) ?? 0;
    }
    return (item['enhancement'] as num?) ?? (item['potency'] as num?) ?? 0;
  }

  /// Grau do item (SF2e), ou null.
  Map<String, dynamic>? gradeOf(Map<String, dynamic>? item) {
    final id = item?['grade'];
    if (id == null) return null;
    return grades.where((g) => g['id'] == id).firstOrNull;
  }

  List<Map<String, dynamic>> get grades => ((magicCfg['grades'] as List?) ?? const [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  /// Proficiência da classe numa categoria ("light", "medium", "heavy", "shield").
  /// Sem classe escolhida, ou classe sem a lista, assume proficiência.
  bool proficientIn(Character c, String? category) {
    if (category == null) return true;
    // Escudo não pede proficiência; "sem armadura" sempre vale.
    if (category == 'shield' || category == 'unarmored') return true;
    final list = classOf(c)?['armorProficiencies'] as List?;
    return list == null || list.contains(category);
  }

  /// Não atinge o modificador de Força exigido pela armadura.
  bool lacksStrengthFor(Character c) {
    final req = (armorOf(c)?['strength'] as num?)?.toInt();
    if (req == null) return false;
    return modifier(c, 'str') < req;
  }

  void _armorVariables(Character c, Map<String, num> v) {
    final armor = armorOf(c);
    final shieldBonus = hasShield(c)
        ? ((armorCfg['shield'] as Map?)?['bonus'] as num? ?? 2) + magicBonus(shieldItemOf(c))
        : 0;
    v['shield.bonus'] = shieldBonus;
    v['armor.itemBonus'] = ((armor?['acBonus'] as num?) ?? 0) + magicBonus(armorItemOf(c));
    v['armor.dexCap'] = (armor?['dexCap'] as num?) ?? 99;
    final penalty = (armor?['speedPenalty'] as num?) ?? 0;
    final reduced = lacksStrengthFor(c) ? penalty : penalty - 1.5;
    v['armor.speedPenalty'] = reduced < 0 ? 0 : reduced;
  }

  /// Efeitos automáticos do equipamento (rótulo, efeitos no formato das condições).
  List<(String, Map)> equipmentEffects(Character c) {
    final out = <(String, Map)>[];
    // Itens equipados que alteram perícias (bônus/penalidade de item).
    for (final item in equippedItems(c)) {
      final mods = [
        for (final m in ((item['skillMods'] as List?) ?? const []).whereType<Map>())
          if (m['skill'] != null && (m['amount'] as num? ?? 0) != 0)
            {
              'to': ['checks'],
              'skills': [m['skill']],
              'amount': m['amount'],
              'type': 'item',
            },
      ];
      if (mods.isNotEmpty) out.add(('item:${item['name']}', {'modifiers': mods}));
    }
    // SF2e: grau da armadura dá bônus resiliente nas salvaguardas.
    if (gradeModel) {
      final resilient = (gradeOf(armorItemOf(c))?['resilient'] as num?) ?? 0;
      if (resilient > 0) {
        out.add(('resilient', {
          'modifiers': [
            {'to': ['saves'], 'amount': resilient, 'type': 'item'},
          ],
        }));
      }
    }
    if (!hasArmorRules) return out;
    final armor = armorOf(c);
    final traits = ((armor?['traits'] as List?) ?? const []).cast<String>();
    final nonProf = (armorCfg['nonProficientEffects'] as Map?) ?? const {};
    if (nonProf.isNotEmpty) {
      if (armor != null && !proficientIn(c, armor['category'] as String?) ||
          hasShield(c) && !proficientIn(c, 'shield')) {
        out.add(('nonprof', nonProf));
      }
    }
    // Penalidade de teste em perícias de FOR/DES sem a Força exigida;
    // "flexível" poupa Acrobatismo/Atletismo; "barulhenta" mantém em Furtividade.
    final check = (armor?['checkPenalty'] as num?) ?? 0;
    if (check < 0) {
      if (lacksStrengthFor(c)) {
        out.add(('checkPenalty', {
          'modifiers': [
            {
              'to': ['checks'],
              'attributes': ['str', 'dex'],
              'amount': check,
              'skillsOnly': true,
              if (traits.contains('flexible')) 'exceptSkills': ['acrobatics', 'athletics'],
            },
          ],
        }));
      } else if (traits.contains('noisy')) {
        out.add(('checkPenalty', {
          'modifiers': [
            {'to': ['checks'], 'skills': ['stealth'], 'amount': check},
          ],
        }));
      }
    }
    return out;
  }

  // ---------- Classes, subclasses e multiclasse ----------

  /// Pode ter mais de uma classe (`multiclass` no JSON).
  bool get allowsMulticlass => system.raw['multiclass'] == true;

  /// Níveis por classe do personagem (sempre ao menos a classe principal).
  List<Map<String, dynamic>> classEntries(Character c) {
    if (c.classLevels.isNotEmpty) return c.classLevels;
    if (c.classId == null) return const [];
    return [
      {'classId': c.classId, 'level': c.level},
    ];
  }

  /// Garante que [Character.classLevels] esteja preenchido (antes de editar).
  void ensureClassLevels(Character c) {
    if (c.classLevels.isEmpty && c.classId != null) {
      c.classLevels.add({'classId': c.classId, 'level': c.level});
    }
  }

  Map<String, dynamic>? classById(Object? id) => classes.where((k) => k['id'] == id).firstOrNull;

  Map<String, dynamic>? subclassOf(Map<String, dynamic> entry) {
    final cls = classById(entry['classId']);
    return ((cls?['subclasses'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .where((s) => s['id'] == entry['subclassId'])
        .firstOrNull;
  }

  /// Habilidades registradas na ficha, com a origem: classe/subclasse
  /// ('class'), talentos ('feat') e traços da ancestralidade ('ancestry').
  /// Toda habilidade fica aqui para consulta, tenha ou não ações.
  List<(Map<String, dynamic>, String)> abilitiesOf(Character c) =>
      syncCached(c, 'abilities', sheetSignature(c), () => List<(Map<String, dynamic>, String)>.unmodifiable(_abilitiesOf(c)));

  List<(Map<String, dynamic>, String)> _abilitiesOf(Character c) {
    final seen = <String>{};
    final names = <String>{};
    final out = <(Map<String, dynamic>, String)>[];
    void add(Map<String, dynamic> f, String source) {
      final name = originalText(f['name']).toLowerCase();
      // Ação concedida com o mesmo nome de uma habilidade/talento já na
      // ficha (o talento que é a própria ação): não repete.
      if (f['granted'] == true && names.contains(name)) return;
      if (seen.add('$source:${abilityId(f)}')) {
        out.add((f, source));
        names.add(name);
      }
    }

    for (final entry in classEntries(c)) {
      for (final f in featuresFor(c, entry)) {
        add(f, 'class');
        // Ação concedida por habilidade de classe/subclasse (catálogo).
        for (final g in ((f['grants'] as List?) ?? const []).whereType<Map>()) {
          // Montada fora da tradução do sistema: traduz pela memória (José, 31/12: Drenar Item Vinculado).
          if (g['type'] == 'action') add(localizedAbility(actionGrantAbility(g)), 'class');
        }
      }
    }
    for (final f in c.feats) {
      add(featWithDef(f), 'feat');
    }
    // Traços da ancestralidade e habilidades da herança/variante/talentos.
    final anc = ancestryOf(c);
    if (isStructuredAncestry(anc)) {
      for (final a in ancestryAbilities(c)) {
        add(a, 'ancestry');
      }
    } else {
      for (final t in ((anc?['traits'] as List?) ?? const []).whereType<Map>()) {
        add(Map<String, dynamic>.from(t), 'ancestry');
      }
    }
    return out;
  }

  /// Ações que as habilidades da ficha concedem (o que vai para a hotbar).
  List<GrantedAction> actionsOf(Character c) => withoutReplaced(modifiedActions(this, c, [
        for (final (f, source) in abilitiesOf(c))
          for (final a in grantedActionsOf(f)) GrantedAction(f, a, source: source),
      ]));

  /// CD de uma ação: número fixo (`dc`), 'spell' (CD de magia) ou
  /// {"attribute": "con"} (10 + proficiência treinada + atributo).
  int actionDc(Character c, Map action) {
    final dc = action['dc'];
    if (dc is num) return dc.toInt();
    if (dc == 'spell') return spellDc(c) ?? 10;
    final attr = dc is Map ? dc['attribute'] as String? : null;
    final mod = attr == null ? 0 : modifier(c, attr);
    return 10 + profFor(c, 1) + mod;
  }

  /// Habilidades de classe e subclasse até o nível atual de cada classe.
  List<Map<String, dynamic>> featuresFor(Character c, Map<String, dynamic> entry, {bool upcoming = false}) {
    final cls = classById(entry['classId']);
    final lvl = (entry['level'] as num?)?.toInt() ?? 1;
    final all = [
      ...((cls?['features'] as List?) ?? const []).whereType<Map>(),
      ...((subclassOf(entry)?['features'] as List?) ?? const []).whereType<Map>(),
    ].map((m) => Map<String, dynamic>.from(m)).toList()
      ..sort((a, b) => ((a['level'] as num?) ?? 0).compareTo((b['level'] as num?) ?? 0));
    return all
        .where((f) => upcoming ? ((f['level'] as num?) ?? 0) > lvl : ((f['level'] as num?) ?? 0) <= lvl)
        .toList();
  }

  // ---------- Magias ----------

  Map<String, dynamic> get spellCfg => system.mapOf('spellcasting');
  List<Map<String, dynamic>> get allSpells => system.listOf('spells');
  Map<String, dynamic>? spellById(Object? id) => allSpells.where((s) => s['id'] == id).firstOrNull;

  /// Classes conjuradoras do personagem, com o nível em cada uma.
  List<(Map<String, dynamic>, int)> casterClasses(Character c) => [
        for (final e in classEntries(c))
          if (classById(e['classId']) case final cls? when cls['spellcasting'] is Map)
            (cls, (e['level'] as num?)?.toInt() ?? 1),
      ];

  /// Atributo de conjuração principal (primeira classe conjuradora).
  String? castingAbility(Character c) {
    final list = casterClasses(c);
    if (list.isEmpty) return null;
    return (list.first.$1['spellcasting'] as Map)['ability'] as String?;
  }

  /// Espaços de magia por grau (índice 0 = 1º). Sem conjuração: vazio.
  List<int> spellSlots(Character c) {
    final casters = casterClasses(c);
    if (casters.isEmpty) return const [];
    final (cls, lvl) = casters.first;
    final per = (((cls['spellcasting'] as Map)['slotsPerRank']) as num?)?.toInt() ?? 3;
    final top = min(9, (lvl + 1) ~/ 2);
    return [
      for (var r = 1; r <= top; r++) r < top || lvl.isEven ? per : per - 1,
    ];
  }

  int? spellDc(Character c) => _spellFormula(c, 'dc');

  /// A ficha não pode usar a magia (traço proibido por uma concessão).
  bool spellForbidden(Character c, Map<String, dynamic> sp) {
    final banned = forbiddenTraits(c);
    return banned.isNotEmpty && ((sp['traits'] as List?) ?? const []).any((t) => banned.contains('$t'.toLowerCase()));
  }
  int? spellAttack(Character c) => _spellFormula(c, 'attack');

  int? _spellFormula(Character c, String key) {
    final ability = castingAbility(c);
    final f = spellCfg[key] as String?;
    if (ability == null || f == null) return null;
    try {
      return Formula.eval(f.replaceAll('{ability}', ability), variables(c)).round();
    } on FormulaException {
      return null;
    }
  }

  /// Magias da lista das classes do personagem (pela tradição ou pela classe).
  List<Map<String, dynamic>> spellsAvailable(Character c) {
    final lists = casterClasses(c).map((x) => '${(x.$1['spellcasting'] as Map)['list']}').toSet();
    // Magias de foco ficam à parte (gastam pontos de foco, não espaços).
    final normal = allSpells.where((s) => s['focus'] != true && !spellForbidden(c, s)).toList();
    if (lists.isEmpty) return normal;
    return normal.where((s) {
      if (lists.contains('any')) return true;
      final classes = ((s['classes'] as List?) ?? const []).map((e) => '$e');
      final trads = ((s['traditions'] as List?) ?? const []).map((e) => '$e');
      return classes.any(lists.contains) || trads.any(lists.contains);
    }).toList();
  }

  /// Truques e magias novas ao subir a classe [classId] para [classLevel]:
  /// (truques, magias). `spellcasting.perLevel` e `cantripLevels` no JSON
  /// vencem. Padrão: quem prepara aprende 2 (grimório/fórmulas) e o
  /// espontâneo 1.
  (int, int) spellsOnLevelUp(String? classId, int classLevel) {
    final sc = classById(classId)?['spellcasting'];
    if (sc is! Map) return (0, 0);
    final cantripLevels = (sc['cantripLevels'] as List?) ?? const [];
    final cantrips = cantripLevels.contains(classLevel) ? 1 : 0;
    final per = (sc['perLevel'] as num?)?.toInt() ?? (sc['prepared'] == true ? 2 : 1);
    return (cantrips, per);
  }

  /// Quantas magias o personagem pode deixar preparadas (null = não prepara):
  /// uma por espaço.
  int? preparedLimit(Character c) {
    final prepares = casterClasses(c).any((x) => (x.$1['spellcasting'] as Map)['prepared'] == true);
    if (!prepares) return null;
    return spellSlots(c).fold<int>(0, (a, b) => a + b);
  }

  /// Tipo de conjuração da classe: 'prepared' (prepara antes) ou 'spontaneous'.
  String castingStyle(Map<String, dynamic> cls) =>
      (cls['spellcasting'] as Map?)?['prepared'] == true ? 'prepared' : 'spontaneous';

  /// Truque (traço Cantrip ou nível 0).
  bool isCantrip(Map<String, dynamic> s) =>
      (s['level'] as num?) == 0 || ((s['traits'] as List?) ?? const []).contains('Cantrip');

  /// Configuração das magias de foco da classe (rótulo, pontos, escolhas).
  Map<String, dynamic>? focusCfg(String? classId) {
    final cls = classById(classId);
    final f = (cls?['spellcasting'] as Map?)?['focus'] ?? cls?['focusSpells'];
    return f is Map ? Map<String, dynamic>.from(f) : null;
  }

  /// Magias de foco da classe (PF2e/SF2e).
  List<Map<String, dynamic>> focusSpells(String? classId) => allSpells
      .where((s) => s['focus'] == true && ((s['classes'] as List?) ?? const []).contains(classId))
      .toList();

  /// Truques e magias que a classe escolhe no 1º nível (null se não conjura).
  Map<String, dynamic>? startingSpells(String? classId) {
    final st = (classById(classId)?['spellcasting'] as Map?)?['start'];
    return st is Map ? Map<String, dynamic>.from(st) : null;
  }

  /// Gasta um espaço do [level] (ou o menor acima disponível). Devolve o nível usado.
  int? useSlot(Character c, int level) {
    final slots = spellSlots(c);
    for (var l = level; l <= slots.length; l++) {
      final used = c.slotsUsed['$l'] ?? 0;
      if (used < slots[l - 1]) {
        c.slotsUsed['$l'] = used + 1;
        return l;
      }
    }
    return null;
  }

  /// Descanso longo recupera todos os espaços de magia.
  void rest(Character c, {required bool long}) {
    if (!long) return;
    c.slotsUsed.clear();
    // Usos por descanso dos itens (magias e habilidades que o item dá).
    for (final i in c.inventory) {
      i.remove('usesSpent');
    }
    // Preparação diária: os investimentos do dia recomeçam pelos que ficaram.
    c.build['investsToday'] = investedCount(c);
  }

  // ---------- Armas e ataques (`weapons` e `magicItems` no JSON) ----------

  Map<String, dynamic> get weaponsCfg => system.mapOf('weapons');
  List<Map<String, dynamic>> get weaponBases => ((weaponsCfg['items'] as List?) ?? const [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
  Map<String, dynamic>? weaponBase(Object? id) => _systemWeapon(id) ?? naturalAttackBase(id) ?? (id == 'fist' ? fistBase : null);

  /// Ataque desarmado padrão (punho): corpo a corpo, nunca uma arma
  /// desarmada à distância (ex.: o lançador de discos do SF2e).
  /// Sem punho nos dados, um golpe com o corpo genérico (investida, cabeçada,
  /// cauda...): toda criatura tem como atacar sem arma.
  Map<String, dynamic> get fistBase =>
      _systemWeapon('fist') ??
      weaponBases.where((w) => w['category'] == 'unarmed' && w['ranged'] != true).firstOrNull ??
      const {
        'id': 'fist',
        'name': {'en': 'Body Strike', 'pt': 'Golpe com o corpo'},
        'category': 'unarmed',
        'group': 'brawling',
        'damage': '1d4',
        'damageType': 'bludgeoning',
        'traits': ['agile', 'finesse', 'nonlethal', 'unarmed'],
      };

  Map<String, dynamic>? _systemWeapon(Object? id) =>
      id == null ? null : weaponBases.where((w) => w['id'] == id).firstOrNull;

  Map<String, dynamic> get magicCfg => system.mapOf('magicItems');

  /// SF2e: graus Comercial → Paragão em vez de runas.
  bool get gradeModel => magicCfg['model'] == 'grades';

  /// Itens equipados em qualquer espaço (sem repetir os de duas mãos).
  List<Map<String, dynamic>> equippedItems(Character c) {
    final seen = <Object?>{};
    return [
      for (final id in c.equipped.values)
        if (seen.add(id)) ?c.item(id),
    ];
  }

  // ---------- Dinheiro (`currency` no JSON) ----------

  Map<String, dynamic> get currencyCfg => system.mapOf('currency');
  List<Map<String, dynamic>> get currencyUnits => ((currencyCfg['units'] as List?) ?? const [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  /// Dinheiro inicial na menor unidade (PF2e: 1500 pc = 15 po; SF2e: 150 créditos).
  int? get startingMoney => (currencyCfg['starting'] as num?)?.toInt();

  /// Total do personagem na menor unidade.
  int moneyTotal(Character c) => currencyUnits.fold(
      0, (a, u) => a + (c.money['${u['id']}'] ?? 0) * ((u['value'] as num?) ?? 1).toInt());

  /// Troca o dinheiro por [total] (na menor unidade), nas maiores moedas possíveis
  void setMoneyTotal(Character c, int total) {
    c.money.clear();
    var left = total < 0 ? 0 : total;
    final units = currencyUnits.where((u) => u['id'] != 'ep' && u['id'] != 'pp').toList()
      ..sort((a, b) => ((b['value'] as num?) ?? 1).compareTo((a['value'] as num?) ?? 1));
    for (final u in units) {
      final v = ((u['value'] as num?) ?? 1).toInt();
      final n = left ~/ v;
      if (n > 0) c.money['${u['id']}'] = n;
      left -= n * v;
    }
  }

  /// "15 po 3 pp" / "150 c" a partir de um valor na menor unidade.
  String formatMoney(int total, String Function(Object?) pick) {
    if (total <= 0) return '0 ${pick((currencyUnits.firstOrNull?['abbr']))}';
    final units = currencyUnits.where((u) => u['id'] != 'ep' && u['id'] != 'pp').toList()
      ..sort((a, b) => ((b['value'] as num?) ?? 1).compareTo((a['value'] as num?) ?? 1));
    var left = total;
    final parts = <String>[];
    for (final u in units) {
      final v = ((u['value'] as num?) ?? 1).toInt();
      final n = left ~/ v;
      if (n > 0) parts.add('$n ${pick(u['abbr'])}');
      left -= n * v;
    }
    return parts.join(' ');
  }

  /// Ações básicas da hotbar (`basicActions` no JSON).
  List<Map<String, dynamic>> get basicActions => system.listOf('basicActions');

  /// Ações e magias concedidas pelos itens equipados: (item, concessão).
  List<(Map<String, dynamic>, Map<String, dynamic>)> itemGrants(Character c) => [
        for (final item in equippedItems(c))
          for (final g in ((item['grants'] as List?) ?? const []).whereType<Map>())
            (item, Map<String, dynamic>.from(g)),
      ];

  List<String> weaponTraits(Map<String, dynamic> item) => {
        ...((weaponBase(item['baseId'])?['traits'] as List?) ?? const []).cast<String>(),
        ...((item['traits'] as List?) ?? const []).cast<String>(),
        // Arma criada pelo mestre que pode ser arremessada.
        if ((item['custom'] as Map?)?['thrown'] == true) 'thrown',
      }.toList();

  /// Arma criada no assistente (`custom`): dano, tipo, corpo a corpo ou à
  /// distância e alcance próprios sobre a arma-modelo (proficiência).
  Map<String, dynamic> withCustomWeapon(Map<String, dynamic> base, Map<String, dynamic> item) {
    final cu = item['custom'];
    if (cu is! Map) return base;
    return {
      ...base,
      if (cu['dice'] is num && cu['die'] is num) 'damage': '${cu['dice']}d${cu['die']}',
      if (cu['type'] != null) 'damageType': cu['type'],
      if (cu['ranged'] != null) 'ranged': cu['ranged'] == true,
      if (cu['range'] is num) 'range': cu['range'],
      'twoHand': null,
      'perItem': false,
    };
  }

  // ---------- Conjuntos de itens (habilidades especiais) ----------

  /// Itens equipados do conjunto [setId].
  int setPiecesEquipped(Character c, String setId) => {
        for (final id in c.equipped.values)
          if (c.item(id)?['set'] == setId) id,
      }.length;

  /// Habilidades especiais de [item] que valem agora: o conjunto dele tem
  /// peças suficientes equipadas (`need` número, ou "all" = `setSize`).
  List<Map<String, dynamic>> activeSetBonuses(Character c, Map<String, dynamic> item) {
    final setId = item['set'];
    if (setId is! String || setId.isEmpty) return const [];
    final have = setPiecesEquipped(c, setId);
    return [
      for (final b in ((item['setBonuses'] as List?) ?? const []).whereType<Map>())
        if (have >= (b['need'] == 'all' ? ((item['setSize'] as num?) ?? 99) : ((b['need'] as num?) ?? 99))) Map<String, dynamic>.from(b),
    ];
  }

  /// O conjunto deixa a arma atirar sem gastar munição.
  bool setNoAmmo(Character c, Map<String, dynamic> item) => activeSetBonuses(c, item).any((b) => b['effect'] == 'noAmmo');

  /// Armas equipadas nas mãos.
  List<Map<String, dynamic>> equippedWeapons(Character c) => [
        for (final id in {for (final slot in handSlots) c.equipped[slot]})
          if (c.item(id) case final i?
              when i['kind'] == 'weapon' && weaponBase(i['baseId']) != null)
            i,
      ];

  /// Classe proficiente com o item (armas, armaduras e escudos; o resto
  /// sempre pode). Sem a lista na classe, assume que pode.
  bool classCanUse(Map<String, dynamic>? cls, Map<String, dynamic> item) {
    if (cls == null) return true;
    final kind = '${item['kind'] ?? ''}';
    if (kind == 'weapon') {
      final list = cls['weaponProficiencies'] as List?;
      final base = weaponBase(item['baseId']);
      if (list == null || base == null) return true;
      return list.contains(base['category']) || list.contains(base['id']);
    }
    final armorList = cls['armorProficiencies'] as List?;
    if (armorList == null) return true;
    if (kind == 'shield') return true;
    if (kind == 'armor') {
      final base = armorItems.where((a) => a['id'] == item['baseId']).firstOrNull;
      if (base == null) return true;
      final cat = '${base['category']}';
      return armorList.contains(cat) || cat == 'unarmored';
    }
    return true;
  }

  /// Na criação, os graus de proficiência em armas vêm da classe
  /// (treinado nas categorias da lista; `proficiencyRanks` sobe alguns).
  void applyClassProficiencyRanks(Character c) {
    final cls = classOf(c);
    if (cls == null) return;
    final list = (cls['weaponProficiencies'] as List?) ?? const [];
    final ranks = (cls['proficiencyRanks'] as Map?) ?? const {};
    for (final cat in const ['unarmed', 'simple', 'martial', 'advanced']) {
      final key = '${cat}Rank';
      if (!inputs.any((i) => i['id'] == key)) continue;
      final r = ranks[cat] ?? (list.contains(cat) ? 1 : null);
      if (r is num) c.inputs[key] = r;
    }
  }

  /// CA atual (armadura, escudo, condições e efeitos).
  int currentAc(Character c) {
    final def = derivedDefs.where((d) => d['affectedAs'] == 'ac').firstOrNull;
    if (def == null) return 10;
    return derivedLine(c, def, derived(c)).total;
  }

  /// Ataque com um item de arma. [strike] é o nº do ataque no turno (0, 1, 2)
  /// para a penalidade de ataques múltiplos.
  Attack attack(Character c, Map<String, dynamic> item, {int strike = 0}) {
    // Sem base conhecida: golpe natural levado no item, ou o golpe com o corpo.
    final known = weaponBase(item['baseId']) ?? (item['natural'] is Map ? Map<String, dynamic>.from(item['natural'] as Map) : fistBase);
    // Arma que se gasta com dano próprio (granadas do catálogo dividem a base
    // "grenade"): o dado e o tipo do item valem.
    final ownDice = spentOnAttack(item) ? (RegExp(r'\d+d\d+').firstMatch('${item['damage'] ?? ''}')?[0]) : null;
    var base = withCustomWeapon({
      ...known,
      'damage': ?ownDice,
      if (ownDice != null && item['damageType'] != null) 'damageType': item['damageType'],
    }, item);
    var traits = weaponTraits(item);
    final setFx = activeSetBonuses(c, item);
    // Efeitos em uso no ataque desarmado (ex.: Punho Flamejante).
    final unarmedFx = [
      if (base['category'] == 'unarmed')
        for (final fx in c.activeEffects)
          if (fx['pending'] != true && (fx['effects'] as Map?)?['unarmedExtra'] is Map) (fx['effects'] as Map)['unarmedExtra'] as Map,
    ];
    for (final u in unarmedFx) {
      final drop = ((u['removeTraits'] as List?) ?? const []).toSet();
      traits = traits.where((t) => !drop.contains(t)).toList();
    }
    final ranged = base['ranged'] == true;
    final finesse = traits.contains(weaponsCfg['finesseTrait'] ?? 'finesse');
    final str = modifier(c, 'str'), dex = modifier(c, 'dex');
    final attr = ranged ? 'dex' : (finesse && dex > str ? 'dex' : 'str');
    final magic = magicBonus(item);

    final parts = <Part>[Part(attr, modifier(c, attr))];
    final prof = _weaponProf(c, base);
    if (prof != 0) parts.add(Part('prof', prof));
    if (magic != 0) parts.add(Part('item', magic));
    // Conjunto: bônus no ataque e sem penalidade de ataques múltiplos.
    final setAtk = setFx.where((b) => b['effect'] == 'attack').fold<num>(0, (a, b) => a + ((b['amount'] as num?) ?? 0));
    if (setAtk != 0) parts.add(Part('set', setAtk));
    if (strike > 0 && !setFx.any((b) => b['effect'] == 'noMap')) {
      final agile = traits.contains(weaponsCfg['agileTrait'] ?? 'agile');
      parts.add(Part('map', (agile ? -4 : -5) * strike.clamp(1, 2)));
    }
    final line = _withConditions(c, parts, RollKind.attack, attr);

    // Dano: dados da arma (+ golpeadora/grau) + atributo.
    // Duas mãos com a outra mão livre: dano de duas mãos.
    final twoHand = twoHandDamage(c, item);
    // Base genérica (bomba, granada): o dano e o tipo vêm de cada item.
    final own = base['perItem'] == true ? (RegExp(r'(\d+d\d+)').firstMatch('${item['damage'] ?? ''}')?.group(1)) : null;
    if (own != null) base = {...base, 'damage': own, if (item['damageType'] != null) 'damageType': item['damageType']};
    final m = RegExp(r'^(\d+)d(\d+)$').firstMatch(twoHand ?? '${base['damage']}');
    // Granada/bomba: o grau já está no dado do item (não soma dados).
    final striking = spentOnAttack(item)
        ? 0
        : gradeModel
        ? ((gradeOf(item)?['dice'] as num?) ?? 0).toInt()
        : ((item['striking'] as num?) ?? 0).toInt();
    final dice = m == null ? (twoHand ?? '${base['damage']}') : '${int.parse(m[1]!) + striking}d${m[2]}';
    num dmgMod;
    if (!ranged || traits.contains('thrown')) {
      dmgMod = str;
    } else if (traits.contains('propulsive')) {
      dmgMod = str > 0 ? (str / 2).floor() : str;
    } else {
      dmgMod = 0;
    }
    // Talentos com bônus de dano por tipo/traço (ex.: Queime! em bombas de fogo).
    dmgMod += damageModifier(c,
        on: 'strike', damageType: '${base['damageType']}', traits: traits, itemLevel: (item['level'] as num?) ?? (base['level'] as num?) ?? 0);
    // Habilidades em uso com bônus de dano corpo a corpo (ex.: Fúria).
    if (!ranged) {
      for (final fx in c.activeEffects) {
        final b = fx['pending'] == true ? null : (fx['effects'] as Map?)?['damageBonus'];
        if (b is num) dmgMod += b;
      }
    }
    final weaponDice = int.tryParse(RegExp(r'^(\d+)d').firstMatch(dice)?[1] ?? '') ?? 1;
    final extra = [
      ...((item['extraDamage'] as List?) ?? const []).whereType<Map>(),
      // Runas de propriedade de energia (PF2e): +1d6 do tipo, só as que
      // cabem nos espaços da potência.
      for (final r in propertyRuneDamage(item)) r,
      for (final b in setFx)
        if (b['effect'] == 'extraDamage') {'dice': b['dice'] ?? '1d6', 'type': b['type']},
      for (final u in unarmedFx)
        {'dice': '${u['amount'] == 'weaponDice' ? weaponDice : (u['amount'] ?? 1)}', 'type': u['type']},
    ];
    // Munição do livro: sem dano (só o efeito) ou dano trocado pelo dela.
    final expr = item['ammoNoDamage'] == true
        ? '0'
        : [
            item['ammoReplace'] is String
                ? '${item['ammoReplace']}'
                : (dmgMod == 0 ? dice : (dmgMod > 0 ? '$dice+$dmgMod' : '$dice$dmgMod')),
            for (final x in extra) '${x['dice']}',
          ].join('+');
    return Attack(
      item: item,
      base: base,
      line: line,
      damage: expr,
      // Munição mágica troca o tipo de dano da arma pelo dela.
      damageType: '${item['ammoDamageType'] ?? base['damageType']}',
      extraDamage: extra,
      onHit: ((item['onHit'] as List?) ?? const []).whereType<Map>().toList(),
      traits: traits,
    );
  }

  /// Bônus de proficiência com a arma: grau da categoria.
  int _weaponProf(Character c, Map<String, dynamic> base) {
    // Familiaridade muda a categoria só para a proficiência; treinamento
    // específico (ex.: Pistola de Clã) vale se for maior.
    final key = '${proficiencyCategory(c, base)}Rank';
    final def = inputs.where((i) => i['id'] == key).firstOrNull;
    final rank = (c.inputs[key] ?? def?['default'] ?? 0).toInt();
    return profFor(c, max(rank, weaponTrainingRank(c, base)));
  }

  /// Arremessar um item da mochila: ataque a distância com Força (+
  /// proficiência e bônus mágico, se for arma). Dano: o da arma, o `damage`
  /// do item ou 1d4 (improvisado), + Força. Alcance: o da arma ou 3 m.
  Attack throwAttack(Character c, Map<String, dynamic> item) {
    final wb = item['kind'] == 'weapon' ? weaponBase(item['baseId']) : null;
    final str = modifier(c, 'str');
    final magic = wb == null ? 0 : magicBonus(item);
    final parts = <Part>[Part('str', str)];
    final prof = wb == null ? 0 : _weaponProf(c, wb);
    if (prof != 0) parts.add(Part('prof', prof));
    if (magic != 0) parts.add(Part('item', magic));
    // Dano do próprio item (granada de fragmentação ≠ granada ácida) vence o
    // da base. Item de arremessar sem dano (fumaça, antimagia) não fere.
    final own = RegExp(r'\d+d\d+').firstMatch('${item['damage'] ?? ''}')?[0];
    final harmless = own == null && wb?['damage'] == null && isThrownItem(item);
    final dice = '${own ?? wb?['damage'] ?? '1d4'}';
    // Bomba e granada não somam Força ao dano (só arma de arremesso comum).
    final mod = harmless || isThrownItem(item) ? 0 : str;
    return Attack(
      item: item,
      base: {...?wb, 'ranged': true, 'range': wb?['range'] ?? 3},
      line: _withConditions(c, parts, RollKind.attack, 'str'),
      damage: harmless ? '0' : (mod == 0 ? dice : (mod > 0 ? '$dice+$mod' : '$dice$mod')),
      damageType: '${item['damageType'] ?? wb?['damageType'] ?? 'bludgeoning'}',
      extraDamage: const [],
      onHit: const [],
      traits: wb == null ? const [] : weaponTraits(item),
    );
  }

  // ---------- Inventário (`inventory` no JSON) ----------

  Map<String, dynamic> get inventoryCfg => system.mapOf('inventory');
  List<Map<String, dynamic>> get equipmentSlots => ((inventoryCfg['slots'] as List?) ?? const [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  /// Soma de peso (ou Volume, no PF2e) do inventário. A mochila equipada nas
  /// costas não pesa (só as que estão guardadas).
  num carriedLoad(Character c) {
    final worn = equippedBackpack(c);
    return c.inventory.fold<num>(
        0, (a, i) => identical(i, worn) ? a : a + itemWeight(i) * ((i['qty'] as num?) ?? 1));
  }

  /// Mochila equipada no espaço das costas (`back`), se houver.
  Map<String, dynamic>? equippedBackpack(Character c) {
    final item = c.item(c.equipped['back']);
    return item != null && itemTags(item).contains('backpack') ? item : null;
  }

  /// Peso (Volume) de uma unidade do item.
  /// Item chave não pesa.
  num itemWeight(Map i) => i['key'] == true ? 0 : (i['weight'] as num?) ?? 0;

  /// Capacidade de carga e limite de sobrecarga, se o JSON tiver as fórmulas.
  /// A mochila equipada soma um valor fixo (`capacityBonus`) aos dois; a
  /// mágica (`capacityInfinite`) deixa os dois infinitos.
  (num?, num?) capacity(Character c) {
    final cfg = (inventoryCfg['capacity'] as Map?) ?? const {};
    final pack = equippedBackpack(c);
    if (pack?['capacityInfinite'] == true) return (double.infinity, double.infinity);
    final bonus = (pack?['capacityBonus'] as num?) ?? 0;
    num? eval(String key) {
      final f = cfg[key] as String?;
      if (f == null) return null;
      try {
        return Formula.eval(f, variables(c)) + bonus;
      } on FormulaException {
        return null;
      }
    }

    // Membros: braço quebrado/decepado carrega menos.
    final arms = house.limbs ? limbBulkPenalty(c) : 0;
    final enc = eval('encumbered'), top = eval('max');
    return (enc == null ? null : enc - arms, top == null ? null : top - arms);
  }

  /// Tags de um item (chapéu, armadura, anel...). Usa `tags` do item ou deduz
  /// pelo tipo (`kind`).
  List<String> itemTags(Map<String, dynamic> item) {
    final explicit = ((item['tags'] as List?) ?? const []).map((e) => '$e').toList();
    if (explicit.isNotEmpty) return explicit;
    return switch (item['kind']) {
      'weapon' => const ['weapon'],
      'armor' => const ['armor'],
      'shield' => const ['shield'],
      'consumable' => const ['consumable'],
      'wondrous' => const ['wondrous'],
      _ => const ['gear'],
    };
  }

  /// Tags aceitas por um espaço de equipamento (`accepts` no JSON).
  List<String> slotAccepts(Map<String, dynamic> slot) =>
      ((slot['accepts'] as List?) ?? [slot['icon'] ?? slot['id']]).map((e) => '$e').toList();

  /// Arma com dano (espada, pistola, bomba, granada): é sempre um ataque com
  /// o item, nunca um "consumir".
  bool isAttackItem(Map<String, dynamic> item) {
    final weapon = item['kind'] == 'weapon' || item['tipo'] == 'weapon' || itemTags(item).contains('weapon');
    if (!weapon) return false;
    return '${item['damage'] ?? ''}'.trim().isNotEmpty || weaponBase(item['baseId'])?['damage'] != null;
  }

  /// Item de arremessar que se gasta (granada, bomba, frasco de respingo),
  /// com ou sem dano: nunca é "consumido" (bebido/comido), só arremessado.
  bool isThrownItem(Map<String, dynamic> item) {
    const words = {'bomb', 'grenade', 'splash'};
    final traits = {
      for (final t in [...((item['traitIds'] as List?) ?? const []), ...((item['traits'] as List?) ?? const [])]) '$t'.toLowerCase(),
    };
    if (traits.any(words.contains)) return true;
    final cat = '${item['category'] ?? ''}'.toLowerCase();
    if (cat.contains('grenade') || cat.contains('bomb')) return true;
    final wb = weaponBase(item['baseId']);
    final group = '${wb?['group'] ?? ''}'.toLowerCase();
    return words.contains(group) || '${item['baseId'] ?? ''}'.contains('grenade') || '${item['baseId'] ?? ''}'.contains('bomb');
  }

  /// Pode ser consumido (beber, comer, aplicar)? Armas e itens de
  /// arremessar ficam de fora: são usados como ataque.
  bool canConsume(Map<String, dynamic> item) =>
      item['key'] != true &&
      !isAttackItem(item) &&
      !isThrownItem(item) &&
      ammoKindOf(item) == null && // bateria e munição vão na arma, não se "consomem"
      ammoFamilyOfItem(item) == null && // munição especial: disparo, não consumo
      (item['use'] is Map || isConsumable(item));

  /// Gasta-se ao atacar (bomba, granada): traço consumable do catálogo.
  bool spentOnAttack(Map<String, dynamic> item) =>
      isAttackItem(item) &&
      (item['kind'] == 'consumable' || item['consumable'] == true || ((item['traitIds'] as List?) ?? const []).contains('consumable'));

  /// Ataque com o item: o Golpe da arma (base do sistema) ou o arremesso.
  Attack itemAttack(Character c, Map<String, dynamic> item) =>
      weaponBase(item['baseId']) != null ? attack(c, item) : throwAttack(c, item);

  /// Consumível (cura, munição, comida, poção...): não vai para espaços de equipamento.
  /// Arma com dano nunca é "consumida": a que se gasta (bomba) fica na
  /// mochila em pilha e é usada como ataque.
  bool isConsumable(Map<String, dynamic> item) {
    if (isAttackItem(item)) return spentOnAttack(item);
    if (isThrownItem(item)) return true;
    if (item['kind'] == 'consumable' || item['use'] is Map && item['use']['treatWounds'] != true) return true;
    // Catálogos do Foundry: o traço consumable vale mesmo em arma (granada).
    if (item['consumable'] == true || ((item['traitIds'] as List?) ?? const []).contains('consumable')) return true;
    final tags = itemTags(item);
    return tags.any((t) => const {'consumable', 'potion', 'ammo', 'food', 'scroll'}.contains(t));
  }

  bool canEquip(Map<String, dynamic> slot, Map<String, dynamic> item, [Character? c]) {
    if (isConsumable(item)) return false;
    // Membros: a mão do braço quebrado/decepado não segura nada.
    if (c != null && house.limbs) {
      final arm = handOfArm.entries.where((e) => e.value == slot['id']).firstOrNull?.key;
      if (arm != null && limbDisabled(c, arm)) return false;
    }
    final accepts = slotAccepts(slot);
    return itemTags(item).any(accepts.contains);
  }

  /// Cabe em algum espaço de equipamento (arma, armadura, anel...).
  bool isEquippable(Map<String, dynamic> item) => equipmentSlots.any((s) => canEquip(s, item));

  /// Item que pode ser equipado nunca fica empilhado: cada unidade vai para
  /// a sua casa. Devolve true se separou algum.
  bool splitEquippableStacks(Character c) {
    var changed = false;
    for (final item in [...c.inventory]) {
      final qty = (item['qty'] as num?)?.toInt() ?? 1;
      if (qty <= 1 || !isEquippable(item)) continue;
      item.remove('qty');
      final at = c.inventory.indexOf(item);
      final copies = [
        for (var n = 1; n < qty; n++)
          {...item, 'id': Character.newId(), if (item['gift'] != null) 'gift': Character.newId()}..remove('cell'),
      ];
      c.inventory.insertAll(at + 1, copies);
      changed = true;
    }
    return changed;
  }

  /// Modelos de item prontos do sistema (`itemTemplates` no JSON).
  List<Map<String, dynamic>> get itemTemplates => system.listOf('itemTemplates');

  int get maxInvested => (inventoryCfg['maxInvested'] as num?)?.toInt() ?? 0;
  int investedCount(Character c) => c.inventory.where((i) => i['invested'] == true).length;

  // ---------- Mãos ----------

  static const handSlots = ['mainHand', 'offHand'];

  /// Mãos que a arma pede: `hands` no JSON ("2", "1+").
  int weaponHands(Map<String, dynamic>? base) {
    if (base == null) return 1;
    return int.tryParse(RegExp(r'\d').firstMatch('${base['hands'] ?? ''}')?[0] ?? '') ?? 1;
  }

  /// Mãos que um item ocupa empunhado (arma pelo JSON; escudo e outros, 1).
  int itemHands(Map<String, dynamic>? item) {
    if (item == null) return 0;
    if (item['kind'] == 'weapon') return weaponHands(weaponBase(item['baseId']));
    return 1;
  }

  /// Braços da criatura: `arms` na ancestralidade/herança, ou "four arms" /
  /// "quatro braços" no texto (ex.: kasatha). Padrão 2.
  int armsOf(Character c) {
    final anc = ancestryOf(c);
    final n = anc?['arms'];
    if (n is num) return n.toInt();
    final text = '${anc?['description'] ?? ''} ${anc?['traits'] ?? ''}'.toLowerCase();
    if (RegExp(r'four arms|quatro braços|4 arms').hasMatch(text)) return 4;
    if (RegExp(r'six arms|seis braços').hasMatch(text)) return 6;
    return 2;
  }

  /// Mãos ocupadas pelos itens empunhados (sem contar [except]).
  int handsUsed(Character c, {String? except}) {
    var n = 0;
    for (final id in {for (final s in handSlots) c.equipped[s]}) {
      if (id == null || id == except) continue;
      n += itemHands(c.item(id));
    }
    if (c.shield && shieldItemOf(c) == null) n += 1;
    return n;
  }

  /// Equipar [item] em [slotId] cabe nas mãos? Devolve a chave do texto do
  /// problema (null = pode). Com 4 braços, cabem dois itens de duas mãos.
  String? handsProblem(Character c, String slotId, Map<String, dynamic> item) {
    if (!handSlots.contains(slotId)) return null;
    final replaced = c.equipped[slotId];
    var used = 0;
    final seen = <String>{};
    for (final s in handSlots) {
      final id = c.equipped[s];
      if (id == null || s == slotId || id == item['id'] || id == replaced || !seen.add(id)) continue;
      used += itemHands(c.item(id));
    }
    if (c.shield && shieldItemOf(c) == null) used += 1;
    final need = itemHands(item);
    if (used + need <= armsOf(c)) return null;
    return item['kind'] == 'shield' ? 'hands.shieldBlocked' : 'hands.full';
  }

  /// Dano com as duas mãos (traço de duas mãos, `twoHand`): só se há uma mão
  /// livre para segurar junto.
  String? twoHandDamage(Character c, Map<String, dynamic> item) {
    if (item['custom'] is Map) return null;
    final base = weaponBase(item['baseId']);
    final v = base?['twoHand'];
    if (v is! String || !handSlots.any((s) => c.equipped[s] == item['id'])) return null;
    final free = armsOf(c) - handsUsed(c);
    return free >= 1 ? v : null;
  }

  /// Equipa [itemId] em [slotId] (tirando-o de outro espaço, se estava).
  /// Item de duas mãos ocupa as duas mãos (com até 2 braços); tirá-lo de uma
  /// mão o tira das duas, e volta um item só para a mochila.
  void equip(Character c, String slotId, String? itemId) {
    final replaced = c.equipped[slotId];
    c.equipped.removeWhere((_, v) => v == itemId);
    if (replaced != null && replaced != itemId) c.equipped.removeWhere((_, v) => v == replaced);
    if (itemId == null) {
      c.equipped.remove(slotId);
      return;
    }
    c.equipped[slotId] = itemId;
    if (handSlots.contains(slotId) && itemHands(c.item(itemId)) >= 2 && armsOf(c) <= 2) {
      for (final s in handSlots) {
        final other = c.equipped[s];
        if (other != null && other != itemId) c.equipped.removeWhere((_, v) => v == other);
        c.equipped[s] = itemId;
      }
    }
  }

  void removeItem(Character c, String itemId) {
    c.inventory.removeWhere((i) => i['id'] == itemId);
    c.equipped.removeWhere((_, v) => v == itemId);
  }

  // ---------- Aumentos de atributo (PF2e/SF2e) ----------

  /// Atributos-chave possíveis da classe (ex.: guerreiro FOR ou DES).
  List<String> keyAttributes(String? classId) {
    final cls = classById(classId);
    if (cls == null) return const [];
    final list = (cls['keyAttributes'] as List?)?.map((e) => '$e').toList();
    if (list != null && list.isNotEmpty) return list;
    final single = cls['keyAttribute'] as String?;
    if (single != null && single.isNotEmpty) return [single];
    // Failsafe: classe sem atributo-chave nos dados não trava a criação.
    // Psíquico: INT ou CAR pela mente subconsciente; outras, qualquer um.
    return _keyFallback[cls['id']] ?? const ['str', 'dex', 'con', 'int', 'wis', 'cha'];
  }

  static const _keyFallback = {
    'psychic': ['int', 'cha'],
  };

  /// Modificadores de atributo pelos aumentos da criação (Paizo): +1 por
  /// aumento (até [max]), −1 por falha. Grupos: ancestralidade (fixos e
  /// livres), antecedente, classe (atributo-chave) e livres.
  Map<String, int> boostedModifiers({
    String? ancestryId,
    List<String?> ancestryFree = const [],
    List<String?> background = const [],
    String? classKey,
    Iterable<String> free = const [],
  }) {
    final cfg = (generationCfg['boosts'] as Map?) ?? const {};
    final max = (cfg['max'] as num?)?.toInt() ?? 4;
    final mods = {for (final a in system.attributes) a['id'] as String: 0};
    final anc = ancestries.where((a) => a['id'] == ancestryId).firstOrNull;
    void add(String? id, int v) {
      if (id == null || !mods.containsKey(id)) return;
      mods[id] = (mods[id]! + v).clamp(-5, max);
    }

    for (final b in ((anc?['boosts'] as List?) ?? const []).map((e) => '$e')) {
      if (b != 'free') add(b, 1);
    }
    for (final f in ((anc?['flaws'] as List?) ?? const []).map((e) => '$e')) {
      add(f, -1);
    }
    for (final b in [...ancestryFree, ...background, classKey, ...free]) {
      add(b, 1);
    }
    return mods;
  }

  // ---------- Geração de atributos (`abilityGeneration` no JSON) ----------

  Map<String, dynamic> get generationCfg => system.mapOf('abilityGeneration');

  // ---------- PV ----------

  void damage(Character c, int amount) {
    var rest = amount;
    if (c.tempHp > 0) {
      final absorbed = rest.clamp(0, c.tempHp);
      c.tempHp -= absorbed;
      rest -= absorbed;
    }
    final before = c.hp;
    c.hp = (c.hp - rest).clamp(0, maxHp(c));
    if (rest > 0) onHpChanged(c, before, overflow: rest - before);
  }

  void heal(Character c, int amount) {
    final before = c.hp;
    c.hp = (c.hp + amount).clamp(0, maxHp(c));
    onHpChanged(c, before);
  }

  // ---------------------------------------------------------------- Caído e morte

  /// Condições Morrendo, Ferido e Condenado.
  bool get usesDying => system.conditions.any((d) => d['id'] == 'dying');

  int conditionValue(Character c, String id) => c.condition(id)?.value ?? 0;

  /// Valor de Morrendo em que o personagem morre (4 − Condenado).
  int dyingLimit(Character c) => (4 - conditionValue(c, 'doomed')).clamp(1, 4);

  bool isDead(Character c) => usesDying && conditionValue(c, 'dying') >= dyingLimit(c);

  /// Regras ao cair a 0 PV, sofrer dano caído e ser curado.
  void onHpChanged(Character c, int before, {int overflow = 0}) {
    final hasUnconscious = system.conditions.any((d) => d['id'] == 'unconscious');
    if (c.hp <= 0 && before > 0) {
      if (hasUnconscious && c.condition('unconscious') == null) c.conditions.add(ActiveCondition('unconscious'));
      if (usesDying) setConditionValue(c, 'dying', (1 + conditionValue(c, 'wounded')).clamp(1, 4));
    } else if (c.hp <= 0 && before <= 0 && overflow > 0) {
      // Dano enquanto caído.
      if (usesDying) setConditionValue(c, 'dying', (conditionValue(c, 'dying') + 1).clamp(1, 4));
    } else if (c.hp > 0 && before <= 0) {
      c.conditions.removeWhere((x) => x.id == 'unconscious');
      if (usesDying && c.condition('dying') != null) {
        c.conditions.removeWhere((x) => x.id == 'dying');
        setConditionValue(c, 'wounded', conditionValue(c, 'wounded') + 1);
      }
    }
  }

  /// CD do teste de recuperação: 10 + Morrendo (ou menos, com concessões
  /// como Robustez da Montanha).
  int recoveryDc(Character c) => recoveryDcBase(c) + conditionValue(c, 'dying');

  /// Teste de recuperação (CD 10 + Morrendo) com o d20 [roll].
  String recoveryCheck(Character c, int roll) {
    final dying = conditionValue(c, 'dying');
    final dc = recoveryDc(c);
    var degree = roll >= dc + 10 ? 3 : (roll >= dc ? 2 : (roll <= dc - 10 ? 0 : 1));
    if (roll == 20) degree = (degree + 1).clamp(0, 3);
    if (roll == 1) degree = (degree - 1).clamp(0, 3);
    final next = dying + const [2, 1, -1, -2][degree];
    if (next <= 0) {
      c.conditions.removeWhere((x) => x.id == 'dying');
      setConditionValue(c, 'wounded', conditionValue(c, 'wounded') + 1);
    } else {
      setConditionValue(c, 'dying', next.clamp(1, 4));
    }
    if (isDead(c)) return 'death.dead';
    return const ['recovery.critFail', 'recovery.fail', 'recovery.success', 'recovery.critSuccess'][degree];
  }
}

/// Resultado do cálculo de um ataque com arma.
class Attack {
  Attack({
    required this.item,
    required this.base,
    required this.line,
    required this.damage,
    required this.damageType,
    required this.extraDamage,
    required this.onHit,
    required this.traits,
  });

  final Map<String, dynamic> item;
  final Map<String, dynamic> base;

  /// Bônus de ataque (com condições, vantagem/desvantagem etc.).
  final StatLine line;

  /// Expressão de dano, ex.: "2d8+4+1d6".
  final String damage;
  final String damageType;
  final List<Map> extraDamage;

  /// Efeitos ao acertar: `{condition, value, save: {attribute, dc}}`.
  final List<Map> onHit;
  final List<String> traits;
}
