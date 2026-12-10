// Exporta as seções dos catálogos já adaptadas (inglês), para o inventário
// de tradução: `dart run tools/catalog/dump_display.dart games/pf2e saida.json`.
import 'dart:convert';
import 'dart:io';

import 'package:hub_augusto_vtt/games/ancestry_data.dart';
import 'package:hub_augusto_vtt/games/foundry_catalog.dart';

void main(List<String> args) {
  final dir = args.isEmpty ? 'games/pf2e' : args[0];
  final out = args.length > 1 ? args[1] : 'catalog_display.json';
  final system = jsonDecode(File('$dir/system.json').readAsStringSync()) as Map<String, dynamic>;
  final anc = Directory('$dir/ancestries');
  if (anc.existsSync()) {
    final files = anc.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()..sort((a, b) => a.path.compareTo(b.path));
    mergeAncestryFiles(system, [for (final f in files) jsonDecode(f.readAsStringSync()) as Map<String, dynamic>]);
  }
  applyFoundryCatalogs(system, [
    for (final n in foundryCatalogFiles)
      if (File('$dir/$n').existsSync()) jsonDecode(File('$dir/$n').readAsStringSync()) as Map<String, dynamic>,
  ]);
  File(out).writeAsStringSync(jsonEncode({for (final k in ['ancestries', 'backgrounds', 'classes', 'catalogFeats', 'deities']) k: system[k]}));
}
