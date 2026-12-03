import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/app_version.dart';

/// A versão no código tem que bater com a do pubspec: se não bater, o app
/// atualiza e continua dizendo que é a versão antiga (e pede para atualizar
/// de novo, sem fim).
void main() {
  test('appVersion bate com o pubspec', () {
    final yaml = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(r'^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)', multiLine: true).firstMatch(yaml)!;
    final build = int.parse(m[4]!);
    final z = build % 10;
    expect('${m[1]}.${m[2]}.${m[3]}.$z', appVersion);
    expect(build ~/ 10, int.parse('${m[1]}${m[2]}${m[3]}'));
  });

  test('comparação de versões', () {
    expect(compareVersions('1.5.1.0', '1.5.0.0'), 1);
    expect(compareVersions('v1.5.0.0', '1.5.0.0'), 0);
  });
}
