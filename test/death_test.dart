import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

RulesEngine engineFor(String id) => RulesEngine(GameSystem.fromJson(
      jsonDecode(File('games/$id/system.json').readAsStringSync()) as Map<String, dynamic>,
      source: GameSource.bundled,
      origin: id,
    ));

void main() {
  test('5e: cair a 0 PV, testes contra a morte e cura', () {
    final e = engineFor('dnd5e');
    expect(e.usesDeathSaves, isTrue);
    final c = Character(id: 'a', name: 'A', owner: 'Ana');
    c.hp = e.maxHp(c);
    e.damage(c, c.hp);
    expect(c.hp, 0);
    expect(c.condition('unconscious'), isNotNull);
    expect(e.deathSave(c, 12), 'death.success');
    expect(e.deathSave(c, 1), 'death.nat1');
    expect(c.deathFailures, 2);
    e.damage(c, 1); // dano caído: mais uma falha
    expect(e.isDead(c), isTrue);
    e.heal(c, 5);
    expect(c.deathFailures, 0);
    expect(c.condition('unconscious'), isNull);
  });

  test('5e: 20 natural volta com 1 PV', () {
    final e = engineFor('dnd5e');
    final c = Character(id: 'a', name: 'A');
    c.hp = 1;
    e.damage(c, 1);
    expect(e.deathSave(c, 20), 'death.nat20');
    expect(c.hp, 1);
  });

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
