
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';

RulesEngine engineFor(String id) => RulesEngine(GameSystem.fromJson(
      gameJson(id, 'system.json'),
      source: GameSource.bundled,
      origin: id,
    ));

void main() {

  test('SF2e: Morrendo, Ferido e Condenado', () {
    final e = engineFor('sf2e');
    expect(e.usesDying, isTrue);
    final c = Character(id: 'b', name: 'B', owner: 'Bia');
    c.hp = 10;
    e.damage(c, 10);
    expect(e.conditionValue(c, 'dying'), 1);
    e.heal(c, 3);
    expect(e.conditionValue(c, 'dying'), 0);
    expect(e.conditionValue(c, 'wounded'), 1);
    e.damage(c, 3);
    expect(e.conditionValue(c, 'dying'), 2); // 1 + Ferido 1
    e.setConditionValue(c, 'doomed', 1);
    expect(e.dyingLimit(c), 3);
    expect(e.recoveryCheck(c, 2), 'death.dead'); // falha: Morrendo 3 = limite
  });
}
