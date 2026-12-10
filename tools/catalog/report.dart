// Relatório dos catálogos SF2e: `dart run tools/catalog/report.dart [pasta]`.
import 'dart:convert';
import 'dart:io';

import 'package:hub_augusto_vtt/games/foundry_catalog.dart';

void main(List<String> args) {
  final dir = args.isEmpty ? 'games/sf2e' : args.first;
  final sw = Stopwatch()..start();
  final system = jsonDecode(File('$dir/system.json').readAsStringSync()) as Map<String, dynamic>;
  final files = [
    for (final n in foundryCatalogFiles)
      if (File('$dir/$n').existsSync()) jsonDecode(File('$dir/$n').readAsStringSync()) as Map<String, dynamic>,
  ];
  final read = sw.elapsedMilliseconds;
  final report = applyFoundryCatalogs(system, files)!;
  final adapt = sw.elapsedMilliseconds - read;
  final enc = jsonEncode(system);
  stdout.writeln(const JsonEncoder.withIndent(' ').convert({
    ...report.toJson(),
    'unresolvedRefs': report.unresolvedRefs.length,
    'unresolvedSample': report.unresolvedRefs.take(15).toList(),
    'timingMs': {'readDecode': read, 'adapt': adapt},
    'systemBytes': enc.length,
    'sections': {for (final k in ['ancestries', 'backgrounds', 'classes', 'catalogFeats']) k: jsonEncode(system[k]).length},
  }));
}
