import 'dart:math';

/// Uma condição ativa num personagem. [value] guarda o valor
/// (PF2e: Amedrontado 2), os acúmulos (Reverberação 3) ou o nível (Exaustão).
class ActiveCondition {
  ActiveCondition(this.id, [this.value = 1]);

  final String id;
  int value;

  Map<String, dynamic> toJson() => {'id': id, 'value': value};
  factory ActiveCondition.fromJson(Map<String, dynamic> j) =>
      ActiveCondition(j['id'] as String, (j['value'] as num?)?.toInt() ?? 1);
}

/// Ficha de personagem genérica. O que cada número significa é definido
/// pelo JSON do sistema e calculado pelo [RulesEngine].
class Character {
  Character({
    required this.id,
    required this.name,
    this.owner = 'DM',
    this.classId,
    this.ancestryId,
    this.level = 1,
    this.xp = 0,
    this.pendingMilestones = 0,
    Map<String, int>? scores,
    Map<String, int>? skillRanks,
    Map<String, int>? saveRanks,
    Map<String, num>? inputs,
    this.armorId,
    this.shield = false,
    this.hp = 0,
    this.tempHp = 0,
    List<ActiveCondition>? conditions,
    this.notes = '',
  })  : scores = scores ?? {},
        skillRanks = skillRanks ?? {},
        saveRanks = saveRanks ?? {},
        inputs = inputs ?? {},
        conditions = conditions ?? [];

  final String id;
  String name;

  /// Quem controla a ficha: "DM" ou o nome de um jogador.
  String owner;
  String? classId;
  String? ancestryId;

  /// Sub-raça (5e) ou herança (PF2e/SF2e).
  String? heritageId;
  int level;
  int xp;

  /// Níveis concedidos por marco pelo DM e ainda não aplicados.
  int pendingMilestones;

  /// Valor de cada atributo (5e: 1–30; PF2e/SF2e: o próprio modificador).
  final Map<String, int> scores;

  /// Grau de proficiência por perícia/salvaguarda (índice em `proficiency.ranks`).
  final Map<String, int> skillRanks;
  final Map<String, int> saveRanks;

  /// Campos livres definidos em `inputs` no JSON (armadura, escudo...).
  final Map<String, num> inputs;

  /// Armadura vestida (id em `armor.items` do JSON) e se usa escudo.
  String? armorId;
  bool shield;

  /// Ações gastas no turno atual (id da ação em `combat.actions` → quantidade).
  final Map<String, int> actionsUsed = {};

  /// Inventário: cada item é um mapa livre com ao menos `id`, `name` e `qty`
  /// (opcionais: `weight`, `slot`, `acBonus`, `invested`, `notes`).
  final List<Map<String, dynamic>> inventory = [];

  /// Espaço de equipamento (id em `inventory.slots` do JSON) → id do item.
  final Map<String, String> equipped = {};

  /// Imagem do token e retrato completo do personagem (caminhos locais).
  String? tokenImage;
  String? portraitImage;

  /// Atributo-chave escolhido (Paizo), destacado na ficha.
  String? keyAttribute;

  /// Tags especiais da criatura (ex.: `translucent` para fantasmas).
  final Set<String> tags = {};

  /// Níveis por classe (multiclasse e subclasse):
  /// `[{classId, level, subclassId}]`. Vazio = só [classId] no nível [level].
  final List<Map<String, dynamic>> classLevels = [];

  /// Talentos, arquétipos e habilidades extras escritos à mão:
  /// `[{name, description, source}]`.
  final List<Map<String, dynamic>> features = [];

  /// Magias conhecidas / do grimório: `[{id, prepared}]` (ou magias próprias
  /// com `custom: true` e os campos da magia).
  final List<Map<String, dynamic>> spells = [];

  /// Dinheiro por moeda (ex.: {"gp": 15, "sp": 3} ou {"credits": 150}).
  final Map<String, int> money = {};

  /// Talentos escolhidos no level up: {id?, name, type, level, summary}.
  final List<Map<String, dynamic>> feats = [];

  /// Aumentos parciais (Paizo, acima de +4): atributo → já tem meio aumento.
  final Set<String> partialBoosts = {};

  /// Espaços de magia gastos por nível/círculo ("1".."10"), pactos e foco.
  final Map<String, int> slotsUsed = {};

  /// Efeitos de habilidades em uso (Fúria etc.): `{id, name, effects,
  /// pending}`. `pending` = esperando o mestre aprovar (ainda não vale).
  final List<Map<String, dynamic>> activeEffects = [];

  /// Aba "Custom" da hotbar: chaves dos atalhos que o jogador arrastou para
  /// lá (ex.: `attack:main`, `spell:fireball`, `basic:stride`, `feat:Nome`).
  final List<String> hotbar = [];
  int hp;
  int tempHp;
  final List<ActiveCondition> conditions;
  String notes;

  /// Roleplay: motivations, family, backstory, personality, flaws, appearance.
  final Map<String, String> roleplay = {};

  /// D&D 5e: testes de resistência contra a morte (0–3 cada).
  int deathSuccesses = 0;
  int deathFailures = 0;

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1 << 16).toRadixString(36)}';

  Map<String, dynamic>? item(String? id) =>
      id == null ? null : inventory.where((i) => i['id'] == id).firstOrNull;

  /// Itens equipados em algum espaço.
  Iterable<Map<String, dynamic>> get equippedItems =>
      equipped.values.toSet().map(item).whereType<Map<String, dynamic>>();

  ActiveCondition? condition(String id) =>
      conditions.where((c) => c.id == id).firstOrNull;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'owner': owner,
        'classId': classId,
        'ancestryId': ancestryId,
        'heritageId': heritageId,
        'level': level,
        'xp': xp,
        'pendingMilestones': pendingMilestones,
        'scores': scores,
        'skillRanks': skillRanks,
        'saveRanks': saveRanks,
        'inputs': inputs,
        'armorId': armorId,
        'shield': shield,
        'actionsUsed': actionsUsed,
        'inventory': inventory,
        'equipped': equipped,
        'tags': tags.toList(),
        'tokenImage': tokenImage,
        'portraitImage': portraitImage,
        'keyAttribute': keyAttribute,
        'classLevels': classLevels,
        'features': features,
        'spells': spells,
        'feats': feats,
        'money': money,
        'partialBoosts': partialBoosts.toList(),
        'slotsUsed': slotsUsed,
        'activeEffects': activeEffects,
        if (hotbar.isNotEmpty) 'hotbar': hotbar,
        'hp': hp,
        'tempHp': tempHp,
        'conditions': conditions.map((c) => c.toJson()).toList(),
        'notes': notes,
        'roleplay': roleplay,
        'deathSuccesses': deathSuccesses,
        'deathFailures': deathFailures,
      };

  factory Character.fromJson(Map<String, dynamic> j) {
    Map<String, int> ints(Object? m) => {
          for (final e in ((m as Map?) ?? const {}).entries)
            e.key.toString(): (e.value as num).toInt(),
        };
    final c = Character(
      id: j['id'] as String,
      name: j['name'] as String? ?? '?',
      owner: j['owner'] as String? ?? 'DM',
      classId: j['classId'] as String?,
      ancestryId: j['ancestryId'] as String?,
      level: (j['level'] as num?)?.toInt() ?? 1,
      xp: (j['xp'] as num?)?.toInt() ?? 0,
      pendingMilestones: (j['pendingMilestones'] as num?)?.toInt() ?? 0,
      scores: ints(j['scores']),
      skillRanks: ints(j['skillRanks']),
      saveRanks: ints(j['saveRanks']),
      inputs: {
        for (final e in ((j['inputs'] as Map?) ?? const {}).entries)
          e.key.toString(): e.value as num,
      },
      armorId: j['armorId'] as String?,
      shield: j['shield'] == true,
      hp: (j['hp'] as num?)?.toInt() ?? 0,
      tempHp: (j['tempHp'] as num?)?.toInt() ?? 0,
      conditions: ((j['conditions'] as List?) ?? const [])
          .map((c) => ActiveCondition.fromJson(Map<String, dynamic>.from(c as Map)))
          .toList(),
      notes: j['notes'] as String? ?? '',
    );
    c.heritageId = j['heritageId'] as String?;
    c.roleplay.addAll({for (final e in ((j['roleplay'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'});
    c.deathSuccesses = (j['deathSuccesses'] as num?)?.toInt() ?? 0;
    c.deathFailures = (j['deathFailures'] as num?)?.toInt() ?? 0;
    c.actionsUsed.addAll(ints(j['actionsUsed']));
    c.inventory.addAll(((j['inventory'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m)));
    c.tags.addAll(((j['tags'] as List?) ?? const []).map((e) => '$e'));
    c.tokenImage = j['tokenImage'] as String?;
    c.portraitImage = j['portraitImage'] as String?;
    c.keyAttribute = j['keyAttribute'] as String?;
    List<Map<String, dynamic>> maps(Object? l) =>
        ((l as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    c.classLevels.addAll(maps(j['classLevels']));
    c.features.addAll(maps(j['features']));
    c.spells.addAll(maps(j['spells']));
    c.feats.addAll(maps(j['feats']));
    c.money.addAll(ints(j['money']));
    c.partialBoosts.addAll(((j['partialBoosts'] as List?) ?? const []).map((e) => '$e'));
    c.slotsUsed.addAll(ints(j['slotsUsed']));
    c.activeEffects.addAll(maps(j['activeEffects']));
    c.hotbar.addAll(((j['hotbar'] as List?) ?? const []).map((e) => '$e'));
    ((j['equipped'] as Map?) ?? const {})
        .forEach((k, v) => c.equipped[k.toString()] = v.toString());
    return c;
  }
}
