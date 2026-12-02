import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/translations.dart';

import 'game_data.dart';

void main() {
  test('original em inglês e tradução à parte', () {
    final raw = jsonDecode(File('games/sf2e/system.json').readAsStringSync()) as Map<String, dynamic>;
    // O original não tem mais textos {pt, en}: só inglês.
    expect(jsonEncode(raw).contains('"pt":'), isFalse);
    expect(raw.containsKey('spells'), isFalse); // ações ficam em _actions.json
    final sys = gameJson('sf2e', 'system.json');
    final cls = (sys['classes'] as List).cast<Map>().first;
    expect(cls['name'], isA<Map>());
    expect(translatedText(cls['name']), isNotEmpty);
    expect(originalText(cls['name']), isNotEmpty);
    expect((sys['spells'] as List).length, greaterThan(100));
  });

  test('sem tradução (original) os textos ficam simples', () {
    final sys = gameJson('sf2e', 'system.json', lang: null);
    expect((sys['classes'] as List).cast<Map>().first['name'], isA<String>());
  });

  test('itens, criaturas e talentos traduzidos', () {
    final feats = gameJson('sf2e', '_feats.json');
    expect(translatedText((feats['feats'] as List).cast<Map>().first['name']), 'Intelecto adaptável');
    final items = gameJson('sf2e', '_items.json');
    expect((items['items'] as List).cast<Map>().where((i) => i['name'] is Map).length, greaterThan(500));
  });
}
