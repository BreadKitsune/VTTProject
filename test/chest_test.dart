import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/rules/chest_loot.dart';
import 'package:hub_augusto_vtt/rules/shared_stash.dart';
import 'package:hub_augusto_vtt/rules/treasure.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

import 'shared_stash_test.dart' show Table, totalQty;

/// Mesa com um mapa e um baú em (5, 5); a token da Ana fica onde o teste quiser.
class ChestTable extends Table {
  ChestTable() : super('pf2e') {
    map = TableMap(id: 'm1', name: 'Mapa', chests: [box]);
    map.tokens.add(token);
  }

  final box = ChestObj(id: 'c1', tile: objectCatalog.first.id, x: 5, y: 5);
  final token = MapToken(id: 't1', name: 'Ana', x: 0, y: 0);
  late final TableMap map;

  ChestObj? find(String mapId, String id) => mapId == map.id ? map.chests.where((c) => c.id == id).firstOrNull : null;

  bool reach(String by, String mapId, String id) {
    final c = find(mapId, id);
    return c != null && map.tokens.any((t) => chars.any((ch) => ch.id == t.characterId && ch.owner == by) && map.nearChest(c, t));
  }

  @override
  StashContext ctx() {
    final base = super.ctx();
    return StashContext(
      characters: base.characters,
      campaign: base.campaign,
      mode: base.mode,
      isEquippable: base.isEquippable,
      unequip: base.unequip,
      moneyTotal: base.moneyTotal,
      setMoneyTotal: base.setMoneyTotal,
      chest: find,
      reach: reach,
    );
  }

  StashPlace get place => StashPlace.chest('m1', 'c1');

  Map<String, dynamic> store(String opId, String itemId, int qty) => buildOp(
        opId: opId,
        kind: StashOpKind.give,
        by: 'ana',
        from: StashPlace.character(a.id),
        itemId: itemId,
        moves: [(place, qty)],
        revs: currentRevs(ctx(), StashPlace.character(a.id)),
        mode: mode,
      );
}

void main() {
  group('baú do mapa', () {
    test('jogador só guarda/retira corpo a corpo, mesmo em combate', () {
      final t = ChestTable();
      t.token.characterId = t.a.id;
      t.a.inventory.add({'id': 'p', 'name': 'Poção', 'kind': 'consumable', 'qty': 3});
      t.mode = 'combat';

      expect(t.run(t.store('o1', 'p', 2)).error, 'chest.err.reach');

      t.token
        ..x = 4
        ..y = 4;
      final r = t.run(t.store('o2', 'p', 2));
      expect(r.ok, isTrue, reason: r.error);
      expect(r.touched, contains('chest'));
      expect(totalQty(t.box.items, 'Poção'), 2);
      expect(totalQty(t.a.inventory, 'Poção'), 1);
      expect(t.box.rev, 1);

      final id = '${t.box.items.single['id']}';
      final back = t.run(buildOp(
        opId: 'o3',
        kind: StashOpKind.give,
        by: 'ana',
        from: t.place,
        itemId: id,
        moves: [(StashPlace.character(t.a.id), 2)],
        revs: currentRevs(t.ctx(), t.place),
        mode: t.mode,
      ));
      expect(back.ok, isTrue, reason: back.error);
      expect(t.box.items, isEmpty);
      expect(totalQty(t.a.inventory, 'Poção'), 3);
    });

    test('baú do viajante continua exigindo exploração', () {
      final t = ChestTable()..mode = 'combat';
      t.a.inventory.add({'id': 'p', 'name': 'Poção', 'kind': 'consumable', 'qty': 1});
      final r = t.run(buildOp(
        opId: 'o1',
        kind: StashOpKind.give,
        by: 'ana',
        from: StashPlace.character(t.a.id),
        itemId: 'p',
        moves: [(StashPlace.stash(), 1)],
        revs: currentRevs(t.ctx(), StashPlace.character(t.a.id)),
        mode: t.mode,
      ));
      expect(r.ok, isFalse);
    });

    test('token grande alcança pela casa mais próxima', () {
      final t = ChestTable();
      final big = MapToken(id: 'g', name: 'Grande', x: 2, y: 2, size: 'large');
      expect(t.map.nearChest(t.box, big), isFalse);
      big.x = 3;
      big.y = 3; // ocupa (3..4, 3..4): (4, 4) é vizinha de (5, 5)
      expect(t.map.nearChest(t.box, big), isTrue);
    });

    test('mestre coloca itens no espaço escolhido e respeita os 16 espaços', () {
      final t = ChestTable();
      Map<String, dynamic> grant(String name, {int? cell}) => {
            'to': t.place.toJson(),
            'item': {'name': name, 'kind': 'gear', 'qty': 1},
            'cell': ?cell,
          };
      final r = t.run({
        'opId': 'r1',
        'kind': StashOpKind.reward,
        'by': 'DM',
        'grants': [grant('Corda', cell: 7)],
        'money': [
          {'to': t.place.toJson(), 'amount': 50},
        ],
      });
      expect(r.ok, isTrue, reason: r.error);
      expect(t.box.items.single['cell'], 7);
      expect(t.box.money, 50);

      final full = t.run({
        'opId': 'r2',
        'kind': StashOpKind.reward,
        'by': 'DM',
        'grants': [for (var i = 0; i < 16; i++) grant('Item $i')],
      });
      expect(full.error, 'chest.err.full');
      expect(t.box.items, hasLength(1), reason: 'nada muda quando recusa');

      expect(t.run({'opId': 'r3', 'kind': StashOpKind.reward, 'by': 'ana', 'grants': [grant('X')]}).ok, isFalse);
    });

    test('JSON do baú vai e volta', () {
      final c = ChestObj(id: 'c', tile: 'chest/scifi_weapons', x: 1, y: 2, name: 'Arsenal', money: 9, rev: 3, items: [
        {'id': 'i', 'name': 'Faca', 'qty': 1, 'cell': 0},
      ]);
      final back = ChestObj.fromJson(c.toJson());
      expect(back.toJson(), c.toJson());
      expect(back.slots, 16);
      expect(back.label(true), 'Arsenal');
      final m = TableMap.fromJson(TableMap(id: 'm', name: 'M', chests: [c]).toJson());
      expect(m.chestAt(1, 2)?.name, 'Arsenal');
      expect(m.canEnter(1, 2), isFalse);
    });
  });

  group('geradores de baú', () {
    final pool = [
      for (var i = 1; i <= 40; i++) {'id': 'i$i', 'uuid': 'u$i', 'name': 'Item $i', 'price': i * 10, 'kind': i.isEven ? 'consumable' : 'gear'},
    ];

    test('compra a partir de um valor não passa do orçamento', () {
      for (var seed = 1; seed < 20; seed++) {
        final picks = lootByBudget(pool, 300, 16, SeededRandom(seed));
        expect(picks, isNotEmpty);
        expect(picks.fold<num>(0, (a, p) => a + p.value), lessThanOrEqualTo(300));
        expect(picks.length, lessThanOrEqualTo(16));
      }
    });

    test('valor médio fica perto do alvo', () {
      final picks = lootByAverage(pool, 200, 5, SeededRandom(7));
      expect(picks, isNotEmpty);
      for (final p in picks) {
        final price = p.item['price'] as num;
        expect(price, inInclusiveRange(120, 280));
      }
    });

    test('aleatório respeita o limite de pilhas e repete a semente', () {
      final a = lootRandom(pool, 4, SeededRandom(3));
      final b = lootRandom(pool, 4, SeededRandom(3));
      expect(a.length, inInclusiveRange(1, 4));
      expect([for (final p in a) '${p.item['id']}x${p.lots}'], [for (final p in b) '${p.item['id']}x${p.lots}']);
    });

    test('pool tira itens sem preço, de nave e únicos', () {
      final l = lootPool([
        ...pool.take(2),
        {'id': 'n', 'price': 0},
        {'id': 's', 'price': 5, 'starship': true},
        {'id': 'u', 'price': 5, 'rarity': 'unique'},
      ], {'common'});
      expect(l.map((i) => i['id']), ['i1', 'i2']);
    });
  });
}
