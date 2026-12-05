import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

// ============================================================================
// Sistema de tiles com texturas (camadas chão, muros e portas)
// ============================================================================
//
// As texturas ficam em `assets/tiles/<camada>/<nome>.png` (256×256, sem
// emendas). O id de um tile é o caminho sem extensão: `floor/green_grass`.
// Cada tile tem:
// - camada (`floor`, `wall`, `door`);
// - nome PT/EN;
// - tags de geração (`cidade`, `masmorra`, `caverna`, `laboratorio`): o
//   gerador aleatório só usa tiles com a tag do modo escolhido;
// - papéis (`road`, `indoor`, `outdoor`, `accent`, `window`): onde o gerador
//   usa o tile dentro do modo (estrada, piso de casa, terreno aberto...);
// - `seeThrough`: muro que bloqueia o movimento mas deixa ver (vidro).
// Para adicionar um tile: ponha o PNG na pasta da camada e uma linha aqui.

enum TileLayer { floor, wall, door }

/// Tags de geração (modos do gerador aleatório).
const genModes = ['cidade', 'masmorra', 'caverna', 'laboratorio'];

class TileDef {
  const TileDef(this.id, this.pt, this.en, this.color,
      {this.gen = const {}, this.roles = const {}, this.seeThrough = false});

  /// `camada/nome` (também é o caminho da textura).
  final String id;
  final String pt;
  final String en;

  /// Cor média (miniaturas e enquanto a textura carrega).
  final int color;
  final Set<String> gen;
  final Set<String> roles;
  final bool seeThrough;

  TileLayer get layer => TileLayer.values.byName(id.split('/').first);
  String get asset => 'assets/tiles/$id.png';
  String name(bool pt) => pt ? this.pt : en;
}

/// Tile "Vazio": buraco para o espaço, sem textura.
const spaceTile = 'floor/space';

const tileCatalog = <TileDef>[
  // ---------- Chão: fantasia
  TileDef('floor/green_grass', 'Grama verde', 'Green grass', 0xFF4C7A35, gen: {'cidade'}, roles: {'outdoor'}),
  TileDef('floor/dead_grass', 'Grama seca', 'Dead grass', 0xFF9A6B32, gen: {'cidade'}, roles: {'outdoor'}),
  TileDef('floor/mystic_grass', 'Grama mística', 'Mystic grass', 0xFF3F6E66, gen: {'cidade', 'caverna'}, roles: {'outdoor', 'accent'}),
  TileDef('floor/wasteland_dirt', 'Terra batida', 'Wasteland dirt', 0xFF7A5E43, gen: {'cidade', 'caverna'}, roles: {'road', 'outdoor'}),
  TileDef('floor/clear_sand', 'Areia clara', 'Clear sand', 0xFFC9B07A, gen: {'cidade', 'caverna'}, roles: {'road', 'outdoor'}),
  TileDef('floor/red_sand', 'Dunas vermelhas', 'Red sand dunes', 0xFFA4583A, gen: {'caverna'}, roles: {'outdoor'}),
  TileDef('floor/cave_rocks', 'Rocha de caverna', 'Cave rocks', 0xFF5E5852, gen: {'caverna', 'masmorra'}, roles: {'outdoor', 'indoor'}),
  TileDef('floor/mossy_stone', 'Pedra com musgo', 'Mossy stone tiles', 0xFF5C6650, gen: {'masmorra', 'cidade'}, roles: {'indoor', 'road'}),
  TileDef('floor/old_temple', 'Piso de templo', 'Old temple tiles', 0xFF8A7F6C, gen: {'masmorra'}, roles: {'indoor', 'accent'}),
  TileDef('floor/sandstone', 'Arenito', 'Sandstone', 0xFFB8986A, gen: {'masmorra', 'cidade'}, roles: {'indoor', 'road'}),
  TileDef('floor/wooden_floor', 'Assoalho de madeira', 'Wooden floor', 0xFF7D5533, gen: {'cidade', 'masmorra'}, roles: {'indoor'}),
  // ---------- Chão: ficção científica
  TileDef('floor/concrete_tiles', 'Piso de concreto', 'Concrete tiled floor', 0xFF85878A, gen: {'laboratorio'}, roles: {'indoor', 'road'}),
  TileDef('floor/urban_concrete', 'Concreto urbano', 'Urban concrete tiles', 0xFF77736D, gen: {'laboratorio'}, roles: {'road', 'outdoor'}),
  TileDef('floor/quartz_mech', 'Quartzo mecânico', 'Holy quartz mechanic floor', 0xFFB9B4AA, gen: {'laboratorio'}, roles: {'indoor', 'accent'}),
  TileDef('floor/iron_grate', 'Grade de ferro', 'Iron grate floor', 0xFF4D5257, gen: {'laboratorio'}, roles: {'road'}),
  TileDef('floor/power_tube_steel', 'Aço com tubos', 'Power tube steel floor', 0xFF5C6670, gen: {'laboratorio'}, roles: {'indoor'}),
  TileDef('floor/rusted_plate', 'Placas enferrujadas', 'Rusted plate floor', 0xFF7A5A44, gen: {'laboratorio'}, roles: {'indoor', 'road'}),
  TileDef('floor/warning_stripes', 'Faixas de alerta', 'Warning stripes', 0xFFB8A030, gen: {'laboratorio'}, roles: {'accent'}),
  // Vazio: o chão some e aparece o espaço (estrelas em parallax). Intransitável.
  TileDef(spaceTile, 'Vazio (espaço)', 'Void (space)', 0xFF070814),
  // ---------- Muros
  TileDef('wall/stone_brick', 'Tijolo de pedra', 'Stone brick wall', 0xFF6F6A63, gen: {'masmorra', 'cidade'}),
  TileDef('wall/dark_dungeon', 'Masmorra sombria', 'Dark dungeon wall', 0xFF3A3540, gen: {'masmorra'}),
  TileDef('wall/red_brick', 'Tijolo vermelho', 'Red brick wall', 0xFF8C4A3A, gen: {'cidade'}),
  TileDef('wall/oak_wood', 'Madeira de carvalho', 'Oak wooden wall', 0xFF6E4A2C, gen: {'cidade'}),
  TileDef('wall/elven_wood', 'Madeira élfica', 'Ornate elven wooden wall', 0xFF7A5C3A, gen: {'cidade'}),
  TileDef('wall/cave_rock', 'Rocha de caverna', 'Cave rock wall', 0xFF4F4943, gen: {'caverna'}),
  TileDef('wall/volcanic_rock', 'Rocha vulcânica', 'Volcanic rock wall', 0xFF3B3030, gen: {'caverna'}),
  TileDef('wall/scifi_steel', 'Aço sci-fi', 'Sci-fi steel wall', 0xFF5A646E, gen: {'laboratorio'}),
  TileDef('wall/rusted_iron', 'Ferro enferrujado', 'Rusted iron wall', 0xFF6B4E3C, gen: {'laboratorio'}),
  TileDef('wall/worn_iron', 'Ferro desgastado', 'Worn iron wall', 0xFF59595C, gen: {'laboratorio'}),
  TileDef('wall/glass_panel', 'Painel de vidro', 'Glass panel wall', 0xFF8FC2D8,
      gen: {'laboratorio', 'cidade'}, roles: {'window'}, seeThrough: true),
  // ---------- Portas
  TileDef('door/wooden', 'Porta de madeira', 'Wooden door', 0xFF7A5230, gen: {'cidade', 'masmorra'}),
  TileDef('door/elven', 'Porta élfica', 'Ornate elven door', 0xFF8A6A3E, gen: {'cidade'}),
  TileDef('door/iron_bunker', 'Porta de bunker', 'Iron bunker door', 0xFF5A5C5E, gen: {'laboratorio', 'masmorra'}),
  TileDef('door/scifi', 'Porta sci-fi', 'Sci-fi door', 0xFF6A7682, gen: {'laboratorio'}),
];

final Map<String, TileDef> _catalogById = {for (final t in tileCatalog) t.id: t};
TileDef? tileDef(String? id) => id == null ? null : _catalogById[id];
Iterable<TileDef> tilesOf(TileLayer layer, {String? gen, String? role}) => tileCatalog.where((t) =>
    t.layer == layer && (gen == null || t.gen.contains(gen)) && (role == null || t.roles.contains(role)));

// ============================================================================
// Formas das camadas
// ============================================================================

List<double> _flat(List<Offset> pts) => [for (final p in pts) ...[_r1(p.dx), _r1(p.dy)]];
double _r1(double v) => (v * 10).roundToDouble() / 10;
List<Offset> _unflat(Object? raw) {
  final l = ((raw as List?) ?? const []).map((e) => (e as num).toDouble()).toList();
  return [for (var i = 0; i + 1 < l.length; i += 2) Offset(l[i], l[i + 1])];
}

/// Forma pintada na camada do chão. `tile` vazio = borracha (apaga o chão).
class FloorShape {
  FloorShape({required this.id, required this.tile, required this.kind, required this.pts, this.r = 0, this.soft = false});

  final String id;
  final String tile;

  /// `rect` (2 cantos), `circle` (centro + raio), `poly` (vértices) ou
  /// `stroke` (pincel: pontos + raio).
  final String kind;
  final List<Offset> pts;
  final double r;

  /// Pincelada com borda suave (transição de terreno).
  final bool soft;

  Map<String, dynamic> toJson() =>
      {'id': id, 'tile': tile, 'kind': kind, 'pts': _flat(pts), if (r > 0) 'r': _r1(r), if (soft) 'soft': true};
  factory FloorShape.fromJson(Map<String, dynamic> j) => FloorShape(
        id: '${j['id']}',
        tile: '${j['tile'] ?? ''}',
        kind: '${j['kind'] ?? 'poly'}',
        pts: _unflat(j['pts']),
        r: (j['r'] as num?)?.toDouble() ?? 0,
        soft: j['soft'] == true,
      );

  Rect get bounds {
    if (kind == 'circle' && pts.isNotEmpty) return Rect.fromCircle(center: pts.first, radius: r);
    if (pts.isEmpty) return Rect.zero;
    var b = Rect.fromPoints(pts.first, pts.first);
    for (final p in pts) {
      b = b.expandToInclude(Rect.fromPoints(p, p));
    }
    return kind == 'stroke' ? b.inflate(r) : b;
  }

  /// O ponto está dentro da forma?
  bool contains(Offset p) {
    switch (kind) {
      case 'rect':
        return pts.length >= 2 && Rect.fromPoints(pts[0], pts[1]).contains(p);
      case 'circle':
        return pts.isNotEmpty && (p - pts.first).distance <= r;
      case 'stroke':
        if (pts.length == 1) return (p - pts.first).distance <= r;
        for (var i = 0; i + 1 < pts.length; i++) {
          if (distToSegment(p, pts[i], pts[i + 1]) <= r) return true;
        }
        return false;
      default:
        return pointInPolygon(p, pts);
    }
  }
}

/// Muro: linha com vértices (aberta ou fechada) ou curva (início, controle, fim).
class WallLine {
  WallLine({required this.id, required this.tile, required this.pts, this.closed = false, this.curve = false, this.thickness = 1});

  final String id;
  String tile;
  final List<Offset> pts;
  final bool closed;
  final bool curve;

  /// Escala da espessura: 1 = 12 px (1/4 de casa).
  double thickness;

  double get width => 12 * thickness;
  bool get seeThrough => tileDef(tile)?.seeThrough ?? false;

  /// Pontos da linha (a curva vira 16 segmentos).
  List<Offset> get path {
    if (curve && pts.length == 3) {
      final a = pts[0], c = pts[1], b = pts[2];
      return [
        for (var i = 0; i <= 16; i++)
          () {
            final t = i / 16, u = 1 - t;
            return a * (u * u) + c * (2 * u * t) + b * (t * t);
          }(),
      ];
    }
    return closed && pts.length > 2 ? [...pts, pts.first] : pts;
  }

  /// Vértices onde uma porta pode se prender.
  List<Offset> get vertices => curve && pts.length == 3 ? [pts[0], pts[2]] : pts;

  Map<String, dynamic> toJson() => {
        'id': id,
        'tile': tile,
        'pts': _flat(pts),
        if (closed) 'closed': true,
        if (curve) 'curve': true,
        'thickness': thickness,
      };
  factory WallLine.fromJson(Map<String, dynamic> j) => WallLine(
        id: '${j['id']}',
        tile: '${j['tile'] ?? 'wall/stone_brick'}',
        pts: _unflat(j['pts']),
        closed: j['closed'] == true,
        curve: j['curve'] == true,
        thickness: (j['thickness'] as num?)?.toDouble() ?? 1,
      );
}

/// Porta entre dois vértices de muro.
class DoorObj {
  DoorObj({
    required this.id,
    required this.tile,
    required this.a,
    required this.b,
    this.isDouble = false,
    this.openable = true,
    this.locked = false,
    this.open = false,
    this.side = 1,
    this.thickness = 1,
  });

  final String id;
  String tile;
  Offset a;
  Offset b;
  bool isDouble;

  /// Pode ser aberta pelos jogadores (falso = porta falsa/emperrada).
  bool openable;
  bool locked;
  bool open;

  /// Lado para onde abre: 1 = à esquerda de a→b, -1 = à direita.
  int side;
  double thickness;

  double get width => 12 * thickness;

  /// Tamanho da porta em % de uma casa da grade (comprimento × espessura).
  double sizeOfCell(double cell) => length * width / (cell * cell);

  /// Uma criatura deste tamanho passa pela porta (aberta)? Minúscula: porta
  /// de 5% da casa; pequena: 10%; média: 20%; grande: porta de 2 casas ou
  /// mais; enorme e imensa não usam portas.
  bool fits(String sizeCategory, double cell) {
    final s = sizeOfCell(cell);
    return switch (sizeCategory) {
      'tiny' => s >= 0.05,
      'small' => s >= 0.10,
      'large' => length >= cell * 2 - 1 && s >= 0.20,
      'huge' || 'gargantuan' => false,
      _ => s >= 0.20,
    };
  }

  Offset get mid => (a + b) / 2;

  /// Folhas da porta como aparecem desenhadas (aberta: giradas para o lado
  /// de abertura). Servem para clicar na imagem da porta.
  List<(Offset, Offset)> get leaves {
    final dir = b - a;
    final len = dir.distance;
    final ang = atan2(dir.dy, dir.dx);
    final sw = open ? side * -pi / 2 : 0.0;
    Offset tip(Offset from, double l, double an) => from + Offset(cos(an), sin(an)) * l;
    if (!isDouble) return [(a, tip(a, len, ang + sw))];
    return [(a, tip(a, len / 2, ang + sw)), (b, tip(b, len / 2, ang + pi - sw))];
  }
  double get length => (b - a).distance;

  /// Direção (unitária) para onde a porta abre.
  Offset get swingDir {
    final d = b - a;
    final len = d.distance;
    if (len == 0) return Offset.zero;
    return Offset(d.dy, -d.dx) / len * side.toDouble();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tile': tile,
        'pts': _flat([a, b]),
        if (isDouble) 'double': true,
        if (!openable) 'openable': false,
        if (locked) 'locked': true,
        if (open) 'open': true,
        'side': side,
        'thickness': thickness,
      };
  factory DoorObj.fromJson(Map<String, dynamic> j) {
    final p = _unflat(j['pts']);
    return DoorObj(
      id: '${j['id']}',
      tile: '${j['tile'] ?? 'door/wooden'}',
      a: p.isNotEmpty ? p[0] : Offset.zero,
      b: p.length > 1 ? p[1] : Offset.zero,
      isDouble: j['double'] == true,
      openable: j['openable'] != false,
      locked: j['locked'] == true,
      open: j['open'] == true,
      side: (j['side'] as num?)?.toInt() == -1 ? -1 : 1,
      thickness: (j['thickness'] as num?)?.toDouble() ?? 1,
    );
  }
}

// ============================================================================
// Geometria: segmentos, casas sólidas (regra dos 40%) e linha de visão
// ============================================================================

double distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

bool pointInPolygon(Offset p, List<Offset> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

/// Os segmentos p–q e a–b se cruzam (inclui encostar)?
bool segmentsIntersect(Offset p, Offset q, Offset a, Offset b) {
  final r = q - p, s = b - a;
  final den = _cross(r, s);
  final ap = a - p;
  if (den.abs() < 1e-9) {
    // Paralelos: só contam se colineares e sobrepostos.
    if (_cross(ap, r).abs() > 1e-6) return false;
    final rr = r.dx * r.dx + r.dy * r.dy;
    if (rr == 0) return false;
    final t0 = (ap.dx * r.dx + ap.dy * r.dy) / rr;
    final t1 = t0 + (s.dx * r.dx + s.dy * r.dy) / rr;
    return max(t0, t1) >= 0 && min(t0, t1) <= 1;
  }
  final t = _cross(ap, s) / den, u = _cross(ap, r) / den;
  return t >= -1e-9 && t <= 1 + 1e-9 && u >= -1e-9 && u <= 1 + 1e-9;
}

/// Parâmetro t (0..1 em p→q) onde p–q cruza a–b, ou null.
double? rayHit(Offset p, Offset q, Offset a, Offset b) {
  final r = q - p, s = b - a;
  final den = _cross(r, s);
  if (den.abs() < 1e-9) return null;
  final ap = a - p;
  final t = _cross(ap, s) / den, u = _cross(ap, r) / den;
  if (t < 0 || t > 1 || u < 0 || u > 1) return null;
  return t;
}

class WallSeg {
  const WallSeg(this.a, this.b, this.half, {required this.sight, required this.move, this.doorId});
  final Offset a, b;
  final double half;
  final bool sight;
  final bool move;
  final String? doorId;
}

/// Geometria derivada dos muros e portas de um mapa (refeita a cada mudança).
class WallGeometry {
  WallGeometry({
    required this.cols,
    required this.rows,
    required this.cell,
    required List<WallLine> walls,
    required List<DoorObj> doors,
    required this.cellCenters,
  }) {
    for (final w in walls) {
      final p = w.path;
      for (var i = 0; i + 1 < p.length; i++) {
        segs.add(WallSeg(p[i], p[i + 1], w.width / 2, sight: !w.seeThrough, move: true));
      }
    }
    for (final d in doors) {
      if (d.open) {
        openDoors.add(d);
        continue;
      }
      segs.add(WallSeg(d.a, d.b, d.width / 2, sight: true, move: true, doorId: d.id));
    }
    _bw = max(1, (cols + 2));
    _bh = max(1, (rows + 2));
    _buckets = List.generate(_bw * _bh, (_) => <int>[]);
    for (var i = 0; i < segs.length; i++) {
      final s = segs[i];
      final x0 = ((min(s.a.dx, s.b.dx) - s.half - 1) / cell).floor(), x1 = ((max(s.a.dx, s.b.dx) + s.half + 1) / cell).floor();
      final y0 = ((min(s.a.dy, s.b.dy) - s.half - 1) / cell).floor(), y1 = ((max(s.a.dy, s.b.dy) + s.half + 1) / cell).floor();
      for (var y = max(0, y0); y <= min(_bh - 1, y1); y++) {
        for (var x = max(0, x0); x <= min(_bw - 1, x1); x++) {
          _buckets[y * _bw + x].add(i);
        }
      }
    }
    _stamp = Int32List(segs.length);
    _computeSolid();
    doorCells = {};
    for (final d in openDoors) {
      for (var k = 0; k < cellCenters.length; k++) {
        if (distToSegment(cellCenters[k], d.a, d.b) <= cell * 0.75) (doorCells[k] ??= []).add(d);
      }
    }
  }

  /// A casa [k] dá passagem a esse tamanho? (sólida pelos muros só se uma
  /// porta aberta que passa por ela comportar a criatura)
  bool passable(int k, String sizeCategory) {
    if (solid[k] == 0) return true;
    return doorCells[k]?.any((d) => d.fits(sizeCategory, cell)) ?? false;
  }

  /// Passar de p a q atravessa o vão de uma porta aberta onde a criatura
  /// não cabe?
  bool doorTooSmall(Offset p, Offset q, String sizeCategory) {
    for (final d in openDoors) {
      if (!d.fits(sizeCategory, cell) && segmentsIntersect(p, q, d.a, d.b)) return true;
    }
    return false;
  }

  final int cols, rows;
  final double cell;

  /// Centro de cada casa do mapa (índice = chave da casa).
  final List<Offset> cellCenters;
  final List<WallSeg> segs = [];

  /// Portas abertas (o vão delas decide quem passa, pelo tamanho).
  final List<DoorObj> openDoors = [];

  /// Portas abertas que passam por cada casa (casa sólida com porta aberta
  /// deixa passar quem cabe na porta).
  late final Map<int, List<DoorObj>> doorCells;
  late final int _bw, _bh;
  late final List<List<int>> _buckets;
  late final Int32List _stamp;
  int _tick = 0;

  /// Casas cobertas em 40% ou mais por muro/porta fechada (bloqueiam passagem).
  late final Uint8List solid;

  bool get isEmpty => segs.isEmpty;

  void _computeSolid() {
    solid = Uint8List(cellCenters.length);
    if (segs.isEmpty) return;
    const n = 6; // 6×6 amostras por casa
    final half = cell / 2;
    for (var k = 0; k < cellCenters.length; k++) {
      final c = cellCenters[k];
      final cands = _near(c, half + 1);
      if (cands.isEmpty) continue;
      var covered = 0;
      for (var iy = 0; iy < n; iy++) {
        for (var ix = 0; ix < n; ix++) {
          final p = Offset(c.dx - half + (ix + 0.5) * cell / n, c.dy - half + (iy + 0.5) * cell / n);
          for (final i in cands) {
            final s = segs[i];
            if (s.move && distToSegment(p, s.a, s.b) <= s.half) {
              covered++;
              break;
            }
          }
        }
      }
      if (covered >= n * n * 0.4) solid[k] = 1;
    }
  }

  /// Segmentos perto de um ponto (pela grade de baldes).
  List<int> _near(Offset p, double r) {
    final out = <int>[];
    _tick++;
    final x0 = ((p.dx - r) / cell).floor(), x1 = ((p.dx + r) / cell).floor();
    final y0 = ((p.dy - r) / cell).floor(), y1 = ((p.dy + r) / cell).floor();
    for (var y = max(0, y0); y <= min(_bh - 1, y1); y++) {
      for (var x = max(0, x0); x <= min(_bw - 1, x1); x++) {
        for (final i in _buckets[y * _bw + x]) {
          if (_stamp[i] == _tick) continue;
          _stamp[i] = _tick;
          out.add(i);
        }
      }
    }
    return out;
  }

  /// A linha p→q cruza algum muro que bloqueia visão ([sight]) ou passagem?
  bool crosses(Offset p, Offset q, {required bool sight}) {
    if (segs.isEmpty) return false;
    _tick++;
    var x = (p.dx / cell).floor(), y = (p.dy / cell).floor();
    final ex = (q.dx / cell).floor(), ey = (q.dy / cell).floor();
    final dx = q.dx - p.dx, dy = q.dy - p.dy;
    final stepX = dx > 0 ? 1 : -1, stepY = dy > 0 ? 1 : -1;
    final tdx = dx == 0 ? double.infinity : cell / dx.abs();
    final tdy = dy == 0 ? double.infinity : cell / dy.abs();
    var tmx = dx == 0 ? double.infinity : ((stepX > 0 ? (x + 1) * cell - p.dx : p.dx - x * cell) / dx.abs());
    var tmy = dy == 0 ? double.infinity : ((stepY > 0 ? (y + 1) * cell - p.dy : p.dy - y * cell) / dy.abs());
    final steps = (ex - x).abs() + (ey - y).abs() + 2;
    for (var n = 0; n <= steps; n++) {
      if (x >= 0 && y >= 0 && x < _bw && y < _bh) {
        for (final i in _buckets[y * _bw + x]) {
          if (_stamp[i] == _tick) continue;
          _stamp[i] = _tick;
          final s = segs[i];
          if (sight ? !s.sight : !s.move) continue;
          if (segmentsIntersect(p, q, s.a, s.b)) return true;
        }
      }
      if (x == ex && y == ey) break;
      if (tmx < tmy) {
        tmx += tdx;
        x += stepX;
      } else {
        tmy += tdy;
        y += stepY;
      }
    }
    return false;
  }

  /// Polígono do que se vê a partir de [o] (raios até os muros), para a
  /// névoa precisa. [bounds] = limites do mapa.
  List<Offset> visibility(Offset o, Rect bounds) {
    final border = [
      WallSeg(bounds.topLeft, bounds.topRight, 0, sight: true, move: true),
      WallSeg(bounds.topRight, bounds.bottomRight, 0, sight: true, move: true),
      WallSeg(bounds.bottomRight, bounds.bottomLeft, 0, sight: true, move: true),
      WallSeg(bounds.bottomLeft, bounds.topLeft, 0, sight: true, move: true),
    ];
    // Um ângulo por ponta de muro (sem repetir pontas compartilhadas).
    final ends = <int, Offset>{};
    for (final s in [...segs.where((s) => s.sight), ...border]) {
      for (final e in [s.a, s.b]) {
        ends[(e.dx * 2).round() * 100003 + (e.dy * 2).round()] = e;
      }
    }
    final angles = <double>[for (var i = 0; i < 64; i++) i * pi * 2 / 64];
    for (final e in ends.values) {
      final a = atan2(e.dy - o.dy, e.dx - o.dx);
      angles
        ..add(a - 1e-4)
        ..add(a)
        ..add(a + 1e-4);
    }
    angles.sort();
    final far = bounds.longestSide * 2 + 10;
    final out = <Offset>[];
    for (final a in angles) {
      final q = o + Offset(cos(a), sin(a)) * far;
      var best = _nearestHit(o, q);
      for (final s in border) {
        final t = rayHit(o, q, s.a, s.b);
        if (t != null && t < best) best = t;
      }
      out.add(o + (q - o) * best);
    }
    return out;
  }

  /// Primeiro muro (que bloqueia visão) no raio p→q, andando casa a casa
  /// pela grade de baldes: para assim que achar o mais perto. 1 = nenhum.
  double _nearestHit(Offset p, Offset q) {
    if (segs.isEmpty) return 1;
    _tick++;
    var x = (p.dx / cell).floor(), y = (p.dy / cell).floor();
    final dx = q.dx - p.dx, dy = q.dy - p.dy;
    final stepX = dx > 0 ? 1 : -1, stepY = dy > 0 ? 1 : -1;
    final tdx = dx == 0 ? double.infinity : cell / dx.abs();
    final tdy = dy == 0 ? double.infinity : cell / dy.abs();
    var tmx = dx == 0 ? double.infinity : ((stepX > 0 ? (x + 1) * cell - p.dx : p.dx - x * cell) / dx.abs());
    var tmy = dy == 0 ? double.infinity : ((stepY > 0 ? (y + 1) * cell - p.dy : p.dy - y * cell) / dy.abs());
    var best = 1.0;
    for (var n = 0; n < (_bw + _bh) * 2 + 4; n++) {
      if (x >= 0 && y >= 0 && x < _bw && y < _bh) {
        for (final i in _buckets[y * _bw + x]) {
          if (_stamp[i] == _tick) continue;
          _stamp[i] = _tick;
          final s = segs[i];
          if (!s.sight) continue;
          final t = rayHit(p, q, s.a, s.b);
          if (t != null && t < best) best = t;
        }
      } else if ((stepX > 0 ? x >= _bw : x < 0) || (stepY > 0 ? y >= _bh : y < 0)) {
        break; // saiu da grade
      }
      // O acerto mais perto já está antes da saída desta casa: pronto.
      if (best <= min(tmx, tmy)) break;
      if (tmx < tmy) {
        tmx += tdx;
        x += stepX;
      } else {
        tmy += tdy;
        y += stepY;
      }
    }
    return best;
  }
}
