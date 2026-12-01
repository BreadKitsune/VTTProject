import 'dart:convert';
import 'dart:math';
import 'dart:ui' show Offset, Size;

/// Tags de tile. Cada tile tem uma ou mais:
/// - `common`: solo comum, anda-se normalmente;
/// - `difficult`: terreno difícil (custa o dobro de movimento);
/// - `solid`: sólido, bloqueia visão e passagem (fantasmas/translúcidos atravessam);
/// - `impassable`: impossível de travessia para qualquer token (abismo, vazio).
const tileTags = ['common', 'difficult', 'solid', 'impassable'];

/// Tipo de tile do criador de mapas. As cores e padrões são desenhados pelo
/// app, então não dependem de imagens externas.
class TileType {
  const TileType(this.id, this.pt, this.en, this.color,
      {this.tags = const {'common'}, this.pattern = 'plain', this.custom = false});

  final String id;
  final String pt;
  final String en;
  final int color;
  final Set<String> tags;

  /// plain, planks, bricks, grass, water, dots, door, tree, void
  final String pattern;

  /// Criado pelo mestre neste mapa.
  final bool custom;

  bool get solid => tags.contains('solid');
  bool get impassable => tags.contains('impassable');
  bool get blocksSight => solid;
  bool get blocksMove => solid || impassable;
  bool get difficult => tags.contains('difficult');

  String name(bool pt) => pt ? this.pt : en;

  Map<String, dynamic> toJson() =>
      {'id': id, 'pt': pt, 'en': en, 'color': color, 'tags': tags.toList(), 'pattern': pattern};

  factory TileType.fromJson(Map<String, dynamic> j) => TileType(
        j['id'] as String,
        j['pt'] as String? ?? j['id'] as String,
        j['en'] as String? ?? j['pt'] as String? ?? j['id'] as String,
        (j['color'] as num?)?.toInt() ?? 0xFF777777,
        tags: ((j['tags'] as List?) ?? const ['common']).map((e) => '$e').toSet(),
        pattern: j['pattern'] as String? ?? 'plain',
        custom: true,
      );
}

const tileTypes = <TileType>[
  TileType('stone', 'Piso de pedra', 'Stone floor', 0xFF5B5A63, pattern: 'bricks'),
  TileType('wood', 'Piso de madeira', 'Wood floor', 0xFF7A5232, pattern: 'planks'),
  TileType('grass', 'Grama', 'Grass', 0xFF3E6B35, pattern: 'grass'),
  TileType('dirt', 'Terra', 'Dirt', 0xFF6B4F34, pattern: 'dots'),
  TileType('sand', 'Areia', 'Sand', 0xFFC2A66B, pattern: 'dots'),
  TileType('water', 'Água', 'Water', 0xFF2B5C8A, tags: {'difficult'}, pattern: 'water'),
  TileType('rubble', 'Escombros', 'Rubble', 0xFF6E6656, tags: {'difficult'}, pattern: 'dots'),
  TileType('wall', 'Parede de pedra', 'Stone wall', 0xFF26232B, tags: {'solid'}, pattern: 'bricks'),
  TileType('wall_wood', 'Parede de madeira', 'Wooden wall', 0xFF3B2617, tags: {'solid'}, pattern: 'planks'),
  TileType('door', 'Porta fechada', 'Closed door', 0xFF8A5A2B, tags: {'solid'}, pattern: 'door'),
  TileType('door_open', 'Porta aberta', 'Open door', 0xFF5E4630, pattern: 'door'),
  TileType('tree', 'Árvore', 'Tree', 0xFF1F4A22, tags: {'solid'}, pattern: 'tree'),
  TileType('chasm', 'Abismo', 'Chasm', 0xFF0B0A10, tags: {'impassable'}, pattern: 'void'),
  TileType('void', 'Vazio', 'Void', 0xFF000000, tags: {'impassable'}, pattern: 'void'),
];

TileType? tileById(String? id, [List<TileType> custom = const []]) {
  if (id == null) return null;
  return custom.where((t) => t.id == id).firstOrNull ?? tileTypes.where((t) => t.id == id).firstOrNull;
}

class MapToken {
  MapToken({
    required this.id,
    required this.name,
    required this.x,
    required this.y,
    this.characterId,
    this.color = 0xFFB0812F,
    this.image,
    this.lightRadius = 0,
    this.darkvision = 0,
    this.hidden = false,
    this.translucent = false,
    this.creature,
  });

  final String id;
  String name;
  int x;
  int y;

  /// Ficha ligada ao token (null para monstros/NPCs genéricos).
  String? characterId;
  int color;

  /// Caminho da imagem importada pelo mestre.
  String? image;

  /// Luz carregada (tocha etc.) e visão no escuro, em quadrados.
  int lightRadius;
  int darkvision;

  /// Escondido dos jogadores (só o mestre vê).
  bool hidden;

  /// Translúcido (fantasmas): atravessa e pode ficar em tiles sólidos.
  bool translucent;

  /// Ficha de criatura do compêndio (já com ajuste fraco/forte) e os PV
  /// atuais em `hpNow`. Null para tokens comuns e de personagens.
  Map<String, dynamic>? creature;

  /// Cópia com outro id e posição (Ctrl+C / Ctrl+V do mestre).
  MapToken copyAt(int nx, int ny, String newId) => MapToken.fromJson({
        ...jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>,
        'id': newId,
        'x': nx,
        'y': ny,
      });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'x': x,
        'y': y,
        'characterId': characterId,
        'color': color,
        'image': image,
        'lightRadius': lightRadius,
        'darkvision': darkvision,
        'hidden': hidden,
        'translucent': translucent,
        if (creature != null) 'creature': creature,
      };

  factory MapToken.fromJson(Map<String, dynamic> j) => MapToken(
        id: j['id'] as String,
        name: j['name'] as String? ?? '?',
        x: (j['x'] as num?)?.toInt() ?? 0,
        y: (j['y'] as num?)?.toInt() ?? 0,
        characterId: j['characterId'] as String?,
        color: (j['color'] as num?)?.toInt() ?? 0xFFB0812F,
        image: j['image'] as String?,
        lightRadius: (j['lightRadius'] as num?)?.toInt() ?? 0,
        darkvision: (j['darkvision'] as num?)?.toInt() ?? 0,
        hidden: j['hidden'] == true,
        translucent: j['translucent'] == true,
        creature: j['creature'] is Map ? Map<String, dynamic>.from(j['creature'] as Map) : null,
      );
}

class LightSource {
  LightSource({required this.id, required this.x, required this.y, this.radius = 6});
  final String id;
  int x;
  int y;
  int radius;

  Map<String, dynamic> toJson() => {'id': id, 'x': x, 'y': y, 'radius': radius};
  factory LightSource.fromJson(Map<String, dynamic> j) => LightSource(
        id: j['id'] as String,
        x: (j['x'] as num).toInt(),
        y: (j['y'] as num).toInt(),
        radius: (j['radius'] as num?)?.toInt() ?? 6,
      );
}

/// Iluminação do ambiente definida pelo mestre.
enum Ambient { bright, dim, dark }

/// Um mapa da mesa: grade de tiles, tokens, luzes e névoa.
class TableMap {
  TableMap({
    required this.id,
    required this.name,
    this.width = 30,
    this.height = 20,
    Map<int, String>? tiles,
    List<MapToken>? tokens,
    List<LightSource>? lights,
    Set<int>? explored,
    this.ambient = Ambient.bright,
    this.fog = true,
    this.mood,
    this.grid = 'square',
    List<TileType>? customTiles,
  })  : customTiles = customTiles ?? [],
        tiles = tiles ?? {},
        tokens = tokens ?? [],
        lights = lights ?? [],
        explored = explored ?? {};

  final String id;
  String name;
  int width;
  int height;
  final Map<int, String> tiles;
  final List<MapToken> tokens;
  final List<LightSource> lights;

  /// Quadrados já vistos pelos jogadores (ficam escurecidos, sem tokens).
  final Set<int> explored;
  Ambient ambient;
  bool fog;

  /// Clima do mapa para a playlist automática: calm, city ou exploration.
  String? mood;

  /// Grade: "square" (quadrados) ou "hex" (hexágonos, linhas deslocadas).
  String grid;
  bool get hex => grid == 'hex';

  // ---------- Geometria da grade (pixels) ----------

  static const double cell = 48;
  static final double _r = cell / sqrt(3); // raio do hexágono (ponta para cima)

  /// Centro do quadrado/hexágono em pixels.
  Offset center(int x, int y) => hex
      ? Offset(cell * (x + 0.5 * (y & 1)) + cell / 2, _r + y * 1.5 * _r)
      : Offset((x + 0.5) * cell, (y + 0.5) * cell);

  /// Tamanho total do mapa em pixels.
  Size get pixelSize =>
      hex ? Size(cell * (width + 0.5), _r * (1.5 * (height - 1) + 2)) : Size(width * cell, height * cell);

  /// Polígono do quadrado/hexágono.
  List<Offset> polygon(int x, int y) {
    final c = center(x, y);
    if (!hex) {
      return [
        c + const Offset(-cell / 2, -cell / 2),
        c + const Offset(cell / 2, -cell / 2),
        c + const Offset(cell / 2, cell / 2),
        c + const Offset(-cell / 2, cell / 2),
      ];
    }
    return [
      for (var i = 0; i < 6; i++)
        c + Offset(_r * cos(pi / 180 * (60 * i - 30)), _r * sin(pi / 180 * (60 * i - 30))),
    ];
  }

  /// Quadrado/hexágono sob um ponto em pixels.
  Point<int> cellAt(Offset p) {
    if (!hex) return Point(p.dx ~/ cell, p.dy ~/ cell);
    final px = p.dx - cell / 2, py = p.dy - _r;
    final q = (sqrt(3) / 3 * px - py / 3) / _r;
    final r = (2 / 3 * py) / _r;
    final (cq, cr) = _cubeRound(q, r);
    return Point(cq + (cr - (cr & 1)) ~/ 2, cr);
  }

  static (int, int) _cubeRound(double q, double r) {
    final s = -q - r;
    var rq = q.round(), rr = r.round();
    final rs = s.round();
    final dq = (rq - q).abs(), dr = (rr - r).abs(), ds = (rs - s).abs();
    if (dq > dr && dq > ds) {
      rq = -rr - rs;
    } else if (dr > ds) {
      rr = -rq - rs;
    }
    return (rq, rr);
  }

  static (int, int) _toAxial(int x, int y) => (x - (y - (y & 1)) ~/ 2, y);

  /// Distância em casas. Quadrados: diagonal 5e (standard) ou PF2e (5-10).
  int distance(int x1, int y1, int x2, int y2, {String diagonal = 'standard'}) {
    if (!hex) return squaresBetween(x1, y1, x2, y2, diagonal: diagonal);
    final (q1, r1) = _toAxial(x1, y1);
    final (q2, r2) = _toAxial(x2, y2);
    final dq = q1 - q2, dr = r1 - r2;
    return max(dq.abs(), max(dr.abs(), (dq + dr).abs()));
  }

  /// Casas no caminho em linha reta (inclui início e fim).
  List<Point<int>> line(int x0, int y0, int x1, int y1) {
    if (!hex) {
      final out = <Point<int>>[];
      var x = x0, y = y0;
      final dx = (x1 - x0).abs(), dy = -(y1 - y0).abs();
      final sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1;
      var err = dx + dy;
      while (true) {
        out.add(Point(x, y));
        if (x == x1 && y == y1) return out;
        final e2 = 2 * err;
        if (e2 >= dy) {
          err += dy;
          x += sx;
        }
        if (e2 <= dx) {
          err += dx;
          y += sy;
        }
      }
    }
    final n = distance(x0, y0, x1, y1);
    final (q0, r0) = _toAxial(x0, y0);
    final (q1, r1) = _toAxial(x1, y1);
    final out = <Point<int>>[];
    for (var i = 0; i <= n; i++) {
      final t = n == 0 ? 0.0 : i / n;
      final (cq, cr) = _cubeRound(q0 + (q1 - q0) * t + 1e-6, r0 + (r1 - r0) * t + 1e-6);
      out.add(Point(cq + (cr - (cr & 1)) ~/ 2, cr));
    }
    return out;
  }

  /// ([x],[y]) está a até [radius] casas de ([cx],[cy])?
  bool within(int cx, int cy, int x, int y, int radius) => hex
      ? distance(cx, cy, x, y) <= radius
      : (x - cx) * (x - cx) + (y - cy) * (y - cy) <= radius * radius;

  /// Tiles criados pelo mestre neste mapa (com nome, cor e tags próprios).
  final List<TileType> customTiles;

  List<TileType> get allTiles => [...tileTypes, ...customTiles];

  int key(int x, int y) => y * width + x;
  bool inside(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;
  TileType? tileAt(int x, int y) => inside(x, y) ? tileById(tiles[key(x, y)], customTiles) : null;

  /// Um token pode ficar neste quadrado? Nunca em intransitável; em sólido só
  /// se for translúcido. Quadrado sem tile conta como solo comum.
  bool canEnter(int x, int y, {bool translucent = false}) {
    if (!inside(x, y)) return false;
    final t = tileAt(x, y);
    if (t == null) return true;
    if (t.impassable) return false;
    return translucent || !t.solid;
  }

  /// O caminho em linha reta de (x0,y0) até (x1,y1) passa só por quadrados
  /// permitidos (não atravessa paredes, a não ser translúcido).
  bool pathClear(int x0, int y0, int x1, int y1, {bool translucent = false}) {
    for (final p in line(x0, y0, x1, y1).skip(1)) {
      if (!canEnter(p.x, p.y, translucent: translucent)) return false;
    }
    return true;
  }

  bool blocksSight(int x, int y) => tileAt(x, y)?.blocksSight ?? false;

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1 << 16).toRadixString(36)}';

  /// Muda o tamanho mantendo os tiles que continuam dentro do mapa.
  void resize(int w, int h) {
    final old = Map.of(tiles);
    final oldW = width;
    tiles.clear();
    width = w;
    height = h;
    old.forEach((k, v) {
      final x = k % oldW, y = k ~/ oldW;
      if (inside(x, y)) tiles[key(x, y)] = v;
    });
    explored.clear();
    for (final t in tokens) {
      t.x = t.x.clamp(0, w - 1);
      t.y = t.y.clamp(0, h - 1);
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'width': width,
        'height': height,
        'tiles': {for (final e in tiles.entries) '${e.key}': e.value},
        'tokens': tokens.map((t) => t.toJson()).toList(),
        'lights': lights.map((l) => l.toJson()).toList(),
        'explored': explored.toList(),
        'ambient': ambient.name,
        'fog': fog,
        'mood': mood,
        'grid': grid,
        'customTiles': customTiles.map((t) => t.toJson()).toList(),
      };

  factory TableMap.fromJson(Map<String, dynamic> j) => TableMap(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Mapa',
        width: (j['width'] as num?)?.toInt() ?? 30,
        height: (j['height'] as num?)?.toInt() ?? 20,
        tiles: {
          for (final e in ((j['tiles'] as Map?) ?? const {}).entries) int.parse('${e.key}'): '${e.value}',
        },
        tokens: ((j['tokens'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => MapToken.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        lights: ((j['lights'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => LightSource.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        explored: ((j['explored'] as List?) ?? const []).map((e) => (e as num).toInt()).toSet(),
        ambient: Ambient.values.firstWhere((a) => a.name == j['ambient'], orElse: () => Ambient.bright),
        fog: j['fog'] != false,
        mood: j['mood'] as String?,
        grid: j['grid'] as String? ?? 'square',
        customTiles: ((j['customTiles'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => TileType.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
      );
}

// ---------------------------------------------------------------- Distância

/// Distância percorrida em quadrados entre dois pontos.
/// `standard` (5e): cada diagonal vale 1 quadrado.
/// `alternate5-10` (PF2e): diagonais alternam 1 e 2 quadrados.
int squaresBetween(int x1, int y1, int x2, int y2, {String diagonal = 'standard'}) {
  final dx = (x2 - x1).abs(), dy = (y2 - y1).abs();
  final diag = min(dx, dy), straight = max(dx, dy) - diag;
  if (diagonal == 'alternate5-10') return straight + diag + diag ~/ 2;
  return straight + diag;
}

// ---------------------------------------------------------------- Visão e névoa

/// Linha de visão entre o centro de dois quadrados (Bresenham). Paredes no
/// caminho bloqueiam; a parede de destino em si é visível.
bool hasLineOfSight(TableMap map, int x0, int y0, int x1, int y1) {
  final path = map.line(x0, y0, x1, y1);
  for (var i = 1; i < path.length - 1; i++) {
    if (map.blocksSight(path[i].x, path[i].y)) return false;
  }
  return true;
}

/// Quadrados iluminados por luzes do mapa e dos tokens.
Set<int> litCells(TableMap map) {
  final lit = <int>{};
  void light(int cx, int cy, int r) {
    for (var y = max(0, cy - r); y <= min(map.height - 1, cy + r); y++) {
      for (var x = max(0, cx - r); x <= min(map.width - 1, cx + r); x++) {
        if (!map.within(cx, cy, x, y, r)) continue;
        if (hasLineOfSight(map, cx, cy, x, y)) lit.add(map.key(x, y));
      }
    }
  }

  for (final l in map.lights) {
    light(l.x, l.y, l.radius);
  }
  for (final t in map.tokens) {
    if (t.lightRadius > 0) light(t.x, t.y, t.lightRadius);
  }
  return lit;
}

/// Quadrados que os [viewers] enxergam agora. Com luz plena, tudo em linha de
/// visão (até [maxRange]); na penumbra/escuro, só o que está iluminado ou
/// dentro da visão no escuro de cada token.
Set<int> visibleCells(TableMap map, Iterable<MapToken> viewers, {int maxRange = 60}) {
  final lit = map.ambient == Ambient.bright ? null : litCells(map);
  final visible = <int>{};
  for (final v in viewers) {
    final r = maxRange;
    for (var y = max(0, v.y - r); y <= min(map.height - 1, v.y + r); y++) {
      for (var x = max(0, v.x - r); x <= min(map.width - 1, v.x + r); x++) {
        final k = map.key(x, y);
        if (visible.contains(k)) continue;
        bool near(int radius) => map.within(v.x, v.y, x, y, radius);
        final seenByLight = lit == null ||
            lit.contains(k) ||
            (v.darkvision > 0 && near(v.darkvision)) ||
            // Na penumbra enxerga-se de perto mesmo sem luz.
            (map.ambient == Ambient.dim && near(2));
        if (!seenByLight) continue;
        if (hasLineOfSight(map, v.x, v.y, x, y)) visible.add(k);
      }
    }
  }
  return visible;
}
