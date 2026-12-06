import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/map_generator.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

TableMap blank([int w = 10, int h = 10]) => TableMap(id: 'm', name: 'M', width: w, height: h);

void main() {
  const c = TableMap.cell;

  test('muro fino na borda da casa bloqueia passo e visão, mas não a casa', () {
    final m = blank();
    // Muro vertical em x = 5 casas, de y 0 a 10.
    m.walls.add(WallLine(id: 'w', tile: 'wall/stone_brick', pts: [const Offset(5 * c, 0), const Offset(5 * c, 10 * c)]));
    m.layersChanged();
    expect(m.canEnter(4, 3), isTrue);
    expect(m.canEnter(5, 3), isTrue);
    expect(m.stepBlocked(4, 3, 5, 3), isTrue);
    expect(m.pathClear(2, 3, 8, 3), isFalse);
    expect(m.pathClear(2, 3, 4, 6), isTrue);
    expect(hasLineOfSight(m, 2, 3, 8, 3), isFalse);
    expect(visibleCells(m, [MapToken(id: 't', x: 1, y: 1, name: 'A')]).contains(m.key(8, 1)), isFalse);
  });

  test('muro grosso cobrindo 40% da casa a torna sólida', () {
    final m = blank();
    m.walls.add(WallLine(
        id: 'w', tile: 'wall/stone_brick', pts: [const Offset(0, 3.5 * c), const Offset(10 * c, 3.5 * c)], thickness: 2));
    m.layersChanged();
    expect(m.canEnter(4, 3), isFalse); // 24 px de 48 = 50%
    expect(m.canEnter(4, 3, translucent: true), isTrue);
    expect(m.canEnter(4, 5), isTrue);
  });

  test('vidro bloqueia movimento mas deixa ver', () {
    final m = blank();
    m.walls.add(WallLine(id: 'w', tile: 'wall/glass_panel', pts: [const Offset(5 * c, 0), const Offset(5 * c, 10 * c)]));
    m.layersChanged();
    expect(m.pathClear(2, 3, 8, 3), isFalse);
    expect(hasLineOfSight(m, 2, 3, 8, 3), isTrue);
  });

  test('porta fechada bloqueia, aberta deixa passar; alcance de 1 casa', () {
    final m = blank();
    m.walls.add(WallLine(id: 'a', tile: 'wall/stone_brick', pts: [const Offset(5 * c, 0), const Offset(5 * c, 4 * c)]));
    m.walls.add(WallLine(id: 'b', tile: 'wall/stone_brick', pts: [const Offset(5 * c, 5 * c), const Offset(5 * c, 10 * c)]));
    final d = DoorObj(id: 'd', tile: 'door/wooden', a: const Offset(5 * c, 4 * c), b: const Offset(5 * c, 5 * c));
    m.doors.add(d);
    m.layersChanged();
    expect(m.pathClear(3, 4, 7, 4), isFalse);
    expect(hasLineOfSight(m, 3, 4, 7, 4), isFalse);
    d.open = true;
    m.layersChanged();
    expect(m.pathClear(3, 4, 7, 4), isTrue);
    expect(m.nearDoor(d, 4, 4), isTrue);
    expect(m.nearDoor(d, 6, 4), isTrue);
    expect(m.nearDoor(d, 2, 4), isFalse);
    expect(m.doorAt(const Offset(5 * c + 3, 4.5 * c))?.id, 'd');
  });

  test('camadas vão e voltam do JSON', () {
    final m = blank();
    m.floors.add(FloorShape(id: 'f', tile: 'floor/green_grass', kind: 'circle', pts: [const Offset(10, 20)], r: 30));
    m.walls.add(WallLine(id: 'w', tile: 'wall/red_brick', pts: [Offset.zero, const Offset(10, 0), const Offset(10, 10)], curve: true, thickness: 1.5));
    m.doors.add(DoorObj(id: 'd', tile: 'door/elven', a: Offset.zero, b: const Offset(48, 0), isDouble: true, locked: true, side: -1));
    final back = TableMap.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);
    expect(back.floors.single.r, 30);
    expect(back.walls.single.curve, isTrue);
    expect(back.walls.single.thickness, 1.5);
    expect(back.doors.single.isDouble, isTrue);
    expect(back.doors.single.locked, isTrue);
    expect(back.doors.single.side, -1);
  });

  test('catálogo: toda textura existe e todo modo tem chão, muro e porta', () {
    for (final mode in genModes) {
      expect(tilesOf(TileLayer.floor, gen: mode), isNotEmpty, reason: mode);
      // Ao ar livre (gruta, tundra, deserto) não há muros nem portas.
      if (['gruta', 'tundra', 'deserto'].contains(mode)) continue;
      expect(tilesOf(TileLayer.wall, gen: mode), isNotEmpty, reason: mode);
      if (mode != 'caverna') expect(tilesOf(TileLayer.door, gen: mode), isNotEmpty, reason: mode);
    }
  });

  for (final mode in genModes) {
    test('gerador "$mode": borda (murada fora da cidade), piso e portas em vértices', () {
      for (final seed in [1, 2, 3, 7]) {
        final m = blank(36, 26);
        m.tokens.add(MapToken(id: 't', x: 0, y: 0, name: 'A'));
        final r = generateMap(m, mode, seed: seed);
        expect(r.floorCells, isNotEmpty);
        // Borda: um muro fechado com os 4 cantos perto dos cantos do mapa.
        final size = m.pixelSize;
        final walled = !['cidade', 'gruta', 'tundra', 'deserto'].contains(mode);
        expect(
            walled && m.walls.any((w) =>
                w.closed &&
                w.pts.length == 4 &&
                w.pts.any((p) => p.dx < 10 && p.dy < 10) &&
                w.pts.any((p) => p.dx > size.width - 10 && p.dy > size.height - 10)),
            walled);
        if (mode == 'cidade') {
          // Casas com piso de pedra ou madeira.
          final indoor = m.floors.where((f) => f.kind == 'rect').skip(1).map((f) => f.tile).toSet()
            ..removeWhere((id) => tileDef(id)?.roles.contains('road') == true && !id.contains('stone'));
          expect(indoor.difference({'floor/wooden_floor', 'floor/mossy_stone', 'floor/sandstone'}), isEmpty);
        }
        // Ninguém sai do mapa atravessando a borda.
        expect(m.stepBlocked(0, 0, -1, 0) || !m.canEnter(-1, 0), isTrue);
        // Portas presas em vértices de muro.
        for (final d in m.doors) {
          bool vertex(Offset p) => m.walls.any((w) => w.pts.any((v) => (v - p).distance < 1));
          expect(vertex(d.a) && vertex(d.b), isTrue, reason: '$mode/$seed');
        }
        // O token foi para uma casa de piso.
        final t = m.tokens.single;
        expect(r.floorCells.contains(m.key(t.x, t.y)), isTrue, reason: '$mode/$seed');
      }
    });
  }

  test('masmorra: com portas abertas dá para chegar a todas as salas', () {
    final m = blank(40, 30);
    final r = generateMap(m, 'masmorra', seed: 11);
    for (final d in m.doors) {
      d.open = true;
    }
    m.layersChanged();
    final start = r.floorCells.first;
    final seen = <int>{start};
    final queue = [start];
    while (queue.isNotEmpty) {
      final k = queue.removeLast();
      final x = k % m.width, y = k ~/ m.width;
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final nx = x + dx, ny = y + dy;
        final nk = m.key(nx, ny);
        if (!m.inside(nx, ny) || !r.floorCells.contains(nk) || seen.contains(nk)) continue;
        if (m.stepBlocked(x, y, nx, ny) || !m.canEnter(nx, ny)) continue;
        seen.add(nk);
        queue.add(nk);
      }
    }
    expect(seen.length / r.floorCells.length, greaterThan(0.95));
  });
  test('porta: tamanho da porta decide quem passa (5%, 10%, 20%, 2 casas)', () {
    const c = TableMap.cell;
    TableMap withDoor(double len, double thickness) {
      final m = TableMap(id: 'm', name: 'M', width: 10, height: 10);
      // Muro grosso (casas sólidas) com vão em y entre 4 e 4+len.
      m.walls.add(WallLine(id: 'a', tile: 'wall/stone_brick', pts: [const Offset(5.5 * c, 0), const Offset(5.5 * c, 4 * c)], thickness: 3));
      m.walls.add(WallLine(id: 'b', tile: 'wall/stone_brick', pts: [Offset(5.5 * c, 4 * c + len), Offset(5.5 * c, 10 * c)], thickness: 3));
      m.doors.add(DoorObj(id: 'd', tile: 'door/wooden', a: const Offset(5.5 * c, 4 * c), b: Offset(5.5 * c, 4 * c + len), open: true, thickness: thickness));
      m.layersChanged();
      return m;
    }

    // 1 casa × 12 px = 25% da casa: médias passam.
    var m = withDoor(c, 1);
    expect(m.pathClear(3, 4, 7, 4, size: 'medium'), isTrue);
    expect(m.pathClear(3, 4, 7, 4, size: 'large'), isFalse);
    expect(m.pathClear(3, 4, 7, 4, size: 'huge'), isFalse);
    // 1 casa × 6 px = 12,5%: pequenas sim, médias não.
    m = withDoor(c, 0.5);
    expect(m.pathClear(3, 4, 7, 4, size: 'small'), isTrue);
    expect(m.pathClear(3, 4, 7, 4, size: 'medium'), isFalse);
    expect(m.pathClear(3, 4, 7, 4, size: 'tiny'), isTrue);
    // Porta de 2 casas: grandes passam.
    m = withDoor(2 * c, 1);
    expect(m.doors.single.fits('large', c), isTrue);
    expect(m.doors.single.fits('gargantuan', c), isFalse);
  });

  test('porta aberta: clicar na imagem girada também acha a porta', () {
    final m = blank();
    const c = TableMap.cell;
    final d = DoorObj(id: 'd', tile: 'door/wooden', a: const Offset(2 * c, 2 * c), b: const Offset(3 * c, 2 * c), side: 1);
    m.doors.add(d);
    final leafTip = d.leaves.first.$2; // fechada: na linha do vão
    expect((leafTip - d.b).distance, lessThan(0.01));
    d.open = true;
    final (f, t) = d.leaves.first;
    expect((f - d.a).distance, lessThan(0.01));
    final onLeaf = (f + t) / 2;
    expect((onLeaf - d.mid).distance, greaterThan(20)); // longe do vão
    expect(m.doorAt(onLeaf, tol: 16), d);
    expect(m.doorAt(d.mid, tol: 16), d); // o vão continua valendo
  });

  test('Vazio (espaço): casas ficam intransitáveis e o pincel suave é salvo', () {
    final m = blank();
    m.floors.add(FloorShape(id: 'g', tile: 'floor/green_grass', kind: 'rect', pts: [Offset.zero, const Offset(480, 480)]));
    m.floors.add(FloorShape(id: 's', tile: spaceTile, kind: 'rect', pts: [Offset.zero, const Offset(96, 96)]));
    m.floors.add(FloorShape(id: 'p', tile: 'floor/wooden_floor', kind: 'stroke', pts: [const Offset(24, 24)], r: 20, soft: true));
    m.layersChanged();
    expect(m.hasSpace, isTrue);
    expect(m.canEnter(0, 0), isTrue); // tábua pintada por cima do vazio
    expect(m.canEnter(1, 1), isFalse);
    expect(m.canEnter(3, 3), isTrue);
    final back = FloorShape.fromJson(m.floors.last.toJson());
    expect(back.soft, isTrue);
  });
}
