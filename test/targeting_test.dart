import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/combat.dart';
import 'package:hub_augusto_vtt/combat/spell_info.dart';
import 'package:hub_augusto_vtt/combat/targeting.dart';

void main() {
  test('chance de acerto fica entre 5% e 95%', () {
    expect(attackChance(0, 30), 0.05); // só o 20 natural
    expect(attackChance(30, 5), 0.95); // o 1 natural sempre erra
    expect(attackChance(5, 15), closeTo(0.55, 1e-9)); // 10+ no d20
  });

  test('chance de falhar a salvaguarda', () {
    expect(saveFailChance(0, 11), closeTo(0.5, 1e-9));
    expect(saveFailChance(20, 5), 0.05);
  });

  test('SpellInfo lê área, salvaguarda e dano', () {
    final i = SpellInfo({
      'range': '150 feet',
      'area': {'type': 'sphere', 'feet': 20},
      'save': {'ability': 'dex', 'half': true},
      'damage': {'dice': '8d6', 'type': 'fire'},
    });
    expect(i.rangeFeet, 150);
    expect(i.hasArea, isTrue);
    expect(i.saveId, 'dex');
    expect(i.halfOnSave, isTrue);
    expect(i.damageDice, '8d6');
    expect(i.needsTarget, isTrue);
  });

  test('criatura 5e usa o atributo como salvaguarda', () {
    final c = CreatureCombatant('t', {'ac': 12, 'hp': 10, 'saves': {}, 'attrs': {'dex': 3}}, paizo: false);
    expect(c.saveBonus('dex'), 3);
    final r = CombatResolver(paizo: false).attack(c, bonus: -2, damage: '1d4', apply: false);
    expect(r.total, inInclusiveRange(-1, 18));
  });

  test('vantagem e desvantagem mudam a chance', () {
    expect(withRollMode(0.5, 1), closeTo(0.75, 1e-9));
    expect(withRollMode(0.5, -1), closeTo(0.25, 1e-9));
    expect(withRollMode(0.5, 0), 0.5);
  });

  test('desprevenido tira 2 da CA no Paizo', () {
    final c = CreatureCombatant('t', {'ac': 18, 'hp': 10, 'conditions': {'off_guard': 1}});
    expect(c.ac, 16);
    final r = CombatResolver(paizo: true).attack(c, bonus: 5, damage: '1d6', apply: false, rollMode: 1);
    expect(r.roll.groups.first.rolls.length, 2);
  });
}
