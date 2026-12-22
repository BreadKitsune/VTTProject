// Restaura o texto completo das habilidades de classe, das subclasses e das
// habilidades de subclasse em games/<sistema>/system.json (antes vinham
// cortadas com "…" ou "..."). O texto sai do documento do Foundry no
// catálogo consolidado (games/<sistema>/_classes.json);
// as habilidades genéricas de progressão usam os textos de [_generic].
//
// Uso (na pasta Projeto): C:\Users\Neto\flutter\bin\dart.bat run tools/class_text/full_class_texts.dart pf2e|sf2e
import 'dart:convert';
import 'dart:io';

import 'package:hub_augusto_vtt/games/foundry_text.dart';

String _key(String s) => s.toLowerCase().replaceAll('’', "'").replaceAll(RegExp(r"[^a-z0-9]+"), ' ').trim();

/// Progressão comum a todas as classes (texto completo).
const _generic = {
  'attribute boosts':
      'In addition to what you get from your class at 1st level, you have four free boosts to different attribute modifiers.\n\n'
          'At 5th level and every 5 levels thereafter, you boost four different attribute modifiers. If an attribute modifier is already +4 or higher, it takes two boosts to increase it by 1 (the first boost is a partial boost, the second completes it).',
  'skill increases':
      'At 3rd level and every 2 levels thereafter, you gain a skill increase. You can use this increase either to increase your proficiency rank to trained in one skill you\'re untrained in, or to increase your proficiency rank in one skill in which you\'re already trained to expert.\n\n'
          'At 7th level, you can use skill increases to increase your proficiency rank to master in a skill in which you\'re already an expert, and at 15th level, you can use them to increase your proficiency rank to legendary in a skill in which you\'re already a master.',
  'skill feats':
      'At 2nd level and every 2 levels thereafter, you gain a skill feat. Skill feats have the skill trait. You must be trained or better in the corresponding skill to select a skill feat.',
  'ancestry feats':
      'In addition to the ancestry feat you started with, you gain an ancestry feat at 5th level and every 4 levels thereafter. The list of ancestry feats available to you can be found in your ancestry\'s entry.',
};

/// Nome no VTT ≠ nome no Foundry (classe:nome → nome do documento).
const _aliases = {'mechanic:reflex expertise': 'Reflex Mastery'};

bool _cut(String t) => RegExp(r'(…|\.\.\.)\s*$').hasMatch(t);

void main(List<String> args) {
  final system = args.isEmpty ? 'pf2e' : args.first;
  final catalog = jsonDecode(File('games/$system/_classes.json').readAsStringSync()) as Map<String, dynamic>;
  // Documentos de habilidade de classe: {nome, traços, html}. O PF2e usa
  // `documentos` (pacote classfeatures); o SF2e, `documents` (class-features:).
  final docs = <({String name, List<String> traits, String? html})>[];
  for (final d in ((catalog['documentos'] as Map?) ?? const {}).values.whereType<Map>()) {
    if (d['pacote'] != 'classfeatures') continue;
    final sys = (d['dadosFoundry'] as Map)['system'] as Map;
    docs.add((name: '${d['nomeOriginal']}', traits: [for (final t in ((sys['traits'] as Map?)?['value'] as List?) ?? const []) '$t'], html: (sys['description'] as Map?)?['value'] as String?));
  }
  for (final e in ((catalog['documents'] as Map?) ?? const {}).entries) {
    if (!'${e.key}'.startsWith('class-features:')) continue;
    final sys = (e.value as Map)['system'] as Map;
    docs.add((name: '${(e.value as Map)['name']}', traits: [for (final t in ((sys['traits'] as Map?)?['value'] as List?) ?? const []) '$t'], html: (sys['description'] as Map?)?['value'] as String?));
  }
  // nome → documentos (com e sem o sufixo "(Classe)").
  final byName = <String, List<({String name, List<String> traits, String? html})>>{};
  for (final d in docs) {
    byName.putIfAbsent(_key(d.name), () => []).add(d);
    final bare = d.name.replaceAll(RegExp(r'\s*\([^)]*\)$'), '');
    if (bare != d.name) byName.putIfAbsent(_key(bare), () => []).add(d);
  }
  // Reservas: "Bloodline: Elemental" → "Elemental"; seções <h2> de um
  // documento que junta várias habilidades (Solar Manifestations → Solar Flare).
  final byTail = <String, List<({String name, List<String> traits, String? html})>>{};
  for (final d in docs) {
    final i = d.name.indexOf(': ');
    if (i > 0) byTail.putIfAbsent(_key(d.name.substring(i + 2)), () => []).add(d);
    final parts = (d.html ?? '').split(RegExp(r'<h2>'));
    for (final p in parts.skip(1)) {
      final end = p.indexOf('</h2>');
      if (end < 0) continue;
      final title = p.substring(0, end).replaceAll(RegExp(r'<[^>]+>'), '');
      final body = p.substring(end + 5);
      byTail.putIfAbsent(_key(title), () => []).add((name: title, traits: d.traits, html: body));
    }
  }

  // Documento comum a várias classes (Weapon Specialization do SF2e): partes
  // separadas por <hr>, cada uma começando com as classes em negrito. Fica a
  // parte da classe, sem a lista.
  String? forClass(String? html, String className) {
    if (html == null || !html.contains('<hr')) return html;
    final lead = RegExp(r'^\s*<p>\s*<strong>([^<]*)</strong>\s*');
    for (final part in html.split(RegExp(r'<hr\s*/?>'))) {
      final m = lead.firstMatch(part);
      if (m == null) continue;
      final names = m.group(1)!.split(',').map((x) => x.trim().toLowerCase());
      if (names.contains(className.toLowerCase())) return part.replaceFirst(lead, '<p>');
    }
    return null; // documento comum sem a parte desta classe
  }

  String? full(String classId, String name, String className) {
    var list = byName[_key(_aliases['$classId:${_key(name)}'] ?? name)];
    // "Premonition's Reflexes" ↔ "Premonition Reflexes".
    list ??= byName[_key(name.replaceAll(RegExp(r"['’]s\b"), ''))];
    // "Light Armor Master" ↔ "Light Armor Mastery"; "Weapon Expertise" ↔ "Weapon Expert".
    list ??= byName[_key('${name}y')] ?? byName[_key(name.replaceAll(RegExp(r'ise$'), ''))];
    list ??= byTail[_key(name)];
    if (list == null || list.isEmpty) return null;
    // Primeiro os documentos com o traço da classe.
    final ordered = [...list.where((d) => d.traits.contains(classId)), ...list.where((d) => !d.traits.contains(classId))];
    for (final d in ordered) {
      final html = forClass(d.html, className);
      // Texto que só existe nos arquivos de idioma do Foundry: não serve.
      if (html == null || html.contains('@Localize[')) continue;
      // Tabela de magias por dia (vira uma coluna de números solta na ficha):
      // fica de fora com o título dela.
      final t = foundryHtmlToText(html
          .replaceAll(RegExp(r'(<h\d>[^<]*</h\d>\s*)?<table[\s\S]*?</table>'), '')
          // Fim de lista colado no parágrafo seguinte ("MassacreEpiphany Spells").
          .replaceAll('</ul>', '</ul><br>')
          .replaceAll('</ol>', '</ol><br>'));
      if (t.isNotEmpty) return t;
    }
    return null;
  }

  // Textos escritos à mão (documento do Foundry só com @Localize): classe:nome.
  final manual = (jsonDecode(File('tools/class_text/manual_en.json').readAsStringSync()) as Map).cast<String, String>();
  final file = File('games/$system/system.json');
  final sys = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  var fixed = 0;
  final still = <String>[];
  void restore(String classId, String className, Map<String, dynamic> f, {bool generic = true}) {
    final old = '${f['description'] ?? ''}';
    final name = '${f['name']}';
    final text = manual['$classId:${_key(name)}'] ?? (generic ? _generic[_key(name)] : null) ?? full(classId, name, className);
    // Texto do documento substitui o cortado, o mais curto, ou o que trazia a
    // lista de classes do documento comum ("Envoy, Operative... You've...").
    if (text != null && (_cut(old) || text.length >= old.trim().length || old.startsWith('$className ') || old.startsWith('$className, ') || old.contains('\n—\n'))) {
      if (text != old) fixed++;
      f['description'] = text;
    } else if (_cut(old)) {
      still.add('$classId: $name');
    }
  }

  for (final cls in (sys['classes'] as List).cast<Map<String, dynamic>>()) {
    final id = '${cls['id']}';
    final cname = '${cls['name']}';
    for (final f in ((cls['features'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      restore(id, cname, f);
    }
    for (final sc in ((cls['subclasses'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      if (sc['description'] != null) restore(id, cname, sc, generic: false);
      for (final f in ((sc['features'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
        restore(id, cname, f);
      }
    }
  }
  file.writeAsStringSync(jsonEncode(sys));
  stdout.writeln('textos completos: $fixed; ainda cortados: ${still.length} ${still.join(', ')}');
}
