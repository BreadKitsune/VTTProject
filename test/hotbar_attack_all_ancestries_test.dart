import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';

/// Toda ficha recém-criada (qualquer ancestralidade) monta a hotbar e calcula
/// o bônus de todos os ataques sem quebrar (erro do José, 25/12: golpe do
/// compêndio sem arma base no sistema).
void main() {
  for (final id in ['pf2e', 'sf2e']) {
    test('$id: ataques da hotbar em todas as ancestralidades', () {
      final e = RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));
      final m = ActionManager(e);
      for (final a in e.ancestries) {
        final c = e.createCharacter(name: 'T', ancestryId: '${a['id']}', classId: e.classes.firstOrNull?['id'] as String?);
        for (final mode in TableMode.values) {
          for (final cap in m.forCharacter(c, HotbarContext(mode: mode)).where((x) => x.kind == 'attack')) {
            final w = Map<String, dynamic>.from(cap.data['weapon'] as Map);
            expect(() => e.attack(c, w), returnsNormally, reason: '${a['id']} ${cap.id}');
          }
        }
      }
    });
  }
}
