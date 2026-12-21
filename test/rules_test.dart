import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/formula.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';

GameSystem loadSystem(String id) => GameSystem.fromJson(
      gameJson(id, 'system.json'),
      source: GameSource.bundled,
      origin: id,
    );

Map<String, dynamic> byId(List<Map<String, dynamic>> list, String id) =>
    list.firstWhere((e) => e['id'] == id);

void main() {
  group('Formula', () {
    test('aritmética, funções e variáveis', () {
      expect(Formula.eval('floor((score - 10) / 2)', {'score': 15}), 2);
      expect(Formula.eval('floor((score - 10) / 2)', {'score': 9}), -1);
      expect(Formula.eval('10 + min(mod.dex, dexCap)', {'mod.dex': 4, 'dexCap': 2}), 12);
      expect(Formula.eval('max(1, 5, 3) * -2', {}), -10);
    });

    test('erros claros', () {
      expect(() => Formula.eval('2 +', {}), throwsA(isA<FormulaException>()));
      expect(() => Formula.eval('x + 1', {}), throwsA(isA<FormulaException>()));
      expect(() => Formula.eval('pow(2)', {}), throwsA(isA<FormulaException>()));
    });
  });

  group('Pathfinder 2e', () {
    final sys = loadSystem('pf2e');
    final e = RulesEngine(sys);

    Character fighter() {
      final c = e.createCharacter(name: 'Valeros', classId: 'fighter', ancestryId: 'human');
      c.scores.addAll({'str': 4, 'dex': 2, 'con': 2, 'wis': 1});
      c.saveRanks['perception'] = 2; // especialista
      c.hp = e.maxHp(c);
      return c;
    }

    test('PV, proficiência com nível e CA', () {
      final c = fighter();
      expect(e.maxHp(c), 20); // 8 + (10 + 2)
      c.skillRanks['athletics'] = 1;
      expect(e.skill(c, byId(sys.skills, 'athletics')).total, 7); // 4 + 2 + nível 1
      expect(e.derived(c)['ac'], 15); // 10 + 2 + treinado (3)
      expect(e.derived(c)['initiative'], 6); // SAB 1 + especialista (4 + 1)
      c.level = 3;
      expect(e.maxHp(c), 44);
    });

    test('Amedrontado e Enjoado não se somam (penalidade de status)', () {
      final c = fighter();
      c.skillRanks['athletics'] = 1;
      e.addCondition(c, 'frightened', value: 2);
      e.addCondition(c, 'sickened', value: 1);
      expect(e.skill(c, byId(sys.skills, 'athletics')).total, 5); // 7 − 2
      final ac = byId(e.derivedDefs, 'ac');
      expect(e.derivedLine(c, ac, e.derived(c)).total, 13);
    });

    test('Desprevenido (circunstância) soma com Amedrontado (status) na CA', () {
      final c = fighter();
      e.addCondition(c, 'frightened', value: 1);
      e.addCondition(c, 'off_guard');
      final ac = byId(e.derivedDefs, 'ac');
      expect(e.derivedLine(c, ac, e.derived(c)).total, 12); // 15 − 1 − 2
    });

    test('Desajeitado só afeta o que usa Destreza', () {
      final c = fighter();
      e.addCondition(c, 'clumsy', value: 2);
      expect(e.save(c, byId(e.saves, 'reflex')).affectedByCondition, isTrue);
      expect(e.save(c, byId(e.saves, 'will')).affectedByCondition, isFalse);
    });

    test('armadura PF2e: limite de DES, item e penalidades pela FOR', () {
      final c = fighter()..ancestryId = 'human';
      c.scores['dex'] = 3;
      c.skillRanks['acrobatics'] = 1;
      c.skillRanks['thievery'] = 1;
      c.armorId = 'full_plate'; // +6, DES 0, teste −3, −3 m, FOR +4
      expect(e.derived(c)['ac'], 19); // 10 + 0 + 3 + 6
      expect(e.lacksStrengthFor(c), isFalse); // guerreiro com FOR +4 atinge o requisito
      c.scores['str'] = 3;
      expect(e.lacksStrengthFor(c), isTrue);
      expect(e.derived(c)['speed'], closeTo(4.5, 0.01)); // 7,5 − 3
      expect(e.skill(c, byId(sys.skills, 'thievery')).total, 3); // 3 + 3 − 3
      expect(e.skill(c, byId(sys.skills, 'acrobatics')).total, 3);
      c.scores['str'] = 4;
      expect(e.derived(c)['speed'], closeTo(6, 0.01)); // penalidade reduzida em 1,5 m
      expect(e.skill(c, byId(sys.skills, 'thievery')).total, 6);
    });

    test('flexível poupa Acrobatismo; barulhenta pune Furtividade', () {
      final c = fighter()..scores['str'] = 0;
      c.scores['dex'] = 2;
      for (final s in ['acrobatics', 'stealth', 'thievery']) {
        c.skillRanks[s] = 1;
      }
      c.armorId = 'chain_shirt'; // teste −1, FOR +1, flexível e barulhenta
      expect(e.skill(c, byId(sys.skills, 'acrobatics')).total, 5); // sem penalidade
      expect(e.skill(c, byId(sys.skills, 'thievery')).total, 4);
      c.scores['str'] = 1;
      expect(e.skill(c, byId(sys.skills, 'thievery')).total, 5);
      expect(e.skill(c, byId(sys.skills, 'stealth')).total, 4); // barulhenta
      expect(e.derived(c)['ac'], 17); // 10 + 2 + 3 + 2
      c.shield = true;
      expect(e.derived(c)['ac'], 19);
    });

    test('XP zera a cada nível (1000 por nível)', () {
      final c = fighter()..xp = 1150;
      e.levelUp(c, TableMode.exploration);
      expect(c.level, 2);
      expect(c.xp, 150);
    });
  });

  test('SF2e: soldado vesk', () {
    final e = RulesEngine(loadSystem('sf2e'));
    final c = e.createCharacter(name: 'Krol', classId: 'soldier', ancestryId: 'vesk');
    c.scores['con'] = 3;
    expect(e.maxHp(c), 23); // 10 + (10 + 3)
    expect(e.derived(c)['speed'], 6);
  });

  test('PF2e: runas, ataques múltiplos e ágil', () {
    final e = RulesEngine(loadSystem('pf2e'));
    final c = e.createCharacter(name: 'V', classId: 'fighter');
    c.scores['str'] = 4;
    expect(c.inputs['martialRank'], 2); // guerreiro especialista
    c.inventory.addAll([
      {'id': 'ls', 'kind': 'weapon', 'baseId': 'longsword', 'potency': 1, 'striking': 1, 'level': 4},
      {'id': 'dg', 'kind': 'weapon', 'baseId': 'dagger'},
      {'id': 'bow', 'kind': 'weapon', 'baseId': 'longbow'},
    ]);
    final a = e.attack(c, c.item('ls')!);
    expect(a.line.total, 10); // 4 + especialista (4 + 1) + 1
    expect(a.damage, '2d8+4');
    expect(e.attack(c, c.item('ls')!, strike: 1).line.total, 5);
    expect(e.attack(c, c.item('dg')!, strike: 2).line.total, 1); // 4 + 5 − 8 (ágil)
    expect(e.attack(c, c.item('bow')!).damage, '1d8'); // arco sem FOR no dano
  });

  test('PF2e: espaços por círculo e magias por tradição', () {
    final e = RulesEngine(loadSystem('pf2e'));
    final w = e.createCharacter(name: 'Ezren', classId: 'wizard')..level = 3;
    expect(e.spellSlots(w), [3, 2]);
    final s = e.createCharacter(name: 'Seoni', classId: 'sorcerer')..level = 4;
    expect(e.spellSlots(s), [4, 4]);
    expect(e.spellsAvailable(w).every((sp) => (sp['traditions'] as List).contains('arcane')), isTrue);
    expect(e.classById('sorcerer')!['subclasses'], isNotEmpty);
  });

  test('PF2e/SF2e: aumentos de atributo da criação', () {
    final e = RulesEngine(loadSystem('pf2e'));
    final mods = e.boostedModifiers(
      ancestryId: 'elf', // DES e INT fixos, livre, falha em CON
      ancestryFree: ['wis'],
      background: ['dex', 'str'],
      classKey: 'int',
      free: ['dex', 'int', 'con', 'cha'],
    );
    expect(mods, {'str': 1, 'dex': 3, 'con': 0, 'int': 3, 'wis': 1, 'cha': 1});
    expect(e.keyAttributes('fighter'), unorderedEquals(['str', 'dex']));
    final sf = RulesEngine(loadSystem('sf2e'));
    expect(sf.keyAttributes('witchwarper'), unorderedEquals(['int', 'cha']));
    expect(sf.boostedModifiers(ancestryId: 'vesk')['wis'], -1);
  });

  test('inventário: equipar, bônus de CA, carga e investidos', () {
    final e = RulesEngine(loadSystem('pf2e'));
    final c = e.createCharacter(name: 'Inv', classId: 'fighter');
    c.scores['str'] = 2;
    expect(e.equipmentSlots.map((s) => s['id']), containsAll(['head', 'cloak', 'hands', 'feet', 'armor']));
    c.inventory.addAll([
      {'id': 'r', 'name': 'Anel', 'qty': 1, 'acBonus': 1, 'weight': 0},
      {'id': 'b', 'name': 'Botas', 'qty': 1, 'weight': 1, 'invested': true},
      {'id': 'c', 'name': 'Corda', 'qty': 3, 'weight': 1},
    ]);
    final before = e.derived(c)['ac']!;
    e.equip(c, 'ring1', 'r');
    expect(e.derived(c)['ac'], before + 1);
    e.equip(c, 'ring2', 'r'); // mudar de espaço não duplica
    expect(c.equipped.keys, ['ring2']);
    expect(e.carriedLoad(c), 4);
    expect(e.capacity(c), (7, 12)); // 5 + FOR, 10 + FOR
    expect(e.investedCount(c), 1);
    e.removeItem(c, 'r');
    expect(c.equipped, isEmpty);
    final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(back.inventory.length, 2);
  });

  test('Character salva e carrega', () {
    final e = RulesEngine(loadSystem('pf2e'));
    final c = e.createCharacter(name: 'X', classId: 'wizard');
    e.addCondition(c, 'frightened', value: 2);
    final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(back.condition('frightened')!.value, 2);
    expect(back.saveRanks, c.saveRanks);
    expect(back.hp, c.hp);
  });
}
