import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

RulesEngine engineFor(String id) => RulesEngine(GameSystem.fromJson(
      gameJson(id, 'system.json'),
      source: GameSource.bundled,
      origin: id,
    ));

void main() {
  test('todas as classes Paizo trazem proficiências', () {
    for (final id in ['pf2e', 'sf2e']) {
      for (final c in engineFor(id).classes) {
        expect(c['armorProficiencies'], isA<List>(), reason: '$id ${c['id']}');
        expect(c['weaponProficiencies'], isA<List>(), reason: '$id ${c['id']}');
      }
    }
  });

  test('filtro da loja: mago não usa espada longa nem armadura pesada', () {
    final e = engineFor('pf2e');
    final wizard = e.classById('wizard');
    final fighter = e.classById('fighter');
    final sword = {'kind': 'weapon', 'baseId': 'longsword'};
    final plate = {'kind': 'armor', 'baseId': 'full_plate'};
    expect(e.classCanUse(wizard, sword), isFalse);
    expect(e.classCanUse(fighter, sword), isTrue);
    expect(e.classCanUse(wizard, {'kind': 'gear'}), isTrue);
    expect(e.classCanUse(wizard, {'kind': 'shield'}), isTrue);
    if (e.armorItems.any((a) => a['id'] == 'full_plate')) {
      expect(e.classCanUse(wizard, plate), isFalse);
      expect(e.classCanUse(fighter, plate), isTrue);
    }
  });

  test('criação PF2e: guerreiro fica especialista em armas marciais', () {
    final e = engineFor('pf2e');
    final c = e.createCharacter(name: 'A', classId: 'fighter');
    e.applyClassProficiencyRanks(c);
    expect(c.inputs['martialRank'], 2);
    expect(c.inputs['advancedRank'], 1);
    final w = e.createCharacter(name: 'B', classId: 'barbarian');
    e.applyClassProficiencyRanks(w);
    expect(w.inputs['martialRank'], 1);
  });

  test('CA atual existe nos três sistemas', () {
    for (final id in ['dnd5e', 'pf2e', 'sf2e']) {
      final e = engineFor(id);
      final c = e.createCharacter(name: 'A', classId: e.classes.first['id'] as String);
      expect(e.currentAc(c), greaterThanOrEqualTo(10), reason: id);
    }
  });
}
