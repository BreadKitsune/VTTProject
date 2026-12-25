import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/catalog_translation.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';

import 'game_data.dart';

void main() {
  test('SF2e: todo antecedente tem nome e descrição traduzidos', () {
    final sys = GameSystem.fromJson(gameJson('sf2e', 'system.json', lang: null), source: GameSource.bundled, origin: 'sf2e');
    final memory = CatalogTranslation.memoryFrom(File('games/sf2e/translations/catalog/pt.json').readAsStringSync())!;
    final data = <String, dynamic>{'backgrounds': sys.listOf('backgrounds')};
    final r = CatalogTranslation.apply(data, memory);
    expect(r.missing, 0);
    final acolyte = (data['backgrounds'] as List).firstWhere((b) => b['id'] == 'acolyte_grave_world') as Map;
    expect((acolyte['name'] as Map)['tr'], 'Acólito (Mundo Sepulcral)');
    expect(((acolyte['text'] as Map)['tr'] as String), contains('Xenoguardiões'));
  });
}
