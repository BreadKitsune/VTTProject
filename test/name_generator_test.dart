import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/name_generator.dart';

void main() {
  final bundled = jsonDecode(File('assets/names/names.json').readAsStringSync()) as Map;

  test('lista do app traz homenagens e versão', () {
    final full = (bundled['full'] as List).cast<String>();
    for (final n in ['Jotaro Kujo', 'Dante', 'Leon S. Kennedy', 'Matthew Mercer', "Vex'ahlia"]) {
      expect(full, contains(n));
    }
    expect(bundled['version'], 2);
  });

  test('nomes novos entram na lista do usuário sem apagar os dele', () {
    final user = {
      'first': ['Zed'],
      'last': ['Mão-de-Ferro'],
    };
    final m = NameGenerator.mergeBundled(user, bundled)!;
    expect(m['first'], contains('Zed'));
    expect(m['first'], contains('Jotaro'));
    expect(m['last'], contains('Mão-de-Ferro'));
    expect((m['full'] as List), contains('Jill Valentine'));
    expect(m['version'], 2);
    // Já atualizada: nada muda (o que o usuário apagou não volta).
    expect(NameGenerator.mergeBundled(m, bundled), isNull);
  });
}
