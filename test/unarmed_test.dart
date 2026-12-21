import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/bestiary.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

RulesEngine _engine(String id) =>
    RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));

void main() {
  test('ataque desarmado padrão é o punho corpo a corpo (nunca o lançador de discos)', () {
    for (final id in ['pf2e', 'sf2e']) {
      final e = _engine(id);
      expect(e.fistBase?['id'], 'fist', reason: id);
      expect(e.fistBase?['ranged'], isNot(true), reason: id);
    }
    final sf = _engine('sf2e');
    final c = sf.createCharacter(name: 'Tora', classId: 'soldier');
    final naturals = sf.unarmedAttacks(c) ?? [?sf.fistBase];
    expect(naturals.map((w) => w['id']), isNot(contains('disc_thrower')));
    expect(naturals.first['ranged'], isNot(true));
  });

  test('criatura sem golpe corpo a corpo ganha o punho; com golpe próprio, não', () {
    final swarm = {'name': 'Enxame', 'level': 1, 'attrs': {'str': -2, 'dex': 3}, 'strikes': []};
    final fist = creatureStrikes(swarm, unarmedName: 'Desarmado');
    expect(fist.single['name'], 'Desarmado');
    expect(fist.single['kind'], 'melee');
    expect(fist.single['bonus'], 1 + 2 + 3); // nível + treinado + DES
    expect(fist.single['damage'], '1d4-2 bludgeoning');

    final turret = {
      'level': 2,
      'attrs': {'str': 1},
      'strikes': [
        {'name': 'laser', 'kind': 'ranged', 'bonus': 9, 'damage': '1d6 fire'},
      ],
    };
    final both = creatureStrikes(turret);
    expect(both.map((s) => s['kind']), ['ranged', 'melee']);
    expect(both.last['damage'], '1d4+1 bludgeoning');

    final dragon = {
      'strikes': [
        {'name': 'jaws', 'kind': 'melee', 'bonus': 12, 'damage': '2d8+4 piercing'},
      ],
    };
    expect(creatureStrikes(dragon).single['name'], 'jaws');
  });
}
