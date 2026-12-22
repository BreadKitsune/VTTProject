/// Importação de fichas exportadas em JSON pelo Pathbuilder 2e
/// (pathbuilder2e.com, "Export JSON"): `{"success": true, "build": {...}}`.
///
/// O Pathbuilder manda o resultado final (atributos, graus de proficiência,
/// talentos por nome, equipamento, dinheiro). A ficha do VTT é montada com
/// os IDs dos catálogos encontrados pelo nome em inglês; o que não existe no
/// catálogo entra como texto (talento próprio, item avulso, magia própria).
library;

import 'ancestry_rules.dart';
import 'catalog_build.dart';
import 'character.dart';
import 'rules_engine.dart';

/// Resultado: a ficha e o que não foi achado nos catálogos (para avisar).
class PathbuilderResult {
  PathbuilderResult(this.character, this.missing);
  final Character character;
  final List<String> missing;
}

class PathbuilderImport {
  /// O texto é um JSON do Pathbuilder.
  static bool matches(Map<String, dynamic> j) => j['build'] is Map && (j.containsKey('success') || (j['build'] as Map).containsKey('abilities'));

  /// Nome comparável: minúsculas, só letras e números ("Cat's Luck" → "cats_luck").
  static String slug(Object? s) =>
      '$s'.toLowerCase().replaceAll(RegExp("['’]"), '').replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');

  /// Todos os nomes de um registro (texto ou mapa por idioma) e o ID.
  static Iterable<String> _keys(Map rec) sync* {
    if (rec['id'] != null) yield slug(rec['id']);
    for (final n in [rec['name'], rec['nameEn'], rec['originalName']]) {
      if (n is String) yield slug(n);
      if (n is Map) yield* n.values.whereType<String>().map(slug);
    }
    for (final a in ((rec['aliases'] as List?) ?? const [])) {
      yield slug(a);
    }
  }

  static Map<String, dynamic>? find(Iterable<Map<String, dynamic>> list, Object? name) {
    final k = slug(name);
    if (k.isEmpty) return null;
    return list.where((r) => _keys(r).contains(k)).firstOrNull;
  }

  /// Tipo do talento no VTT a partir do Pathbuilder ("Ancestry Feat"...).
  static String? featType(Object? pbType) {
    final t = '$pbType'.toLowerCase();
    if (t.contains('ancestry') || t.contains('heritage')) return 'ancestry';
    if (t.contains('class') || t.contains('archetype')) return 'class';
    if (t.contains('skill')) return 'skill';
    if (t.contains('general')) return 'general';
    return null; // concedido (Awarded) ou outro: vira habilidade da ficha
  }

  /// Monta a ficha. [catalogFeats] é a lista do `_feats.json`; [item] cria um
  /// item do inventário pelo nome (null = não está no catálogo).
  static PathbuilderResult build(
    RulesEngine e,
    Map<String, dynamic> json, {
    String owner = 'DM',
    List<Map<String, dynamic>> catalogFeats = const [],
    Map<String, dynamic>? Function(String name, int qty)? item,
  }) {
    final b = Map<String, dynamic>.from(json['build'] as Map);
    final missing = <String>[];
    final name = '${b['name'] ?? ''}'.trim().isEmpty ? 'Pathbuilder' : '${b['name']}'.trim();

    final cls = find(e.classes, b['class']);
    final anc = find(e.ancestries, b['ancestry']);
    if (cls == null && b['class'] != null) missing.add('${b['class']}');
    if (anc == null && b['ancestry'] != null) missing.add('${b['ancestry']}');
    final c = e.createCharacter(name: name, owner: owner, classId: cls?['id'] as String?, ancestryId: anc?['id'] as String?);
    c.level = ((b['level'] as num?) ?? 1).toInt().clamp(1, 20);
    c.xp = ((b['xp'] as num?) ?? 0).toInt();
    if (c.classId != null) c.classLevels.add({'classId': c.classId, 'level': c.level});

    // Herança e antecedente.
    final heritages = [for (final h in ((anc?['heritages'] as List?) ?? const [])) if (h is Map) Map<String, dynamic>.from(h)];
    final her = find(heritages, b['heritage']);
    c.heritageId = her?['id'] as String?;
    if (her == null && '${b['heritage'] ?? ''}'.isNotEmpty) missing.add('${b['heritage']}');
    final bg = find(e.system.listOf('backgrounds'), b['background']);
    c.backgroundId = bg?['id'] as String?;
    if (bg == null && '${b['background'] ?? ''}'.isNotEmpty) missing.add('${b['background']}');

    // Atributos: o Pathbuilder manda o valor antigo (16 = +3; 19 = +4 e meio).
    final ab = (b['abilities'] as Map?) ?? const {};
    for (final a in e.system.attributes) {
      final id = '${a['id']}';
      final v = (ab[id] as num?)?.toInt();
      if (v == null) continue;
      c.scores[id] = ((v - 10) / 2).floor();
      if (v > 18 && v.isOdd) c.partialBoosts.add(id);
    }
    final key = '${b['keyability'] ?? ''}'.toLowerCase();
    if (c.scores.containsKey(key)) c.keyAttribute = key;

    // Proficiências: 0/2/4/6/8 → destreinado..lendário.
    final prof = (b['proficiencies'] as Map?) ?? const {};
    int? rank(String k) => (prof[k] as num?) == null ? null : ((prof[k] as num) / 2).floor().clamp(0, 4);
    for (final s in [...e.saves, ...e.otherChecks]) {
      final r = rank('${s['id']}');
      if (r != null) c.saveRanks['${s['id']}'] = r;
    }
    for (final s in e.system.listOf('skills')) {
      final r = rank('${s['id']}');
      if (r != null) c.skillRanks['${s['id']}'] = r;
    }
    // Conhecimentos: o VTT tem uma perícia Conhecimento; vale o maior grau.
    final lores = [for (final l in ((b['lores'] as List?) ?? const [])) if (l is List && l.isNotEmpty) (name: '${l[0]}', rank: ((l.length > 1 ? l[1] as num? : null) ?? 2) ~/ 2)];
    if (lores.isNotEmpty) {
      c.skillRanks['lore'] = lores.map((l) => l.rank).reduce((a, x) => a > x ? a : x).clamp(0, 4);
      c.choices['pathbuilder:lores'] = [for (final l in lores) l.name];
    }
    void input(String id, num? v) {
      if (v != null && e.inputs.any((i) => i['id'] == id)) c.inputs[id] = v;
    }

    for (final cat in const ['unarmed', 'simple', 'martial', 'advanced']) {
      input('${cat}Rank', rank(cat));
    }
    final casting = [for (final t in const ['castingArcane', 'castingDivine', 'castingOccult', 'castingPrimal']) rank(t) ?? 0];
    final bestCasting = casting.reduce((a, x) => a > x ? a : x);
    if (bestCasting > 0) input('spellRank', bestCasting);
    final attrs = (b['attributes'] as Map?) ?? const {};
    final hpBonus = ((attrs['bonushp'] as num?) ?? 0) + ((attrs['bonushpPerLevel'] as num?) ?? 0) * c.level;
    if (hpBonus != 0) input('hpBonus', hpBonus);
    final speedBonus = (attrs['speedBonus'] as num?) ?? 0;
    if (speedBonus != 0) {
      final metric = '${e.system.mapOf('movement')['unit'] ?? ''}'.startsWith('m');
      input('speedBonus', metric ? speedBonus * 0.3 : speedBonus);
    }

    // Talentos: do catálogo pelo nome; senão, talento escrito à mão.
    final featPool = [...catalogFeats, ...e.ancestryFeatDefs];
    for (final f in ((b['feats'] as List?) ?? const [])) {
      if (f is! List || f.isEmpty || f[0] == null) continue;
      final fname = '${f[0]}';
      final extra = f.length > 1 && f[1] != null ? '${f[1]}' : null;
      final type = featType(f.length > 2 ? f[2] : null);
      final lvl = f.length > 3 ? ((f[3] as num?) ?? 1).toInt() : 1;
      final def = e.featDef(slug(fname)) ?? find(featPool, fname);
      if (type == null) {
        c.features.add({'name': extra == null ? fname : '$fname ($extra)', 'description': def?['summary'] ?? '', 'source': 'Pathbuilder'});
        continue;
      }
      if (def == null) missing.add(fname);
      c.feats.add({
        'id': ?def?['id'],
        'name': def?['name'] ?? fname,
        'type': type,
        'level': lvl,
        'note': ?extra,
      });
    }

    // Equipamento: armas, armaduras e o resto, pelo nome do catálogo.
    void addItem(String n, int qty, {String? display, String? slot}) {
      final it = item?.call(n, qty) ?? (display != null ? item?.call(display, qty) : null);
      final entry = it ?? {'id': Character.newId(), 'name': display ?? n, 'qty': qty};
      if (it == null) missing.add(display ?? n);
      if (display != null && display != n) entry['name'] = display;
      c.inventory.add(entry);
      if (slot != null && c.equipped[slot] == null) c.equipped[slot] = '${entry['id']}';
    }

    String? armorCat;
    for (final w in ((b['weapons'] as List?) ?? const [])) {
      if (w is! Map) continue;
      addItem('${w['name']}', ((w['qty'] as num?) ?? 1).toInt(), display: w['display'] as String?, slot: 'mainHand');
    }
    for (final a in ((b['armor'] as List?) ?? const [])) {
      if (a is! Map) continue;
      final worn = a['worn'] == true;
      final shield = '${a['name']}'.toLowerCase().contains('shield');
      addItem('${a['name']}', ((a['qty'] as num?) ?? 1).toInt(), display: a['display'] as String?, slot: worn ? (shield ? 'offHand' : 'armor') : null);
      if (worn && !shield) armorCat = '${a['prof'] ?? ''}'.toLowerCase();
    }
    for (final q in ((b['equipment'] as List?) ?? const [])) {
      if (q is! List || q.isEmpty) continue;
      addItem('${q[0]}', q.length > 1 ? ((q[1] as num?) ?? 1).toInt() : 1);
    }
    final armorRank = rank(armorCat != null && prof.containsKey(armorCat) ? armorCat : 'unarmored');
    input('armorRank', armorRank);

    // Dinheiro (pc/pp/po/pl no Pathbuilder; créditos onde houver).
    final units = {for (final u in ((e.system.mapOf('currency')['units'] as List?) ?? const [])) if (u is Map) '${u['id']}'};
    ((b['money'] as Map?) ?? const {}).forEach((k, v) {
      if (units.contains('$k') && v is num && v > 0) c.money['$k'] = v.toInt();
    });

    // Magias: sem catálogo de magias, entram como magias próprias.
    var n = 0;
    for (final sc in ((b['spellCasters'] as List?) ?? const [])) {
      if (sc is! Map) continue;
      for (final lv in ((sc['spells'] as List?) ?? const [])) {
        if (lv is! Map) continue;
        final level = ((lv['spellLevel'] as num?) ?? 1).toInt();
        for (final sp in ((lv['list'] as List?) ?? const [])) {
          final def = e.spellById(slug(sp));
          c.spells.add(def != null
              ? {'id': def['id'], 'prepared': true}
              : {'custom': true, 'id': 'custom_pb_${n++}', 'name': '$sp', 'level': level, 'description': '${sc['name'] ?? ''}', 'prepared': true});
        }
      }
    }

    // Idiomas e o resto do Pathbuilder nas anotações.
    final langs = [for (final l in ((b['languages'] as List?) ?? const [])) if ('$l' != 'None selected') '$l'];
    if (langs.isNotEmpty) c.build['languages'] = langs;
    final notes = [
      for (final k in const ['deity', 'alignment', 'gender', 'age'])
        if (b[k] != null && '${b[k]}' != 'Not set' && '${b[k]}'.isNotEmpty) '$k: ${b[k]}',
      if (langs.isNotEmpty) 'languages: ${langs.join(', ')}',
      if (lores.isNotEmpty) 'lore: ${lores.map((l) => l.name).join(', ')}',
    ];
    c.notes = notes.join('\n');

    if (e.usesCatalogBuild) {
      c.build
        ..['ancestry'] = c.ancestryId
        ..['heritage'] = c.heritageId
        ..['background'] = c.backgroundId
        ..['classId'] = c.classId
        ..['keyAttr'] = c.keyAttribute
        ..['imported'] = 'pathbuilder';
    }
    c.hp = e.maxHp(c);
    return PathbuilderResult(c, {...missing}.toList());
  }
}
