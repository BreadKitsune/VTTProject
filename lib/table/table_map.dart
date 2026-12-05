import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'map_layers.dart';

export 'map_layers.dart';

/// Tags de tile. Cada tile tem uma ou mais:
/// - `common`: solo comum, anda-se normalmente;
/// - `difficult`: terreno difícil (custa o dobro de movimento);
/// - `solid`: sólido, bloqueia visão e passagem (fantasmas/translúcidos atravessam);
/// - `impassable`: impossível de travessia para qualquer token (abismo, vazio);
/// - `opaque`: opaco (vidro): tokens não passam, mas a visão e a luz atravessam;
/// - `light:X`: o tile emite luz de valor X (0 a 15), como a lava.
const tileTags = ['common', 'difficult', 'solid', 'impassable', 'opaque'];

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
  bool get opaque => tags.contains('opaque');
  bool get blocksSight => solid;
  bool get blocksMove => solid || impassable || opaque;
  bool get difficult => tags.contains('difficult');

  /// Luz emitida pela tag `luz:X` / `light:X` (0 = não emite).
  int get light {
    for (final t in tags) {
      final m = RegExp(r'^(?:light|luz):(\d+)$').firstMatch(t);
      if (m != null) return int.parse(m[1]!).clamp(0, 15);
    }
    return 0;
  }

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
  TileType('metal_floor', 'Piso de metal', 'Metal floor', 0xFF6E7883, pattern: 'metal'),
  TileType('steel_wall', 'Parede de aço', 'Steel wall', 0xFF39424C, tags: {'solid'}, pattern: 'steel'),
  TileType('glass', 'Vidro', 'Glass', 0xFF7FB8D8, tags: {'opaque'}, pattern: 'glass'),
  TileType('lava', 'Lava', 'Lava', 0xFFD9480F, tags: {'difficult', 'light:8'}, pattern: 'lava'),
  TileType('chasm', 'Abismo', 'Chasm', 0xFF0B0A10, tags: {'impassable'}, pattern: 'void'),
  TileType('void', 'Vazio', 'Void', 0xFF000000, tags: {'impassable'}, pattern: 'void'),
];

/// Tiles antigos que saíram da paleta mas ainda aparecem em mapas salvos.
/// (A árvore vai para a futura camada de objetos.)
const legacyTiles = <TileType>[
  TileType('tree', 'Árvore', 'Tree', 0xFF1F4A22, tags: {'solid'}, pattern: 'tree'),
];

TileType? tileById(String? id, [List<TileType> custom = const []]) {
  if (id == null) return null;
  return custom.where((t) => t.id == id).firstOrNull ??
      tileTypes.where((t) => t.id == id).firstOrNull ??
      legacyTiles.where((t) => t.id == id).firstOrNull;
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
    this.disposition,
    List<Point<int>>? path,
    this.pathIndex = 0,
    this.size,
    this.forceCombat = false,
  }) : path = path ?? [];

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

  /// Disposição de criaturas/NPCs: "neutral" (padrão), "hostile" ou "friendly".
  String? disposition;
  /// "player" marca o token de um jogador: sempre aliado, sem caminho.
  bool get isPlayer => disposition == 'player';
  String get attitude => isPlayer ? 'friendly' : (disposition ?? 'neutral');

  /// Caminho programado pelo mestre (casas visitadas em ordem, em loop).
  final List<Point<int>> path;
  int pathIndex;

  /// Mestre forçou esta criatura neutra a entrar no combate.
  bool forceCombat;

  /// Tamanho: tiny, small, medium, large, huge, gargantuan (null = da ficha ou médio).
  String? size;

  /// Categoria de tamanho efetiva (do token, da ficha da criatura ou médio).
  String get sizeCategory {
    final raw = (size ?? creature?['size'] ?? 'medium').toString().toLowerCase();
    if (raw.startsWith('tiny') || raw.startsWith('minú')) return 'tiny';
    if (raw.startsWith('large') || raw.startsWith('grande')) return 'large';
    if (raw.startsWith('huge') || raw.startsWith('enorme')) return 'huge';
    if (raw.startsWith('garg') || raw.startsWith('colos') || raw.startsWith('imen')) return 'gargantuan';
    if (raw.startsWith('small') || raw.startsWith('peq')) return 'small';
    return 'medium';
  }

  /// Casas ocupadas por lado: 1 (minúsculo a médio), 2 (grande), 3 (enorme), 4 (colossal).
  int get footprint => switch (sizeCategory) { 'large' => 2, 'huge' => 3, 'gargantuan' => 4, _ => 1 };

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
        'disposition': ?disposition,
        if (path.isNotEmpty) 'path': [for (final p in path) [p.x, p.y]],
        if (path.isNotEmpty) 'pathIndex': pathIndex,
        'size': ?size,
        if (forceCombat) 'forceCombat': true,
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
        disposition: j['disposition'] as String?,
        path: [
          for (final e in ((j['path'] as List?) ?? const []).whereType<List>())
            if (e.length == 2) Point((e[0] as num).toInt(), (e[1] as num).toInt()),
        ],
        pathIndex: (j['pathIndex'] as num?)?.toInt() ?? 0,
        size: j['size'] as String?,
        forceCombat: j['forceCombat'] == true,
      );
}

class LightSource {
  LightSource({required this.id, required this.x, required this.y, this.radius = 15});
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
    List<FloorShape>? floors,
    List<WallLine>? walls,
    List<DoorObj>? doors,
  })  : customTiles = customTiles ?? [],
        floors = floors ?? [],
        walls = walls ?? [],
        doors = doors ?? [],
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

  /// Camadas desenhadas livremente (não casa a casa): chão, muros e portas.
  final List<FloorShape> floors;
  final List<WallLine> walls;
  final List<DoorObj> doors;

  WallGeometry? _geo;
  String? _geoSig;
  String? _sig;
  Set<int>? _space;
  String? _spaceSig;

  /// Há chão "Vazio" (espaço) no mapa?
  bool get hasSpace => floors.any((f) => f.tile == spaceTile);

  /// Casas cujo centro mostra o espaço (a última forma de chão por cima é
  /// o Vazio). Ninguém entra nelas.
  Set<int> get spaceCells {
    final sig = layerSig;
    if (_space != null && _spaceSig == sig) return _space!;
    final out = <int>{};
    if (hasSpace) {
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final c = center(x, y);
          for (final f in floors.reversed) {
            if (!f.bounds.contains(c) || !f.contains(c)) continue;
            if (f.tile == spaceTile) out.add(key(x, y));
            break;
          }
        }
      }
    }
    _spaceSig = sig;
    return _space = out;
  }

  /// Assinatura de tudo que é desenhado fixo no mapa (tiles, chão, muros,
  /// portas, grade, tamanho). Mapas iguais (ex.: recarregados a cada
  /// atualização do mestre) reaproveitam geometria e desenho em cache.
  String get layerSig {
    final s = _sig;
    if (s != null) return s;
    final raw = jsonEncode([
      width,
      height,
      grid,
      [for (final e in tiles.entries) '${e.key}=${e.value}'],
      floors.map((f) => f.toJson()).toList(),
      walls.map((w) => w.toJson()).toList(),
      doors.map((d) => d.toJson()).toList(),
      customTiles.map((t) => t.toJson()).toList(),
    ]);
    return _sig = '${raw.length}:${raw.hashCode}';
  }

  static final Map<String, WallGeometry> _geoCache = {};

  /// Muros/portas em segmentos, casas sólidas (40%) e linha de visão precisa.
  WallGeometry get geo {
    final sig = layerSig;
    final g = _geo;
    if (g != null && _geoSig == sig) return g;
    _geoSig = sig;
    final cached = _geoCache.remove(sig);
    final built = cached ??
        WallGeometry(
          cols: hex ? width + 1 : width,
          rows: height,
          cell: cell,
          walls: walls,
          doors: doors,
          cellCenters: [for (var y = 0; y < height; y++) for (var x = 0; x < width; x++) center(x, y)],
        );
    _geoCache[sig] = built; // o mais recente vai para o fim
    while (_geoCache.length > 8) {
      _geoCache.remove(_geoCache.keys.first);
    }
    return _geo = built;
  }

  /// Chamar depois de mudar tiles, chão, muros ou portas.
  void layersChanged() => _sig = null;

  Rect get pixelRect => Offset.zero & pixelSize;

  /// O token em (x,y) está a até [reach] casas da porta (de qualquer lado)?
  bool nearDoor(DoorObj d, int x, int y, {int reach = 1}) {
    final n = d.swingDir * (cell * 0.5);
    for (final f in const [0.15, 0.5, 0.85]) {
      final p = Offset.lerp(d.a, d.b, f)!;
      for (final q in [p + n, p - n]) {
        final c = cellAt(q);
        if (distance(x, y, c.x, c.y) <= reach) return true;
      }
    }
    return false;
  }

  /// Porta mais perto de [p] (até [tol] pixels da linha da porta).
  DoorObj? doorAt(Offset p, {double tol = 14}) {
    DoorObj? best;
    var bd = tol;
    for (final d in doors) {
      // O vão da porta e, se aberta, a própria imagem da porta girada.
      var dist = distToSegment(p, d.a, d.b);
      if (d.open) {
        for (final (f, t) in d.leaves) {
          dist = min(dist, distToSegment(p, f, t));
        }
      }
      if (dist <= bd) {
        bd = dist;
        best = d;
      }
    }
    return best;
  }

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
  bool canEnter(int x, int y, {bool translucent = false, String size = 'medium'}) {
    if (!inside(x, y)) return false;
    final t = tileAt(x, y);
    if (t != null && t.impassable) return false;
    if (floors.isNotEmpty && spaceCells.contains(key(x, y))) return false;
    if (translucent) return true;
    if (walls.isNotEmpty || doors.isNotEmpty) {
      if (!geo.passable(key(x, y), size)) return false;
    }
    return t == null || !(t.solid || t.opaque);
  }

  /// Passar da casa (x0,y0) para (x1,y1) atravessa um muro ou porta fechada?
  bool stepBlocked(int x0, int y0, int x1, int y1, {bool translucent = false, String size = 'medium'}) {
    if (translucent || (walls.isEmpty && doors.isEmpty)) return false;
    final g = geo;
    final a = center(x0, y0), b = center(x1, y1);
    return g.crosses(a, b, sight: false) || g.doorTooSmall(a, b, size);
  }

  /// O caminho em linha reta de (x0,y0) até (x1,y1) passa só por quadrados
  /// permitidos (não atravessa paredes, a não ser translúcido).
  bool pathClear(int x0, int y0, int x1, int y1, {bool translucent = false, String size = 'medium'}) {
    final cells = line(x0, y0, x1, y1);
    for (var i = 1; i < cells.length; i++) {
      final p = cells[i];
      if (!canEnter(p.x, p.y, translucent: translucent, size: size)) return false;
      if (stepBlocked(cells[i - 1].x, cells[i - 1].y, p.x, p.y, translucent: translucent, size: size)) return false;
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
    // Chão que cobria o mapa inteiro continua cobrindo depois de mudar o tamanho.
    final oldSize = pixelSize;
    final full = [
      for (final f in floors)
        if (f.kind == 'rect' && f.pts.length == 2 && f.bounds.left <= 1 && f.bounds.top <= 1 &&
            f.bounds.right >= oldSize.width - 1 && f.bounds.bottom >= oldSize.height - 1)
          f,
    ];
    tiles.clear();
    width = w;
    height = h;
    old.forEach((k, v) {
      final x = k % oldW, y = k ~/ oldW;
      if (inside(x, y)) tiles[key(x, y)] = v;
    });
    explored.clear();
    final ns = pixelSize;
    for (final f in full) {
      f.pts
        ..clear()
        ..addAll([Offset.zero, Offset(ns.width, ns.height)]);
    }
    layersChanged();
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
        if (floors.isNotEmpty) 'floors': floors.map((f) => f.toJson()).toList(),
        if (walls.isNotEmpty) 'walls': walls.map((w) => w.toJson()).toList(),
        if (doors.isNotEmpty) 'doors': doors.map((d) => d.toJson()).toList(),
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
        floors: ((j['floors'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => FloorShape.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        walls: ((j['walls'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => WallLine.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        doors: ((j['doors'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => DoorObj.fromJson(Map<String, dynamic>.from(m)))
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
  if (map.walls.isEmpty && map.doors.isEmpty) return true;
  return !map.geo.crosses(map.center(x0, y0), map.center(x1, y1), sight: true);
}

/// A casa (x1,y1) é vista de (x0,y0)? Com muros desenhados, basta enxergar o
/// centro ou um dos quatro pontos perto dos cantos (muros finos não escondem
/// a casa inteira).
bool cellSeen(TableMap map, int x0, int y0, int x1, int y1) {
  final path = map.line(x0, y0, x1, y1);
  for (var i = 1; i < path.length - 1; i++) {
    if (map.blocksSight(path[i].x, path[i].y)) return false;
  }
  if (map.walls.isEmpty && map.doors.isEmpty) return true;
  final g = map.geo;
  final from = map.center(x0, y0), to = map.center(x1, y1);
  if (!g.crosses(from, to, sight: true)) return true;
  const d = TableMap.cell * 0.35;
  for (final o in const [Offset(-d, -d), Offset(d, -d), Offset(d, d), Offset(-d, d)]) {
    if (!g.crosses(from, to + o, sight: true)) return true;
  }
  return false;
}

/// Nível de luz por casa (0 a 15), como no Minecraft: cada fonte começa no
/// seu valor (luzes do mapa 15, tiles com `luz:X`, tochas dos tokens) e perde
/// 1 por casa até 0; paredes sólidas barram a luz (vidro deixa passar).
/// Mapa claro = 15 em tudo; penumbra = no mínimo 7; escuro = 0 fora da luz.
/// Faixas num mapa escuro: 0 escuro, 1–7 penumbra, 8–15 luz clara.
Uint8List lightLevels(TableMap map) {
  final n = map.width * map.height;
  final level = Uint8List(n);
  if (map.ambient == Ambient.bright) {
    level.fillRange(0, n, 15);
    return level;
  }
  final base = map.ambient == Ambient.dim ? 7 : 0;
  if (base > 0) level.fillRange(0, n, base);
  // BFS por "baldes" de nível: cada casa é processada no seu maior valor.
  final buckets = List.generate(16, (_) => <int>[]);
  void seed(int x, int y, int v) {
    if (!map.inside(x, y) || v <= 0) return;
    final k = map.key(x, y);
    final c = v.clamp(0, 15);
    if (c > level[k]) {
      level[k] = c;
      buckets[c].add(k);
    }
  }

  for (final l in map.lights) {
    seed(l.x, l.y, l.radius);
  }
  for (final t in map.tokens) {
    if (t.lightRadius > 0) seed(t.x, t.y, t.lightRadius);
  }
  for (final e in map.tiles.entries) {
    final lv = tileById(e.value, map.customTiles)?.light ?? 0;
    if (lv > 0) seed(e.key % map.width, e.key ~/ map.width, lv);
  }
  final walled = map.walls.isNotEmpty || map.doors.isNotEmpty;
  for (var v = 15; v > 1; v--) {
    final list = buckets[v];
    for (var i = 0; i < list.length; i++) {
      final k = list[i];
      if (level[k] != v) continue;
      final x = k % map.width, y = k ~/ map.width;
      if (map.blocksSight(x, y)) continue; // parede iluminada não espalha
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final nx = x + dx, ny = y + dy;
        if (!map.inside(nx, ny)) continue;
        if (walled && map.geo.crosses(map.center(x, y), map.center(nx, ny), sight: true)) continue;
        final nk = map.key(nx, ny);
        if (level[nk] < v - 1) {
          level[nk] = v - 1;
          buckets[v - 1].add(nk);
        }
      }
    }
  }
  return level;
}

/// Faixa de luz de uma casa: "bright" (8–15), "dim" (1–7) ou "dark" (0).
String lightBand(int level) => level >= 8 ? 'bright' : (level >= 1 ? 'dim' : 'dark');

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
Set<int> visibleCells(TableMap map, Iterable<MapToken> viewers, {int maxRange = 60, Uint8List? light}) {
  final levels = map.ambient == Ambient.bright ? null : (light ?? lightLevels(map));
  final visible = <int>{};
  for (final v in viewers) {
    final r = maxRange;
    for (var y = max(0, v.y - r); y <= min(map.height - 1, v.y + r); y++) {
      for (var x = max(0, v.x - r); x <= min(map.width - 1, v.x + r); x++) {
        final k = map.key(x, y);
        if (visible.contains(k)) continue;
        bool near(int radius) => map.within(v.x, v.y, x, y, radius);
        final seenByLight = levels == null ||
            levels[k] > 0 ||
            (v.darkvision > 0 && near(v.darkvision)) ||
            near(1); // sempre se enxerga a casa ao lado
        if (!seenByLight) continue;
        if (cellSeen(map, v.x, v.y, x, y)) visible.add(k);
      }
    }
  }
  return visible;
}
