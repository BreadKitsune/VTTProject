import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'dungeon.dart';
import 'table_map.dart';

/// Gerador aleatório de mapas por camadas (chão, muros e portas).
/// Modos: `cidade`, `masmorra`, `caverna`, `laboratorio`, `gruta`, `tundra`
/// e `deserto`. Lugares fechados ganham borda murada. Usa só tiles com a tag
/// de geração do modo. Gruta, tundra, deserto e caverna usam relevo com
/// rampas (tudo continua alcançável) e podem vir com rios.
class MapGenResult {
  MapGenResult(this.floorCells, this.rooms);

  /// Casas por onde se anda (para testes e para posicionar tokens).
  final Set<int> floorCells;
  final List<DungeonRect> rooms;
}

const double _c = TableMap.cell;

/// Camadas de desenho do mapa gerado (o mestre liga e desliga cada uma).
const _lTerrain = 'gen-terrain', _lBuild = 'gen-build', _lVeg = 'gen-veg';

/// [layerNames]: nomes das camadas (terrain, build, veg) no idioma da mesa.
MapGenResult generateMap(TableMap map, String mode, {int? seed, Map<String, String>? layerNames}) {
  final rnd = Random(seed);
  map.trees.clear();
  map.furniture.clear();
  map.chests.removeWhere((c) => !c.isDrop);
  map.drawLayers.clear();
  map.grid = 'square'; // a planta é feita em quadrados
  map.floors.clear();
  map.walls.clear();
  map.doors.clear();
  map.tiles.clear();
  map.explored.clear();
  map.liquids.clear();
  map.elev = null;
  map.reliefShapes.clear();
  map.cliffTiles.clear();
  map.bridges.clear();
  map.ramps.clear();
  final r = switch (mode) {
    'cidade' => _city(map, rnd),
    'caverna' => _cave(map, rnd),
    'laboratorio' => _lab(map, rnd),
    'gruta' || 'tundra' || 'deserto' => _outdoor(map, rnd, mode),
    _ => _dungeon(map, rnd),
  };
  // Borda murada (menos na cidade: a muralha da vila fica além do mapa).
  final borderTile = _pick(rnd, TileLayer.wall, mode, avoid: (t) => t.seeThrough)!;
  const inset = 6.0;
  final size = map.pixelSize;
  if (!_openAir.contains(mode)) {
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
  // Muros até o teto (José, 27/12): cavernas, masmorras e laboratórios
  // barram até quem voa; na cidade e ao ar livre quem voa passa por cima.
  if (_roofed.contains(mode) || !_openAir.contains(mode)) {
    for (final w in map.walls) {
      w.blocksFly = true;
    }
  }
  // Camadas: o que não foi marcado como construção vira terreno.
  for (final f in map.floors) {
    if (f.layer.isEmpty) f.layer = _lTerrain;
  }
  final names = layerNames ?? const {'terrain': 'Terreno', 'build': 'Construções', 'veg': 'Vegetação'};
  for (final (id, key, used) in [
    (_lTerrain, 'terrain', map.floors.any((f) => f.layer == _lTerrain)),
    (_lBuild, 'build', map.floors.any((f) => f.layer == _lBuild)),
    (_lVeg, 'veg', map.trees.isNotEmpty),
  ]) {
    if (used) map.drawLayers.add(DrawLayer(id: id, name: names[key] ?? key));
  }
  // Troncos e baús ocupam a casa: ficam fora das casas por onde se anda.
  r.floorCells.removeAll(map.trunkCells);
  r.floorCells.removeAll([for (final c in map.chests) if (!c.isDrop) map.key(c.x, c.y)]);
  r.floorCells.removeAll(map.furnitureCells);
  map.layersChanged();
  map.lights.removeWhere((l) => !r.floorCells.contains(map.key(l.x, l.y)));
  if (r.floorCells.isNotEmpty) {
    placeTokens(map, r.rooms.isNotEmpty ? r.rooms.first : DungeonRect(0, 0, 1, 1), r.floorCells);
  }
  map.mood = mode == 'cidade' ? 'city' : 'exploration';
  if (map.elev != null && !map.elev!.any((v) => v != 0)) map.elev = null;
  map.layersChanged();
  return r;
}

/// Modos ao ar livre: sem muro na borda.
const _openAir = {'cidade', 'gruta', 'tundra', 'deserto'};

/// Mapas fechados por cima: os muros barram o voo.
const _roofed = {'caverna', 'masmorra', 'laboratorio'};

/// A casa (x,y) pode receber um baú sem fechar passagem? Os vizinhos de
/// piso em volta dela formam um anel só (contínuo) e ela encosta numa parede.
bool _safeSpot(TableMap map, Set<int> floor, int x, int y) {
  if (map.cells.rampIndex.containsKey(map.key(x, y))) return false;
  final ring = _ring(map, (k) => floor.contains(k), x, y);
  // Encosta numa parede (vizinho de lado sem piso) e não fecha passagem.
  return ring.contains(false) && ![1, 3, 5, 7].every((i) => ring[i]) && _oneRun(ring);
}

/// Os 8 vizinhos em volta de (x,y), em ordem: livres e no mesmo nível (um
/// degrau de relevo também fecha a passagem)?
List<bool> _ring(TableMap map, bool Function(int k) free, int x, int y) {
  const ring = [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0)];
  final level = map.elevAt(x, y);
  return [
    for (final (dx, dy) in ring)
      map.inside(x + dx, y + dy) && free(map.key(x + dx, y + dy)) && map.elevAt(x + dx, y + dy) == level,
  ];
}

/// Os vizinhos livres formam um trecho contínuo só (ocupar o meio não
/// separa nada)? Todos livres também serve.
bool _oneRun(List<bool> ring) {
  if (!ring.contains(true)) return false;
  if (!ring.contains(false)) return true;
  var runs = 0;
  for (var i = 0; i < 8; i++) {
    if (ring[i] && !ring[(i + 7) % 8]) runs++;
  }
  return runs == 1;
}

/// Põe um baú numa das casas candidatas, longe das portas (quem entra não
/// tromba nele). Devolve null se nenhuma servir.
ChestObj? _addChest(TableMap map, Random rnd, Iterable<Point<int>> cands, List<String> tiles, {double locked = 0.2}) {
  final doorMids = [for (final d in map.doors) (d.a + d.b) / 2];
  final ok = [
    for (final p in cands)
      if (!map.chests.any((c) => (c.x - p.x).abs() <= 1 && (c.y - p.y).abs() <= 1) &&
          !map.trunkCells.contains(map.key(p.x, p.y)) &&
          !map.furniture.any((f) => f.cells.any((c) => (c.$1 - p.x).abs() <= 1 && (c.$2 - p.y).abs() <= 1)) &&
          !doorMids.any((m) => (m - Offset((p.x + 0.5) * _c, (p.y + 0.5) * _c)).distance < 1.6 * _c))
        p,
  ];
  if (ok.isEmpty) return null;
  final p = ok[rnd.nextInt(ok.length)];
  final c = ChestObj(
      id: TableMap.newId(), tile: tiles[rnd.nextInt(tiles.length)], x: p.x, y: p.y, locked: rnd.nextDouble() < locked);
  map.chests.add(c);
  return c;
}

/// Baús nas salas (menos a primeira, a da chegada): casas da sala junto da
/// parede que não fecham passagem nem ficam na boca de uma entrada.
void _roomChests(TableMap map, Random rnd, Iterable<DungeonRect> rooms, Set<int> floor, List<String> tiles, double chance,
    {double locked = 0.2}) {
  for (final r in rooms) {
    if (rnd.nextDouble() > chance) continue;
    _addChest(
      map,
      rnd,
      [
        for (var y = r.y; y < r.y + r.h; y++)
          for (var x = r.x; x < r.x + r.w; x++)
            if (floor.contains(map.key(x, y)) &&
                map.elevAt(x, y) > TableMap.abyssLevel &&
                _safeSpot(map, floor, x, y) &&
                // Nenhuma entrada (piso de fora da sala) encostada.
                ![(0, -1), (1, 0), (0, 1), (-1, 0)].any((d) =>
                    !r.contains(x + d.$1, y + d.$2) &&
                    map.inside(x + d.$1, y + d.$2) &&
                    floor.contains(map.key(x + d.$1, y + d.$2))))
              Point(x, y),
      ],
      tiles,
      locked: locked,
    );
  }
}

/// Bosques: árvores em manchas (mais densas perto de alguns centros), sem
/// troncos vizinhos (sempre sobra passagem), fora da água, das rampas e
/// das pontes. Copas de tamanhos variados. Devolve as casas dos troncos.
Set<int> _forest(TableMap map, Random rnd, Set<int> allowed, List<String> styles,
    {double density = 0.08, List<String>? highStyles}) {
  final out = <int>{};
  if (allowed.isEmpty || styles.isEmpty) return out;
  final w = map.width;
  map.layersChanged();
  final info = map.cells;
  final list = allowed.toList()..shuffle(rnd);
  final groves = [for (var i = 0; i < max(2, allowed.length ~/ 170); i++) list[rnd.nextInt(list.length)]];
  final radius = 4.0 + rnd.nextDouble() * 4;
  bool nearRamp(int x, int y) => [(0, 0), (0, -1), (1, 0), (0, 1), (-1, 0)]
      .any((d) => map.inside(x + d.$1, y + d.$2) && info.rampIndex.containsKey(map.key(x + d.$1, y + d.$2)));
  for (final k in list) {
    final x = k % w, y = k ~/ w;
    if (info.liquidCover[k] > 0.15 || map.isBridge(x, y) || map.elevAt(x, y) <= TableMap.abyssLevel) continue;
    if (nearRamp(x, y)) continue;
    var d = double.infinity;
    for (final g in groves) {
      d = min(d, sqrt(pow(g % w - x, 2) + pow(g ~/ w - y, 2)));
    }
    final p = density * (0.25 + 2.4 * exp(-pow(d / radius, 2)));
    if (rnd.nextDouble() > p) continue;
    var crowded = false;
    for (var dy = -1; dy <= 1 && !crowded; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (out.contains(map.key(x + dx, y + dy)) && map.inside(x + dx, y + dy)) crowded = true;
      }
    }
    if (crowded) continue;
    // O tronco não pode fechar uma passagem estreita.
    if (!_oneRun(_ring(map, (j) => !out.contains(j) && map.elevAt(j % w, j ~/ w) > TableMap.abyssLevel, x, y))) continue;
    final pool = highStyles != null && map.elevAt(x, y) >= 2 ? highStyles : styles;
    final style = pool[rnd.nextInt(pool.length)];
    final pine = style.startsWith('pine');
    map.trees.add(TreeObj(
      id: TableMap.newId(),
      x: x,
      y: y,
      top: style,
      bottom: style,
      canopy: randomCanopy(rnd, pine ? 2.4 : 3.2),
      dx: (rnd.nextDouble() - 0.5) * 0.5,
      dy: (rnd.nextDouble() - 0.5) * 0.5,
      rot: rnd.nextDouble(),
      layer: _lVeg,
    ));
    out.add(k);
  }
  map.layersChanged();
  return out;
}

/// Ponto dentro do polígono (em casas), pelo método do raio.
bool _inPoly(List<Offset> poly, Offset p) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) inside = !inside;
  }
  return inside;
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
  // Salas secretas: onde sobrar espaço, uma sala fechada (sem porta). O
  // mestre leva os tokens para lá se os jogadores acharem a passagem.
  final secret = _secretRooms(map, rnd, floor, layout.rooms.length >= 4 ? 2 : 1);
  for (final r in secret) {
    for (var y = r.y; y < r.y + r.h; y++) {
      for (var x = r.x; x < r.x + r.w; x++) {
        floor.add(y * w + x);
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
        layer: _lBuild,
      ),
    );
  }
  _corridorDoors(map, rnd, layout.corridors, floor, _pick(rnd, TileLayer.door, 'masmorra')!, 0.6, lockedChance: true);
  // Partes inacessíveis: em uma ou duas salas grandes, um fosso de abismo
  // em volta de uma ilha no meio (só voando, ou levado pelo mestre).
  final walk = {...floor};
  var islands = 0;
  for (final r in layout.rooms.skip(1)) {
    if (islands >= 2 || r.w < 6 || r.h < 6 || rnd.nextDouble() > 0.5) continue;
    if (round.any((k) => r.contains(k % w, k ~/ w))) continue;
    islands++;
    for (var y = r.y + 1; y < r.y + r.h - 1; y++) {
      for (var x = r.x + 1; x < r.x + r.w - 1; x++) {
        final island = x >= r.x + 2 && x < r.x + r.w - 2 && y >= r.y + 2 && y < r.y + r.h - 2;
        if (island) {
          walk.remove(y * w + x); // só voando ou levado pelo mestre
          continue;
        }
        map.setElev(y * w + x, TableMap.abyssLevel);
        map.cliffTiles[y * w + x] = 'relief/rock';
        walk.remove(y * w + x);
      }
    }
  }
  // Baús: em algumas salas; nas secretas, quase sempre (e mais ricos).
  _roomChests(map, rnd, layout.rooms.skip(1), floor, const ['chest/wood', 'chest/wood', 'chest/steel', 'chest/royal'], 0.45,
      locked: 0.35);
  _roomChests(map, rnd, secret, floor, const ['chest/steel', 'chest/royal', 'chest/royal'], 0.85, locked: 0.5);
  // Salas secretas também ficam fora do caminho a pé.
  for (final r in secret) {
    for (var y = r.y; y < r.y + r.h; y++) {
      for (var x = r.x; x < r.x + r.w; x++) {
        walk.remove(y * w + x);
      }
    }
  }
  return MapGenResult(walk, [...layout.rooms, ...secret]);
}

/// Retângulos livres (3x3 a 5x4) longe do piso, com 1 casa de folga.
List<DungeonRect> _secretRooms(TableMap map, Random rnd, Set<int> floor, int count) {
  final w = map.width, h = map.height;
  final out = <DungeonRect>[];
  bool free(DungeonRect r) {
    if (r.x < 2 || r.y < 2 || r.x + r.w > w - 2 || r.y + r.h > h - 2) return false;
    for (var y = r.y - 1; y <= r.y + r.h; y++) {
      for (var x = r.x - 1; x <= r.x + r.w; x++) {
        if (floor.contains(y * w + x)) return false;
        if (out.any((o) => DungeonRect(o.x - 1, o.y - 1, o.w + 2, o.h + 2).contains(x, y))) return false;
      }
    }
    return true;
  }

  for (var i = 0; i < 300 && out.length < count; i++) {
    final r = DungeonRect(rnd.nextInt(max(1, w)), rnd.nextInt(max(1, h)), 3 + rnd.nextInt(3), 3 + rnd.nextInt(2));
    if (free(r)) out.add(r);
  }
  return out;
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
  final cliff = rnd.nextDouble() < 0.25 ? 'relief/evil_rock' : 'relief/rock';
  // Relevo dentro da caverna (-1 a +2), com rampas ligando os níveis.
  final levels = _levels(w, h, rnd, const [-1, 0, 0, 1, 2], inside: floor);
  for (final k in floor) {
    if (levels[k] != 0) {
      map.setElev(k, levels[k]);
      map.cliffTiles[k] = cliff;
    }
  }
  // Rio de água, ácido ou lava atravessando a caverna.
  if (floor.length > 60 && rnd.nextDouble() < 0.7) {
    const rivers = ['liquid/shallow_water', 'liquid/deep_water', 'liquid/acid', 'liquid/lava'];
    final path = _longestPath(floor, w, rnd);
    if (path.length >= 6) {
      final pts = [
        for (var i = 0; i < path.length; i += 3) Offset((path[i] % w + 0.5) * _c, (path[i] ~/ w + 0.5) * _c),
        Offset((path.last % w + 0.5) * _c, (path.last ~/ w + 0.5) * _c),
      ];
      _addRiver(map, rivers[rnd.nextInt(rivers.length)], pts, _c * (0.45 + rnd.nextDouble() * 0.3), level: 0, only: floor);
    }
  }
  // Abismos (perigo): poços de abismo no meio do piso, longe das bordas.
  final chasms = min(3, inner.length ~/ 40);
  final walk = {...floor};
  for (var i = 0; i < chasms; i++) {
    final c = inner[rnd.nextInt(inner.length)];
    final size = 2 + rnd.nextInt(4);
    var k = c;
    for (var s = 0; s < size; s++) {
      if (!inner.contains(k) || map.cells.liquidCover[k] > 0) break;
      map.setElev(k, TableMap.abyssLevel);
      map.cliffTiles[k] = cliff;
      walk.remove(k);
      final (dx, dy) = const [(1, 0), (-1, 0), (0, 1), (0, -1)][rnd.nextInt(4)];
      k = (k ~/ w + dy) * w + (k % w + dx);
    }
  }
  _connectLevels(map, rnd, walk);
  // Ponto de partida: a casa de piso mais à esquerda/acima, longe da parede.
  bool roomy(int k) => [k + 1, k - 1, k + w, k - w].every(walk.contains);
  final starts = walk.where(roomy).toList();
  final pool = starts.isEmpty ? walk.toList() : starts;
  final start = pool.isEmpty ? 0 : pool.reduce((a, b) => (a % w + a ~/ w) <= (b % w + b ~/ w) ? a : b);
  // Um a três baús escondidos longe da entrada.
  map.layersChanged();
  final spots = [
    for (final k in walk)
      if ((k % w - start % w).abs() + (k ~/ w - start ~/ w).abs() > 8 &&
          map.cells.liquidCover[k] == 0 &&
          _safeSpot(map, walk, k % w, k ~/ w))
        Point(k % w, k ~/ w),
  ];
  for (var i = 1 + rnd.nextInt(3); i > 0; i--) {
    _addChest(map, rnd, spots, const ['chest/wood', 'chest/steel', 'chest/steel', 'chest/royal'], locked: 0.3);
  }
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
        layer: _lBuild,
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
  _roomChests(map, rnd, rooms.skip(1), floor, const ['chest/scifi', 'chest/scifi', 'chest/scifi_weapons'], 0.5, locked: 0.4);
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
    final hw = 5 + rnd.nextInt(5), hh = 4 + rnd.nextInt(4);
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
    final wallsBefore = map.walls.length, doorsBefore = map.doors.length;
    final wt = rnd.nextDouble() < 0.7 ? wallTile : _pick(rnd, TileLayer.wall, 'cidade', avoid: (t) => t.seeThrough)!;
    // Forma: caixote simples, casa de cantos chanfrados ou em L.
    final roll = hw >= 6 && hh >= 5 ? rnd.nextDouble() : 0.0;
    final shape = roll < 0.5 ? 0 : (roll < 0.78 ? 1 : 2);
    final cut = shape == 1 ? (hw >= 8 && hh >= 7 ? 2 : 1) : 0;
    late final List<Offset> poly; // cantos em casas, em volta da casa
    (int, int, int, int)? innerLine; // em L: a parede que separa as alas
    if (shape == 0) {
      poly = [Offset(x * 1.0, y * 1.0), Offset((x + hw) * 1.0, y * 1.0), Offset((x + hw) * 1.0, (y + hh) * 1.0), Offset(x * 1.0, (y + hh) * 1.0)];
    } else if (shape == 1) {
      final c = cut.toDouble(), x0 = x * 1.0, y0 = y * 1.0, x1 = (x + hw) * 1.0, y1 = (y + hh) * 1.0;
      poly = [
        Offset(x0 + c, y0), Offset(x1 - c, y0), Offset(x1, y0 + c), Offset(x1, y1 - c),
        Offset(x1 - c, y1), Offset(x0 + c, y1), Offset(x0, y1 - c), Offset(x0, y0 + c),
      ];
    } else {
      // Recorte no canto de cima à direita, espelhado para o canto sorteado.
      final nw = 2 + rnd.nextInt(max(1, hw - 4)), nh = 2 + rnd.nextInt(max(1, hh - 4));
      final fx = rnd.nextBool(), fy = rnd.nextBool();
      Offset tr(num px, num py) => Offset(x + (fx ? hw - px : px).toDouble(), y + (fy ? hh - py : py).toDouble());
      poly = [tr(0, 0), tr(hw - nw, 0), tr(hw - nw, nh), tr(hw, nh), tr(hw, hh), tr(0, hh)];
      final (la, lb) = rnd.nextBool() ? (tr(hw - nw, nh), tr(hw - nw, hh)) : (tr(0, nh), tr(hw - nw, nh));
      innerLine = (min(la.dx, lb.dx).round(), min(la.dy, lb.dy).round(), max(la.dx, lb.dx).round(), max(la.dy, lb.dy).round());
    }
    final n = poly.length;
    map.floors.add(
      shape == 0
          ? FloorShape(
              id: TableMap.newId(),
              tile: indoorPick(),
              kind: 'rect',
              pts: [Offset(x * _c, y * _c), Offset((x + hw) * _c, (y + hh) * _c)],
              layer: _lBuild)
          : FloorShape(id: TableMap.newId(), tile: indoorPick(), kind: 'poly', pts: [for (final p in poly) p * _c], layer: _lBuild),
    );
    // Lado de cada parede em casas (na diagonal, o tamanho do chanfro).
    final len = [
      for (var i = 0; i < n; i++) max((poly[(i + 1) % n].dx - poly[i].dx).abs(), (poly[(i + 1) % n].dy - poly[i].dy).abs()).round(),
    ];
    bool straight(int e) => poly[e].dx == poly[(e + 1) % n].dx || poly[e].dy == poly[(e + 1) % n].dy;
    // Distância até a rua saindo pelo meio da parede.
    int distRoad(int e) {
      final a = poly[e], b = poly[(e + 1) % n], mid = (a + b) / 2, d = b - a;
      var out = Offset(-d.dy, d.dx) / d.distance;
      if (_inPoly(poly, mid + out * 0.5)) out = -out;
      final p = mid + out * 0.5;
      final cx = p.dx.floor(), cy = p.dy.floor(), ox = out.dx.round(), oy = out.dy.round();
      for (var s = 0; s < 40; s++) {
        final xx = cx + ox * s, yy = cy + oy * s;
        if (xx < 0 || yy < 0 || xx >= w || yy >= h) break;
        if (roadCells.contains(yy * w + xx)) return s;
      }
      return 999;
    }

    final doorable = [for (var e = 0; e < n; e++) if (straight(e) && len[e] >= 3) e]
      ..sort((p, q) => distRoad(p).compareTo(distRoad(q)));
    final doorSide = doorable.first;
    final corners = [for (final p in poly) p * _c];
    // Aberturas: (lado, índice da casa no lado, porta?)
    final openings = <(int, int, bool)>[];
    openings.add((doorSide, 1 + rnd.nextInt(max(1, len[doorSide] - 2)), true));
    for (final sd in doorable) {
      if (sd == doorSide || glass == null || rnd.nextDouble() < 0.4) continue;
      openings.add((sd, 1 + rnd.nextInt(max(1, len[sd] - 2)), false));
    }
    // Monta o contorno em trechos sólidos separados pelas aberturas.
    final run = <Offset>[corners[0]];
    final runs = <List<Offset>>[];
    for (var sd = 0; sd < n; sd++) {
      final a = corners[sd], b = corners[(sd + 1) % n];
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
    runs[0] = [...run.sublist(0, run.length - 1), ...runs[0]];
    for (final r in runs) {
      map.walls.add(WallLine(id: TableMap.newId(), tile: wt, pts: _simplifyOpen(r)));
    }
    // Quartos e salas por dentro.
    if (shape == 0) {
      _rooms(map, rnd, house, openings, doorTile, wt, indoorPick);
    } else if (shape == 1) {
      // Lados retos do chanfro (pares) viram os lados do caixote.
      _rooms(map, rnd, house, [for (final (e, i, d) in openings) if (e.isEven) (e ~/ 2, i + cut, d)], doorTile, wt, indoorPick,
          rectFloors: false);
    } else if (innerLine != null) {
      _innerWall(map, rnd, innerLine.$1, innerLine.$2, innerLine.$3, innerLine.$4, wt, doorTile);
    }
    bool inHouse(num px, num py) => _inPoly(poly, Offset(px.toDouble(), py.toDouble()));
    // Mobília: quarto com cama e sala com mesa e cadeira (num cômodo só, se
    // a casa não tiver dois).
    _furnishHouse(map, rnd, {
      for (var yy = y; yy < y + hh; yy++)
        for (var xx = x; xx < x + hw; xx++)
          if ([(0.2, 0.2), (0.8, 0.2), (0.2, 0.8), (0.8, 0.8)].every((o) => inHouse(xx + o.$1, yy + o.$2))) Point(xx, yy),
    }, wallsFrom: wallsBefore, doorsFrom: doorsBefore);
    // Baú junto de uma parede de fora, longe das portas.
    if (rnd.nextDouble() < 0.75) {
      _addChest(
        map,
        rnd,
        [
          for (var yy = y; yy < y + hh; yy++)
            for (var xx = x; xx < x + hw; xx++)
              if ([(0.2, 0.2), (0.8, 0.2), (0.2, 0.8), (0.8, 0.8)].every((o) => inHouse(xx + o.$1, yy + o.$2)) &&
                  [(0, -1), (1, 0), (0, 1), (-1, 0)].any((d) => !inHouse(xx + 0.5 + d.$1, yy + 0.5 + d.$2)))
                Point(xx, yy),
        ],
        const ['chest/wood', 'chest/wood', 'chest/wood', 'chest/wood', 'chest/wood', 'chest/steel', 'chest/royal'],
      );
    }
  }
  // Árvores no gramado (fora das ruas e das casas).
  _forest(map, rnd, {for (var k = 0; k < w * h; k++) if (!taken.contains(k)) k},
      const ['oak_spring', 'oak_forest', 'oak_forest', 'oak_autumn'], density: 0.05);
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

/// Mobília de uma casa gerada ([cells]: as casas de dentro; muros e portas
/// dela a partir de [wallsFrom]/[doorsFrom]). Os cômodos saem das paredes:
/// casas vizinhas separadas por muro ou porta ficam em cômodos diferentes.
/// Quarto (o menor cômodo onde a cama cabe) com cama; sala (o maior dos
/// outros) com mesa e cadeira virada para ela. Sem dois cômodos, tudo no
/// mesmo. Nada encosta nas portas nem fecha a passagem do cômodo.
void _furnishHouse(TableMap map, Random rnd, Set<Point<int>> cells, {required int wallsFrom, required int doorsFrom}) {
  if (cells.isEmpty) return;
  final segs = <(Offset, Offset)>[
    for (final w in map.walls.skip(wallsFrom))
      for (var i = 0; i + 1 < w.pts.length; i++) (w.pts[i], w.pts[i + 1]),
    for (final d in map.doors.skip(doorsFrom)) (d.a, d.b),
  ];
  bool blocked(Offset mid) => segs.any((s) => _segDist(mid, s.$1, s.$2) < _c * 0.1);
  // Cômodos (componentes ligados sem atravessar parede).
  final rooms = <Set<Point<int>>>[];
  final seen = <Point<int>>{};
  for (final c0 in cells) {
    if (!seen.add(c0)) continue;
    final room = <Point<int>>{c0};
    final queue = [c0];
    while (queue.isNotEmpty) {
      final p = queue.removeLast();
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final q = Point(p.x + dx, p.y + dy);
        if (!cells.contains(q) || seen.contains(q)) continue;
        final mid = Offset((p.x + 0.5 + dx / 2) * _c, (p.y + 0.5 + dy / 2) * _c);
        if (blocked(mid)) continue;
        seen.add(q);
        room.add(q);
        queue.add(q);
      }
    }
    rooms.add(room);
  }
  // Casas junto das portas (dos dois lados) ficam livres.
  final doorCells = <Point<int>>{
    for (final d in map.doors.skip(doorsFrom))
      for (final s in const [-0.5, 0.5])
        () {
          final m = (d.a + d.b) / 2, dir = d.b - d.a;
          final n = Offset(-dir.dy, dir.dx) / dir.distance;
          final p = m + n * (s * _c);
          return Point((p.dx / _c).floor(), (p.dy / _c).floor());
        }(),
  };
  final used = <Point<int>>{}, solid = <Point<int>>{};

  /// Cabe a peça sem fechar a passagem? (o resto do cômodo continua ligado)
  bool fits(FurnitureObj f, Set<Point<int>> room) {
    final mine = [for (final (x, y) in f.cells) Point(x, y)];
    if (mine.any((p) => !room.contains(p) || used.contains(p) || doorCells.contains(p))) return false;
    if (!f.solid) return true;
    final left = room.difference({...solid, ...mine});
    if (left.isEmpty) return false;
    final reach = <Point<int>>{left.first};
    final queue = [left.first];
    while (queue.isNotEmpty) {
      final p = queue.removeLast();
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final q = Point(p.x + dx, p.y + dy);
        if (left.contains(q) && reach.add(q)) queue.add(q);
      }
    }
    return reach.length == left.length;
  }

  bool byWall(FurnitureObj f, Set<Point<int>> room) =>
      f.cells.any((c) => const [(1, 0), (-1, 0), (0, 1), (0, -1)].any((d) => !room.contains(Point(c.$1 + d.$1, c.$2 + d.$2))));

  /// Põe a peça [tile] num lugar sorteado do cômodo (junto da parede, se
  /// [wall]); devolve a peça ou null.
  FurnitureObj? place(String tile, Set<Point<int>> room, {bool wall = false}) {
    final opts = <FurnitureObj>[];
    for (final p in room) {
      for (var rot = 0; rot < 4; rot++) {
        final f = FurnitureObj(id: TableMap.newId(), tile: tile, x: p.x, y: p.y, rot: rot, layer: _lBuild);
        if (fits(f, room) && (!wall || byWall(f, room))) opts.add(f);
      }
    }
    if (opts.isEmpty) return null;
    final f = opts[rnd.nextInt(opts.length)];
    map.furniture.add(f);
    final cs = [for (final (x, y) in f.cells) Point(x, y)];
    used.addAll(cs);
    if (f.solid) solid.addAll(cs);
    return f;
  }

  /// Cadeira numa casa ao lado da mesa, virada para ela.
  void chairBy(FurnitureObj table, Set<Point<int>> room) {
    final opts = <FurnitureObj>[];
    for (final (tx, ty) in table.cells) {
      // Direção da cadeira para a mesa → giro (0 = olhando para baixo).
      for (final (dx, dy, rot) in const [(0, -1, 0), (1, 0, 1), (0, 1, 2), (-1, 0, 3)]) {
        final f = FurnitureObj(id: TableMap.newId(), tile: 'medieval_cadeira', x: tx + dx, y: ty + dy, rot: rot, layer: _lBuild);
        if (!table.covers(f.x, f.y) && fits(f, room)) opts.add(f);
      }
    }
    if (opts.isEmpty) return;
    final f = opts[rnd.nextInt(opts.length)];
    map.furniture.add(f);
    used.add(Point(f.x, f.y));
  }

  rooms.sort((a, b) => a.length.compareTo(b.length));
  final served = rnd.nextBool() ? '_servida' : '';
  final tables = [
    'medieval_mesa_retangular$served',
    'medieval_mesa_redonda$served',
  ];
  // Sala: o maior cômodo; quarto: o menor dos outros onde a cama cabe.
  final living = rooms.last;
  FurnitureObj? bed;
  for (final r in rooms) {
    if (identical(r, living) && rooms.length > 1) continue;
    bed = place('medieval_cama', r, wall: true);
    if (bed != null) break;
  }
  bed ??= place('medieval_cama', living, wall: true);
  // Mesa grande só em sala folgada; senão a redonda.
  FurnitureObj? table;
  for (final t in living.length >= 16 ? tables : tables.reversed) {
    table = place(t, living);
    if (table != null) break;
  }
  if (table == null) {
    // Sala pequena demais: tenta nos outros cômodos.
    for (final r in rooms.reversed.skip(1)) {
      table = place(tables[1], r);
      if (table != null) break;
    }
  }
  if (table != null) {
    final room = rooms.firstWhere((r) => r.contains(Point(table!.x, table.y)));
    chairBy(table, room);
    if (rnd.nextDouble() < 0.5) chairBy(table, room);
    // Às vezes uma poltrona ou pufe na sala.
    if (rnd.nextDouble() < 0.35) place(rnd.nextBool() ? 'medieval_poltrona' : 'medieval_pufe', room, wall: true);
  }
}

/// Divide a casa em sala e quartos: uma parede interna com porta (longe das
/// portas e janelas de fora) e, se couber, outra parede num dos lados. Cada
/// cômodo novo pode ter outro piso.
/// Parede interna de (x0,y0) a (x1,y1) em casas, com porta numa casa do meio.
void _innerWall(TableMap map, Random rnd, int x0, int y0, int x1, int y1, String wallTile, String doorTile) {
  final vertical = x0 == x1;
  final len = vertical ? y1 - y0 : x1 - x0;
  if (len < 2) return;
  final d = 1 + rnd.nextInt(max(1, len - 2));
  Offset at(int s) => vertical ? Offset(x0 * _c, (y0 + s) * _c) : Offset((x0 + s) * _c, y0 * _c);
  map.walls.add(WallLine(id: TableMap.newId(), tile: wallTile, pts: [at(0), at(d)]));
  map.walls.add(WallLine(id: TableMap.newId(), tile: wallTile, pts: [at(d + 1), at(len)]));
  map.doors.add(DoorObj(id: TableMap.newId(), tile: doorTile, a: at(d), b: at(d + 1), side: rnd.nextBool() ? 1 : -1));
}

/// [rectFloors]: cômodos com piso próprio em retângulo (não nas casas
/// chanfradas, onde o retângulo passaria do canto).
void _rooms(TableMap map, Random rnd, DungeonRect r, List<(int, int, bool)> openings, String doorTile, String wallTile,
    String Function() floorPick, {bool rectFloors = true}) {
  // Deslocamentos (a partir do canto de cima/esquerda) tocados pelas aberturas.
  Set<int> touched(bool vertical) {
    final out = <int>{};
    for (final (side, i, _) in openings) {
      if (vertical && side == 0) out.addAll([i, i + 1]);
      if (vertical && side == 2) out.addAll([r.w - i - 1, r.w - i]);
      if (!vertical && side == 1) out.addAll([i, i + 1]);
      if (!vertical && side == 3) out.addAll([r.h - i - 1, r.h - i]);
    }
    return out;
  }

  void wall(int x0, int y0, int x1, int y1) => _innerWall(map, rnd, x0, y0, x1, y1, wallTile, doorTile);

  void floorRect(int x0, int y0, int x1, int y1) {
    if (!rectFloors || rnd.nextDouble() < 0.4) return;
    map.floors.add(FloorShape(
        id: TableMap.newId(),
        tile: floorPick(),
        kind: 'rect',
        pts: [Offset(x0 * _c, y0 * _c), Offset(x1 * _c, y1 * _c)],
        layer: _lBuild));
  }

  final vertical = r.w >= r.h;
  final span = vertical ? r.w : r.h;
  if (span < 5) return;
  final bad = touched(vertical);
  final ks = [for (var k = 2; k <= span - 2; k++) if (!bad.contains(k)) k];
  if (ks.isEmpty) return;
  final k = ks[rnd.nextInt(ks.length)];
  if (vertical) {
    floorRect(r.x + k, r.y, r.x + r.w, r.y + r.h);
    wall(r.x + k, r.y, r.x + k, r.y + r.h);
  } else {
    floorRect(r.x, r.y + k, r.x + r.w, r.y + r.h);
    wall(r.x, r.y + k, r.x + r.w, r.y + k);
  }
  // Segundo quarto: divide o lado maior ao meio, se tiver espaço.
  final rest = span - k;
  final bigFar = rest >= k;
  final part = bigFar ? rest : k;
  final cross = vertical ? r.h : r.w;
  if (part < 3 || cross < 5 || rnd.nextDouble() < 0.3) return;
  final bad2 = touched(!vertical);
  final js = [for (var j = 2; j <= cross - 2; j++) if (!bad2.contains(j)) j];
  if (js.isEmpty) return;
  final j = js[rnd.nextInt(js.length)];
  if (vertical) {
    final x0 = bigFar ? r.x + k : r.x, x1 = bigFar ? r.x + r.w : r.x + k;
    floorRect(x0, r.y + j, x1, r.y + r.h);
    wall(x0, r.y + j, x1, r.y + j);
  } else {
    final y0 = bigFar ? r.y + k : r.y, y1 = bigFar ? r.y + r.h : r.y + k;
    floorRect(r.x + j, y0, r.x + r.w, y1);
    wall(r.x + j, y0, r.x + j, y1);
  }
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

// ---------------------------------------------------------------- Relevo e rios

/// Mapa de alturas suave (manchas somadas) cortado nos [levels] dados, do
/// mais baixo ao mais alto (repetir um nível o deixa mais comum). Casas fora
/// de [inside] ficam em 0. Depois tira pontinhas soltas.
List<int> _levels(int w, int h, Random rnd, List<int> levels, {Set<int>? inside, double scale = 1}) {
  final v = List<double>.filled(w * h, 0);
  final blobs = max(5, w * h ~/ 55);
  for (var i = 0; i < blobs; i++) {
    final cx = rnd.nextDouble() * w, cy = rnd.nextDouble() * h;
    final r = (2.0 + rnd.nextDouble() * min(w, h) * 0.22) * scale;
    final a = rnd.nextDouble() * 2 - 0.7;
    final r2 = r * r;
    final x0 = max(0, (cx - 2 * r).floor()), x1 = min(w - 1, (cx + 2 * r).ceil());
    final y0 = max(0, (cy - 2 * r).floor()), y1 = min(h - 1, (cy + 2 * r).ceil());
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final d2 = (x + 0.5 - cx) * (x + 0.5 - cx) + (y + 0.5 - cy) * (y + 0.5 - cy);
        v[y * w + x] += a * exp(-d2 / r2);
      }
    }
  }
  // Pelos quantis: cada faixa de [levels] pega a mesma fatia do mapa.
  final cells = [for (var k = 0; k < w * h; k++) if (inside == null || inside.contains(k)) k];
  final out = List<int>.filled(w * h, 0);
  if (cells.isEmpty) return out;
  final sorted = [for (final k in cells) v[k]]..sort();
  for (final k in cells) {
    final rank = _lowerBound(sorted, v[k]) / sorted.length;
    out[k] = levels[min(levels.length - 1, (rank * levels.length).floor())];
  }
  // Suaviza: casa que discorda de 5+ vizinhos iguais vira o nível deles.
  for (var pass = 0; pass < 2; pass++) {
    final copy = List.of(out);
    for (final k in cells) {
      final x = k % w, y = k ~/ w;
      final count = <int, int>{};
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          if (dx == 0 && dy == 0) continue;
          final nx = x + dx, ny = y + dy;
          if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
          final nk = ny * w + nx;
          if (inside != null && !inside.contains(nk)) continue;
          count[copy[nk]] = (count[copy[nk]] ?? 0) + 1;
        }
      }
      final top = count.entries.fold<MapEntry<int, int>?>(null, (b, e) => b == null || e.value > b.value ? e : b);
      if (top != null && top.key != copy[k] && top.value >= 5) out[k] = top.key;
    }
  }
  return out;
}

int _lowerBound(List<double> sorted, double v) {
  var lo = 0, hi = sorted.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (sorted[mid] < v) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Caminho mais comprido (aproximado) dentro de [cells]: de uma ponta à
/// outra da região, pelos lados das casas.
List<int> _longestPath(Set<int> cells, int w, Random rnd) {
  if (cells.isEmpty) return const [];
  (int, Map<int, int>) bfs(int from) {
    final prev = <int, int>{from: -1};
    final queue = [from];
    var last = from;
    for (var i = 0; i < queue.length; i++) {
      final c = queue[i];
      last = c;
      final x = c % w;
      for (final n in [c + 1, c - 1, c + w, c - w]) {
        if ((n == c + 1 && x == w - 1) || (n == c - 1 && x == 0)) continue;
        if (!cells.contains(n) || prev.containsKey(n)) continue;
        prev[n] = c;
        queue.add(n);
      }
    }
    return (last, prev);
  }

  final start = cells.elementAt(rnd.nextInt(cells.length));
  final (a, _) = bfs(start);
  final (b, prev) = bfs(a);
  final path = <int>[];
  for (var c = b; c != -1; c = prev[c]!) {
    path.add(c);
  }
  return path;
}

/// Rio suave pelos pontos dados. As casas por onde ele passa ficam no nível
/// [level] (o rio corre no fundo do vale, sem cortar paredes de relevo).
void _addRiver(TableMap map, String tile, List<Offset> pts, double r, {int level = 0, Set<int>? only}) {
  if (pts.length < 2) return;
  final smooth = smoothPolyline(pts);
  map.liquids.add(LiquidBody(
    id: TableMap.newId(),
    tile: tile,
    parts: [FloorShape(id: TableMap.newId(), tile: tile, kind: 'river', pts: smooth, r: r)],
  ));
  final reach = r + _c * 0.75;
  for (var y = 0; y < map.height; y++) {
    for (var x = 0; x < map.width; x++) {
      final k = map.key(x, y);
      if (only != null && !only.contains(k)) continue;
      final c = map.center(x, y);
      for (var i = 0; i + 1 < smooth.length; i++) {
        if (_segDist(c, smooth[i], smooth[i + 1]) < reach) {
          map.setElev(k, level);
          if (level == 0) map.cliffTiles.remove(k);
          break;
        }
      }
    }
  }
  map.layersChanged();
}

double _segDist(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  final t = len2 == 0 ? 0.0 : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

/// Liga todos os níveis com rampas: cada pedaço de mesmo nível ganha pelo
/// menos um caminho até os outros (e às vezes um a mais), para nada ficar
/// fora de alcance. [walk] são as casas onde se anda (abismo fica de fora).
void _connectLevels(TableMap map, Random rnd, Set<int> walk) {
  final w = map.width;
  if (map.elev == null) return;
  final region = Int32List(map.width * map.height)..fillRange(0, map.width * map.height, -1);
  var count = 0;
  for (final k in walk) {
    if (region[k] >= 0) continue;
    final lv = map.elev![k];
    final queue = [k];
    region[k] = count;
    for (var i = 0; i < queue.length; i++) {
      final c = queue[i];
      final x = c % w;
      for (final n in [c + 1, c - 1, c + w, c - w]) {
        if ((n == c + 1 && x == w - 1) || (n == c - 1 && x == 0)) continue;
        if (n < 0 || n >= region.length || region[n] >= 0 || !walk.contains(n) || map.elev![n] != lv) continue;
        region[n] = count;
        queue.add(n);
      }
    }
    count++;
  }
  if (count < 2) return;
  // Pares de casas vizinhas em regiões diferentes (baixa, alta).
  final pairs = <(int, int)>[];
  for (final k in walk) {
    final x = k % w;
    for (final n in [if (x < w - 1) k + 1, k + w]) {
      if (n >= region.length || !walk.contains(n) || region[n] == region[k]) continue;
      pairs.add(map.elev![k] <= map.elev![n] ? (k, n) : (n, k));
    }
  }
  pairs.shuffle(rnd);
  final parent = List<int>.generate(count, (i) => i);
  int find(int i) => parent[i] == i ? i : (parent[i] = find(parent[i]));
  final used = <int>{};
  bool placeRamp(int low, int high) {
    final lx = low % w, ly = low ~/ w, hx = high % w, hy = high ~/ w;
    final dx = hx - lx, dy = hy - ly;
    // Uma casa antes, no lado de baixo, para a rampa ter três casas.
    var sx = lx - dx, sy = ly - dy;
    if (!map.inside(sx, sy) || !walk.contains(map.key(sx, sy)) || map.elev![map.key(sx, sy)] != map.elev![low]) {
      sx = lx;
      sy = ly;
    }
    final ramp = Ramp(sx, sy, hx, hy);
    if (ramp.cells.any((c) => used.contains(map.key(c.$1, c.$2)))) return false;
    map.ramps.add(ramp);
    for (final c in ramp.cells) {
      used.add(map.key(c.$1, c.$2));
    }
    return true;
  }

  final extra = <(int, int)>[];
  for (final (low, high) in pairs) {
    final a = find(region[low]), b = find(region[high]);
    if (a == b) {
      extra.add((low, high));
      continue;
    }
    if (placeRamp(low, high)) parent[a] = b;
  }
  // Algumas rampas a mais, para haver mais de um caminho.
  final more = min(extra.length, max(1, count ~/ 3));
  for (var i = 0; i < more; i++) {
    final (low, high) = extra[rnd.nextInt(extra.length)];
    placeRamp(low, high);
  }
}

// ---------------------------------------------------------------- Ao ar livre

/// Pinta as casas onde [pick] devolve uma textura, juntando as casas
/// seguidas de cada linha num retângulo só.
void _paintRuns(TableMap map, String? Function(int k) pick) {
  final w = map.width;
  for (var y = 0; y < map.height; y++) {
    var x = 0;
    while (x < w) {
      final t = pick(y * w + x);
      if (t == null) {
        x++;
        continue;
      }
      var e = x + 1;
      while (e < w && pick(y * w + e) == t) {
        e++;
      }
      map.floors.add(FloorShape(
          id: TableMap.newId(), tile: t, kind: 'rect', pts: [Offset(x * _c, y * _c), Offset(e * _c, (y + 1) * _c)]));
      x = e;
    }
  }
}

/// Manchas de pincel com borda suave (variação do terreno).
void _patches(TableMap map, Random rnd, List<String> tiles, int count) {
  if (tiles.isEmpty) return;
  final size = map.pixelSize;
  for (var i = 0; i < count; i++) {
    var p = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
    final pts = <Offset>[p];
    final steps = 3 + rnd.nextInt(6);
    for (var s = 0; s < steps; s++) {
      p += Offset((rnd.nextDouble() * 2 - 1) * _c * 1.5, (rnd.nextDouble() * 2 - 1) * _c * 1.5);
      pts.add(p);
    }
    map.floors.add(FloorShape(
      id: TableMap.newId(),
      tile: tiles[rnd.nextInt(tiles.length)],
      kind: 'stroke',
      pts: pts,
      r: _c * (0.7 + rnd.nextDouble() * 1.2),
      soft: true,
    ));
  }
}

/// Gruta (natureza), tundra (neve) e deserto (cânions de areia): relevo com
/// montanhas, platôs e vales ligados por rampas, e rios.
MapGenResult _outdoor(TableMap map, Random rnd, String mode) {
  final w = map.width, h = map.height;
  final all = {for (var k = 0; k < w * h; k++) k};
  late final String base, cliff;
  late final List<String> patches;
  String? high;
  List<int> levels;
  switch (mode) {
    case 'tundra':
      base = 'floor/snow';
      patches = ['floor/icy_grass'];
      high = rnd.nextBool() ? 'floor/icy_grass' : null;
      cliff = rnd.nextDouble() < 0.7 ? 'relief/rock' : 'relief/dirt';
      levels = _levels(w, h, rnd, const [-1, 0, 0, 0, 1, 1, 2, 3]);
    case 'deserto':
      base = rnd.nextBool() ? 'floor/clear_sand' : 'floor/red_sand';
      patches = [base == 'floor/clear_sand' ? 'floor/red_sand' : 'floor/clear_sand', 'floor/sandstone'];
      high = 'floor/sandstone';
      cliff = rnd.nextDouble() < 0.6 ? 'relief/sand' : 'relief/rock';
      levels = _canyons(w, h, rnd);
    default: // gruta
      final grass = ['floor/green_grass', 'floor/green_grass', 'floor/dead_grass', 'floor/swamp_grass'];
      base = grass[rnd.nextInt(grass.length)];
      patches = [
        for (final t in ['floor/green_grass', 'floor/dead_grass', 'floor/mystic_grass', 'floor/wasteland_dirt'])
          if (t != base) t,
      ];
      high = rnd.nextBool() ? 'floor/cave_rocks' : 'floor/wasteland_dirt';
      cliff = rnd.nextDouble() < 0.6 ? 'relief/rock' : 'relief/dirt';
      levels = _levels(w, h, rnd, const [-1, 0, 0, 0, 1, 1, 2, 3]);
  }
  map.floors.add(FloorShape(id: TableMap.newId(), tile: base, kind: 'rect', pts: [Offset.zero, Offset(w * _c, h * _c)]));
  _patches(map, rnd, patches, max(3, w * h ~/ 90));
  for (var k = 0; k < w * h; k++) {
    if (levels[k] != 0) {
      map.setElev(k, levels[k]);
      map.cliffTiles[k] = cliff;
    }
  }
  // Rio de borda a borda, no fundo do vale (no deserto, só às vezes).
  final riverChance = mode == 'deserto' ? 0.25 : 0.75;
  if (rnd.nextDouble() < riverChance && w >= 8 && h >= 8) {
    final horizontal = w >= h ? rnd.nextDouble() < 0.7 : rnd.nextDouble() < 0.3;
    final n = 5 + rnd.nextInt(4);
    final pts = <Offset>[];
    var lateral = (horizontal ? h : w) * (0.25 + rnd.nextDouble() * 0.5);
    for (var i = 0; i <= n; i++) {
      final along = (horizontal ? w : h) * i / n;
      lateral = (lateral + (rnd.nextDouble() * 2 - 1) * 2.5).clamp(2.0, (horizontal ? h : w) - 2.0);
      pts.add(horizontal ? Offset(along * _c, lateral * _c) : Offset(lateral * _c, along * _c));
    }
    final water = mode == 'tundra'
        ? 'liquid/deep_water'
        : (rnd.nextDouble() < 0.6 ? 'liquid/shallow_water' : 'liquid/deep_water');
    _addRiver(map, water, pts, _c * (0.55 + rnd.nextDouble() * 0.5));
  }
  // Lagoa (gruta): água de pântano num canto baixo.
  if (mode == 'gruta' && rnd.nextDouble() < 0.35) {
    final low = [for (var k = 0; k < w * h; k++) if (map.elevAt(k % w, k ~/ w) < 0) k];
    if (low.isNotEmpty) {
      final c = low[rnd.nextInt(low.length)];
      map.liquids.add(LiquidBody(id: TableMap.newId(), tile: 'liquid/bog', parts: [
        FloorShape(
            id: TableMap.newId(),
            tile: 'liquid/bog',
            kind: 'circle',
            pts: [map.center(c % w, c ~/ w)],
            r: _c * (1 + rnd.nextDouble() * 1.5)),
      ]));
    }
  }
  // Topo das montanhas com outro chão.
  if (high != null) {
    final top = high;
    _paintRuns(map, (k) => map.elevAt(k % w, k ~/ w) >= 2 ? top : null);
  }
  _connectLevels(map, rnd, all);
  map.layersChanged();
  // Árvores: carvalhos e pinheiros na gruta (pinheiros no alto), pinheiros
  // com neve na tundra; o deserto fica sem.
  if (mode != 'deserto') {
    final autumn = base == 'floor/dead_grass';
    all.removeAll(_forest(
      map,
      rnd,
      all,
      mode == 'tundra'
          ? const ['pine_light_snow', 'pine_heavy_snow', 'pine_heavy_snow', 'pine_mature']
          : autumn
              ? const ['oak_autumn', 'oak_autumn', 'oak_ancient', 'pine_mature']
              : const ['oak_spring', 'oak_forest', 'oak_forest', 'oak_ancient', 'pine_young', 'pine_mature'],
      density: mode == 'tundra' ? 0.07 : 0.09,
      highStyles: mode == 'tundra' ? const ['pine_heavy_snow'] : const ['pine_young', 'pine_mature', 'pine_light_snow'],
    ));
  }
  // Começo: uma casa no nível 0 perto do canto de cima à esquerda.
  final start = all.where((k) => map.elevAt(k % w, k ~/ w) == 0).fold<int?>(
          null, (b, k) => b == null || (k % w + k ~/ w) < (b % w + b ~/ w) ? k : b) ??
      0;
  return MapGenResult(all, [DungeonRect(start % w, start ~/ w, 1, 1)]);
}

/// Deserto: platôs altos (+2, alguns +3) cortados por cânions no nível 0
/// (às vezes com um fundo -1). As paredes dos cânions só se sobem por rampas.
List<int> _canyons(int w, int h, Random rnd) {
  final out = List<int>.filled(w * h, 2);
  final mesa = _levels(w, h, rnd, const [2, 2, 2, 3]);
  for (var k = 0; k < w * h; k++) {
    out[k] = mesa[k];
  }
  final count = 2 + (w * h > 900 ? 1 : 0);
  for (var i = 0; i < count; i++) {
    final horizontal = i.isEven;
    var lateral = (horizontal ? h : w) * (0.2 + rnd.nextDouble() * 0.6);
    var width = 2 + rnd.nextInt(2);
    final len = horizontal ? w : h;
    for (var a = 0; a < len; a++) {
      if (rnd.nextDouble() < 0.35) lateral += rnd.nextInt(3) - 1;
      if (rnd.nextDouble() < 0.2) width = (width + rnd.nextInt(3) - 1).clamp(2, 4);
      lateral = lateral.clamp(1.0, (horizontal ? h : w) - 2.0 - width);
      for (var b = 0; b < width; b++) {
        final x = horizontal ? a : lateral.round() + b, y = horizontal ? lateral.round() + b : a;
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        out[y * w + x] = (width >= 4 && b > 0 && b < width - 1 && rnd.nextDouble() < 0.6) ? -1 : 0;
      }
    }
  }
  return out;
}
