import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/formula.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';
import 'package:hub_augusto_vtt/games/translations.dart';

GameSystem loadSystem(String id) => GameSystem.fromJson(
      gameJson('$id', 'system.json') as Map<String, dynamic>,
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

  group('D&D 5e', () {
    final sys = loadSystem('dnd5e');
    final e = RulesEngine(sys);

    Character fighter() {
      final c = e.createCharacter(name: 'Tora', classId: 'fighter', ancestryId: 'dwarf');
      c.scores.addAll({'str': 16, 'dex': 14, 'con': 14, 'wis': 12});
      c.hp = e.maxHp(c);
      return c;
    }

    test('modificadores, PV, CA e deslocamento', () {
      final c = fighter();
      expect(e.modifier(c, 'str'), 3);
      expect(e.modifier(c, 'wis'), 1);
      expect(e.maxHp(c), 12); // d10 + CON 2
      final d = e.derived(c);
      expect(d['ac'], 12); // 10 + DES 2
      expect(d['speed'], 7.5); // anão
      expect(d['initiative'], 2);
    });

    test('salvaguardas da classe e perícias com especialização', () {
      final c = fighter();
      expect(e.save(c, byId(e.saves, 'str')).total, 5); // 3 + prof 2
      expect(e.save(c, byId(e.saves, 'dex')).total, 2);
      c.skillRanks['athletics'] = 2;
      expect(e.skill(c, byId(sys.skills, 'athletics')).total, 7); // 3 + 2×2
      c.skillRanks['perception'] = 1;
      expect(e.derived(c)['passive_perception'], 13);
    });

    test('envenenado dá desvantagem em perícias, não em salvaguardas', () {
      final c = fighter();
      e.addCondition(c, 'poisoned');
      final athletics = e.skill(c, byId(sys.skills, 'athletics'));
      expect(athletics.mode, RollMode.disadvantage);
      expect(athletics.rollExpression('1d20'), '2d20kl1+3');
      expect(e.save(c, byId(e.saves, 'str')).mode, RollMode.normal);
    });

    test('Reverberação acumula −1 por acúmulo em FOR/DES/CON, até 5', () {
      final c = fighter();
      e.addCondition(c, 'reverberation', value: 3);
      expect(e.save(c, byId(e.saves, 'str')).total, 2); // 5 − 3
      expect(e.save(c, byId(e.saves, 'wis')).total, 1); // não afetada
      e.addCondition(c, 'reverberation', value: 9);
      expect(c.condition('reverberation')!.value, 5);
    });

    test('Exaustão por nível e paralisia com falha automática', () {
      final c = fighter();
      e.setConditionValue(c, 'exhaustion', 1);
      expect(e.skill(c, byId(sys.skills, 'athletics')).mode, RollMode.disadvantage);
      expect(e.save(c, byId(e.saves, 'con')).mode, RollMode.normal);
      e.setConditionValue(c, 'exhaustion', 3);
      expect(e.save(c, byId(e.saves, 'con')).mode, RollMode.disadvantage);
      e.addCondition(c, 'paralyzed');
      expect(e.save(c, byId(e.saves, 'dex')).autoFail, 'paralyzed');
      expect(e.save(c, byId(e.saves, 'wis')).autoFail, isNull);
    });

    test('Molhado apaga Queimando', () {
      final c = fighter();
      e.addCondition(c, 'burning');
      e.addCondition(c, 'wet');
      expect(c.condition('burning'), isNull);
    });

    test('level up por XP sobe PV e é bloqueado em combate', () {
      final c = fighter();
      c.xp = 300;
      expect(e.levelUpAvailable(c), isTrue);
      expect(() => e.levelUp(c, TableMode.combat), throwsStateError);
      expect(() => e.levelUp(c, TableMode.turns), throwsStateError);
      final r = e.levelUp(c, TableMode.exploration);
      expect(r.newLevel, 2);
      expect(r.hpGained, 8); // média d10 (6) + CON 2
      expect(c.hp, 20);
      expect(e.levelUpAvailable(c), isFalse);
      c.xp = 2700;
      e.levelUp(c, TableMode.exploration);
      final r4 = (c..xp = 6500, e.levelUp(c, TableMode.exploration)).$2;
      expect(r4.newLevel, 4);
      expect(r4.features, isNotEmpty); // aumento de atributo
    });

    test('level up por marco', () {
      final c = fighter();
      c.pendingMilestones = 1;
      expect(e.levelUpAvailable(c), isTrue);
      e.levelUp(c, TableMode.exploration);
      expect(c.level, 2);
      expect(c.pendingMilestones, 0);
    });

    test('armaduras: leve, média (DES máx. 2), pesada e escudo', () {
      final c = fighter()..scores['dex'] = 18; // DES +4
      expect(e.derived(c)['ac'], 14); // sem armadura: 10 + 4
      c.armorId = 'studded_leather';
      expect(e.derived(c)['ac'], 16); // 12 + 4
      c.armorId = 'half_plate';
      expect(e.derived(c)['ac'], 17); // 15 + 2 (máx.)
      c.armorId = 'plate';
      c.scores['str'] = 15;
      expect(e.derived(c)['ac'], 18); // pesada ignora DES
      c.shield = true;
      expect(e.derived(c)['ac'], 20);
    });

    test('pesada sem FOR reduz deslocamento; furtividade com desvantagem', () {
      final c = fighter()..ancestryId = 'human';
      c.armorId = 'plate';
      c.scores['str'] = 13;
      expect(e.lacksStrengthFor(c), isTrue);
      expect(e.derived(c)['speed'], 6); // 9 − 3
      final stealth = e.skill(c, byId(sys.skills, 'stealth'));
      expect(stealth.mode, RollMode.disadvantage);
      expect(e.skill(c, byId(sys.skills, 'acrobatics')).mode, RollMode.normal);
    });

    test('armadura sem proficiência dá desvantagem em FOR/DES', () {
      final c = e.createCharacter(name: 'Mago', classId: 'wizard');
      c.armorId = 'chain_shirt';
      expect(e.save(c, byId(e.saves, 'dex')).mode, RollMode.disadvantage);
      expect(e.save(c, byId(e.saves, 'int')).mode, RollMode.normal);
      c.armorId = null;
      expect(e.save(c, byId(e.saves, 'dex')).mode, RollMode.normal);
    });

    test('Defesa sem Armadura de bárbaro e monge', () {
      final b = e.createCharacter(name: 'B', classId: 'barbarian');
      b.scores.addAll({'dex': 14, 'con': 16});
      expect(e.derived(b)['ac'], 15); // 10 + 2 + 3
      b.shield = true;
      expect(e.derived(b)['ac'], 17); // bárbaro pode usar escudo
      b.armorId = 'hide';
      expect(e.derived(b)['ac'], 16); // 12 + 2 + escudo; Defesa sem Armadura não vale
      final m = e.createCharacter(name: 'M', classId: 'monk');
      m.scores.addAll({'dex': 16, 'wis': 14});
      expect(e.derived(m)['ac'], 15); // 10 + 3 + 2
      m.shield = true;
      expect(e.derived(m)['ac'], 15); // monge com escudo perde a defesa: 10 + 3 + 2 (escudo)
    });

    test('compra de pontos estilo BG3', () {
      expect(e.pointBuyCost({'str': 15, 'dex': 15, 'con': 15, 'int': 8, 'wis': 8, 'cha': 8}), 27);
      expect(e.pointBuyCost({'str': 14, 'dex': 14, 'con': 13, 'int': 12, 'wis': 10, 'cha': 8}), 25);
      expect(e.pointBuyCost({'str': 16, 'dex': 8, 'con': 8, 'int': 8, 'wis': 8, 'cha': 8}), isNull);
      expect(e.generationMethods, containsAll(['pointBuy', 'random', 'standardArray', 'manual']));
      expect(e.standardArray, [15, 14, 13, 12, 10, 8]);
    });

    test('proficiência sobe no nível 5', () {
      final c = fighter()..level = 5;
      expect(e.profBonus(c), 3);
      expect(e.save(c, byId(e.saves, 'str')).total, 6);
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

  test('5e: ataques com arma +1, acuidade, proficiência e efeitos ao acertar', () {
    final e = RulesEngine(loadSystem('dnd5e'));
    final c = e.createCharacter(name: 'G', classId: 'fighter');
    c.scores.addAll({'str': 16, 'dex': 18});
    c.inventory.addAll([
      {'id': 'ls', 'name': 'Espada +1', 'kind': 'weapon', 'baseId': 'longsword', 'enhancement': 1,
        'extraDamage': [{'dice': '1d6', 'type': 'fire'}],
        'onHit': [{'condition': 'burning', 'value': 1}]},
      {'id': 'rp', 'name': 'Rapieira', 'kind': 'weapon', 'baseId': 'rapier'},
      {'id': 'pl', 'name': 'Placas +2', 'kind': 'armor', 'baseId': 'plate', 'enhancement': 2},
    ]);
    e.equip(c, 'mainHand', 'ls');
    expect(e.equippedWeapons(c).single['id'], 'ls');
    final a = e.attack(c, c.item('ls')!);
    expect(a.line.total, 6); // FOR 3 + prof 2 + 1
    // Versátil com a outra mão livre: dano de duas mãos (1d10).
    expect(a.damage, '1d10+4+1d6');
    expect(a.onHit.single['condition'], 'burning');
    // Com outra arma na mão secundária, volta ao dano de uma mão.
    e.equip(c, 'offHand', 'rp');
    expect(e.attack(c, c.item('ls')!).damage, '1d8+4+1d6');
    e.equip(c, 'offHand', null);
    expect(e.attack(c, c.item('rp')!).line.total, 6); // DES 4 + prof 2 (acuidade)
    final wiz = e.createCharacter(name: 'W', classId: 'wizard');
    wiz.inventory.add({'id': 'ls', 'kind': 'weapon', 'baseId': 'longsword'});
    expect(e.attack(wiz, wiz.item('ls')!).line.total, 0); // sem proficiência
    // Armadura mágica do inventário no espaço de armadura.
    c.scores['str'] = 15;
    e.equip(c, 'armor', 'pl');
    expect(e.derived(c)['ac'], 20); // 18 + 2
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

  test('5e: multiclasse, PV por classe, habilidades e espaços de magia', () {
    final e = RulesEngine(loadSystem('dnd5e'));
    final c = e.createCharacter(name: 'MC', classId: 'fighter');
    c.scores['con'] = 14;
    expect(e.maxHp(c), 12);
    c.xp = 300;
    e.levelUp(c, TableMode.exploration, classId: 'wizard'); // guerreiro 1 / mago 1
    expect(c.level, 2);
    expect(e.classEntries(c).map((x) => '${x['classId']}${x['level']}'), ['fighter1', 'wizard1']);
    expect(e.maxHp(c), 12 + 4 + 2); // d10 cheio + média d6 (4) + CON
    expect(e.featuresFor(c, e.classEntries(c).first).map((f) => originalText(f['name'])), contains('Second Wind'));
    expect(e.spellSlots(c), [2]); // mago 1: dois espaços de 1º
    expect(e.spellDc(c), isNotNull);
    expect(e.useSlot(c, 1), 1);
    expect(e.useSlot(c, 1), 1);
    expect(e.useSlot(c, 1), isNull);
    e.rest(c, long: true);
    expect(c.slotsUsed, isEmpty);
    expect(e.spellsAvailable(c).every((s) => (s['classes'] as List).contains('wizard')), isTrue);

    final pal = e.createCharacter(name: 'P', classId: 'paladin')..level = 5;
    expect(e.spellSlots(pal), [4, 2]); // meio-conjurador: como conjurador completo de nível 3
    final wl = e.createCharacter(name: 'B', classId: 'warlock')..level = 5;
    expect(e.pactSlots(wl), (2, 3));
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
    final e = RulesEngine(loadSystem('dnd5e'));
    final c = e.createCharacter(name: 'X', classId: 'wizard');
    e.addCondition(c, 'reverberation', value: 2);
    final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(back.condition('reverberation')!.value, 2);
    expect(back.saveRanks['int'], 1);
    expect(back.hp, c.hp);
  });
}
