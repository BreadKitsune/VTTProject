// Gera games/_shared/games_manifest.json: tamanho e sha256 de cada arquivo
// de sistema que vai no app (as pastas games/ do pubspec.yaml). A abertura
// do app compara os arquivos com ele (lib/core/integrity.dart).
// Uso: dart run tool/make_games_manifest.dart   (antes de cada build)
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

const manifestPath = 'games/_shared/games_manifest.json';

/// Pastas de sistema declaradas no pubspec (sem recursão, como o Flutter).
List<String> gameAssetDirs(String pubspec) => [
      for (final l in LineSplitter.split(pubspec))
        if (RegExp(r'^\s+- games/').hasMatch(l)) l.trim().substring(2).trim(),
    ];

/// Mapa caminho → {size, sha256} dos arquivos que entram no app.
Map<String, Map<String, Object>> buildManifestFiles(String root) {
  final out = <String, Map<String, Object>>{};
  for (final d in gameAssetDirs(File('$root/pubspec.yaml').readAsStringSync())) {
    final dir = Directory('$root/$d');
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync().whereType<File>()) {
      final rel = '$d${f.uri.pathSegments.last}';
      if (rel == manifestPath) continue;
      final bytes = f.readAsBytesSync();
      out[rel] = {'size': bytes.length, 'sha256': sha256.convert(bytes).toString()};
    }
  }
  return Map.fromEntries(out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
}

void main() {
  final files = buildManifestFiles('.');
  File(manifestPath).writeAsStringSync(const JsonEncoder.withIndent(' ').convert({'files': files}));
  stdout.writeln('${files.length} arquivos em $manifestPath');
}
