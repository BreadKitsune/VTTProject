import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/app_version.dart';
import 'package:hub_augusto_vtt/games/bestiary.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/sheet/level_up_dialog.dart';

GameSystem loadSystem(String id) => GameSystem.fromJson(
      jsonDecode(File('games/$id/system.json').readAsStringSync()) as Map<String, dynamic>,
      source: GameSource.bundled,
      origin: id,
    );

void main() {
  group('SF2e pelo guia', () {
    final e = RulesEngine(loadSystem('sf2e'));

    test('8 classes, magias, armas e armaduras', () {
      expect(e.classes.map((c) => c['id']),
          containsAll(['envoy', 'mechanic', 'mystic', 'operative', 'solarian', 'soldier', 'technomancer', 'witchwarper']));
      expect(e.allSpells.length, greaterThan(300));
      expect(e.weaponBases.length, greaterThan(50));
      expect(e.armorItems.length, greaterThan(20));
      expect(e.gradeModel, isTrue);
      expect(e.runeModel, isTrue); // ataques múltiplos e proficiência como no Paizo
      expect(e.system.progression['xpPerLevel'], 1000);
    });

    test('grau da arma: rastreamento no ataque e dados extras no dano', () {
      final c = e.createCharacter(name: 'Vesk', classId: 'soldier');
      final base = e.weaponBases.firstWhere((w) => w['category'] == 'simple' && w['ranged'] == false,
          orElse: () => e.weaponBases.first);
      final plain = {'id': 'w1', 'kind': 'weapon', 'baseId': base['id'], 'name': 'Arma'};
      c.inventory.add(plain);
      final a0 = e.attack(c, plain);
      final elite = {...plain, 'id': 'w2', 'grade': 'elite'};
      c.inventory.add(elite);
      final a1 = e.attack(c, elite);
      expect(a1.line.total - a0.line.total, 2); // Elite: tracking +2
      final dice = RegExp(r'^(\d+)d').firstMatch(a1.damage)!;
      final dice0 = RegExp(r'^(\d+)d').firstMatch(a0.damage)!;
      expect(int.parse(dice[1]!) - int.parse(dice0[1]!), 2); // Elite: +2 dados
    });

    test('grau da armadura: resiliente nas salvaguardas', () {
      final c = e.createCharacter(name: 'Ysoki', classId: 'operative');
      final armor = e.armorItems.firstWhere((a) => a['category'] == 'light');
      final before = e.save(c, e.saves.first).total;
      c.inventory.add({'id': 'a1', 'kind': 'armor', 'baseId': armor['id'], 'name': 'Traje', 'grade': 'paragon'});
      c.equipped['armor'] = 'a1';
      expect(e.save(c, e.saves.first).total - before, 3);
    });

    test('item altera perícia e concede ação', () {
      final c = e.createCharacter(name: 'Lashunta', classId: 'envoy');
      final skill = e.system.skills.first['id'] as String;
      final before = e.skill(c, e.system.skills.first).total;
      c.inventory.add({
        'id': 'h1',
        'kind': 'gear',
        'name': 'Visor',
        'skillMods': [
          {'skill': skill, 'amount': 2},
        ],
        'grants': [
          {'kind': 'action', 'name': 'Escanear', 'cost': 1},
        ],
      });
      c.equipped['head'] = 'h1';
      expect(e.skill(c, e.system.skills.first).total - before, 2);
      expect(e.itemGrants(c).single.$2['name'], 'Escanear');
      expect(e.basicActions.map((a) => a['id']), contains('stride'));
    });
  });

  group('Compêndio de monstros', () {
    Map<String, dynamic> load(String id) =>
        jsonDecode(File('games/$id/_bestiary.json').readAsStringSync()) as Map<String, dynamic>;

    test('os três sistemas têm criaturas com ataques', () {
      for (final id in ['sf2e', 'pf2e', 'dnd5e']) {
        final list = (load(id)['creatures'] as List).cast<Map>();
        expect(list.length, greaterThan(300), reason: id);
        expect(list.where((c) => (c['strikes'] as List).isNotEmpty).length, greaterThan(list.length ~/ 2), reason: id);
      }
    });

    test('ajuste forte e fraco do Paizo', () {
      final base = {
        'level': 3,
        'hp': 45,
        'ac': 18,
        'perception': 9,
        'saves': {'fortitude': 8, 'reflex': 10, 'will': 7},
        'skills': {'stealth': 10},
        'strikes': [
          {'name': 'claw', 'bonus': 12, 'damage': '2d6+4 slashing'},
        ],
      };
      final elite = adjustCreature(base, 'elite');
      expect(elite['level'], 4);
      expect(elite['hp'], 60);
      expect(elite['ac'], 20);
      expect((elite['strikes'] as List).first['damage'], '2d6+6 slashing');
      final weak = adjustCreature(base, 'weak');
      expect(weak['level'], 2);
      expect(weak['hp'], 30);
      expect((weak['saves'] as Map)['will'], 5);
      expect((weak['strikes'] as List).first['damage'], '2d6+2 slashing');
      expect(adjustCreature({...base, 'level': 1}, 'weak')['level'], -1);
      expect(adjustCreature({...base, 'level': 0}, 'elite')['level'], 2);
    });

    test('token de criatura salva a ficha e copia com outro id', () {
      final t = MapToken(id: 'a', name: 'Ksarik', x: 1, y: 1, creature: {'hp': 60, 'hpNow': 30});
      final back = MapToken.fromJson(jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>);
      expect(back.creature!['hpNow'], 30);
      final copy = t.copyAt(4, 5, 'b');
      expect(copy.id, 'b');
      expect(copy.x, 4);
      copy.creature!['hpNow'] = 60;
      expect(t.creature!['hpNow'], 30); // cópia independente
    });
  });

  group('Level up', () {
    test('Paizo: aumentos acima de +4 contam meio', () {
      final e = RulesEngine(loadSystem('pf2e'));
      final c = e.createCharacter(name: 'Ezren', classId: 'wizard');
      c.scores['int'] = 4;
      c.scores['dex'] = 1;
      final ch = LevelUpChoices()
        ..attributeDelta['int'] = 1
        ..attributeDelta['dex'] = 1
        ..feats.add({'name': 'Reach Spell', 'type': 'class', 'level': 2});
      applyLevelUpChoices(e, c, ch);
      expect(c.scores['int'], 4);
      expect(c.partialBoosts, contains('int'));
      expect(c.scores['dex'], 2);
      applyLevelUpChoices(e, c, LevelUpChoices()..attributeDelta['int'] = 1);
      expect(c.scores['int'], 5);
      expect(c.feats.single['name'], 'Reach Spell');
    });

    test('5e: aumento de atributo soma ao valor', () {
      final e = RulesEngine(loadSystem('dnd5e'));
      final c = e.createCharacter(name: 'Tora', classId: 'fighter');
      final str = c.scores['str']!;
      applyLevelUpChoices(e, c, LevelUpChoices()..attributeDelta['str'] = 2);
      expect(c.scores['str'], str + 2);
      expect(e.system.mapOf('levelUp')['asi'], isNotNull);
    });

    test('talentos existem para os três sistemas', () {
      for (final id in ['pf2e', 'sf2e', 'dnd5e']) {
        final j = jsonDecode(File('games/$id/_feats.json').readAsStringSync()) as Map;
        expect((j['feats'] as List), isNotEmpty, reason: id);
      }
    });
  });

  test('versões X.Y.W.Z', () {
    expect(compareVersions('1.1.0.0', '1.0.9.9'), 1);
    expect(compareVersions('v1.10.0.0', '1.9.0.0'), 1);
    expect(compareVersions('1.1.0', '1.1.0.0'), 0);
    expect(compareVersions('1.1.0.0', '1.1.0.1'), -1);
  });
}
