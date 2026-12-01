import 'dart:math';

/// Tipo de tile do criador de mapas. As cores e padrões são desenhados pelo
/// app, então não dependem de imagens externas.
class TileType {
  const TileType(this.id, this.pt, this.en, this.color,
      {this.blocksSight = false, this.blocksMove = false, this.difficult = false, this.pattern = 'plain'});

  final String id;
  final String pt;
  final String en;
  final int color;
  final bool blocksSight;
  final bool blocksMove;
  final bool difficult;

  /// plain, planks, bricks, grass, water, dots, door, tree
  final String pattern;
}

const tileTypes = <TileType>[
  TileType('stone', 'Piso de pedra', 'Stone floor', 0xFF5B5A63, pattern: 'bricks'),
  TileType('wood', 'Piso de madeira', 'Wood floor', 0xFF7A5232, pattern: 'planks'),
  TileType('grass', 'Grama', 'Grass', 0xFF3E6B35, pattern: 'grass'),
  TileType('dirt', 'Terra', 'Dirt', 0xFF6B4F34, pattern: 'dots'),
  TileType('sand', 'Areia', 'Sand', 0xFFC2A66B, pattern: 'dots'),
  TileType('water', 'Água (terreno difícil)', 'Water (difficult)', 0xFF2B5C8A, difficult: true, pattern: 'water'),
  TileType('rubble', 'Escombros (terreno difícil)', 'Rubble (difficult)', 0xFF6E6656, difficult: true, pattern: 'dots'),
  TileType('wall', 'Parede de pedra', 'Stone wall', 0xFF26232B, blocksSight: true, blocksMove: true, pattern: 'bricks'),
  TileType('wall_wood', 'Parede de madeira', 'Wooden wall', 0xFF3B2617, blocksSight: true, blocksMove: true, pattern: 'planks'),
  TileType('door', 'Porta fechada', 'Closed door', 0xFF8A5A2B, blocksSight: true, blocksMove: true, pattern: 'door'),
  TileType('door_open', 'Porta aberta', 'Open door', 0xFF5E4630, pattern: 'door'),
  TileType('tree', 'Árvore', 'Tree', 0xFF1F4A22, blocksSight: true, blocksMove: true, pattern: 'tree'),
];

TileType? tileById(String? id) => id == null ? null : tileTypes.where((t) => t.id == id).firstOrNull;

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
  })  : tiles = tiles ?? {},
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

  int key(int x, int y) => y * width + x;
  bool inside(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;
  TileType? tileAt(int x, int y) => inside(x, y) ? tileById(tiles[key(x, y)]) : null;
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
  var x = x0, y = y0;
  final dx = (x1 - x0).abs(), dy = -(y1 - y0).abs();
  final sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1;
  var err = dx + dy;
  while (!(x == x1 && y == y1)) {
    if (!(x == x0 && y == y0) && map.blocksSight(x, y)) return false;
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
  return true;
}

/// Quadrados iluminados por luzes do mapa e dos tokens.
Set<int> litCells(TableMap map) {
  final lit = <int>{};
  void light(int cx, int cy, int r) {
    for (var y = max(0, cy - r); y <= min(map.height - 1, cy + r); y++) {
      for (var x = max(0, cx - r); x <= min(map.width - 1, cx + r); x++) {
        if ((x - cx) * (x - cx) + (y - cy) * (y - cy) > r * r) continue;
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
        final d2 = (x - v.x) * (x - v.x) + (y - v.y) * (y - v.y);
        final seenByLight = lit == null ||
            lit.contains(k) ||
            (v.darkvision > 0 && d2 <= v.darkvision * v.darkvision) ||
            // Na penumbra enxerga-se de perto mesmo sem luz.
            (map.ambient == Ambient.dim && d2 <= 4);
        if (!seenByLight) continue;
        if (hasLineOfSight(map, v.x, v.y, x, y)) visible.add(k);
      }
    }
  }
  return visible;
}
