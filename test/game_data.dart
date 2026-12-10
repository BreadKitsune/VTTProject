import 'dart:convert';
import 'dart:io';

import 'package:hub_augusto_vtt/games/ancestry_data.dart';
import 'package:hub_augusto_vtt/games/catalog_translation.dart';
import 'package:hub_augusto_vtt/games/foundry_catalog.dart';
import 'package:hub_augusto_vtt/games/translations.dart';

/// Lê um arquivo de jogo como o app faz: regras + ações juntas e a tradução
/// em português aplicada (nomes viram {en, tr}).
Map<String, dynamic> gameJson(String id, String file, {String? lang = 'pt'}) {
  final data = jsonDecode(File('games/$id/$file').readAsStringSync()) as Map<String, dynamic>;
  final sections = <String>[];
  if (file == 'system.json') {
    final actions = File('games/$id/_actions.json');
    if (actions.existsSync()) {
      final a = jsonDecode(actions.readAsStringSync()) as Map<String, dynamic>..remove('id');
      data.addAll(a);
    }
    final dir = Directory('games/$id/ancestries');
    if (dir.existsSync()) {
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      mergeAncestryFiles(data, [for (final f in files) jsonDecode(f.readAsStringSync()) as Map<String, dynamic>]);
    }
    applyFoundryCatalogs(data, [
      for (final n in foundryCatalogFiles)
        if (File('games/$id/$n').existsSync()) jsonDecode(File('games/$id/$n').readAsStringSync()) as Map<String, dynamic>,
    ]);
    sections.addAll(['system', 'actions']);
  } else {
    sections.add({'_bestiary.json': 'bestiary', '_items.json': 'items', '_feats.json': 'feats'}[file] ?? file);
  }
  final tf = File('games/$id/translations/$lang.json');
  final imf = File('games/$id/translations/imported/$lang.json');
  if (lang != null && (tf.existsSync() || imf.existsSync())) {
    var t = tf.existsSync() ? jsonDecode(tf.readAsStringSync()) as Map<String, dynamic> : <String, dynamic>{};
    if (imf.existsSync()) t = GameTranslations.mergeLayers(t, jsonDecode(imf.readAsStringSync()) as Map<String, dynamic>);
    for (final s in sections) {
      final table = t[s];
      if (table is Map) GameTranslations.apply(data, Map<String, dynamic>.from(table));
      final feats = t['feats'];
      if (s == 'system' && feats is Map && data['catalogFeats'] is List) {
        GameTranslations.apply({'feats': data['catalogFeats']}, Map<String, dynamic>.from(feats));
      }
    }
  }
  final cf = File('games/$id/translations/catalog/$lang.json');
  if (lang != null && file == 'system.json' && cf.existsSync()) {
    final segs = ((jsonDecode(cf.readAsStringSync()) as Map)['segments'] as Map).cast<String, String>();
    CatalogTranslation.apply(data, segs);
  }
  return data;
}
