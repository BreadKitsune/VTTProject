import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/combat.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

RulesEngine engineFor(String id) =>
    RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));

void main() {
  test('graus de sucesso: Paizo ±10 e natural 20/1; 5e crítico no 20', () {
    final p = CombatResolver(paizo: true);
    expect(p.degreeOf(25, 15, 10), Degree.criticalSuccess);
    expect(p.degreeOf(15, 15, 10), Degree.success);
    expect(p.degreeOf(14, 15, 10), Degree.failure);
    expect(p.degreeOf(5, 15, 3), Degree.criticalFailure);
    expect(p.degreeOf(14, 15, 20), Degree.success); // natural 20 sobe um grau
    expect(p.degreeOf(16, 15, 1), Degree.failure); // natural 1 desce um grau
    final d = CombatResolver(paizo: false);
    expect(d.degreeOf(3, 30, 20), Degree.criticalSuccess);
    expect(d.degreeOf(40, 10, 1), Degree.criticalFailure);
  });

  test('criatura: resistência, fraqueza e imunidade (Paizo e 5e)', () {
    final sf = CreatureCombatant('t1', {
      'name': 'Robô', 'hp': 20, 'ac': 15,
      'immunities': ['poison'], 'resistances': {'piercing': 3}, 'weaknesses': {'electricity': 2},
    });
    expect(sf.adjustDamage(10, 'piercing'), 7);
    expect(sf.adjustDamage(10, 'electricity'), 12);
    expect(sf.adjustDamage(10, 'poison'), 0);
    final dnd = CreatureCombatant('t2', {'name': 'Gato', 'hp': 10, 'ac': 9, 'resistances': {'piercing': true}, 'weaknesses': {'fire': true}}, paizo: false);
    expect(dnd.adjustDamage(9, 'piercing'), 4);
    expect(dnd.adjustDamage(5, 'fire'), 10);
    dnd.takeDamage(4);
    expect(dnd.hp, 6);
  });

  test('ataque de personagem em criatura e salvaguarda com dano', () {
    final e = engineFor('sf2e');
    final c = e.createCharacter(name: 'Tora', classId: 'soldier');
    c.hp = e.maxHp(c);
    final hero = CharacterCombatant(e, c);
    expect(hero.ac, greaterThan(9));
    final foe = CreatureCombatant('t1', {'name': 'Alvo', 'hp': 1000, 'ac': 5, 'saves': {'reflex': 0}});
    final r = CombatResolver(paizo: true);
    var hits = 0;
    for (var i = 0; i < 30; i++) {
      final a = r.attack(foe, bonus: 20, damage: '1d6+2', damageType: 'slashing');
      if (a.hit) hits++;
    }
    expect(hits, 30); // +20 contra CA 5 sempre acerta
    expect(foe.hp, lessThan(1000));
    final before = foe.hp;
    final s = r.save(foe, saveId: 'reflex', dc: 40, damage: '2d6');
    expect(s.degree.index, lessThanOrEqualTo(Degree.failure.index));
    expect(foe.hp, lessThan(before));
    // O personagem leva dano pela ficha (com as regras de caído).
    hero.takeDamage(hero.hp);
    expect(c.hp, 0);
    expect(e.conditionValue(c, 'dying'), greaterThan(0));
  });
}
