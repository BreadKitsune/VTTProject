import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/catalog_translation.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';

import 'game_data.dart';

/// Linhas exibidas das classes (subclasses, especializações, características,
/// tabelas e efeitos manuais) que ficaram no inglês depois de todas as
/// camadas de tradução.
List<String> untranslatedClassLines(String id) {
  final sys = GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id);
  final out = <String>[];
  void walk(Object? n, bool display) {
    if (n is Map) {
      if (n.containsKey('en') && n.containsKey('tr')) return;
      n.forEach((k, v) {
        if (!CatalogTranslation.skipKeys.contains(k)) walk(v, display || CatalogTranslation.displayKeys.contains(k));
      });
    } else if (n is List) {
      for (final v in n) {
        walk(v, display);
      }
    } else if (n is String && display) {
      out.addAll(n.split('\n').where(CatalogTranslation.eligible).map((l) => l.trim()));
    }
  }

  walk(sys.listOf('classes'), false);
  return out;
}

void main() {
  for (final id in ['pf2e', 'sf2e']) {
    test('$id: textos das classes e subclasses todos traduzidos', () {
      expect(untranslatedClassLines(id), isEmpty);
    });
  }

  test('SF2e: especialização do operativo traduzida', () {
    final sys = GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e');
    final op = sys.listOf('classes').firstWhere((c) => c['id'] == 'operative') as Map;
    final axis = (op['choiceAxes'] as List).first as Map;
    expect((axis['label'] as Map)['tr'], isNotNull);
    final ghost = (axis['options'] as List).cast<Map>().firstWhere((o) => o['id'] == 'ghost');
    expect('${(ghost['summary'] as Map)['tr']}', contains('sem ser descoberto'));
  });
}
