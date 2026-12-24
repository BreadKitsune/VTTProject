import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/rules/shared_stash.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

import 'chest_test.dart' show ChestTable;

/// Itens largados no chão (José, 24/12): pilha na casa, passa por cima,
/// arremesso cai numa casa livre, mestre bloqueia a retirada.
void main() {
  test('pilha no chão: junta na casa, não bloqueia e cai em casa livre', () {
    final m = TableMap(id: 'm', name: 'M');
    m.tokens.add(MapToken(id: 'g', name: 'Goblin', x: 3, y: 3));
    final a = m.dropItem(1, 1, {'id': 'a', 'name': 'Adaga', 'qty': 1})!;
    m.dropItem(1, 1, {'id': 'b', 'name': 'Corda', 'qty': 1});
    expect(m.chests, hasLength(1));
    expect(a.isDrop, isTrue);
    expect(a.items, hasLength(2));
    expect(m.canEnter(1, 1), isTrue);
    // Arremesso no goblin: cai do lado, fora da casa ocupada.
    final thrown = m.dropItem(3, 3, {'id': 'c', 'name': 'Machadinha', 'qty': 1}, preferFree: true)!;
    expect((thrown.x, thrown.y) == (3, 3), isFalse);
    expect(((thrown.x - 3).abs()) <= 1 && ((thrown.y - 3).abs()) <= 1, isTrue);
    // Fora do mapa: nada.
    expect(m.dropItem(-1, 0, {'id': 'd', 'name': 'X'}), isNull);
    // Vazia some; o JSON guarda o bloqueio.
    a.locked = true;
    final back = TableMap.fromJson(m.toJson());
    expect(back.chests.firstWhere((c) => c.id == a.id).locked, isTrue);
    thrown.items.clear();
    expect(m.pruneDrops(), isTrue);
    expect(m.chests, hasLength(1));
  });

  test('bloqueado pelo mestre: jogador olha mas não pega', () {
    final t = ChestTable();
    t.box.tile = dropTile;
    t.box.items.add({'id': 'p', 'name': 'Poção', 'kind': 'consumable', 'qty': 1});
    t.token
      ..characterId = t.a.id
      ..x = 5
      ..y = 5;
    Map<String, dynamic> take(String id) => buildOp(
          opId: id,
          kind: StashOpKind.give,
          by: 'ana',
          from: t.place,
          itemId: 'p',
          moves: [(StashPlace.character(t.a.id), 1)],
          revs: currentRevs(t.ctx(), t.place),
          mode: t.mode,
        );
    t.box.locked = true;
    expect(t.run(take('o1')).error, 'chest.err.locked');
    t.box.locked = false;
    final r = t.run(take('o2'));
    expect(r.ok, isTrue, reason: r.error);
    expect(t.box.items, isEmpty);
  });
}
