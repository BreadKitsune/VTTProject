import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/catalog_translation.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

/// Ações concedidas por classes, talentos, antecedentes e ancestralidades
/// (José, 31/12: Drenar Item Vinculado do mago em inglês). Elas são montadas
/// fora da tradução do sistema, então toda linha precisa estar na memória.
void main() {
  for (final id in ['pf2e', 'sf2e']) {
    test('$id: toda ação concedida tem tradução', () {
      final mem = CatalogTranslation.memoryFrom(File('games/$id/translations/catalog/pt.json').readAsStringSync())!;
      final miss = <String>{};
      void walk(Object? n) {
        if (n is Map) {
          if (n['type'] == 'action' && n.containsKey('name')) {
            for (final k in ['name', 'text', 'summary']) {
              if (n[k] case final String v) {
                miss.addAll(v.split('\n').where(CatalogTranslation.eligible).map((l) => l.trim()).where((t) => mem[CatalogTranslation.hashOf(t)] == null));
              }
            }
          }
          n.values.forEach(walk);
        } else if (n is List) {
          n.forEach(walk);
        }
      }

      walk(jsonDecode(jsonEncode(gameJson(id, 'system.json'))));
      expect(miss, isEmpty);
    });
  }

  test('mago: Drenar Item Vinculado sai em português na hotbar', () {
    GameTranslations.language = 'pt';
    addTearDown(() => GameTranslations.language = null);
    CatalogTranslation.seed('pf2e', 'pt', null, CatalogTranslation.memoryFrom(File('games/pf2e/translations/catalog/pt.json').readAsStringSync()));
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final w = e.createCharacter(name: 'W', classId: 'wizard')..ancestryId = 'human';
    final drain = e.actionsOf(w).map((g) => g.ability).firstWhere((a) => '${a['id']}'.contains('drain_bonded'));
    expect(translatedText(drain['name']), 'Drenar Item Vinculado');
    expect(translatedText(drain['text']), contains('Requisitos Seu item vinculado está com você.'));
  });
}
