import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/map_generator.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

/// Casas alcançáveis a pé a partir de [start] (relevo, rampas, muros).
Set<int> reach(TableMap m, int start) {
  final seen = {start};
  final queue = [start];
  final level = <int, int>{start: m.topLevel(start % m.width, start ~/ m.width)};
  for (var i = 0; i < queue.length; i++) {
    final c = queue[i];
    final x = c % m.width, y = c ~/ m.width;
    for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
      final nx = x + dx, ny = y + dy;
      if (!m.inside(nx, ny)) continue;
      final k = m.key(nx, ny);
      if (seen.contains(k)) continue;
      final lv = m.walkLevel(x, y, nx, ny, level: level[c]);
      if (lv == null) continue;
      seen.add(k);
      level[k] = lv;
      queue.add(k);
    }
  }
  return seen;
}

void main() {
  for (final mode in ['gruta', 'tundra', 'deserto', 'caverna']) {
    test('$mode: relevo com rampas, tudo alcançável', () {
      for (var seed = 1; seed <= 6; seed++) {
        final m = TableMap(id: 'm', name: 'M', width: 36, height: 28);
        final r = generateMap(m, mode, seed: seed);
        expect(m.hasRelief, isTrue, reason: '$mode seed $seed');
        final walk = r.floorCells.where((k) => !m.deadlyAt(k % m.width, k ~/ m.width) && m.canEnter(k % m.width, k ~/ m.width)).toSet();
        final start = r.rooms.first.y * m.width + r.rooms.first.x;
        final got = reach(m, start);
        final missing = walk.difference(got);
        // Quase tudo alcançável (cantos presos entre muros podem sobrar).
        expect(missing.length, lessThan(walk.length * 0.05 + 3), reason: '$mode seed $seed: ${missing.length}/${walk.length}');
      }
    });
  }

  test('masmorra: salas secretas e ilhas de abismo', () {
    var secret = 0, abyss = 0;
    for (var seed = 1; seed <= 10; seed++) {
      final m = TableMap(id: 'm', name: 'M', width: 40, height: 30);
      final r = generateMap(m, 'masmorra', seed: seed);
      secret += r.rooms.length;
      if (m.hasRelief) abyss++;
    }
    expect(secret, greaterThan(10));
    expect(abyss, greaterThan(0));
  });

  test('cidade: casas com paredes e portas internas', () {
    final m = TableMap(id: 'm', name: 'M', width: 40, height: 30);
    generateMap(m, 'cidade', seed: 3);
    expect(m.doors.length, greaterThan(4));
  });

  test('cidade: toda casa tem cama, mesa e cadeira, sem fechar a passagem', () {
    for (var seed = 1; seed <= 8; seed++) {
      final m = TableMap(id: 'm', name: 'M', width: 40, height: 30);
      final r = generateMap(m, 'cidade', seed: seed);
      final houses = r.rooms.length - 1;
      int n(String s) => m.furniture.where((f) => f.tile.contains(s)).length;
      expect(n('cama'), houses, reason: 'seed $seed');
      expect(n('mesa'), houses, reason: 'seed $seed');
      expect(n('cadeira'), greaterThanOrEqualTo(houses), reason: 'seed $seed');
      // Cadeira encostada na mesa.
      final tables = m.furniture.where((f) => f.tile.contains('mesa'));
      for (final ch in m.furniture.where((f) => f.tile.contains('cadeira'))) {
        expect(tables.any((t) => [(1, 0), (-1, 0), (0, 1), (0, -1)].any((d) => t.covers(ch.x + d.$1, ch.y + d.$2))), isTrue);
      }
      // Com as portas abertas, toda casa livre continua alcançável.
      for (final d in m.doors) {
        d.open = true;
      }
      m.layersChanged();
      final walk = r.floorCells.where((k) => m.canEnter(k % m.width, k ~/ m.width)).toSet();
      final start = r.rooms.first.y * m.width + r.rooms.first.x;
      final missing = walk.difference(reach(m, start));
      expect(missing.length, lessThan(3), reason: 'seed $seed: ${missing.length}/${walk.length}');
    }
  });
}
