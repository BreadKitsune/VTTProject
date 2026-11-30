import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/dice.dart';
import 'package:hub_augusto_vtt/games/game_repository.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';

void main() {
  group('DiceRoller', () {
    final roller = DiceRoller(Random(1));

    test('rola NdX + modificador dentro dos limites', () {
      for (var i = 0; i < 200; i++) {
        final r = roller.roll('2d6+3');
        expect(r.total, inInclusiveRange(5, 15));
      }
    });

    test('mantém os maiores (4d6kh3)', () {
      final r = roller.roll('4d6kh3');
      expect(r.groups.single.kept.length, 3);
      final sorted = [...r.groups.single.rolls]..sort();
      expect(r.total, sorted.sublist(1).reduce((a, b) => a + b));
    });

    test('vantagem e desvantagem', () {
      final adv = roller.roll('2d20kh1');
      expect(adv.total, adv.groups.single.rolls.reduce(max));
      final dis = roller.roll('2d20kl1');
      expect(dis.total, dis.groups.single.rolls.reduce(min));
    });

    test('vários grupos e sinais', () {
      final r = roller.roll('1d8 + 1d6 - 2');
      expect(r.groups.length, 2);
      expect(r.modifier, -2);
      expect(roller.roll('d%').groups.single.sides, 100);
    });

    test('rejeita expressões inválidas', () {
      for (final bad in ['', 'abc', '2d', '1d20+', 'd1', '1000d6']) {
        expect(() => roller.roll(bad), throwsFormatException, reason: bad);
      }
    });
  });

  group('Sistemas JSON embutidos', () {
    for (final id in ['dnd5e', 'pf2e', 'sf2e']) {
      test('$id carrega e valida', () {
        final json = jsonDecode(File('games/$id/system.json').readAsStringSync())
            as Map<String, dynamic>;
        final s = GameSystem.fromJson(json,
            source: GameSource.bundled, origin: id);
        expect(s.id, id);
        expect(s.type, GameType.rpg);
        expect(s.attributes.length, 6);
        expect(s.skills, isNotEmpty);
        expect(s.conditions, isNotEmpty);
        for (final sk in s.skills) {
          expect(s.attributes.any((a) => a['id'] == sk['attribute']), isTrue,
              reason: '${sk['id']} aponta para atributo inexistente');
        }
      });
    }

    test('5e tem as condições extras de BG3', () {
      final json = jsonDecode(File('games/dnd5e/system.json').readAsStringSync())
          as Map<String, dynamic>;
      final ids = (json['conditions'] as List).map((c) => c['id']).toSet();
      expect(ids, containsAll(['reverberation', 'burning', 'bleeding', 'wet']));
    });

    test('erros de validação são legíveis', () {
      expect(
        () => GameSystem.fromJson({'schemaVersion': 1, 'id': 'X Y', 'type': 'rpg'},
            source: GameSource.userFolder, origin: 'x.json'),
        throwsA(isA<GameSystemFormatException>()),
      );
      expect(
        () => GameSystem.fromJson(
            {'schemaVersion': 1, 'id': 'ok', 'type': 'banana', 'name': 'x'},
            source: GameSource.userFolder, origin: 'x.json'),
        throwsA(isA<GameSystemFormatException>()
            .having((e) => e.message, 'message', contains('banana'))),
      );
    });
  });

  testWidgets('GameRepository encontra os sistemas empacotados', (tester) async {
    final catalog = await tester.runAsync(() => GameRepository().loadAll());
    expect(catalog!.errors, isEmpty);
    expect(catalog.systems.map((s) => s.id),
        containsAll(['dnd5e', 'pf2e', 'sf2e']));
  });

  test('salvar e carregar campanha', () async {
    final dir = await Directory.systemTemp.createTemp('hub_saves');
    addTearDown(() => dir.delete(recursive: true));
    final repo = SaveRepository(folder: dir);
    final json = jsonDecode(File('games/dnd5e/system.json').readAsStringSync())
        as Map<String, dynamic>;
    final system =
        GameSystem.fromJson(json, source: GameSource.bundled, origin: 'dnd5e');
    final save = SaveGame.create(system, 'Teste');
    (save.campaign['customEnemies'] as List).add({'name': 'Goblin chefe'});
    await repo.save(save);

    final loaded = await repo.list();
    expect(loaded.single.campaignName, 'Teste');
    expect(loaded.single.campaign['customEnemies'], [
      {'name': 'Goblin chefe'}
    ]);
    expect(loaded.single.snapshotSystem().id, 'dnd5e');
  });
}
