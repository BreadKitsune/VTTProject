import 'dart:math';

import 'table_map.dart';

/// Retângulo em casas (inclusive em x..x+w-1, y..y+h-1).
class DungeonRect {
  const DungeonRect(this.x, this.y, this.w, this.h);
  final int x, y, w, h;
  bool contains(int px, int py) => px >= x && py >= y && px < x + w && py < y + h;
  Point<int> get mid => Point(x + w ~/ 2, y + h ~/ 2);
}

/// Resultado da geração (útil para testes).
class DungeonResult {
  DungeonResult(this.rooms, this.corridors, [Set<int>? floorCells]) : floorCells = floorCells ?? {};
  final List<DungeonRect> rooms;
  final List<DungeonRect> corridors;

  /// Casas de piso (chave = y * largura + x).
  final Set<int> floorCells;
}

/// Gera uma masmorra "sala, corredor, sala, corredor...": salas de no mínimo
/// 3x3, corredores de no mínimo 1x2. Às vezes uma sala extra é colada por cima
/// de outra para formar salas em L, T ou cruz. Tudo fora do piso vira vazio,
/// com paredes em volta do piso.
DungeonResult generateDungeon(TableMap map, {int? seed, String floor = 'stone', String wall = 'wall'}) {
  final layout = dungeonLayout(map, Random(seed));
  final floorCells = layout.floorCells;
  final rooms = layout.rooms;
  final first = rooms.first;
  final w = map.width, h = map.height;
  _paintDungeon(map, floorCells, floor, wall, w, h);
  map.explored.clear();
  map.lights.removeWhere((l) => !floorCells.contains(map.key(l.x, l.y)));
  placeTokens(map, first, floorCells);
  return layout;
}

/// Só a planta (salas, corredores e casas de piso), sem pintar o mapa.
DungeonResult dungeonLayout(TableMap map, Random rnd, {double extraRoomChance = 0.4}) {
  final w = map.width, h = map.height;
  final floorCells = <int>{};
  final rooms = <DungeonRect>[];
  final corridors = <DungeonRect>[];

  void carve(DungeonRect r) {
    for (var y = r.y; y < r.y + r.h; y++) {
      for (var x = r.x; x < r.x + r.w; x++) {
        floorCells.add(map.key(x, y));
      }
    }
  }

  // Margem de 1 casa para as paredes.
  bool fits(DungeonRect r) => r.x >= 1 && r.y >= 1 && r.x + r.w <= w - 1 && r.y + r.h <= h - 1;

  DungeonRect? room(int cx, int cy) {
    for (var i = 0; i < 12; i++) {
      final rw = 3 + rnd.nextInt(max(1, min(6, w ~/ 4)));
      final rh = 3 + rnd.nextInt(max(1, min(6, h ~/ 4)));
      final r = DungeonRect(cx - rnd.nextInt(rw), cy - rnd.nextInt(rh), rw, rh);
      if (fits(r)) return r;
    }
    return null;
  }

  // Sala inicial.
  final first = room(1 + rnd.nextInt(max(1, w - 4)), 1 + rnd.nextInt(max(1, h - 4))) ??
      DungeonRect(1, 1, min(3, w - 2), min(3, h - 2));
  rooms.add(first);
  carve(first);

  final target = max(3, (w * h) ~/ 90);
  var attempts = 0;
  while (rooms.length < target && attempts++ < 200) {
    final from = rooms[rnd.nextInt(rooms.length)];
    // Corredor saindo de uma parede da sala.
    final dir = rnd.nextInt(4);
    final len = 2 + rnd.nextInt(5);
    late DungeonRect corr;
    late int ex, ey; // fim do corredor (onde nasce a próxima sala)
    switch (dir) {
      case 0: // direita
        final y = from.y + rnd.nextInt(from.h);
        corr = DungeonRect(from.x + from.w, y, len, 1);
        ex = corr.x + len;
        ey = y;
      case 1: // esquerda
        final y = from.y + rnd.nextInt(from.h);
        corr = DungeonRect(from.x - len, y, len, 1);
        ex = corr.x - 1;
        ey = y;
      case 2: // baixo
        final x = from.x + rnd.nextInt(from.w);
        corr = DungeonRect(x, from.y + from.h, 1, len);
        ex = x;
        ey = corr.y + len;
      default: // cima
        final x = from.x + rnd.nextInt(from.w);
        corr = DungeonRect(x, from.y - len, 1, len);
        ex = x;
        ey = corr.y - 1;
    }
    if (!fits(corr)) continue;
    // A próxima sala precisa encostar no fim do corredor.
    DungeonRect? next;
    for (var i = 0; i < 10 && next == null; i++) {
      final rw = 3 + rnd.nextInt(5), rh = 3 + rnd.nextInt(5);
      final r = switch (dir) {
        0 => DungeonRect(ex, ey - rnd.nextInt(rh), rw, rh),
        1 => DungeonRect(ex - rw + 1, ey - rnd.nextInt(rh), rw, rh),
        2 => DungeonRect(ex - rnd.nextInt(rw), ey, rw, rh),
        _ => DungeonRect(ex - rnd.nextInt(rw), ey - rh + 1, rw, rh),
      };
      if (!fits(r)) continue;
      // Não pode engolir salas existentes (evita corredores sem sentido).
      final overlaps = rooms.any((o) => r.x < o.x + o.w + 1 && o.x < r.x + r.w + 1 && r.y < o.y + o.h + 1 && o.y < r.y + r.h + 1);
      if (!overlaps) next = r;
    }
    if (next == null) continue;
    corridors.add(corr);
    carve(corr);
    rooms.add(next);
    carve(next);
    // Sala dentro/encostada em outra: forma irregular.
    if (rnd.nextDouble() < extraRoomChance) {
      final extra = room(next.x + rnd.nextInt(next.w), next.y + rnd.nextInt(next.h));
      if (extra != null) carve(extra);
    }
  }

  return DungeonResult(rooms, corridors, floorCells);
}

void _paintDungeon(TableMap map, Set<int> floorCells, String floor, String wall, int w, int h) {
  // Pinta o mapa: piso, paredes ao redor do piso e vazio no resto.
  map.tiles.clear();
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final k = map.key(x, y);
      if (floorCells.contains(k)) {
        map.tiles[k] = floor;
        continue;
      }
      var nearFloor = false;
      for (var dy = -1; dy <= 1 && !nearFloor; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final nx = x + dx, ny = y + dy;
          if (map.inside(nx, ny) && floorCells.contains(map.key(nx, ny))) {
            nearFloor = true;
            break;
          }
        }
      }
      map.tiles[k] = nearFloor ? wall : 'void';
    }
  }
}

/// Tokens vão para o piso, começando pela sala [first].
void placeTokens(TableMap map, DungeonRect first, Set<int> floorCells) {
  final w = map.width;
  final spots = <Point<int>>[
    for (var y = first.y; y < first.y + first.h; y++)
      for (var x = first.x; x < first.x + first.w; x++) Point(x, y),
    for (final k in floorCells) Point(k % w, k ~/ w),
  ];
  final used = <int>{};
  for (final t in map.tokens) {
    final spot = spots.firstWhere((p) => used.add(map.key(p.x, p.y)), orElse: () => spots.first);
    t.x = spot.x;
    t.y = spot.y;
  }
}
