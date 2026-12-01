import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/table/dungeon.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/world/world_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('grade hexagonal', () {
    final m = TableMap(id: 'h', name: 'h', width: 10, height: 10)..grid = 'hex';

    test('centro e clique voltam para a mesma casa', () {
      for (var y = 0; y < 10; y++) {
        for (var x = 0; x < 10; x++) {
          expect(m.cellAt(m.center(x, y)), Point(x, y));
        }
      }
    });

    test('distância hexagonal', () {
      expect(m.distance(0, 0, 0, 0), 0);
      expect(m.distance(0, 0, 1, 0), 1);
      expect(m.distance(0, 0, 0, 1), 1); // vizinho da linha deslocada
      expect(m.distance(0, 0, 3, 0), 3);
      expect(m.distance(2, 2, 2, 6), 4);
    });

    test('linha liga início e fim com casas vizinhas', () {
      final l = m.line(0, 0, 6, 5);
      expect(l.first, const Point(0, 0));
      expect(l.last, const Point(6, 5));
      for (var i = 1; i < l.length; i++) {
        expect(m.distance(l[i - 1].x, l[i - 1].y, l[i].x, l[i].y), 1);
      }
    });

    test('grade salva e carrega', () {
      expect(TableMap.fromJson(m.toJson()).hex, isTrue);
    });
  });

  group('gerador de masmorras', () {
    for (final seed in [1, 2, 3, 42, 99]) {
      test('salas >= 3x3, corredores >= 1x2, tudo conectado (seed $seed)', () {
        final m = TableMap(id: 'd', name: 'd', width: 40, height: 30);
        final r = generateDungeon(m, seed: seed);
        expect(r.rooms.length, greaterThanOrEqualTo(2));
        expect(r.corridors, isNotEmpty);
        for (final room in r.rooms) {
          expect(room.w >= 3 && room.h >= 3, isTrue);
        }
        for (final c in r.corridors) {
          expect(min(c.w, c.h) >= 1 && max(c.w, c.h) >= 2, isTrue);
        }
        // Piso conectado (sala, corredor, sala...).
        final floor = <Point<int>>{
          for (var y = 0; y < m.height; y++)
            for (var x = 0; x < m.width; x++)
              if (m.tiles[m.key(x, y)] == 'stone') Point(x, y),
        };
        final seen = <Point<int>>{floor.first};
        final queue = [floor.first];
        while (queue.isNotEmpty) {
          final p = queue.removeLast();
          for (final d in const [Point(1, 0), Point(-1, 0), Point(0, 1), Point(0, -1)]) {
            final n = p + d;
            if (floor.contains(n) && seen.add(n)) queue.add(n);
          }
        }
        expect(seen.length, floor.length);
        // Piso nunca encosta no vazio: sempre há parede no meio.
        for (final p in floor) {
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              expect(m.tiles[m.key(p.x + dx, p.y + dy)], isNot('void'));
            }
          }
        }
      });
    }

    test('tokens vão para o piso', () {
      final m = TableMap(id: 'd', name: 'd', width: 30, height: 30);
      m.tokens.add(MapToken(id: 't', name: 'A', x: 0, y: 0));
      generateDungeon(m, seed: 5);
      final t = m.tokens.first;
      expect(m.tiles[m.key(t.x, t.y)], 'stone');
    });
  });

  testWidgets('mapa estelar mostra todos os tipos de ponto celeste e o marcador', (tester) async {
    final world = WorldState(<String, dynamic>{
      'world': {
        'planets': [
          {'id': 'a', 'name': 'Absalom', 'x': 0.1, 'y': 0.1, 'size': 22},
          {'id': 'n', 'name': 'Nuvem', 'kind': 'nebula', 'x': 0.9, 'y': 0.9, 'size': 70},
          {'id': 'b', 'name': 'Poço', 'kind': 'blackhole', 'x': 0.5, 'y': 0.5, 'size': 26},
          {'id': 'w1', 'name': 'W1', 'kind': 'wormhole', 'x': 0.2, 'y': 0.8, 'link': 'w2'},
          {'id': 'w2', 'name': 'W2', 'kind': 'wormhole', 'x': 0.8, 'y': 0.2, 'link': 'w1'},
        ],
        'partyAt': 'a',
      },
    });
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(body: WorldMapView(world: world, stars: true, isDm: false, onChanged: () {})),
      ),
    ));
    await tester.pump();
    for (final n in ['Absalom', 'Nuvem', 'Poço', 'W1', 'W2']) {
      expect(find.text(n), findsOneWidget);
    }
    expect(find.byType(CelestialBody), findsNWidgets(5));
    expect(laneColor('common'), const Color(0xFFFFFFFF));
    expect(laneColor('commercial').g > laneColor('commercial').r, isTrue);
    expect(laneColor('military').r > laneColor('military').g, isTrue);
  });
}
