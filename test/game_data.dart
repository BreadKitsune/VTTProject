import 'dart:convert';
import 'dart:io';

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
    sections.addAll(['system', 'actions']);
  } else {
    sections.add({'_bestiary.json': 'bestiary', '_items.json': 'items', '_feats.json': 'feats'}[file] ?? file);
  }
  final tf = File('games/$id/translations/$lang.json');
  if (lang != null && tf.existsSync()) {
    final t = jsonDecode(tf.readAsStringSync()) as Map<String, dynamic>;
    for (final s in sections) {
      final table = t[s];
      if (table is Map) GameTranslations.apply(data, Map<String, dynamic>.from(table));
    }
  }
  return data;
}
