/// Padrão de ação do futuro editor de ações. Cada ação é montada com as
/// mesmas peças:
///
///   Ataque corpo a corpo: alcance 1, linha reta, d20, rolagem de ataque,
///   atributo Força.
///   Sopro de dragão: alcance 9, cone, teste de resistência de Destreza,
///   12d6 fogo + 12d6 radiante.
///
/// Os movimentos (voar, nadar, escalar, cavar) seguem o mesmo padrão com
/// `kind: move`: gastam movimento em vez de ações (ver movement_modes.dart).
library;

/// Forma da área: alvo único em linha reta, cone, linha, esfera (raio),
/// cubo, em si mesmo ou aura em volta.
enum ActionShape { single, line, cone, sphere, cube, self, aura }

/// Como a ação acerta: rolagem de ataque contra a CA, teste de resistência
/// do alvo contra a CD, ou automático.
enum ActionCheck { attack, save, auto }

/// Uma parcela de dano (ou cura, com `heal`).
class DamagePart {
  const DamagePart(this.dice, this.type, {this.heal = false});
  final String dice;
  final String type;
  final bool heal;

  Map<String, dynamic> toJson() => {'dice': dice, 'type': type, if (heal) 'heal': true};
  factory DamagePart.fromJson(Map j) => DamagePart('${j['dice'] ?? '0'}', '${j['type'] ?? ''}', heal: j['heal'] == true);
}

class ActionTemplate {
  const ActionTemplate({
    required this.id,
    required this.name,
    this.kind = 'action',
    this.cost = 'action',
    this.range = 1,
    this.shape = ActionShape.single,
    this.size = 0,
    this.dice = 'd20',
    this.check = ActionCheck.attack,
    this.attribute,
    this.saveAttribute,
    this.damage = const [],
    this.halfOnSave = true,
    this.icon,
    this.auxIcon,
    this.description = '',
  });

  final String id;
  final String name;

  /// 'action' (gasta ações) ou 'move' (gasta movimento).
  final String kind;

  /// Custo como nas ações do sistema: 'action', 'bonus', 'reaction', 1, 2...
  final Object? cost;

  /// Alcance em casas.
  final int range;
  final ActionShape shape;

  /// Tamanho da área em casas (cone/linha: comprimento; esfera: raio).
  final int size;

  /// Dado da rolagem (d20 nos três sistemas).
  final String dice;
  final ActionCheck check;

  /// Atributo do ataque (ou da CD, no teste de resistência).
  final String? attribute;

  /// Atributo do teste de resistência do alvo.
  final String? saveAttribute;
  final List<DamagePart> damage;

  /// Passar no teste de resistência tira metade do dano.
  final bool halfOnSave;
  final String? icon, auxIcon;
  final String description;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        'cost': ?cost,
        'range': range,
        'shape': shape.name,
        if (size > 0) 'size': size,
        'dice': dice,
        'check': check.name,
        'attribute': ?attribute,
        'saveAttribute': ?saveAttribute,
        if (damage.isNotEmpty) 'damage': [for (final d in damage) d.toJson()],
        if (!halfOnSave) 'halfOnSave': false,
        'icon': ?icon,
        'auxIcon': ?auxIcon,
        if (description.isNotEmpty) 'description': description,
      };

  factory ActionTemplate.fromJson(Map<String, dynamic> j) => ActionTemplate(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        kind: '${j['kind'] ?? 'action'}',
        cost: j['cost'],
        range: ((j['range'] as num?) ?? 1).toInt(),
        shape: ActionShape.values.where((s) => s.name == j['shape']).firstOrNull ?? ActionShape.single,
        size: ((j['size'] as num?) ?? 0).toInt(),
        dice: '${j['dice'] ?? 'd20'}',
        check: ActionCheck.values.where((c) => c.name == j['check']).firstOrNull ?? ActionCheck.attack,
        attribute: j['attribute'] as String?,
        saveAttribute: j['saveAttribute'] as String?,
        damage: [for (final d in ((j['damage'] as List?) ?? const []).whereType<Map>()) DamagePart.fromJson(d)],
        halfOnSave: j['halfOnSave'] != false,
        icon: j['icon'] as String?,
        auxIcon: j['auxIcon'] as String?,
        description: '${j['description'] ?? ''}',
      );

  /// Modelos prontos para o editor começar.
  static const presets = [
    ActionTemplate(id: 'melee', name: 'Ataque corpo a corpo', range: 1, attribute: 'str', icon: 'actions/atacar_corpo_a_corpo'),
    ActionTemplate(id: 'ranged', name: 'Ataque à distância', range: 16, attribute: 'dex', icon: 'actions/atacar_a_distancia'),
    ActionTemplate(
      id: 'breath',
      name: 'Sopro de dragão',
      range: 9,
      shape: ActionShape.cone,
      size: 9,
      check: ActionCheck.save,
      attribute: 'con',
      saveAttribute: 'dex',
      damage: [DamagePart('12d6', 'fire'), DamagePart('12d6', 'radiant')],
    ),
    ActionTemplate(id: 'fly', name: 'Voar', kind: 'move', cost: null, range: 0, check: ActionCheck.auto, icon: 'actions/voar'),
  ];
}
