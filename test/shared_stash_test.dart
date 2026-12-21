import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/crafting.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/rules/shared_stash.dart';
import 'package:hub_augusto_vtt/rules/treasure.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';

import 'game_data.dart';

GameSystem loadSystem(String id) =>
    GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id);

/// Mesa de teste: mestre + fichas de dois jogadores e uma do mestre.
class Table {
  Table(String system) : e = RulesEngine(loadSystem(system)) {
    a = e.createCharacter(name: 'Ana', classId: e.classes.first['id'] as String)..owner = 'ana';
    b = e.createCharacter(name: 'Beto', classId: e.classes.first['id'] as String)..owner = 'beto';
    d = e.createCharacter(name: 'Duda', classId: e.classes.first['id'] as String)..owner = 'DM';
    chars = [a, b, d];
  }

  final RulesEngine e;
  late Character a, b, d;
  late List<Character> chars;
  final Map<String, dynamic> campaign = {};
  String mode = 'exploration';

  StashContext ctx() => StashContext(
        characters: chars,
        campaign: campaign,
        mode: mode,
        isEquippable: e.isEquippable,
        unequip: (c, id) {
          for (final slot in [...c.equipped.keys]) {
            if (c.equipped[slot] == id) e.equip(c, slot, null);
          }
        },
        moneyTotal: e.moneyTotal,
        setMoneyTotal: e.setMoneyTotal,
      );

  StashResult run(Map<String, dynamic> op) => applyStashOp(ctx(), op);

  Map<String, dynamic> get stash => stashOf(campaign);
  List<Map<String, dynamic>> get chest => stash['items'] as List<Map<String, dynamic>>;
}

int totalQty(Iterable<Map<String, dynamic>> l, String name) =>
    l.where((i) => i['name'] == name).fold(0, (a, i) => a + qtyOf(i));

void main() {
  group('aceite 1: dividir 11 entre três', () {
    test('3 em cada destino, 2 na origem; repetir não move mais', () {
      final t = Table('pf2e');
      t.d.inventory.add({'id': 'p', 'name': 'Poção', 'kind': 'consumable', 'qty': 11});
      final (each, rest) = evenSplit(11, 3);
      expect((each, rest), (3, 2));
      final op = buildOp(
        opId: 'op1',
        kind: StashOpKind.distribute,
        by: 'DM',
        from: StashPlace.character(t.d.id),
        itemId: 'p',
        moves: [(StashPlace.character(t.a.id), 3), (StashPlace.character(t.b.id), 3), (const StashPlace.stash(), 3)],
        revs: currentRevs(t.ctx(), StashPlace.character(t.d.id)),
        mode: 'exploration',
      );
      final r = t.run(op);
      expect(r.ok, isTrue, reason: r.error);
      expect(totalQty(t.d.inventory, 'Poção'), 2);
      expect(totalQty(t.a.inventory, 'Poção'), 3);
      expect(totalQty(t.b.inventory, 'Poção'), 3);
      expect(totalQty(t.chest, 'Poção'), 3);
      expect(r.giftFor, {t.a.id, t.b.id});
      // Mesmo pedido de novo (reenvio/reconexão): nada muda.
      final again = t.run(jsonDecode(jsonEncode(op)) as Map<String, dynamic>);
      expect(again.ok && again.duplicate, isTrue);
      expect(totalQty(t.d.inventory, 'Poção'), 2);
      expect(totalQty(t.a.inventory, 'Poção'), 3);
      expect((t.stash['history'] as List).length, 1);
    });

    test('cancelar (não enviar) conserva 11', () {
      final t = Table('pf2e');
      t.d.inventory.add({'id': 'p', 'name': 'Poção', 'kind': 'consumable', 'qty': 11});
      // O diálogo só monta a operação; cancelar não chama applyStashOp.
      buildOp(
          opId: 'x',
          kind: StashOpKind.distribute,
          by: 'DM',
          from: StashPlace.character(t.d.id),
          itemId: 'p',
          moves: [(StashPlace.character(t.a.id), 3)],
          revs: const {},
          mode: 'exploration');
      expect(totalQty(t.d.inventory, 'Poção'), 11);
      expect(t.d.invRev, 0);
    });
  });

  group('baú trancado', () {
    test('jogador guarda mas não retira; o mestre retira', () {
      final t = Table('pf2e');
      t.chest.add({'id': 'g', 'name': 'Corda', 'kind': 'gear', 'qty': 2});
      t.a.inventory.add({'id': 'p', 'name': 'Poção', 'kind': 'consumable', 'qty': 1});
      t.stash['locked'] = true;
      Map<String, dynamic> take(String id, String by, Character to) => buildOp(
          opId: id,
          kind: StashOpKind.give,
          by: by,
          from: const StashPlace.stash(),
          itemId: 'g',
          moves: [(StashPlace.character(to.id), 1)],
          revs: currentRevs(t.ctx(), const StashPlace.stash()),
          mode: 'exploration');
      final no = t.run(take('t1', 'ana', t.a));
      expect(no.ok, isFalse);
      expect(no.error, 'stash.err.locked');
      final store = t.run(buildOp(
          opId: 's1',
          kind: StashOpKind.give,
          by: 'ana',
          from: StashPlace.character(t.a.id),
          itemId: 'p',
          moves: [(const StashPlace.stash(), 1)],
          revs: currentRevs(t.ctx(), StashPlace.character(t.a.id)),
          mode: 'exploration'));
      expect(store.ok, isTrue, reason: store.error);
      expect(totalQty(t.chest, 'Poção'), 1);
      expect(t.run(take('t2', 'DM', t.a)).ok, isTrue);
      expect(totalQty(t.a.inventory, 'Corda'), 1);
    });
  });

  group('aceite 2: duas retiradas concorrentes do baú', () {
    test('só uma retirada de 4 confirma; baú fica com 1; nada negativo', () {
      final t = Table('sf2e');
      t.chest.add({'id': 'g', 'name': 'Granada', 'kind': 'consumable', 'consumable': true, 'qty': 5});
      final revs = currentRevs(t.ctx(), const StashPlace.stash());
      Map<String, dynamic> withdraw(String id, String by, Character to) => buildOp(
          opId: id,
          kind: StashOpKind.give,
          by: by,
          from: const StashPlace.stash(),
          itemId: 'g',
          moves: [(StashPlace.character(to.id), 4)],
          revs: revs,
          mode: 'exploration');
      final r1 = t.run(withdraw('w-ana', 'ana', t.a));
      final r2 = t.run(withdraw('w-beto', 'beto', t.b));
      expect(r1.ok, isTrue);
      expect(r2.ok, isFalse);
      expect(r2.error, 'stash.err.stale');
      expect(totalQty(t.chest, 'Granada'), 1);
      expect(totalQty(t.a.inventory, 'Granada'), 4);
      expect(totalQty(t.b.inventory, 'Granada'), 0);
      // Beto tenta de novo com a revisão nova: só há 1.
      final r3 = t.run(buildOp(
          opId: 'w-beto-2',
          kind: StashOpKind.give,
          by: 'beto',
          from: const StashPlace.stash(),
          itemId: 'g',
          moves: [(StashPlace.character(t.b.id), 4)],
          revs: currentRevs(t.ctx(), const StashPlace.stash()),
          mode: 'exploration'));
      expect(r3.ok, isFalse);
      expect(r3.error, 'stash.err.qty');
      expect(t.chest.every((i) => qtyOf(i) > 0), isTrue);
    });

    test('salvar, reabrir e reconectar: a retirada não se repete nem volta', () {
      final t = Table('sf2e');
      t.chest.add({'id': 'g', 'name': 'Granada', 'kind': 'consumable', 'qty': 5});
      final op = buildOp(
          opId: 'w1',
          kind: StashOpKind.give,
          by: 'ana',
          from: const StashPlace.stash(),
          itemId: 'g',
          moves: [(StashPlace.character(t.a.id), 4)],
          revs: currentRevs(t.ctx(), const StashPlace.stash()),
          mode: 'exploration');
      // Cópia antiga da ficha de Ana (antes da retirada), como o cliente tinha.
      final staleAna = Character.fromJson(jsonDecode(jsonEncode(t.a.toJson())) as Map<String, dynamic>);
      expect(t.run(op).ok, isTrue);
      // Salva e reabre (JSON do save).
      t.campaign['characters'] = [for (final c in t.chars) c.toJson()];
      final save = SaveGame(id: 's', campaignName: 'c', systemId: 'sf2e', systemSnapshot: const {}, createdAt: DateTime(2026), updatedAt: DateTime(2026), campaign: t.campaign);
      final reopened = SaveGame.fromJson(jsonDecode(jsonEncode(save.toJson())) as Map<String, dynamic>);
      final t2 = Table('sf2e');
      t2.campaign.addAll(reopened.campaign);
      t2.chars = [for (final j in (reopened.campaign['characters'] as List)) Character.fromJson(Map<String, dynamic>.from(j as Map))];
      t2.a = t2.chars.first;
      expect(totalQty(t2.chest, 'Granada'), 1);
      expect(totalQty(t2.a.inventory, 'Granada'), 4);
      // Reconexão: o cliente reenvia a operação e a ficha antiga.
      expect(t2.run(jsonDecode(jsonEncode(op)) as Map<String, dynamic>).duplicate, isTrue);
      expect(mergeIncomingInventory(t2.a, staleAna), isTrue);
      expect(totalQty(staleAna.inventory, 'Granada'), 4);
      expect(totalQty(t2.chest, 'Granada'), 1);
    });
  });

  group('aceite 3: arma personalizada depositada e retirada', () {
    test('mesmo exemplar, carga pessoal e sem cópia equipada', () {
      final t = Table('pf2e');
      final sword = {
        'id': 'sw1',
        'name': 'Espada longa +1',
        'kind': 'weapon',
        'baseId': 'longsword',
        'potency': 1,
        'charges': {'value': 2, 'max': 3},
        'weight': 1,
        'compendiumId': 'longsword',
      };
      t.a.inventory.add(Map.of(sword));
      t.e.equip(t.a, 'mainHand', 'sw1');
      final loadBefore = t.e.carriedLoad(t.a);
      final dep = t.run(buildOp(
          opId: 'dep',
          kind: StashOpKind.give,
          by: 'ana',
          from: StashPlace.character(t.a.id),
          itemId: 'sw1',
          moves: [(const StashPlace.stash(), 1)],
          revs: currentRevs(t.ctx(), StashPlace.character(t.a.id)),
          mode: 'exploration'));
      expect(dep.ok, isTrue, reason: dep.error);
      expect(t.a.equipped.containsValue('sw1'), isFalse);
      expect(t.a.inventory, isEmpty);
      expect(t.e.carriedLoad(t.a), loadBefore - 1);
      final w = t.run(buildOp(
          opId: 'wd',
          kind: StashOpKind.give,
          by: 'beto',
          from: const StashPlace.stash(),
          itemId: 'sw1',
          moves: [(StashPlace.character(t.b.id), 1)],
          revs: currentRevs(t.ctx(), const StashPlace.stash()),
          mode: 'exploration'));
      expect(w.ok, isTrue, reason: w.error);
      final got = t.b.inventory.single;
      expect(got['id'], 'sw1'); // mesmo exemplar
      expect(got['potency'], 1);
      expect(got['charges'], {'value': 2, 'max': 3});
      expect(t.b.equipped.containsValue('sw1'), isFalse);
      expect(t.chest, isEmpty);
      expect(t.e.carriedLoad(t.b), 1);
    });

    test('trocar para combate entre abrir e confirmar invalida', () {
      final t = Table('pf2e');
      t.a.inventory.add({'id': 'x', 'name': 'Corda', 'kind': 'gear'});
      final op = buildOp(
          opId: 'm',
          kind: StashOpKind.give,
          by: 'ana',
          from: StashPlace.character(t.a.id),
          itemId: 'x',
          moves: [(const StashPlace.stash(), 1)],
          revs: currentRevs(t.ctx(), StashPlace.character(t.a.id)),
          mode: 'exploration');
      t.mode = 'combat';
      final r = t.run(op);
      expect(r.ok, isFalse);
      expect(r.error, 'stash.err.mode');
      expect(t.a.inventory.length, 1);
      t.mode = 'turns';
      expect(t.run(op).error, 'stash.err.mode');
    });
  });

  group('regras de transferência', () {
    test('jogador não move ficha alheia nem retira do baú para outra ficha', () {
      final t = Table('pf2e');
      t.b.inventory.add({'id': 'x', 'name': 'Corda', 'kind': 'gear', 'qty': 2});
      t.chest.add({'id': 'y', 'name': 'Tocha', 'kind': 'gear', 'qty': 2});
      expect(
          t.run(buildOp(
                  opId: '1',
                  kind: StashOpKind.give,
                  by: 'ana',
                  from: StashPlace.character(t.b.id),
                  itemId: 'x',
                  moves: [(StashPlace.character(t.a.id), 1)],
                  revs: currentRevs(t.ctx(), StashPlace.character(t.b.id)),
                  mode: 'exploration'))
              .error,
          'stash.err.control');
      expect(
          t.run(buildOp(
                  opId: '2',
                  kind: StashOpKind.give,
                  by: 'ana',
                  from: const StashPlace.stash(),
                  itemId: 'y',
                  moves: [(StashPlace.character(t.b.id), 1)],
                  revs: currentRevs(t.ctx(), const StashPlace.stash()),
                  mode: 'exploration'))
              .error,
          'stash.err.control');
    });

    test('quantidades inteiras positivas e sem passar do disponível', () {
      final t = Table('pf2e');
      t.a.inventory.add({'id': 'x', 'name': 'Flecha', 'kind': 'consumable', 'qty': 3});
      Map<String, dynamic> op(Object q, String id) => {
            'opId': id,
            'kind': StashOpKind.give,
            'by': 'ana',
            'from': StashPlace.character(t.a.id).toJson(),
            'itemId': 'x',
            'moves': [
              {'to': const StashPlace.stash().toJson(), 'qty': q},
            ],
            'revs': currentRevs(t.ctx(), StashPlace.character(t.a.id)),
            'mode': 'exploration',
          };
      expect(t.run(op(0, 'a')).error, 'stash.err.qty');
      expect(t.run(op(-1, 'b')).error, 'stash.err.qty');
      expect(t.run(op(1.5, 'c')).error, 'stash.err.qty');
      expect(t.run(op(4, 'd')).error, 'stash.err.qty');
      expect(qtyOf(t.a.inventory.single), 3);
    });

    test('separar pilha cria pilha nova e não junta de volta', () {
      final t = Table('pf2e');
      t.a.inventory.add({'id': 'x', 'name': 'Flecha', 'kind': 'consumable', 'qty': 10});
      final r = t.run(buildOp(
          opId: 's',
          kind: StashOpKind.split,
          by: 'ana',
          from: StashPlace.character(t.a.id),
          itemId: 'x',
          moves: [(StashPlace.character(t.a.id), 4)],
          revs: currentRevs(t.ctx(), StashPlace.character(t.a.id)),
          mode: 'exploration'));
      expect(r.ok, isTrue);
      expect(t.a.inventory.map(qtyOf).toList(), [6, 4]);
      expect(r.giftFor, isEmpty);
    });

    test('só junta pilhas equivalentes em tudo', () {
      final list = <Map<String, dynamic>>[
        {'id': '1', 'name': 'Bateria', 'kind': 'consumable', 'qty': 2, 'charges': 10},
      ];
      addStack(list, {'id': '2', 'name': 'Bateria', 'kind': 'consumable', 'qty': 1, 'charges': 10}, (_) => false);
      expect(list.length, 1);
      expect(qtyOf(list.single), 3);
      addStack(list, {'id': '3', 'name': 'Bateria', 'kind': 'consumable', 'qty': 1, 'charges': 4}, (_) => false);
      expect(list.length, 2);
    });

    test('recipiente vai com o conteúdo e ciclos são barrados', () {
      final t = Table('pf2e');
      t.a.inventory.addAll([
        {'id': 'bag', 'name': 'Mochila', 'kind': 'gear'},
        {'id': 'rope', 'name': 'Corda', 'kind': 'gear', 'containerId': 'bag'},
        {'id': 'pouch', 'name': 'Bolsa', 'kind': 'gear', 'containerId': 'bag'},
        {'id': 'coin', 'name': 'Moeda rara', 'kind': 'gear', 'containerId': 'pouch'},
      ]);
      expect(wouldCycle(t.a.inventory, 'bag', 'coin'), isTrue);
      expect(wouldCycle(t.a.inventory, 'bag', 'bag'), isTrue);
      expect(wouldCycle(t.a.inventory, 'coin', 'rope'), isFalse);
      final r = t.run(buildOp(
          opId: 'c',
          kind: StashOpKind.give,
          by: 'ana',
          from: StashPlace.character(t.a.id),
          itemId: 'bag',
          moves: [(StashPlace.character(t.b.id), 1)],
          revs: currentRevs(t.ctx(), StashPlace.character(t.a.id)),
          mode: 'exploration'));
      expect(r.ok, isTrue, reason: r.error);
      expect(t.a.inventory, isEmpty);
      expect(t.b.inventory.map((i) => i['id']).toSet(), {'bag', 'rope', 'pouch', 'coin'});
      expect(t.b.inventory.firstWhere((i) => i['id'] == 'coin')['containerId'], 'pouch');
    });

    test('moeda conserva o total (PF2e em peças de cobre)', () {
      final t = Table('pf2e');
      t.e.setMoneyTotal(t.a, 1234);
      final r = t.run(buildOp(
          opId: 'm',
          kind: StashOpKind.money,
          by: 'ana',
          from: StashPlace.character(t.a.id),
          moves: [(const StashPlace.stash(), 1000), (StashPlace.character(t.b.id), 34)],
          revs: currentRevs(t.ctx(), StashPlace.character(t.a.id)),
          mode: 'exploration'));
      expect(r.ok, isTrue, reason: r.error);
      expect(t.e.moneyTotal(t.a), 200);
      expect(t.stash['money'], 1000);
      expect(t.e.moneyTotal(t.b), 34 + 0);
    });

    test('save antigo começa com o baú vazio', () {
      final campaign = <String, dynamic>{'characters': []};
      final s = stashOf(campaign);
      expect(s['items'], isEmpty);
      expect(s['money'], 0);
      expect(campaign['stash'], same(s));
      // Reaberto do JSON: tipos voltam certos.
      final back = stashOf(jsonDecode(jsonEncode(campaign)) as Map<String, dynamic>);
      expect(back['items'], isA<List<Map<String, dynamic>>>());
    });

    test('desfazer não devolve itens transferidos depois do instantâneo', () {
      final t = Table('pf2e');
      t.a.inventory.add({'id': 'x', 'name': 'Corda', 'kind': 'gear', 'qty': 2});
      t.campaign['characters'] = [for (final c in t.chars) c.toJson()];
      final snapshot = jsonDecode(jsonEncode(t.campaign)) as Map<String, dynamic>;
      t.run(buildOp(
          opId: 'u',
          kind: StashOpKind.give,
          by: 'ana',
          from: StashPlace.character(t.a.id),
          itemId: 'x',
          moves: [(const StashPlace.stash(), 2)],
          revs: currentRevs(t.ctx(), StashPlace.character(t.a.id)),
          mode: 'exploration'));
      t.campaign['characters'] = [for (final c in t.chars) c.toJson()];
      protectTransfersOnRestore(snapshot, t.campaign);
      final ana = Character.fromJson(Map<String, dynamic>.from((snapshot['characters'] as List).first as Map));
      expect(ana.inventory, isEmpty);
      expect(totalQty(stashOf(snapshot)['items'] as List<Map<String, dynamic>>, 'Corda'), 2);
    });
  });

  group('aceite 4: recompensas', () {
    final rules = jsonDecode(File('games/_shared/item_rules.json').readAsStringSync())['rules'] as Map<String, dynamic>;
    List<Map<String, dynamic>> catalog(String s) =>
        ((jsonDecode(File('games/$s/_items.json').readAsStringSync()) as Map)['items'] as List).cast<Map<String, dynamic>>();

    test('nível 1, quatro PJs: PF2e 175 po / 40 po; SF2e 1.750 / 400 créditos', () {
      final pf = generateReward(rules: rules, system: 'pf2e', level: 1, partySize: 4, catalog: catalog('pf2e'), seed: 7)!;
      expect(pf.budget, 17500);
      expect(pf.money, 4000);
      expect(pf.lines.where((l) => !l.consumable).length, 4);
      expect(pf.lines.where((l) => l.consumable).length, 5);
      expect(pf.lines.every((l) => l.item['rarity'] == 'common'), isTrue);
      final sf = generateReward(rules: rules, system: 'sf2e', level: 1, partySize: 4, catalog: catalog('sf2e'), seed: 7)!;
      expect(sf.budget, 1750);
      expect(sf.money, 400);
    });

    test('mesma semente = mesma prévia; semente diferente muda', () {
      final a = generateReward(rules: rules, system: 'pf2e', level: 5, partySize: 4, catalog: catalog('pf2e'), seed: 99)!;
      final b = generateReward(rules: rules, system: 'pf2e', level: 5, partySize: 4, catalog: catalog('pf2e'), seed: 99)!;
      final c = generateReward(rules: rules, system: 'pf2e', level: 5, partySize: 4, catalog: catalog('pf2e'), seed: 100)!;
      String ids(RewardPreview p) => p.lines.map((l) => l.item['id']).join(',');
      expect(ids(a), ids(b));
      expect(ids(a) == ids(c), isFalse);
    });

    test('nível 20, pool vazio e grupo de 6 / de 3', () {
      final top = generateReward(rules: rules, system: 'sf2e', level: 20, partySize: 4, catalog: catalog('sf2e'), seed: 1)!;
      expect(top.budget, 4900000);
      final empty = generateReward(rules: rules, system: 'pf2e', level: 3, partySize: 4, catalog: const [], seed: 1)!;
      expect(empty.lines, isEmpty);
      expect(empty.openQuotas, isNotEmpty);
      final six = generateReward(rules: rules, system: 'pf2e', level: 1, partySize: 6, catalog: catalog('pf2e'), seed: 1)!;
      expect(six.money, 6000); // 40 + 2×10 po
      expect(six.budget, 19500);
      final three = generateReward(rules: rules, system: 'pf2e', level: 1, partySize: 3, catalog: catalog('pf2e'), seed: 1)!;
      expect(three.manualAdjust, isTrue);
      expect(three.money, 3000);
    });

    test('confirmar no baú uma vez, reabrir e as cotas saem do nível', () {
      final t = Table('pf2e');
      final p = generateReward(rules: rules, system: 'pf2e', level: 1, partySize: 4, catalog: catalog('pf2e'), seed: 3)!;
      final op = {
        'opId': 'reward:${p.rewardId}',
        'rewardId': p.rewardId,
        'kind': StashOpKind.reward,
        'by': 'DM',
        'level': p.level,
        'value': p.total,
        'quota': p.quotaUse,
        'grants': [
          for (final l in p.lines) {'to': const StashPlace.stash().toJson(), 'item': {'name': l.item['name'], 'compendiumId': l.item['id'], 'qty': l.qty, 'kind': l.item['kind']}},
        ],
        'money': [
          {'to': const StashPlace.stash().toJson(), 'amount': p.money},
        ],
      };
      expect(t.run(op).ok, isTrue);
      expect(t.run(op).duplicate, isTrue);
      expect(t.stash['money'], 4000);
      final reopened = stashOf(jsonDecode(jsonEncode(t.campaign)) as Map<String, dynamic>);
      final row = (reopened['treasure'] as Map)['1'] as Map<String, dynamic>;
      expect(row['money'], 4000);
      final next = generateReward(rules: rules, system: 'pf2e', level: 1, partySize: 4, catalog: catalog('pf2e'), seed: 3, granted: row)!;
      expect(next.lines, isEmpty);
      expect(next.money, 0);
      // Jogador não confirma recompensa.
      expect(t.run({...op, 'opId': 'x', 'by': 'ana'}).error, 'stash.err.control');
    });
  });

  group('aceite 5: catálogo migrado', () {
    Map<String, Map<String, dynamic>> byId(String s) => {
          for (final i in ((jsonDecode(File('games/$s/_items.json').readAsStringSync()) as Map)['items'] as List).cast<Map<String, dynamic>>())
            '${i['id']}': i,
        };
    final pt = (String s) => ((jsonDecode(File('games/$s/translations/pt.json').readAsStringSync()) as Map)['items'] as Map);

    test('Pistola laser 30; equipamento de aventura e peças de nave fora do SF2e', () {
      final sf = byId('sf2e');
      expect(sf['laser_pistol']!['price'], 30);
      expect(pt('sf2e')['items/laser_pistol/name'], 'Pistola laser');
      // Pedido do José (14/12): itens de roleplay, segurança, virtuais e de nave saem.
      expect(sf['archaic_text'], isNull);
      expect(pt('sf2e')['items/archaic_text/name'], isNull);
      expect(sf.values.where((i) => i['starship'] == true), isEmpty);
      expect(sf.values.map((i) => i['category']).toSet().intersection({'Adventuring Gear', 'Security Systems', 'Virtual Items', 'Starship Weapons'}), isEmpty);
    });

    test('mochilas do VTT no PF2e (a do equipamento de aventura saiu) e preço por lote', () {
      final pf = byId('pf2e');
      expect(pf['backpack'], isNull);
      expect(pf['vtt_backpack_traveler']!['capacityBonus'], 2);
      expect(pt('pf2e')['items/vtt_backpack_traveler/name'], 'Mochila de viajante');
      final lot = pf.values.firstWhere((i) => i['per'] == 10);
      expect(lot['price'], isA<int>());
    });

    test('granada com traço consumable é consumível (também arma)', () {
      final e = RulesEngine(loadSystem('sf2e'));
      final sf = byId('sf2e');
      final g = sf.values.firstWhere((i) => i['kind'] == 'weapon' && ((i['traitIds'] as List?) ?? const []).contains('consumable'));
      expect(isConsumableEntry(g), isTrue);
      expect(e.isConsumable({'name': g['name'], 'kind': 'weapon', 'traitIds': g['traitIds']}), isTrue);
      expect(isConsumableEntry(sf['laser_pistol']!), isFalse);
    });

    test('sem arredondamento: preços SF2e inteiros em créditos e ausentes marcados', () {
      for (final s in ['pf2e', 'sf2e']) {
        for (final i in byId(s).values.where((i) => i['src'] != 'vtt')) {
          final p = i['price'];
          if (p == null) {
            expect(i['priceUnknown'], isTrue, reason: '${i['id']}');
          } else {
            expect(p, isA<num>());
          }
        }
      }
    });
  });

  group('fabricação e criação', () {
    test('requisitos: nível, graduação, talentos por sistema', () {
      final c = Character(id: 'c', name: 'Fab', level: 3);
      final potion = {'level': 1, 'rarity': 'common', 'traitIds': ['consumable', 'healing', 'magical', 'potion']};
      expect(requiredCraftFeats('pf2e', potion), ['Magical Crafting']);
      expect(requiredCraftFeats('sf2e', {'traitIds': ['tech', 'consumable']}), ['Tech Crafting']);
      final probs = craftProblems(system: 'pf2e', c: c, item: potion, craftingRank: 1);
      expect(probs.map((p) => p.$1), ['craft.err.feat']);
      c.feats.add({'name': 'Magical Crafting'});
      expect(craftProblems(system: 'pf2e', c: c, item: potion, craftingRank: 1), isEmpty);
      expect(craftProblems(system: 'pf2e', c: c, item: {...potion, 'level': 9}, craftingRank: 1).map((p) => p.$1),
          containsAll(['craft.err.level', 'craft.err.master']));
    });

    test('resultado: metade do preço, falha recupera, crítica perde 10%', () {
      expect(resolveCraft(price: 400, degree: CraftDegree.success, hasFormula: true).materialsSpent, 200);
      expect(resolveCraft(price: 400, degree: CraftDegree.success, hasFormula: true, extraPaid: 200).completed, isTrue);
      expect(resolveCraft(price: 400, degree: CraftDegree.failure, hasFormula: false).materialsSpent, 0);
      expect(resolveCraft(price: 400, degree: CraftDegree.criticalFailure, hasFormula: false).materialsSpent, 20);
      expect(resolveCraft(price: 400, degree: CraftDegree.failure, hasFormula: false).setupDays, 2);
    });

    test('CD por nível e raridade; comparáveis do mesmo nível e função', () {
      final rules = jsonDecode(File('games/_shared/item_rules.json').readAsStringSync())['rules'] as Map<String, dynamic>;
      expect(craftDc(rules, 1, 'common'), 15);
      expect(craftDc(rules, 20, 'rare'), 48);
      final cat = ((jsonDecode(File('games/pf2e/_items.json').readAsStringSync()) as Map)['items'] as List).cast<Map<String, dynamic>>();
      final base = cat.firstWhere((i) => i['id'] == 'longsword');
      final comp = comparableItems(cat, base);
      expect(comp, isNotEmpty);
      expect(comp.every((i) => i['level'] == base['level'] && i['kind'] == base['kind']), isTrue);
    });
  });
}
