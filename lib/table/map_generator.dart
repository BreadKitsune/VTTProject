import 'dart:math';
import 'dart:ui' show Offset;

import 'dungeon.dart';
import 'table_map.dart';

/// Gerador aleatório de mapas por camadas (chão, muros e portas).
/// Modos: `cidade`, `masmorra`, `caverna`, `laboratorio`. A borda do mapa
/// sempre fica murada. Usa só tiles com a tag de geração do modo.
class MapGenResult {
  MapGenResult(this.floorCells, this.rooms);

  /// Casas por onde se anda (para testes e para posicionar tokens).
  final Set<int> floorCells;
  final List<DungeonRect> rooms;
}

const double _c = TableMap.cell;

MapGenResult generateMap(TableMap map, String mode, {int? seed}) {
  final rnd = Random(seed);
  map.grid = 'square'; // a planta é feita em quadrados
  map.floors.clear();
  map.walls.clear();
  map.doors.clear();
  map.tiles.clear();
  map.explored.clear();
  final r = switch (mode) {
    'cidade' => _city(map, rnd),
    'caverna' => _cave(map, rnd),
    'laboratorio' => _lab(map, rnd),
    _ => _dungeon(map, rnd),
  };
  // Borda murada (menos na cidade: a muralha da vila fica além do mapa).
  final borderTile = _pick(rnd, TileLayer.wall, mode, avoid: (t) => t.seeThrough)!;
  const inset = 6.0;
  final size = map.pixelSize;
  if (mode != 'cidade') {
    map.walls.add(
      WallLine(
        id: TableMap.newId(),
        tile: borderTile,
        pts: [
          const Offset(inset, inset),
          Offset(size.width - inset, inset),
          Offset(size.width - inset, size.height - inset),
          Offset(inset, size.height - inset),
        ],
        closed: true,
      ),
    );
  }
  map.layersChanged();
  map.lights.removeWhere((l) => !r.floorCells.contains(map.key(l.x, l.y)));
  if (r.floorCells.isNotEmpty) {
    placeTokens(map, r.rooms.isNotEmpty ? r.rooms.first : DungeonRect(0, 0, 1, 1), r.floorCells);
  }
  map.mood = mode == 'cidade' ? 'city' : 'exploration';
  return r;
}

String? _pick(Random rnd, TileLayer layer, String mode, {String? role, bool Function(TileDef)? avoid}) {
  var list = tilesOf(layer, gen: mode, role: role).where((t) => avoid == null || !avoid(t)).toList();
  if (list.isEmpty) list = tilesOf(layer, gen: mode).where((t) => avoid == null || !avoid(t)).toList();
  if (list.isEmpty) list = tilesOf(layer).toList();
  return list.isEmpty ? null : list[rnd.nextInt(list.length)].id;
}

// ---------------------------------------------------------------- Contornos

/// Contornos das regiões de piso (pontos da grade, em casas), com o piso à
/// direita de quem anda. Área > 0 = contorno externo; < 0 = buraco.
List<List<Point<int>>> traceLoops(int w, int h, bool Function(int x, int y) floor) {
  bool f(int x, int y) => x >= 0 && y >= 0 && x < w && y < h && floor(x, y);
  final out = <int, List<int>>{}; // ponto inicial → índices das arestas
  final edges = <(Point<int>, Point<int>)>[];
  void add(int ax, int ay, int bx, int by) {
    edges.add((Point(ax, ay), Point(bx, by)));
    (out[ay * (w + 1) + ax] ??= []).add(edges.length - 1);
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (!f(x, y)) continue;
      if (!f(x, y - 1)) add(x, y, x + 1, y);
      if (!f(x + 1, y)) add(x + 1, y, x + 1, y + 1);
      if (!f(x, y + 1)) add(x + 1, y + 1, x, y + 1);
      if (!f(x - 1, y)) add(x, y + 1, x, y);
    }
  }
  final used = List.filled(edges.length, false);
  final loops = <List<Point<int>>>[];
  for (var s = 0; s < edges.length; s++) {
    if (used[s]) continue;
    final pts = <Point<int>>[];
    var e = s;
    while (!used[e]) {
      used[e] = true;
      final (a, b) = edges[e];
      pts.add(a);
      final dir = b - a;
      final next = (out[b.y * (w + 1) + b.x] ?? const []).where((i) => !used[i]).toList();
      if (next.isEmpty) break;
      // Prefere virar à direita (separa casas que só se tocam na quina).
      int score(int i) {
        final d = edges[i].$2 - edges[i].$1;
        final cross = dir.x * d.y - dir.y * d.x;
        return cross > 0 ? 0 : (cross == 0 ? 1 : 2);
      }

      next.sort((i, j) => score(i).compareTo(score(j)));
      e = next.first;
    }
    // Só os cantos (onde a direção muda).
    final corners = <Point<int>>[];
    for (var i = 0; i < pts.length; i++) {
      final prev = pts[(i - 1 + pts.length) % pts.length], cur = pts[i], nxt = pts[(i + 1) % pts.length];
      final d1 = cur - prev, d2 = nxt - cur;
      if (d1.x * d2.y - d1.y * d2.x != 0) corners.add(cur);
    }
    if (corners.length >= 3) loops.add(corners);
  }
  return loops;
}

double _area(List<Offset> p) {
  var a = 0.0;
  for (var i = 0; i < p.length; i++) {
    final q = p[i], r = p[(i + 1) % p.length];
    a += q.dx * r.dy - r.dx * q.dy;
  }
  return a / 2;
}

/// Corta os cantos marcados como redondos (escadinha vira diagonal).
List<Offset> _cutCorners(List<Point<int>> loop, bool Function(Point<int>) round) {
  final pts = [for (final p in loop) Offset(p.x * _c, p.y * _c)];
  final out = <Offset>[];
  for (var i = 0; i < pts.length; i++) {
    final cur = pts[i];
    if (!round(loop[i])) {
      out.add(cur);
      continue;
    }
    final prev = pts[(i - 1 + pts.length) % pts.length], nxt = pts[(i + 1) % pts.length];
    final d1 = min(_c / 2, (prev - cur).distance / 2), d2 = min(_c / 2, (nxt - cur).distance / 2);
    out
      ..add(cur + (prev - cur) / (prev - cur).distance * d1)
      ..add(cur + (nxt - cur) / (nxt - cur).distance * d2);
  }
  return _simplify(out);
}

/// Tira pontos repetidos e pontos no meio de uma reta.
List<Offset> _simplify(List<Offset> pts) {
  var list = <Offset>[];
  for (final p in pts) {
    if (list.isEmpty || (list.last - p).distance > 0.5) list.add(p);
  }
  if (list.length > 1 && (list.first - list.last).distance <= 0.5) list.removeLast();
  var changed = true;
  while (changed && list.length > 3) {
    changed = false;
    final keep = <Offset>[];
    for (var i = 0; i < list.length; i++) {
      final a = list[(i - 1 + list.length) % list.length], b = list[i], c = list[(i + 1) % list.length];
      final cross = (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
      if (cross.abs() < 1e-3) {
        changed = true;
        continue;
      }
      keep.add(b);
    }
    list = keep;
  }
  return list;
}

/// Muros e chão a partir da máscara de piso. [roundAt] diz quais casas são
/// redondas (salas circulares, cavernas); [jitter] deixa o contorno irregular.
List<List<Offset>> _buildFromMask(
  TableMap map,
  Random rnd, {
  required Set<int> floor,
  required String wallTile,
  required String floorTile,
  required String baseTile,
  bool Function(int x, int y)? roundAt,
  double jitter = 0,
}) {
  final w = map.width, h = map.height;
  map.floors.add(
    FloorShape(id: TableMap.newId(), tile: baseTile, kind: 'rect', pts: [Offset.zero, Offset(w * _c, h * _c)]),
  );
  final loops = traceLoops(w, h, (x, y) => floor.contains(y * w + x));
  bool roundCorner(Point<int> p) {
    if (roundAt == null) return false;
    for (final (dx, dy) in const [(-1, -1), (0, -1), (-1, 0), (0, 0)]) {
      final x = p.x + dx, y = p.y + dy;
      if (x >= 0 && y >= 0 && x < w && y < h && floor.contains(y * w + x) && roundAt(x, y)) return true;
    }
    return false;
  }

  final shapes = <List<Offset>>[];
  final outer = <List<Offset>>[], holes = <List<Offset>>[];
  for (final loop in loops) {
    var pts = _cutCorners(loop, roundCorner);
    if (jitter > 0) {
      pts = [for (final p in pts) p + Offset((rnd.nextDouble() * 2 - 1) * jitter, (rnd.nextDouble() * 2 - 1) * jitter)];
    }
    if (pts.length < 3) continue;
    (_area(pts) > 0 ? outer : holes).add(pts);
    shapes.add(pts);
    map.walls.add(WallLine(id: TableMap.newId(), tile: wallTile, pts: pts, closed: true));
  }
  for (final p in outer) {
    map.floors.add(FloorShape(id: TableMap.newId(), tile: floorTile, kind: 'poly', pts: p));
  }
  for (final p in holes) {
    map.floors.add(FloorShape(id: TableMap.newId(), tile: baseTile, kind: 'poly', pts: p));
  }
  return shapes;
}

/// Vértices de todos os muros (para prender portas só em vértices).
bool _isVertex(TableMap map, Offset p) => map.walls.any((w) => w.pts.any((v) => (v - p).distance < 1));

/// Porta na boca de um corredor/vão: segmento a→b entre dois vértices.
void _door(TableMap map, Random rnd, Offset a, Offset b, String tile, {bool lockedChance = false}) {
  if (!_isVertex(map, a) || !_isVertex(map, b)) return;
  if (map.doors.any((d) => (d.mid - (a + b) / 2).distance < 2)) return;
  map.doors.add(
    DoorObj(
      id: TableMap.newId(),
      tile: tile,
      a: a,
      b: b,
      side: rnd.nextBool() ? 1 : -1,
      locked: lockedChance && rnd.nextDouble() < 0.15,
    ),
  );
}

/// Bocas dos corredores (entre a ponta do corredor e a casa vizinha de piso).
void _corridorDoors(
  TableMap map,
  Random rnd,
  List<DungeonRect> corridors,
  Set<int> floor,
  String tile,
  double chance, {
  bool lockedChance = false,
}) {
  final w = map.width;
  bool fl(int x, int y) => x >= 0 && y >= 0 && x < w && y < map.height && floor.contains(y * w + x);
  for (final c in corridors) {
    if (c.h == 1) {
      // Horizontal: bocas à esquerda e à direita.
      if (fl(c.x - 1, c.y) && rnd.nextDouble() < chance) {
        _door(map, rnd, Offset(c.x * _c, c.y * _c), Offset(c.x * _c, (c.y + 1) * _c), tile, lockedChance: lockedChance);
      }
      if (fl(c.x + c.w, c.y) && rnd.nextDouble() < chance) {
        _door(
          map,
          rnd,
          Offset((c.x + c.w) * _c, c.y * _c),
          Offset((c.x + c.w) * _c, (c.y + 1) * _c),
          tile,
          lockedChance: lockedChance,
        );
      }
    } else if (c.w == 1) {
      if (fl(c.x, c.y - 1) && rnd.nextDouble() < chance) {
        _door(map, rnd, Offset(c.x * _c, c.y * _c), Offset((c.x + 1) * _c, c.y * _c), tile, lockedChance: lockedChance);
      }
      if (fl(c.x, c.y + c.h) && rnd.nextDouble() < chance) {
        _door(
          map,
          rnd,
          Offset(c.x * _c, (c.y + c.h) * _c),
          Offset((c.x + 1) * _c, (c.y + c.h) * _c),
          tile,
          lockedChance: lockedChance,
        );
      }
    }
  }
}

// ---------------------------------------------------------------- Masmorra

MapGenResult _dungeon(TableMap map, Random rnd) {
  final layout = dungeonLayout(map, rnd, extraRoomChance: 0.3);
  final w = map.width;
  final floor = {...layout.floorCells};
  // Algumas salas grandes viram circulares (o corredor é levado até o centro).
  final round = <int>{};
  for (final r in layout.rooms.skip(1)) {
    if (r.w < 5 || r.h < 5 || rnd.nextDouble() > 0.45) continue;
    final cx = r.x + r.w / 2, cy = r.y + r.h / 2, rad = min(r.w, r.h) / 2;
    for (var y = r.y; y < r.y + r.h; y++) {
      for (var x = r.x; x < r.x + r.w; x++) {
        final k = y * w + x;
        final inside = pow(x + 0.5 - cx, 2) + pow(y + 0.5 - cy, 2) <= rad * rad;
        if (inside) {
          round.add(k);
        } else if (!layout.corridors.any((c) => c.contains(x, y))) {
          floor.remove(k);
        }
      }
    }
    // Liga as pontas de corredor que encostavam na sala ao centro dela.
    for (final c in layout.corridors) {
      for (final (ex, ey) in [(c.x - 1, c.y), (c.x + c.w, c.y), (c.x, c.y - 1), (c.x, c.y + c.h)]) {
        if (!r.contains(ex, ey)) continue;
        var x = ex, y = ey;
        final mx = r.x + r.w ~/ 2, my = r.y + r.h ~/ 2;
        while (x != mx || y != my) {
          floor.add(y * w + x);
          if (round.contains(y * w + x)) break;
          if (x != mx && (c.h == 1 || y == my)) {
            x += x < mx ? 1 : -1;
          } else {
            y += y < my ? 1 : -1;
          }
        }
      }
    }
  }
  final wallTile = _pick(rnd, TileLayer.wall, 'masmorra', avoid: (t) => t.seeThrough)!;
  final floorTile = _pick(rnd, TileLayer.floor, 'masmorra', role: 'indoor')!;
  _buildFromMask(
    map,
    rnd,
    floor: floor,
    wallTile: wallTile,
    floorTile: floorTile,
    baseTile: 'wall/dark_dungeon',
    roundAt: (x, y) => round.contains(y * w + x),
  );
  // Algumas salas com piso de destaque.
  final accent = _pick(rnd, TileLayer.floor, 'masmorra', role: 'accent');
  for (final r in layout.rooms) {
    if (accent == null || rnd.nextDouble() > 0.25 || round.contains(r.y * w + r.x)) continue;
    if (round.any((k) => r.contains(k % w, k ~/ w))) continue;
    map.floors.add(
      FloorShape(
        id: TableMap.newId(),
        tile: accent,
        kind: 'rect',
        pts: [Offset(r.x * _c, r.y * _c), Offset((r.x + r.w) * _c, (r.y + r.h) * _c)],
      ),
    );
  }
  _corridorDoors(map, rnd, layout.corridors, floor, _pick(rnd, TileLayer.door, 'masmorra')!, 0.6, lockedChance: true);
  return MapGenResult(floor, layout.rooms);
}

// ---------------------------------------------------------------- Caverna

MapGenResult _cave(TableMap map, Random rnd) {
  final w = map.width, h = map.height;
  var rock = List.generate(w * h, (k) {
    final x = k % w, y = k ~/ w;
    if (x == 0 || y == 0 || x == w - 1 || y == h - 1) return true;
    return rnd.nextDouble() < 0.45;
  });
  int walls(List<bool> g, int x, int y) {
    var n = 0;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (dx == 0 && dy == 0) continue;
        final nx = x + dx, ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= w || ny >= h || g[ny * w + nx]) n++;
      }
    }
    return n;
  }

  for (var i = 0; i < 5; i++) {
    rock = List.generate(w * h, (k) {
      final x = k % w, y = k ~/ w;
      if (x == 0 || y == 0 || x == w - 1 || y == h - 1) return true;
      final n = walls(rock, x, y);
      return n >= 5 || (n == 0 && i < 2);
    });
  }
  // Fica só a maior região conectada.
  final seen = <int>{};
  var best = <int>{};
  for (var k = 0; k < w * h; k++) {
    if (rock[k] || seen.contains(k)) continue;
    final region = <int>{k};
    final queue = [k];
    seen.add(k);
    while (queue.isNotEmpty) {
      final c = queue.removeLast();
      final x = c % w, y = c ~/ w;
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final nx = x + dx, ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final nk = ny * w + nx;
        if (rock[nk] || !seen.add(nk)) continue;
        region.add(nk);
        queue.add(nk);
      }
    }
    if (region.length > best.length) best = region;
  }
  if (best.length < 6) {
    // Mapa pequeno demais: um salão no meio.
    best = {
      for (var y = 1; y < h - 1; y++)
        for (var x = 1; x < w - 1; x++) y * w + x,
    };
  }
  final floor = best;
  _buildFromMask(
    map,
    rnd,
    floor: floor,
    wallTile: _pick(rnd, TileLayer.wall, 'caverna', avoid: (t) => t.seeThrough)!,
    floorTile: _pick(rnd, TileLayer.floor, 'caverna', role: 'outdoor')!,
    baseTile: 'wall/cave_rock',
    roundAt: (_, _) => true,
    jitter: _c * 0.12,
  );
  // Abismos (perigo): manchas de "Abismo" no meio do piso, longe das bordas.
  final inner = floor.where((k) {
    final x = k % w, y = k ~/ w;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (!floor.contains((y + dy) * w + x + dx)) return false;
      }
    }
    return true;
  }).toList();
  final chasms = min(3, inner.length ~/ 40);
  final walk = {...floor};
  for (var i = 0; i < chasms; i++) {
    final c = inner[rnd.nextInt(inner.length)];
    final size = 2 + rnd.nextInt(4);
    var k = c;
    for (var s = 0; s < size; s++) {
      if (!inner.contains(k)) break;
      map.tiles[k] = 'chasm';
      walk.remove(k);
      final (dx, dy) = const [(1, 0), (-1, 0), (0, 1), (0, -1)][rnd.nextInt(4)];
      k = (k ~/ w + dy) * w + (k % w + dx);
    }
  }
  // Ponto de partida: a casa de piso mais à esquerda/acima.
  final start = walk.isEmpty ? 0 : walk.reduce((a, b) => (a % w + a ~/ w) <= (b % w + b ~/ w) ? a : b);
  return MapGenResult(walk, [DungeonRect(start % w, start ~/ w, 1, 1)]);
}

// ---------------------------------------------------------------- Laboratório

MapGenResult _lab(TableMap map, Random rnd) {
  final w = map.width, h = map.height;
  final floor = <int>{};
  void carve(int x0, int y0, int rw, int rh) {
    for (var y = max(1, y0); y < min(h - 1, y0 + rh); y++) {
      for (var x = max(1, x0); x < min(w - 1, x0 + rw); x++) {
        floor.add(y * w + x);
      }
    }
  }

  // Corredores principais de 2 casas em grade.
  final xs = <int>[], ys = <int>[];
  for (var x = 1 + 6 + rnd.nextInt(3); x < w - 4; x += 8 + rnd.nextInt(4)) {
    xs.add(x);
  }
  for (var y = 1 + 5 + rnd.nextInt(3); y < h - 4; y += 7 + rnd.nextInt(3)) {
    ys.add(y);
  }
  if (xs.isEmpty) xs.add(w ~/ 2 - 1);
  if (ys.isEmpty) ys.add(h ~/ 2 - 1);
  for (final x in xs) {
    carve(x, 1, 2, h - 2);
  }
  for (final y in ys) {
    carve(1, y, w - 2, 2);
  }
  // Salas entre os corredores (afastadas 1 casa = parede grossa).
  final rooms = <DungeonRect>[];
  final colEdges = [
    0,
    ...xs.expand((x) => [x, x + 2]),
    w,
  ];
  final rowEdges = [
    0,
    ...ys.expand((y) => [y, y + 2]),
    h,
  ];
  final mouths = <(Offset, Offset, bool)>[]; // a, b, vidro?
  for (var cy = 0; cy + 1 < rowEdges.length; cy += 2) {
    for (var cx = 0; cx + 1 < colEdges.length; cx += 2) {
      final bx0 = colEdges[cx] + 1, bx1 = colEdges[cx + 1] - 1; // limites do bloco (sem a parede)
      final by0 = rowEdges[cy] + 1, by1 = rowEdges[cy + 1] - 1;
      final rx0 = max(1, bx0 + (cx == 0 ? 0 : 0)), ry0 = max(1, by0);
      final rx1 = min(w - 1, bx1), ry1 = min(h - 1, by1);
      final rw = rx1 - rx0, rh = ry1 - ry0;
      if (rw < 3 || rh < 3) continue;
      final room = DungeonRect(rx0, ry0, rw, rh);
      rooms.add(room);
      carve(rx0, ry0, rw, rh);
      // Vão até um corredor vizinho (porta) e talvez uma janela de vidro.
      final options = <(int, int, int, int)>[]; // casa do vão (x,y) e direção
      if (colEdges[cx + 1] < w && xs.contains(colEdges[cx + 1])) {
        options.add((rx1, ry0 + 1 + rnd.nextInt(max(1, rh - 2)), 1, 0));
      }
      if (cx > 0 && xs.contains(colEdges[cx] - 2)) options.add((rx0 - 1, ry0 + 1 + rnd.nextInt(max(1, rh - 2)), -1, 0));
      if (rowEdges[cy + 1] < h && ys.contains(rowEdges[cy + 1])) {
        options.add((rx0 + 1 + rnd.nextInt(max(1, rw - 2)), ry1, 0, 1));
      }
      if (cy > 0 && ys.contains(rowEdges[cy] - 2)) options.add((rx0 + 1 + rnd.nextInt(max(1, rw - 2)), ry0 - 1, 0, -1));
      options.shuffle(rnd);
      for (var i = 0; i < options.length && i < 2; i++) {
        final (gx, gy, dx, dy) = options[i];
        floor.add(gy * w + gx); // vão na parede
        // Boca entre o vão e a sala.
        final Offset a, b;
        if (dx != 0) {
          final lineX = (dx > 0 ? gx : gx + 1) * _c;
          a = Offset(lineX, gy * _c);
          b = Offset(lineX, (gy + 1) * _c);
        } else {
          final lineY = (dy > 0 ? gy : gy + 1) * _c;
          a = Offset(gx * _c, lineY);
          b = Offset((gx + 1) * _c, lineY);
        }
        mouths.add((a, b, i == 1 && rnd.nextDouble() < 0.6));
      }
    }
  }
  final wallTile = _pick(rnd, TileLayer.wall, 'laboratorio', avoid: (t) => t.seeThrough)!;
  _buildFromMask(
    map,
    rnd,
    floor: floor,
    wallTile: wallTile,
    floorTile: _pick(rnd, TileLayer.floor, 'laboratorio', role: 'road')!,
    baseTile: 'wall/scifi_steel',
  );
  // Salas com piso próprio.
  for (final r in rooms) {
    final t = _pick(rnd, TileLayer.floor, 'laboratorio', role: 'indoor')!;
    map.floors.add(
      FloorShape(
        id: TableMap.newId(),
        tile: t,
        kind: 'rect',
        pts: [Offset(r.x * _c, r.y * _c), Offset((r.x + r.w) * _c, (r.y + r.h) * _c)],
      ),
    );
  }
  final doorTile = _pick(rnd, TileLayer.door, 'laboratorio')!;
  final glass = tilesOf(TileLayer.wall, gen: 'laboratorio').where((t) => t.seeThrough).firstOrNull?.id;
  for (final (a, b, isGlass) in mouths) {
    if (isGlass && glass != null && _isVertex(map, a) && _isVertex(map, b)) {
      map.walls.add(WallLine(id: TableMap.newId(), tile: glass, pts: [a, b]));
    } else {
      _door(map, rnd, a, b, doorTile, lockedChance: true);
    }
  }
  if (rooms.isEmpty) rooms.add(DungeonRect(1, 1, 1, 1));
  return MapGenResult(floor, rooms);
}

// ---------------------------------------------------------------- Cidade

MapGenResult _city(TableMap map, Random rnd) {
  final w = map.width, h = map.height;
  final grass = _pick(rnd, TileLayer.floor, 'cidade', role: 'outdoor')!;
  final road = _pick(rnd, TileLayer.floor, 'cidade', role: 'road')!;
  map.floors.add(
    FloorShape(id: TableMap.newId(), tile: grass, kind: 'rect', pts: [Offset.zero, Offset(w * _c, h * _c)]),
  );
  // Ruas de terra (2 casas): uma ou duas em cada direção.
  final roadCells = <int>{};
  void roadRect(int x, int y, int rw, int rh) {
    map.floors.add(
      FloorShape(
        id: TableMap.newId(),
        tile: road,
        kind: 'rect',
        pts: [Offset(x * _c, y * _c), Offset((x + rw) * _c, (y + rh) * _c)],
      ),
    );
    for (var yy = y; yy < y + rh; yy++) {
      for (var xx = x; xx < x + rw; xx++) {
        roadCells.add(yy * w + xx);
      }
    }
  }

  final hRoads = h >= 18 ? 2 : 1, vRoads = w >= 24 ? 2 : 1;
  for (var i = 0; i < hRoads; i++) {
    final y = ((i + 1) * h / (hRoads + 1)).round() - 1 + rnd.nextInt(3) - 1;
    roadRect(0, y.clamp(1, h - 3), w, 2);
  }
  for (var i = 0; i < vRoads; i++) {
    final x = ((i + 1) * w / (vRoads + 1)).round() - 1 + rnd.nextInt(3) - 1;
    roadRect(x.clamp(1, w - 3), 0, 2, h);
  }
  // Casas: retângulos fora das ruas, com 1 casa de folga.
  final taken = <int>{...roadCells};
  final houses = <DungeonRect>[];
  final wallTile = _pick(rnd, TileLayer.wall, 'cidade', avoid: (t) => t.seeThrough)!;
  final glass = tilesOf(TileLayer.wall, gen: 'cidade').where((t) => t.seeThrough).firstOrNull?.id;
  final doorTile = _pick(rnd, TileLayer.door, 'cidade')!;
  // Piso das casas: sempre pedra ou madeira.
  const indoorFloors = ['floor/wooden_floor', 'floor/mossy_stone', 'floor/sandstone'];
  String indoorPick() => indoorFloors[rnd.nextInt(indoorFloors.length)];
  for (var attempt = 0; attempt < 220 && houses.length < (w * h) ~/ 60; attempt++) {
    final hw = 4 + rnd.nextInt(4), hh = 4 + rnd.nextInt(3);
    final x = 1 + rnd.nextInt(max(1, w - hw - 2)), y = 1 + rnd.nextInt(max(1, h - hh - 2));
    var free = true;
    for (var yy = y - 1; yy <= y + hh && free; yy++) {
      for (var xx = x - 1; xx <= x + hw; xx++) {
        if (taken.contains(yy * w + xx)) {
          free = false;
          break;
        }
      }
    }
    if (!free || x + hw >= w - 1 || y + hh >= h - 1) continue;
    final house = DungeonRect(x, y, hw, hh);
    houses.add(house);
    for (var yy = y - 1; yy <= y + hh; yy++) {
      for (var xx = x - 1; xx <= x + hw; xx++) {
        taken.add(yy * w + xx);
      }
    }
    final wt = rnd.nextDouble() < 0.7 ? wallTile : _pick(rnd, TileLayer.wall, 'cidade', avoid: (t) => t.seeThrough)!;
    map.floors.add(
      FloorShape(
        id: TableMap.newId(),
        tile: indoorPick(),
        kind: 'rect',
        pts: [Offset(x * _c, y * _c), Offset((x + hw) * _c, (y + hh) * _c)],
      ),
    );
    // Lado da porta: o que fica mais perto de uma rua.
    int distRoad(int cx, int cy, int dx, int dy) {
      for (var s = 1; s < 40; s++) {
        final k = (cy + dy * s) * w + cx + dx * s;
        if (roadCells.contains(k)) return s;
        if (cx + dx * s < 0 || cy + dy * s < 0 || cx + dx * s >= w || cy + dy * s >= h) break;
      }
      return 999;
    }

    final sides = [
      (0, distRoad(x + hw ~/ 2, y, 0, -1)), // cima
      (1, distRoad(x + hw - 1, y + hh ~/ 2, 1, 0)), // direita
      (2, distRoad(x + hw ~/ 2, y + hh - 1, 0, 1)), // baixo
      (3, distRoad(x, y + hh ~/ 2, -1, 0)), // esquerda
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final doorSide = sides.first.$1;
    // Cantos da casa no sentido horário; cada lado dividido em casas.
    final corners = [
      Offset(x * _c, y * _c),
      Offset((x + hw) * _c, y * _c),
      Offset((x + hw) * _c, (y + hh) * _c),
      Offset(x * _c, (y + hh) * _c),
    ];
    // Aberturas: (lado, índice da casa no lado, porta?)
    final openings = <(int, int, bool)>[];
    final len = [hw, hh, hw, hh];
    openings.add((doorSide, 1 + rnd.nextInt(max(1, len[doorSide] - 2)), true));
    for (var sd = 0; sd < 4; sd++) {
      if (sd == doorSide || glass == null || rnd.nextDouble() < 0.4) continue;
      openings.add((sd, 1 + rnd.nextInt(max(1, len[sd] - 2)), false));
    }
    // Monta o contorno em trechos sólidos separados pelas aberturas.
    final run = <Offset>[corners[0]];
    final runs = <List<Offset>>[];
    for (var sd = 0; sd < 4; sd++) {
      final a = corners[sd], b = corners[(sd + 1) % 4];
      final step = (b - a) / len[sd].toDouble();
      final ops = openings.where((o) => o.$1 == sd).toList()..sort((p, q) => p.$2.compareTo(q.$2));
      for (final o in ops) {
        final p0 = a + step * o.$2.toDouble(), p1 = a + step * (o.$2 + 1).toDouble();
        run.add(p0);
        runs.add(List.of(run));
        run
          ..clear()
          ..add(p1);
        if (o.$3) {
          map.doors.add(DoorObj(id: TableMap.newId(), tile: doorTile, a: p0, b: p1, side: -1));
        } else {
          map.walls.add(WallLine(id: TableMap.newId(), tile: glass!, pts: [p0, p1]));
        }
      }
      run.add(b);
    }
    // O último trecho emenda com o primeiro (os dois passam pelo canto 0).
    if (runs.isEmpty) {
      map.walls.add(WallLine(id: TableMap.newId(), tile: wt, pts: corners, closed: true));
    } else {
      runs[0] = [...run.sublist(0, run.length - 1), ...runs[0]];
      for (final r in runs) {
        map.walls.add(WallLine(id: TableMap.newId(), tile: wt, pts: _simplifyOpen(r)));
      }
    }
  }
  final floor = <int>{
    for (var y = 0; y < h; y++)
      for (var x = 0; x < w; x++) y * w + x,
  };
  final start = DungeonRect(
    max(0, roadCells.isEmpty ? 1 : roadCells.first % w),
    roadCells.isEmpty ? 1 : roadCells.first ~/ w,
    2,
    2,
  );
  return MapGenResult(floor, [start, ...houses]);
}

/// Tira pontos do meio de retas numa linha aberta.
List<Offset> _simplifyOpen(List<Offset> pts) {
  final list = <Offset>[];
  for (final p in pts) {
    if (list.isEmpty || (list.last - p).distance > 0.5) list.add(p);
  }
  final out = <Offset>[];
  for (var i = 0; i < list.length; i++) {
    if (i == 0 || i == list.length - 1) {
      out.add(list[i]);
      continue;
    }
    final a = out.last, b = list[i], c = list[i + 1];
    final cross = (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
    if (cross.abs() > 1e-3) out.add(b);
  }
  return out;
}
