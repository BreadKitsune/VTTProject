import 'dart:convert';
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

  /// Herança.
  String? heritageId;

  /// Antecedente (catálogo do compêndio, por ID).
  String? backgroundId;

  /// Decisões da criação e da evolução (catálogos do compêndio): cada
  /// escolha por ID, a origem de cada ajuste e as decisões manuais do
  /// mestre. A ficha é recalculada a partir daqui; nada de definições
  /// copiadas (só IDs), para a ficha continuar pequena na rede.
  final Map<String, dynamic> build = {};
  int level;
  int xp;

  /// Níveis concedidos por marco pelo DM e ainda não aplicados.
  int pendingMilestones;

  /// Valor de cada atributo (o próprio modificador).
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

  /// Revisão do inventário (itens, equipados e dinheiro): o mestre aumenta
  /// a cada transferência confirmada. Ficha de jogador com revisão antiga não
  /// sobrescreve itens movidos depois (ver `shared_stash.dart`).
  int invRev = 0;

  /// Espaço de equipamento (id em `inventory.slots` do JSON) → id do item.
  final Map<String, String> equipped = {};

  /// Imagem do token e retrato completo do personagem (caminhos locais).
  String? tokenImage;
  String? portraitImage;

  /// Imagem do token em cada forma alternativa (Mudar de Forma da
  /// ancestralidade; José, 31/12): id da forma → caminho local.
  final Map<String, String> formImages = {};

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

  /// Escolhas feitas na ancestralidade, herança e habilidades (tamanho,
  /// variante, ataque natural, perícia substituta...): chave da origem e do
  /// grupo → opções escolhidas. As escolhas de talentos ficam no próprio
  /// talento (`feats[i]['choices']`), então somem junto com ele.
  final Map<String, List<String>> choices = {};

  /// Concessões únicas já aplicadas (itens dados, perícias treinadas): chave
  /// da concessão → o que foi feito, para não repetir ao recarregar a ficha e
  /// para desfazer ao remover o talento ou trocar a herança.
  final Map<String, Map<String, dynamic>> grantLedger = {};

  /// Aba "Custom" da hotbar: chaves dos atalhos que o jogador arrastou para
  /// lá (ex.: `attack:main`, `spell:fireball`, `basic:stride`, `feat:Nome`).
  final List<String> hotbar = [];

  /// Estado da hotbar nova: alternáveis ligados (`toggles`), configuração
  /// das reações (`reactions`: ask/auto/off), trava e região recolhida.
  final Map<String, dynamic> hotbarState = {};
  int hp;
  int tempHp;
  final List<ActiveCondition> conditions;
  String notes;

  /// Roleplay: motivations, family, backstory, personality, flaws, appearance.
  final Map<String, String> roleplay = {};

  /// Regras de casa (membros, PV da armadura, cicatrizes). Só o mestre muda.
  final Map<String, dynamic> house = {};

  /// Forma temporária (José, 30/12): disfarce (`{kind: disguise, ancestry,
  /// name, image}`) ou transformação (`{kind: transform, creature, name,
  /// image, rounds, spell}`). Null = a própria forma.
  Map<String, dynamic>? form;

  /// Familiares, companheiros animais e drones (`{id, kind, name,
  /// creature, image}`): ficam na aba de classe e viram token pela ação
  /// especial de invocar.
  final List<Map<String, dynamic>> companions = [];

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1 << 16).toRadixString(36)}';

  Map<String, dynamic>? item(String? id) =>
      id == null ? null : inventory.where((i) => i['id'] == id).firstOrNull;

  /// Tem uma tocha equipada (na mão)?
  bool get holdsTorchItem => equippedItems.any(isTorchItem);

  /// Maior alcance de luz das fontes acesas equipadas (0 = nenhuma).
  int get heldLight => equippedItems.map((i) => lightOf(i)).whereType<LightSpec>().where((l) => l.lit).fold(0, (a, l) => max(a, l.radius));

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
        if (backgroundId != null) 'backgroundId': backgroundId,
        if (build.isNotEmpty) 'build': build,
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
        if (invRev > 0) 'invRev': invRev,
        'tags': tags.toList(),
        'tokenImage': tokenImage,
        'portraitImage': portraitImage,
        if (formImages.isNotEmpty) 'formImages': formImages,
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
        if (hotbarState.isNotEmpty) 'hotbarState': hotbarState,
        if (choices.isNotEmpty) 'choices': choices,
        if (grantLedger.isNotEmpty) 'grantLedger': grantLedger,
        'hp': hp,
        'tempHp': tempHp,
        'conditions': conditions.map((c) => c.toJson()).toList(),
        'notes': notes,
        'roleplay': roleplay,
        if (house.isNotEmpty) 'house': house,
        'form': ?form,
        if (companions.isNotEmpty) 'companions': companions,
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
    c.backgroundId = j['backgroundId'] as String?;
    if (j['build'] is Map) c.build.addAll(Map<String, dynamic>.from(j['build'] as Map));
    if (j['house'] is Map) c.house.addAll(Map<String, dynamic>.from(jsonDecode(jsonEncode(j['house'])) as Map));
    if (j['form'] is Map) c.form = Map<String, dynamic>.from(j['form'] as Map);
    c.companions.addAll([for (final m in ((j['companions'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(m)]);
    c.roleplay.addAll({for (final e in ((j['roleplay'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'});
    c.actionsUsed.addAll(ints(j['actionsUsed']));
    c.inventory.addAll(((j['inventory'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m)));
    c.invRev = (j['invRev'] as num?)?.toInt() ?? 0;
    c.tags.addAll(((j['tags'] as List?) ?? const []).map((e) => '$e'));
    c.tokenImage = j['tokenImage'] as String?;
    c.portraitImage = j['portraitImage'] as String?;
    if (j['formImages'] case final Map m) c.formImages.addAll({for (final e in m.entries) if (e.value is String) '${e.key}': e.value as String});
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
    if (j['hotbarState'] is Map) c.hotbarState.addAll(Map<String, dynamic>.from(j['hotbarState'] as Map));
    ((j['choices'] as Map?) ?? const {}).forEach((k, v) {
      if (v is List) c.choices['$k'] = [for (final x in v) '$x'];
    });
    ((j['grantLedger'] as Map?) ?? const {}).forEach((k, v) {
      if (v is Map) c.grantLedger['$k'] = Map<String, dynamic>.from(v);
    });
    ((j['equipped'] as Map?) ?? const {})
        .forEach((k, v) => c.equipped[k.toString()] = v.toString());
    return c;
  }
}

/// Item é uma tocha (pelo nome ou pela etiqueta `torch`).
bool isTorchItem(Map item) {
  final tags = ((item['tags'] as List?) ?? const []).map((e) => '$e'.toLowerCase());
  if (tags.contains('torch')) return true;
  final name = '${item['name'] ?? ''} ${item['baseId'] ?? ''}'.toLowerCase();
  return RegExp(r'\b(torch|tocha)\b').hasMatch(name);
}

/// Personagem com tocha equipada (acende a luz do token).
bool holdsTorch(Character c) => c.holdsTorchItem;

/// Fonte de luz de um item: alcance (casas), se é chama (apaga na água e
/// precisa de óleo e isqueiro para reacender) e se está acesa.
typedef LightSpec = ({int radius, bool flame, bool lit});

/// Alcance da tocha (luz plena em 6 m).
const torchLight = 4;

/// Fonte de luz do item (`light: {radius, flame, lit}`). Tochas antigas
/// (pelo nome ou etiqueta) contam como tocha acesa. Null = não ilumina.
LightSpec? lightOf(Map item) {
  final l = item['light'];
  if (l is Map) {
    return (radius: (l['radius'] as num?)?.toInt() ?? torchLight, flame: l['flame'] == true, lit: l['lit'] != false);
  }
  if (isTorchItem(item)) return (radius: torchLight, flame: true, lit: true);
  return null;
}

/// Acende ou apaga a fonte de luz do item (cria o `light` das tochas antigas).
void setLit(Map item, bool lit) {
  final l = lightOf(item);
  if (l == null) return;
  item['light'] = {'radius': l.radius, 'flame': l.flame, 'lit': lit};
}

/// Óleo (reacende chamas): etiqueta `oil` ou o nome "óleo/oil" num item comum.
bool isOilItem(Map item) {
  final tags = ((item['tags'] as List?) ?? const []).map((e) => '$e');
  if (tags.contains('oil')) return true;
  return RegExp(r'^(oil|óleo|frasco de óleo)\b', caseSensitive: false).hasMatch('${item['name'] ?? ''}'.trim()) &&
      !'${item['name']}'.toLowerCase().contains(' of ');
}

/// Isqueiro (pederneira, caixa de isca, isqueiro).
bool isLighterItem(Map item) {
  final tags = ((item['tags'] as List?) ?? const []).map((e) => '$e');
  if (tags.contains('lighter')) return true;
  return RegExp(r'flint and steel|tindertwig|tinderbox|isqueiro|pederneira', caseSensitive: false).hasMatch('${item['name'] ?? ''}');
}

/// Reacende a chama de [item] gastando 1 óleo; precisa de óleo e isqueiro no
/// inventário. Devolve false se faltar algum.
bool relightWithOil(Character c, Map<String, dynamic> item) {
  final oil = c.inventory.where(isOilItem).firstOrNull;
  if (oil == null || !c.inventory.any(isLighterItem)) return false;
  final q = (oil['qty'] as num?)?.toInt() ?? 1;
  if (q <= 1) {
    c.inventory.remove(oil);
  } else {
    oil['qty'] = q - 1;
  }
  setLit(item, true);
  return true;
}

/// Entrou na água: as chamas acesas que o personagem leva apagam. Devolve
/// quantas apagaram.
int douseFlames(Character c) {
  var n = 0;
  for (final i in c.inventory) {
    final l = lightOf(i);
    if (l != null && l.flame && l.lit) {
      setLit(i, false);
      n++;
    }
  }
  return n;
}

/// Criatura do compêndio de tipo humanoide (pode levar tocha).
bool isHumanoid(Map? creature) =>
    ((creature?['traits'] as List?) ?? const []).any((t) => '$t'.toLowerCase() == 'humanoid' || '$t'.toLowerCase() == 'humanoide');
