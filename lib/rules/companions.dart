import '../games/translations.dart' show originalText;
import 'ancestry_rules.dart';
import 'character.dart';
import 'forms_summons.dart' show companionKinds;
import 'rules_engine.dart';

/// Companheiros animais (PF2e/SF2e) e chassis de companheiro robô (drone do
/// Mecânico), de `games/_shared/companions.json` (tool/gen_companions.js).
/// José, 30/12: o Mecânico escolhe o chassis do drone na criação e o invoca
/// pela hotbar.
class CompanionCatalog {
  static List<Map<String, dynamic>> _all = const [];

  static void use(Map json) {
    _all = [for (final c in (json['companions'] as List? ?? const [])) Map<String, dynamic>.from(c as Map)];
  }

  static List<Map<String, dynamic>> get all => _all;

  static Map<String, dynamic>? byId(String? id) => id == null ? null : _all.where((c) => c['id'] == id).firstOrNull;

  // Textos em português (José, 31/12), de `games/_shared/companions_pt.json`:
  // os dados continuam em inglês (as regras leem o original).
  static Map<String, Map<String, String>> _pt = const {};
  static Map<String, String> _ptSenses = const {};

  static void usePt(Map json) {
    _pt = {
      for (final e in ((json['companions'] as Map?) ?? const {}).entries)
        if (e.value is Map) '${e.key}': {for (final x in (e.value as Map).entries) '${x.key}': '${x.value}'},
    };
    _ptSenses = {for (final e in ((json['senses'] as Map?) ?? const {}).entries) '${e.key}'.toLowerCase(): '${e.value}'};
  }

  /// [field] (name, summary, support, maneuver) de um companheiro do
  /// catálogo ou da ficha dele, no idioma da tela.
  static String text(Map base, String field, {required bool pt}) {
    final en = '${base[field] ?? ''}';
    if (!pt) return en;
    return _pt['${base['companionId'] ?? base['id']}']?[field] ?? en;
  }

  /// Sentidos do companheiro no idioma da tela.
  static String senses(String en, {required bool pt}) => !pt ? en : _ptSenses[en.trim().toLowerCase()] ?? en;

  /// Opções de um tipo: drone = chassis de robô; companhia animal = os
  /// animais do sistema (no SF2e, também os do PF2e, que valem lá).
  static List<Map<String, dynamic>> forKind(String systemId, String kind) => [
        for (final c in _all)
          if (kind == 'drone' ? c['kind'] == 'robot' : c['kind'] == 'animal' && (c['system'] == systemId || systemId != 'pf2e' && c['system'] == 'pf2e'))
            if (c['rarity'] == 'common' || kind == 'drone') c,
      ]..sort((a, b) {
          final s = (a['system'] == systemId ? 0 : 1).compareTo(b['system'] == systemId ? 0 : 1);
          return s != 0 ? s : '${a['name']}'.compareTo('${b['name']}');
        });
}

const _sizes = ['Tiny', 'Small', 'Medium', 'Large', 'Huge', 'Gargantuan'];

/// Ficha de combate do companheiro no nível do dono, pela regra do
/// companheiro animal (o robô segue a mesma): jovem/comercial; maduro/tático
/// soma +1 em For/Des/Con/Sab, sobe um tamanho, dobra os dados e fica
/// especialista em Percepção e salvaguardas.
Map<String, dynamic> companionStats(Map<String, dynamic> base, {required int level, bool mature = false}) {
  final a = Map<String, int>.from({for (final e in ((base['attrs'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()});
  if (mature) {
    for (final k in const ['str', 'dex', 'con', 'wis']) {
      a[k] = (a[k] ?? 0) + 1;
    }
  }
  int at(String k) => a[k] ?? 0;
  final lv = level.clamp(1, 20);
  final trained = lv + 2;
  final good = lv + (mature ? 4 : 2);
  final robot = base['kind'] == 'robot';
  var size = '${base['size'] ?? 'Medium'}';
  if (mature) size = _sizes[(_sizes.indexOf(size) + 1).clamp(0, _sizes.length - 1)];
  final speed = Map<String, dynamic>.from((base['speed'] as Map?) ?? const {'land': 25});
  final speedText = [
    '${speed['land'] ?? 25} feet',
    for (final e in speed.entries)
      if (e.key != 'land') '${e.key} ${e.value} feet',
  ].join(', ');
  return {
    'id': base['id'],
    'name': base['name'],
    'companionId': base['id'],
    'level': lv,
    'size': size,
    'traits': robot ? const ['Construct', 'Robot', 'Tech'] : const ['Animal', 'Minion'],
    'hp': ((base['hp'] as num?)?.toInt() ?? 6) + (6 + at('con')) * lv,
    'ac': 10 + at('dex') + trained,
    'perception': at('wis') + good,
    'saves': {'fortitude': at('con') + good, 'reflex': at('dex') + good, 'will': at('wis') + good},
    'attrs': a,
    'speed': speedText,
    'speedFt': speed['land'] ?? 25,
    'senses': base['senses'] ?? '',
    'skills': {
      if ('${base['skill']}'.isNotEmpty) '${base['skill']}'.toLowerCase(): at(_skillAttr('${base['skill']}')) + trained,
      'acrobatics': at('dex') + trained,
      'athletics': at('str') + trained,
    },
    'strikes': [
      for (final atk in (base['attacks'] as List? ?? const []))
        if (atk is Map) _strike(atk, a, trained, mature),
    ],
    'abilities': [
      if ('${base['support'] ?? ''}'.isNotEmpty) {'name': 'Support Benefit', 'id': 'support_benefit', 'text': base['support']},
      if (mature && '${base['maneuver'] ?? ''}'.isNotEmpty) {'name': '${base['maneuver']}'.split(':').first, 'id': 'advanced_maneuver', 'text': base['maneuver']},
    ],
    'minion': true,
    'companion': true,
  };
}

Map<String, dynamic> _strike(Map atk, Map<String, int> a, int trained, bool mature) {
  final traits = '${atk['traits'] ?? ''}';
  final ranged = atk['kind'] == 'ranged';
  final finesse = ranged || traits.toLowerCase().contains('finesse');
  final str = a['str'] ?? 0, dex = a['dex'] ?? 0;
  final bonus = trained + (finesse ? (dex > str ? dex : str) : str);
  final die = '${atk['die'] ?? '1d4'}';
  final dice = mature ? die.replaceFirst(RegExp(r'^1d'), '2d') : die;
  final add = ranged ? 0 : str;
  return {
    'name': atk['name'],
    'kind': ranged ? 'ranged' : 'melee',
    'bonus': bonus,
    'traits': traits,
    'damage': '$dice${add > 0 ? '+$add' : add < 0 ? '$add' : ''} ${atk['type'] ?? ''}'.trim(),
  };
}

String _skillAttr(String skill) => switch (skill.toLowerCase()) {
      'athletics' => 'str',
      'acrobatics' || 'stealth' || 'thievery' => 'dex',
      'deception' || 'intimidation' || 'diplomacy' || 'performance' => 'cha',
      _ => 'wis',
    };

/// O companheiro já está maduro (talento de companheiro maduro ou drone
/// tático na ficha).
bool companionIsMature(Iterable<String> featNames, String kind) => featNames.any((n) {
      final l = n.toLowerCase();
      return kind == 'drone' ? l.contains('tactical drone') || l.contains('drone tático') : l.contains('mature animal companion') || l.contains('companheiro animal maduro');
    });

/// Subclasse que já traz companheiro: exocórtex Drone do Mecânico e ordem
/// Animal do druida.
String? subclassCompanionKind(Object? classId, Object? subclassId) => switch ((classId, subclassId)) {
      (_, 'drone') => 'drone',
      ('druid', 'animal') => 'companion',
      _ => null,
    };

/// Tipos de companheiro que a ficha permite: talentos, habilidades de classe,
/// subclasse e o que ela já tem.
Set<String> companionKindsOf(RulesEngine e, Character c) {
  final names = <String>[
    for (final f in c.feats) originalText(f['name']),
    for (final entry in e.classEntries(c))
      for (final f in e.featuresFor(c, entry)) originalText(f['name']),
    for (final f in c.features) originalText(f['name']),
    // Talentos que dão familiar sem dizer no nome (Orbe Estelar do kitsune).
    for (final f in c.feats)
      if (originalText(e.featDef(f['id'])?['text']).toLowerCase().contains('you gain a familiar')) 'familiar',
  ];
  return {
    ...companionKinds(names),
    for (final entry in e.classEntries(c))
      ?subclassCompanionKind(entry['classId'], entry['subclassId']),
    for (final x in c.companions) '${x['kind']}',
  };
}

/// Estatísticas atuais do companheiro (acompanham o nível do dono); os
/// antigos, tirados do bestiário, ficam com a criatura guardada.
Map<String, dynamic>? liveCompanion(RulesEngine e, Character c, Map comp) {
  final base = CompanionCatalog.byId(comp['companionId'] as String?);
  if (base == null) {
    final cr = comp['creature'];
    return cr is Map ? Map<String, dynamic>.from(cr) : null;
  }
  final kind = '${comp['kind']}';
  final feats = [for (final f in c.feats) originalText(f['name'])];
  return companionStats(base, level: c.level, mature: companionIsMature(feats, kind));
}

/// Companheiro novo para a ficha a partir de uma opção do catálogo.
/// [name]: o apelido inicial (o nome do catálogo no idioma da tela).
Map<String, dynamic> newCompanion(String kind, Map<String, dynamic> base, {required int level, String? name}) => {
      'id': '$kind-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'kind': kind,
      'name': name ?? base['name'],
      'companionId': base['id'],
      'creature': companionStats(base, level: level),
    };
