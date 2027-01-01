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
/// - `impassable`: intransitável em terra (só quem voa passa: abismo, vazio);
/// - `deadly`: morte: quem é empurrado para cá vai a 0 PV (e o jogador morre);
/// - `opaque`: opaco (vidro): tokens não passam, mas a visão e a luz atravessam;
/// - `light:X`: o tile emite luz de valor X (0 a 15), como a lava.
const tileTags = ['common', 'difficult', 'solid', 'impassable', 'opaque', 'deadly'];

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

  /// Morte: quem é empurrado para cá vai a 0 PV (jogador morre), a não ser que voe.
  bool get deadly => tags.contains('deadly');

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
  TileType('lava', 'Lava', 'Lava', 0xFFD9480F, tags: {'difficult', 'light:10'}, pattern: 'lava'),
  TileType('chasm', 'Abismo', 'Chasm', 0xFF0B0A10, tags: {'impassable', 'deadly'}, pattern: 'void'),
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
    this.elev,
    this.fly = false,
    this.jumps = 0,
    List<Map<String, dynamic>>? lingering,
    this.torch = false,
    this.itemLight = 0,
    this.devilSight = 0,
    this.trueSight = 0,
    this.shape,
    this.cellsW,
    this.cellsH,
    this.stealth,
  })  : path = path ?? [],
        lingering = lingering ?? [];

  /// Ocultação de combate configurada pelo mestre (perfil, alcance, CD,
  /// método; ver `stealth.dart`). Null = sem ocultação própria (a condição
  /// Invisível usa o perfil padrão). [hidden] continua sendo o "só mestre".
  Map<String, dynamic>? stealth;

  /// Tamanho livre do token em branco, em casas (largura × altura), até
  /// [maxBlankCells]: um a mais que o maior tamanho de criatura (colossal, 4).
  int? cellsW;
  int? cellsH;
  static const maxBlankCells = 5;

  /// Token em branco (objeto do mestre): `circle`, `square` ou `hex`.
  /// Null = token comum.
  String? shape;
  bool get isBlank => shape != null;

  static const blankShapes = ['circle', 'square', 'hex'];

  /// Nível de relevo em que o token está (importa nas pontes). Null = o da casa.
  int? elev;

  /// Voa: passa por cima do relevo, de abismos e do que é intransitável em terra.
  bool fly;

  /// Quantos saltos o token já deu: muda a cada salto e faz todos verem a
  /// animação do pulo (token_animations.dart).
  int jumps;

  /// O que continua no token depois do acerto (munição do livro): dano
  /// persistente (`{kind: persistent, dice, type, source}`) e condições com
  /// prazo (`{kind: cond, id, value, rounds, source}`). O mestre resolve no
  /// fim do turno do token; vai no JSON, todos veem.
  final List<Map<String, dynamic>> lingering;

  final String id;
  String name;
  int x;
  int y;

  /// Mapa sem grid: deslocamento livre (px do mapa) a partir do centro das
  /// casas [x],[y] (até meia casa para cada lado). As regras usam a casa.
  double ox = 0, oy = 0;

  /// Ficha ligada ao token (null para monstros/NPCs genéricos).
  String? characterId;
  int color;

  /// Caminho da imagem importada pelo mestre.
  String? image;

  /// Luz carregada (tocha etc.) e visão no escuro, em quadrados.
  int lightRadius;
  int darkvision;

  /// Tocha acesa: NPC humanoide (mestre, pelo anel) ou personagem com uma
  /// tocha equipada.
  bool torch;

  /// Raio da tocha: luz plena em 6 m (4 quadrados).
  static const torchRadius = 4;

  /// Luz das fontes acesas equipadas na ficha (tocha, lamparina, lanterna).
  int itemLight;

  /// Visão do diabo e visão verdadeira (casas): enxergam na escuridão
  /// mágica. A verdadeira também vê através de disfarces e ilusões.
  int devilSight;
  int trueSight;

  /// Alcance que atravessa a escuridão mágica (o maior dos dois).
  int get magicSight => max(devilSight, trueSight);

  /// Luz efetiva do token (a maior entre a configurada, a tocha do anel e
  /// as fontes equipadas).
  int get light => max(max(lightRadius, torch ? torchRadius : 0), itemLight);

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

  /// Tamanho da forma de batalha do personagem (o mestre põe e tira; José,
  /// 30/12). Vale por cima de [size] enquanto a forma durar.
  String? formSize;

  /// Categoria de tamanho efetiva (do token, da ficha da criatura ou médio).
  String get sizeCategory {
    final raw = (formSize ?? size ?? creature?['size'] ?? 'medium').toString().toLowerCase();
    if (raw.startsWith('tiny') || raw.startsWith('minú')) return 'tiny';
    if (raw.startsWith('large') || raw.startsWith('grande')) return 'large';
    if (raw.startsWith('huge') || raw.startsWith('enorme')) return 'huge';
    if (raw.startsWith('garg') || raw.startsWith('colos') || raw.startsWith('imen')) return 'gargantuan';
    if (raw.startsWith('small') || raw.startsWith('peq')) return 'small';
    return 'medium';
  }

  /// Casas ocupadas por lado: 1 (minúsculo a médio), 2 (grande), 3 (enorme), 4 (colossal).
  int get footprint => switch (sizeCategory) { 'large' => 2, 'huge' => 3, 'gargantuan' => 4, _ => 1 };

  /// Casas ocupadas na largura e na altura (só o token em branco pode ser
  /// retangular; os outros usam [footprint] nos dois).
  int get footW => isBlank && cellsW != null ? cellsW!.clamp(1, maxBlankCells) : footprint;
  int get footH => isBlank && cellsH != null ? cellsH!.clamp(1, maxBlankCells) : footprint;

  /// O token ocupa a casa (cx, cy)?
  bool covers(int cx, int cy) => cx >= x && cy >= y && cx < x + footW && cy < y + footH;

  /// O token ocuparia alguma casa do retângulo (rx, ry, w × h)?
  bool overlaps(int rx, int ry, int w, int h) => x < rx + w && rx < x + footW && y < ry + h && ry < y + footH;

  /// Cópia com outro id e posição (Ctrl+C / Ctrl+V do mestre).
  MapToken copyAt(int nx, int ny, String newId) => MapToken.fromJson({
        ...jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>,
        'id': newId,
        'x': nx,
        'y': ny,
        'lingering': const [],
      });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'x': x,
        'y': y,
        if (ox != 0) 'ox': (ox * 10).round() / 10,
        if (oy != 0) 'oy': (oy * 10).round() / 10,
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
        'formSize': ?formSize,
        if (forceCombat) 'forceCombat': true,
        'elev': ?elev,
        if (fly) 'fly': true,
        if (jumps > 0) 'jumps': jumps,
        if (lingering.isNotEmpty) 'lingering': lingering,
        if (torch) 'torch': true,
        if (itemLight > 0) 'itemLight': itemLight,
        if (devilSight > 0) 'devilSight': devilSight,
        if (trueSight > 0) 'trueSight': trueSight,
        'shape': ?shape,
        if (isBlank && cellsW != null) 'cellsW': cellsW,
        if (isBlank && cellsH != null) 'cellsH': cellsH,
        'stealth': ?stealth,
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
        elev: (j['elev'] as num?)?.toInt(),
        fly: j['fly'] == true,
        jumps: (j['jumps'] as num?)?.toInt() ?? 0,
        lingering: [for (final e in ((j['lingering'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(e)],
        torch: j['torch'] == true,
        itemLight: (j['itemLight'] as num?)?.toInt() ?? 0,
        devilSight: (j['devilSight'] as num?)?.toInt() ?? 0,
        trueSight: (j['trueSight'] as num?)?.toInt() ?? 0,
        shape: MapToken.blankShapes.contains(j['shape']) ? j['shape'] as String : null,
        cellsW: (j['cellsW'] as num?)?.toInt().clamp(1, maxBlankCells),
        cellsH: (j['cellsH'] as num?)?.toInt().clamp(1, maxBlankCells),
        stealth: j['stealth'] is Map ? Map<String, dynamic>.from(j['stealth'] as Map) : null,
      )
        ..ox = (j['ox'] as num?)?.toDouble() ?? 0
        ..oy = (j['oy'] as num?)?.toDouble() ?? 0
        ..formSize = j['formSize'] as String?;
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
    List<ChestObj>? chests,
    List<TreeObj>? trees,
    List<FurnitureObj>? furniture,
    List<LiquidBody>? liquids,
    this.elev,
    Map<int, String>? cliffTiles,
    Set<int>? bridges,
    Map<int, int>? bridgeLevels,
    Map<int, int>? darkCells,
    Map<int, int>? fogCells,
    Map<int, int>? iceCells,
    this.fxClock = 0,
    List<Ramp>? ramps,
    List<ReliefShape>? reliefShapes,
    List<DrawLayer>? drawLayers,
    Map<String, int>? tints,
    this.background,
    this.gridAlpha = defaultGridAlpha,
  })  : customTiles = customTiles ?? [],
        liquids = liquids ?? [],
        cliffTiles = cliffTiles ?? {},
        bridges = bridges ?? {},
        bridgeLevels = bridgeLevels ?? {},
        darkCells = darkCells ?? {},
        fogCells = fogCells ?? {},
        iceCells = iceCells ?? {},
        ramps = ramps ?? [],
        reliefShapes = reliefShapes ?? [],
        drawLayers = drawLayers ?? [],
        tints = tints ?? {},
        floors = floors ?? [],
        walls = walls ?? [],
        doors = doors ?? [],
        chests = chests ?? [],
        trees = trees ?? [],
        furniture = furniture ?? [],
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

  /// Baús (objetos de uma casa, com inventário).
  final List<ChestObj> chests;

  /// Árvores (tronco embaixo dos tokens, copa por cima).
  final List<TreeObj> trees;

  /// Mobília (embaixo dos tokens; a sólida ocupa as casas).
  final List<FurnitureObj> furniture;

  /// Mobília das camadas visíveis (camada sumida conta como Base).
  Iterable<FurnitureObj> get shownFurniture {
    if (drawLayers.isEmpty) return furniture;
    final known = {for (final l in drawLayers) l.id};
    return furniture.where((f) => layerVisible(known.contains(f.layer) ? f.layer : ''));
  }

  FurnitureObj? furnitureAt(int x, int y) => furniture.reversed.where((f) => f.covers(x, y)).firstOrNull;

  /// Centro da peça (meio entre a primeira e a última casa; serve no hex).
  Offset furnitureCenter(FurnitureObj f) => (center(f.x, f.y) + center(f.x + f.w - 1, f.y + f.h - 1)) / 2;

  /// Casas ocupadas por mobília sólida.
  Set<int> get furnitureCells {
    if (_furnCells == null || _furnCount != furniture.length) {
      _furnCount = furniture.length;
      _furnCells = {
        for (final f in shownFurniture)
          if (f.solid)
            for (final (cx, cy) in f.cells)
              if (inside(cx, cy)) key(cx, cy)
      };
    }
    return _furnCells!;
  }

  int _furnCount = -1;
  Set<int>? _furnCells;

  /// Árvores das camadas visíveis (camada sumida conta como Base).
  Iterable<TreeObj> get shownTrees {
    if (drawLayers.isEmpty) return trees;
    final known = {for (final l in drawLayers) l.id};
    return trees.where((t) => layerVisible(known.contains(t.layer) ? t.layer : ''));
  }

  /// Árvore cujo tronco está na casa (x, y).
  TreeObj? treeAt(int x, int y) => trees.where((t) => t.x == x && t.y == y).firstOrNull;

  /// Casas bloqueadas por troncos sólidos (cache pela assinatura das árvores).
  /// Folhagem sobre o token: 0 = nada; 1 = meia-luz (ocultado, mapa claro);
  /// 2 = oculto (mapa em penumbra ou escuro). Só vale com o token inteiro
  /// embaixo das copas (as bordas da textura são irregulares, então o
  /// contorno do token é medido um pouco para dentro e a copa um pouco
  /// menor). Quem está acima do chão (voando) fica fora.
  int canopyCover(MapToken t) {
    if (trees.isEmpty || hex || t.fly) return 0;
    if (hasRelief && tokenLevel(t) > topLevel(t.x, t.y)) return 0;
    final copas = [
      for (final tr in shownTrees)
        (center(tr.x, tr.y) + Offset(tr.dx, tr.dy) * cell, tr.canopy * cell / 2 * 0.85),
    ];
    if (copas.isEmpty) return 0;
    const inset = cell * 0.15;
    final l = t.x * cell + inset, r = (t.x + t.footW) * cell - inset;
    final top = t.y * cell + inset, bottom = (t.y + t.footH) * cell - inset;
    for (final p in [Offset(l, top), Offset(r, top), Offset(l, bottom), Offset(r, bottom), Offset((l + r) / 2, (top + bottom) / 2)]) {
      if (!copas.any((c) => (p - c.$1).distance <= c.$2)) return 0;
    }
    return ambient == Ambient.bright ? 1 : 2;
  }

  /// Refeito quando o mapa muda ([layersChanged]) ou o número de árvores
  /// muda (canEnter chama isto a cada casa: precisa ser barato).
  Set<int> get trunkCells {
    if (_trunks == null || _trunkCount != trees.length) {
      _trunkCount = trees.length;
      _trunks = {for (final t in shownTrees) if (t.solid) key(t.x, t.y)};
    }
    return _trunks!;
  }

  int _trunkCount = -1;
  Set<int>? _trunks;

  /// Líquidos (sempre acima do chão, animados).
  final List<LiquidBody> liquids;

  /// Relevo por casa: [minLevel] a [maxLevel], e [abyssLevel] = abismo.
  /// Null = tudo no nível 0. Um nível = um bloco (1 casa de altura).
  Int8List? elev;

  static const minLevel = -10, maxLevel = 50, abyssLevel = -11;

  /// Pincel de relevo que faz ponte sobre casas negativas.
  static const bridgeBrush = 100;

  /// Textura da parede de relevo de cada casa elevada/rebaixada.
  final Map<int, String> cliffTiles;

  /// Pontes: casas negativas pintadas com +3 (passagem no nível do chão).
  final Set<int> bridges;

  /// Altura escolhida pelo mestre para a ponte (casa → nível). Sem entrada,
  /// a ponte fica no nível das bordas.
  final Map<int, int> bridgeLevels;

  /// Escuridão mágica e névoa por casa: valor = volta do [fxClock] em que
  /// acaba (0 = até o mestre apagar). Escuridão: só visão do diabo ou
  /// verdadeira enxerga; névoa: ninguém vê através. Dentro, sem visão
  /// especial, só se vê a casa ao lado.
  final Map<int, int> darkCells;
  final Map<int, int> fogCells;

  /// Gelo (munição de gelo): terreno difícil por alguns turnos.
  final Map<int, int> iceCells;

  /// Relógio dos efeitos de magia: +1 a cada turno (6 s na exploração, uma
  /// rodada nos turnos/combate).
  int fxClock;

  bool get hasFx => darkCells.isNotEmpty || fogCells.isNotEmpty || iceCells.isNotEmpty;

  /// Assinatura dos efeitos (cache da visão).
  String get fxSig => hasFx ? '${darkCells.length}:${fogCells.length}:${darkCells.keys.fold(0, (a, b) => a ^ b * 31)}:${fogCells.keys.fold(0, (a, b) => a ^ b * 17)}' : '';

  /// Põe escuridão ([kind] 'dark') ou névoa ('fog') nas casas, por [rounds]
  /// turnos (null = até apagar).
  void addFx(String kind, Iterable<int> cells, {int? rounds}) {
    final int until = rounds == null ? 0 : fxClock + max(1, rounds);
    final m = switch (kind) { 'fog' => fogCells, 'ice' => iceCells, _ => darkCells };
    for (final k in cells) {
      m[k] = until;
    }
  }

  /// Passa um turno: efeitos com duração que acabaram somem. Devolve true se
  /// algo sumiu.
  bool tickFx() {
    fxClock++;
    if (!hasFx) return false;
    final before = darkCells.length + fogCells.length + iceCells.length;
    for (final m in [darkCells, fogCells, iceCells]) {
      m.removeWhere((_, v) => v > 0 && v <= fxClock);
    }
    return darkCells.length + fogCells.length + iceCells.length != before;
  }
  final List<Ramp> ramps;

  /// Formas de relevo como foram desenhadas (o desenho segue a forma; as
  /// casas continuam valendo para as regras).
  final List<ReliefShape> reliefShapes;

  /// Camadas de desenho acima da "Base" (id ''), de baixo para cima.
  final List<DrawLayer> drawLayers;

  /// Ordem de desenho das camadas: Base e depois as outras.
  List<String> get layerOrder => ['', for (final l in drawLayers) l.id];

  bool layerVisible(String id) => drawLayers.where((l) => l.id == id).firstOrNull?.visible ?? true;

  /// Chão agrupado por camada visível, na ordem de desenho (camada sumida
  /// conta como Base).
  List<List<FloorShape>> get floorsByLayer {
    final known = {for (final l in drawLayers) l.id};
    final groups = {for (final id in layerOrder) id: <FloorShape>[]};
    for (final f in floors) {
      groups[known.contains(f.layer) ? f.layer : '']!.add(f);
    }
    return [for (final id in layerOrder) if (layerVisible(id)) groups[id]!];
  }

  /// Tonalidade escolhida pelo mestre para cada textura (ARGB; o alfa é a força).
  final Map<String, int> tints;

  /// Imagem importada por baixo do mapa (mapa pronto), ajustável à grade.
  MapBackground? background;

  /// Força das linhas da grade (0 = sem grade).
  double gridAlpha;
  static const defaultGridAlpha = 0.07;

  /// Grid invisível (movimento sem grid): as linhas somem e a distância vale
  /// em linha reta. As casas continuam por baixo (1,5 m ou 5 pés cada).
  bool gridless = false;

  /// Escala do modo sem grid numa imagem: [freePx] pixels da imagem =
  /// [freeDist] metros ou pés ([freeUnit] 'm' ou 'ft').
  double freePx = 30, freeDist = 1;
  String freeUnit = 'm';

  /// Uma casa do grid na unidade: 1,5 m ou 5 pés.
  static double squareIn(String unit) => unit == 'ft' ? 5 : 1.5;

  /// Aplica a escala do modo sem grid à imagem (pixels por casa).
  void applyFreeScale() {
    if (freePx <= 0 || freeDist <= 0) return;
    setPxPerSquare(freePx / freeDist * squareIn(freeUnit));
    fitGridToBackground();
  }

  WallGeometry? _geo;
  String? _geoSig;
  String? _sig;
  CellInfo? _cells;
  String? _spaceSig;

  /// Há chão "Vazio" (espaço) no mapa?
  bool get hasSpace => floors.any((f) => f.tile == spaceTile);

  /// Casas cujo centro mostra o espaço (a última forma de chão por cima é
  /// o Vazio). Ninguém entra nelas.
  Set<int> get spaceCells => cells.space;

  /// Informações por casa tiradas das camadas desenhadas (em cache).
  CellInfo get cells {
    final sig = layerSig;
    final c = _cells;
    if (c != null && _spaceSig == sig) return c;
    _spaceSig = sig;
    return _cells = CellInfo.build(this);
  }

  // ---------- Relevo ----------

  int elevAt(int x, int y) {
    final e = elev;
    if (e == null || !inside(x, y)) return 0;
    return e[key(x, y)];
  }

  void setElev(int k, int v) {
    final e = elev ??= Int8List(width * height);
    if (k >= 0 && k < e.length) e[k] = v.clamp(abyssLevel, maxLevel);
  }

  bool get hasRelief => ramps.isNotEmpty || (elev?.any((v) => v != 0) ?? false);

  /// Nível de cima de uma ponte: o maior nível dos vizinhos que não são ponte.
  int bridgeTop(int x, int y) {
    final fixed = bridgeLevels[key(x, y)];
    if (fixed != null) return fixed;
    var top = 0;
    var found = false;
    for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
      final nx = x + dx, ny = y + dy;
      if (!inside(nx, ny) || bridges.contains(key(nx, ny))) continue;
      final e = elevAt(nx, ny);
      if (!found || e > top) top = e;
      found = true;
    }
    return max(0, top);
  }

  bool isBridge(int x, int y) => inside(x, y) && bridges.contains(key(x, y));

  /// Níveis em que se pode estar nesta casa (a ponte tem dois: embaixo e em cima).
  List<int> levelsAt(int x, int y) {
    final e = elevAt(x, y);
    return isBridge(x, y) ? [e, bridgeTop(x, y)] : [e];
  }

  /// Nível "de cima" da casa (onde um token cai ao ser posto ali).
  int topLevel(int x, int y) => isBridge(x, y) ? bridgeTop(x, y) : elevAt(x, y);

  /// Nível atual do token (pontes: o nível guardado no token, se valer ali).
  int tokenLevel(MapToken t) {
    final ls = levelsAt(t.x, t.y);
    final e = t.elev;
    if (e != null && ls.contains(e)) return e;
    return topLevel(t.x, t.y);
  }

  /// As duas casas estão na mesma rampa, uma logo após a outra?
  bool rampStep(int x0, int y0, int x1, int y1) {
    final idx = cells.rampIndex;
    final a = idx[key(x0, y0)], b = idx[key(x1, y1)];
    if (a == null || b == null) return false;
    for (final (ra, ia) in a) {
      for (final (rb, ib) in b) {
        if (ra == rb && (ia - ib).abs() <= 2 && ia != ib) return true;
      }
    }
    return false;
  }

  /// Passo de (x0,y0) a (x1,y1) estando no nível [level]: o nível depois do
  /// passo, ou null se o relevo bloqueia (só voando, escalando/cavando ou por rampa).
  int? reliefStep(int x0, int y0, int x1, int y1, int level, {bool fly = false, bool climb = false}) {
    if (fly || climb) return topLevel(x1, y1);
    final ls = levelsAt(x1, y1);
    if (ls.contains(level)) return level;
    if (rampStep(x0, y0, x1, y1)) return topLevel(x1, y1);
    return null;
  }

  /// Casa difícil para um token deste tamanho em (x,y)? Tile ou chão difícil
  /// (escombros, teias) ou pelo menos 50% do token dentro de um líquido.
  bool difficultFor(int x, int y, int footprint, {bool swim = false}) {
    final info = cells;
    var cover = 0.0;
    var n = 0;
    for (var yy = y; yy < y + footprint; yy++) {
      for (var xx = x; xx < x + footprint; xx++) {
        if (!inside(xx, yy)) continue;
        final k = key(xx, yy);
        if ((tileAt(xx, yy)?.difficult ?? false) || info.difficultFloor.contains(k) || iceCells.containsKey(k)) return true;
        cover += info.liquidCover[k];
        n++;
      }
    }
    return !swim && n > 0 && cover / n >= 0.5;
  }

  /// Casas extras de movimento (terreno difícil custa o dobro) no caminho reto.
  int difficultExtra(int x0, int y0, int x1, int y1, {int footprint = 1, bool swim = false}) {
    final path = line(x0, y0, x1, y1);
    var extra = 0;
    for (var i = 1; i < path.length; i++) {
      if (difficultFor(path[i].x, path[i].y, footprint, swim: swim)) extra++;
    }
    return extra;
  }

  /// Pinta relevo nas casas cobertas pela forma (centro dentro dela ou um
  /// ponto da pincelada na casa). [bridgeBrush] sobre casa negativa vira ponte. A
  /// borracha volta as casas ao nível 0 e tira as rampas que passam ali.
  /// Casas que a forma pega (centro dentro, ou pontos do pincel).
  Set<int> cellsUnder(FloorShape f) {
    final hit = <int>{};
    final b = f.bounds;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final c = center(x, y);
        if (b.contains(c) && f.contains(c)) hit.add(key(x, y));
      }
    }
    if (f.isStroke) {
      for (final p in f.pts) {
        final c = cellAt(p);
        if (inside(c.x, c.y)) hit.add(key(c.x, c.y));
      }
    }
    return hit;
  }

  /// [bridgeHeight]: altura da ponte (só com [bridgeBrush]); ela passa por
  /// cima de qualquer casa mais baixa. Sem altura, só sobre relevo negativo.
  void applyRelief(FloorShape f, {required int level, required String tile, bool erase = false, int? bridgeHeight}) {
    final hit = cellsUnder(f);
    for (final k in hit) {
      if (erase) {
        setElev(k, 0);
        cliffTiles.remove(k);
        bridges.remove(k);
        bridgeLevels.remove(k);
      } else if (level == bridgeBrush) {
        final e = elev?[k] ?? 0;
        if (bridgeHeight != null ? e < bridgeHeight : e < 0) {
          bridges.add(k);
          cliffTiles[k] = tile;
          if (bridgeHeight != null) {
            bridgeLevels[k] = bridgeHeight;
          } else {
            bridgeLevels.remove(k);
          }
        }
      } else {
        setElev(k, level);
        bridges.remove(k);
        bridgeLevels.remove(k);
        if (level != 0) {
          cliffTiles[k] = tile;
        } else {
          cliffTiles.remove(k);
        }
      }
    }
    if (erase) {
      ramps.removeWhere((r) => r.cells.any((c) => inside(c.$1, c.$2) && hit.contains(key(c.$1, c.$2))));
    }
    // A forma fica guardada para o desenho seguir o contorno (pontes são por casa).
    if (level != bridgeBrush && !hex) reliefShapes.add(ReliefShape(f, erase ? 0 : level, tile));
    if (elev != null && !elev!.any((v) => v != 0)) elev = null;
  }

  /// Tira as rampas que passam pelas casas cobertas pela forma.
  void removeRampsIn(FloorShape f) {
    final b = f.bounds.inflate(cell / 2);
    ramps.removeWhere((r) => r.cells.any((c) {
          final p = center(c.$1, c.$2);
          return b.contains(p) && (f.contains(p) || (f.isStroke && f.pts.any((q) => (q - p).distance < f.r + cell / 2)));
        }));
  }

  /// Tile da casa com a propriedade "morte" (ou abismo): quem é empurrado
  /// para cá cai e morre.
  bool deadlyAt(int x, int y) => elevAt(x, y) <= abyssLevel || (tileAt(x, y)?.deadly ?? false);

  /// Casa com água (rio, mar, pântano): apaga chamas de quem entra.
  bool waterAt(int x, int y) {
    if (!inside(x, y)) return false;
    bool wet(String? id) => id != null && RegExp(r"water|ocean|bog|agua|água").hasMatch(id);
    return wet(cells.liquidTile[key(x, y)]) || wet(tileAt(x, y)?.id);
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
      liquids.map((l) => l.toJson()).toList(),
      _reliefJson(),
      tints,
      background?.toJson(),
      gridAlpha,
      gridless,
      [for (final l in drawLayers) l.toJson()],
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
  void layersChanged() {
    _sig = null;
    _cut = null;
    _trunks = null;
    _furnCells = null;
  }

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

  /// Baú na casa (x, y).
  ChestObj? chestAt(int x, int y) => chests.where((c) => c.x == x && c.y == y).firstOrNull;

  /// Pilha de itens largados na casa (x, y), se houver.
  ChestObj? dropAt(int x, int y) => chests.where((c) => c.isDrop && c.x == x && c.y == y).firstOrNull;

  /// Larga [item] no chão perto de (x, y): junta com a pilha da casa ou cria
  /// uma. [preferFree]: procura em volta uma casa sem token (arremesso).
  /// Devolve a pilha (null = fora do mapa).
  ChestObj? dropItem(int x, int y, Map<String, dynamic> item, {bool preferFree = false}) {
    if (!inside(x, y)) return null;
    var at = Point(x, y);
    bool taken(int cx, int cy) => tokens.any((t) => t.covers(cx, cy));
    bool ok(int cx, int cy) => inside(cx, cy) && canEnter(cx, cy, translucent: true) && !chests.any((c) => c.x == cx && c.y == cy && !c.isDrop);
    if (preferFree && (taken(x, y) || !ok(x, y))) {
      Point<int>? best;
      for (var r = 1; r <= 2 && best == null; r++) {
        for (var dy = -r; dy <= r && best == null; dy++) {
          for (var dx = -r; dx <= r; dx++) {
            if (max(dx.abs(), dy.abs()) != r) continue;
            if (ok(x + dx, y + dy) && !taken(x + dx, y + dy)) {
              best = Point(x + dx, y + dy);
              break;
            }
          }
        }
      }
      if (best != null) at = best;
    }
    var pile = dropAt(at.x, at.y);
    if (pile == null) chests.add(pile = ChestObj(id: TableMap.newId(), tile: dropTile, x: at.x, y: at.y));
    pile.items.add(item);
    pile.rev++;
    return pile;
  }

  /// Tira as pilhas de chão que ficaram vazias.
  bool pruneDrops() {
    final before = chests.length;
    chests.removeWhere((c) => c.isDrop && c.items.isEmpty && c.money == 0);
    return chests.length != before;
  }

  /// O token alcança o baú corpo a corpo (alguma casa dele vizinha ao baú)?
  bool nearChest(ChestObj c, MapToken t, {int reach = 1}) {
    for (var y = t.y; y < t.y + t.footH; y++) {
      for (var x = t.x; x < t.x + t.footW; x++) {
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

  /// Distância em casas. Quadrados: diagonal simples (standard) ou 5-10.
  int distance(int x1, int y1, int x2, int y2, {String diagonal = 'standard'}) {
    // Sem grid: em linha reta (2 diagonais = 2,83 → 3 casas, como no 5-10).
    if (gridless && !hex) {
      final dx = (x2 - x1).toDouble(), dy = (y2 - y1).toDouble();
      return sqrt(dx * dx + dy * dy).round();
    }
    if (!hex) return squaresBetween(x1, y1, x2, y2, diagonal: diagonal);
    final (q1, r1) = _toAxial(x1, y1);
    final (q2, r2) = _toAxial(x2, y2);
    final dq = q1 - q2, dr = r1 - r2;
    return max(dq.abs(), max(dr.abs(), (dq + dr).abs()));
  }

  /// Distância de [a] até a casa (x,y), pela casa de [a] mais próxima: um
  /// token grande mede o alcance da borda do espaço dele, não do canto.
  int gapToCell(MapToken a, int x, int y) {
    var best = 1 << 30;
    for (var yy = a.y; yy < a.y + a.footH; yy++) {
      for (var xx = a.x; xx < a.x + a.footW; xx++) {
        best = min(best, distance(xx, yy, x, y));
      }
    }
    return best;
  }

  /// Distância entre os espaços de dois tokens (1 = vizinhos, 0 =
  /// sobrepostos), pelas casas mais próximas: um token pequeno alcança uma
  /// criatura grande por qualquer lado, e a grande alcança a partir de
  /// qualquer casa dela.
  int tokenGap(MapToken a, MapToken b) {
    var best = 1 << 30;
    for (var yy = b.y; yy < b.y + b.footH; yy++) {
      for (var xx = b.x; xx < b.x + b.footW; xx++) {
        best = min(best, gapToCell(a, xx, yy));
      }
    }
    return best;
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
  Set<int>? _cut;
  (Rect, int, int)? _cutFor;

  /// Casas cortadas pela borda da imagem calibrada (só parte da casa tem
  /// mapa): ninguém entra nelas, nem voando ou atravessando paredes.
  Set<int> get cutCells {
    final b = background;
    if (b == null || !b.cut) return const {};
    // Imagem movida ou mapa redimensionado: recalcula.
    final sig = (b.rect, width, height);
    if (_cutFor != sig) _cut = null;
    _cutFor = sig;
    return _cut ??= () {
      final r = b.rect.inflate(0.5);
      return {
        for (var y = 0; y < height; y++)
          for (var x = 0; x < width; x++)
            if (!polygon(x, y).every(r.contains)) key(x, y),
      };
    }();
  }

  /// [fly]: voando (passa por cima do intransitável, baús, troncos, mobília e
  /// muros que não vão até o teto; [flyWalls] = false mantém os muros, como
  /// no salto). [burrow]: escavando (passa por baixo dos troncos).
  bool canEnter(int x, int y, {bool translucent = false, String size = 'medium', bool fly = false, bool burrow = false, bool? flyWalls}) {
    if (!inside(x, y)) return false;
    if (background?.cut == true && cutCells.contains(key(x, y))) return false;
    final t = tileAt(x, y);
    // Intransitável em terra: só quem voa passa.
    if (t != null && t.impassable && !fly) return false;
    if (floors.isNotEmpty && spaceCells.contains(key(x, y))) return false;
    // Baú ocupa a casa (fica ao lado para abrir).
    if (chests.isNotEmpty && !fly && chests.any((c) => c.x == x && c.y == y && !c.isDrop)) return false;
    // Tronco sólido ocupa a casa (a copa não).
    if (trees.isNotEmpty && !fly && !burrow && trunkCells.contains(key(x, y))) return false;
    if (furniture.isNotEmpty && !fly && furnitureCells.contains(key(x, y))) return false;
    if (translucent) return true;
    if (walls.isNotEmpty || doors.isNotEmpty) {
      if (!geo.passable(key(x, y), size, fly: flyWalls ?? fly)) return false;
    }
    return t == null || !(t.solid || t.opaque);
  }

  /// Passar da casa (x0,y0) para (x1,y1) atravessa um muro ou porta fechada?
  /// Voando ([fly]), só os muros que vão até o teto barram.
  bool stepBlocked(int x0, int y0, int x1, int y1, {bool translucent = false, String size = 'medium', bool fly = false}) {
    if (translucent || (walls.isEmpty && doors.isEmpty)) return false;
    final g = geo;
    final a = center(x0, y0), b = center(x1, y1);
    return g.crosses(a, b, sight: false, fly: fly) || (!fly && g.doorTooSmall(a, b, size));
  }

  /// O caminho em linha reta de (x0,y0) até (x1,y1) passa só por quadrados
  /// permitidos (não atravessa paredes, a não ser translúcido).
  bool pathClear(int x0, int y0, int x1, int y1,
          {bool translucent = false, String size = 'medium', int? level, bool fly = false, bool climb = false, bool burrow = false}) =>
      walkLevel(x0, y0, x1, y1, translucent: translucent, size: size, level: level, fly: fly, climb: climb, burrow: burrow) != null;

  /// Anda em linha reta e devolve o nível de relevo no fim (null = bloqueado).
  int? walkLevel(int x0, int y0, int x1, int y1,
      {bool translucent = false, String size = 'medium', int? level, bool fly = false, bool climb = false, bool burrow = false}) {
    final path = line(x0, y0, x1, y1);
    var lv = level ?? topLevel(x0, y0);
    final relief = hasRelief && !translucent;
    for (var i = 1; i < path.length; i++) {
      final p = path[i], q = path[i - 1];
      if (!canEnter(p.x, p.y, translucent: translucent, size: size, fly: fly, burrow: burrow)) return null;
      if (stepBlocked(q.x, q.y, p.x, p.y, translucent: translucent, size: size, fly: fly)) return null;
      if (relief) {
        final next = reliefStep(q.x, q.y, p.x, p.y, lv, fly: fly, climb: climb);
        if (next == null) return null;
        lv = next;
      }
    }
    return relief ? lv : topLevel(x1, y1);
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
    final oldElev = elev;
    final oldCliff = Map.of(cliffTiles);
    final oldBridges = Set.of(bridges);
    final oldBridgeLv = Map.of(bridgeLevels);
    tiles.clear();
    cliffTiles.clear();
    bridges.clear();
    bridgeLevels.clear();
    darkCells.clear();
    fogCells.clear();
    iceCells.clear();
    width = w;
    height = h;
    old.forEach((k, v) {
      final x = k % oldW, y = k ~/ oldW;
      if (inside(x, y)) tiles[key(x, y)] = v;
    });
    // Relevo, paredes, pontes e rampas que continuam dentro do mapa.
    if (oldElev != null) {
      elev = Int8List(w * h);
      for (var k = 0; k < oldElev.length; k++) {
        final x = k % oldW, y = k ~/ oldW;
        if (inside(x, y)) elev![key(x, y)] = oldElev[k];
      }
    }
    oldCliff.forEach((k, v) {
      final x = k % oldW, y = k ~/ oldW;
      if (inside(x, y)) cliffTiles[key(x, y)] = v;
    });
    for (final k in oldBridges) {
      final x = k % oldW, y = k ~/ oldW;
      if (inside(x, y)) bridges.add(key(x, y));
    }
    oldBridgeLv.forEach((k, v) {
      final x = k % oldW, y = k ~/ oldW;
      if (inside(x, y)) bridgeLevels[key(x, y)] = v;
    });
    ramps.removeWhere((r) => !inside(r.ax, r.ay) || !inside(r.bx, r.by));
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
        if (chests.isNotEmpty) 'chests': chests.map((c) => c.toJson()).toList(),
        if (trees.isNotEmpty) 'trees': trees.map((t) => t.toJson()).toList(),
        if (furniture.isNotEmpty) 'furniture': furniture.map((f) => f.toJson()).toList(),
        if (liquids.isNotEmpty) 'liquids': liquids.map((l) => l.toJson()).toList(),
        if (hasRelief || cliffTiles.isNotEmpty || bridges.isNotEmpty || reliefShapes.isNotEmpty) 'relief': _reliefJson(),
        if (tints.isNotEmpty) 'tints': tints,
        if (drawLayers.isNotEmpty) 'drawLayers': [for (final l in drawLayers) l.toJson()],
        if (background != null) 'bg': background!.toJson(),
        if (gridAlpha != defaultGridAlpha) 'gridAlpha': gridAlpha,
        if (gridless) 'gridless': true,
        if (gridless) ...{'freePx': freePx, 'freeDist': freeDist, 'freeUnit': freeUnit},
        if (darkCells.isNotEmpty) 'dark': [for (final e in darkCells.entries) ...[e.key, e.value]],
        if (fogCells.isNotEmpty) 'fogFx': [for (final e in fogCells.entries) ...[e.key, e.value]],
        if (iceCells.isNotEmpty) 'iceFx': [for (final e in iceCells.entries) ...[e.key, e.value]],
        if (fxClock > 0) 'fxClock': fxClock,
      };

  Map<String, dynamic> _reliefJson() => {
        // Um caractere por casa: '0' = abismo, '1' = -10 ... ';' = 0 ... 'm' = +50.
        if (elev != null) 'e2': String.fromCharCodes([for (final v in elev!) 0x30 + v - abyssLevel]),
        if (cliffTiles.isNotEmpty) 'c': {for (final e in cliffTiles.entries) '${e.key}': e.value},
        if (bridges.isNotEmpty) 'b': bridges.toList(),
        if (bridgeLevels.isNotEmpty) 'bl': [for (final e in bridgeLevels.entries) ...[e.key, e.value]],
        if (ramps.isNotEmpty) 'r': [for (final r in ramps) r.toJson()],
        if (reliefShapes.isNotEmpty) 's': [for (final r in reliefShapes) r.toJson()],
      };

  /// Lista plana [k, v, k, v...] → mapa.
  static Map<int, int> _pairs(Object? raw) {
    final l = raw is List ? raw : const [];
    return {for (var i = 0; i + 1 < l.length; i += 2) (l[i] as num).toInt(): (l[i + 1] as num).toInt()};
  }

  /// Relevo salvo: 'e2' (faixa nova) ou 'e' (antigo, -4 = abismo a +3).
  static Int8List? _elevFrom(Map? relief, int n) {
    final now = relief?['e2'], old = relief?['e'];
    final raw = now ?? old;
    if (raw is! String || raw.length != n) return null;
    final out = Int8List(n);
    for (var i = 0; i < n; i++) {
      if (now != null) {
        out[i] = (raw.codeUnitAt(i) - 0x30 + abyssLevel).clamp(abyssLevel, maxLevel);
      } else {
        final v = (raw.codeUnitAt(i) - 0x30 - 4).clamp(-4, 3);
        out[i] = v <= -4 ? abyssLevel : v;
      }
    }
    return out;
  }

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
        chests: ((j['chests'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => ChestObj.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        trees: ((j['trees'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => TreeObj.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        furniture: ((j['furniture'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => FurnitureObj.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        liquids: ((j['liquids'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => LiquidBody.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        elev: _elevFrom(j['relief'] as Map?,
            ((j['width'] as num?)?.toInt() ?? 30) * ((j['height'] as num?)?.toInt() ?? 20)),
        cliffTiles: {
          for (final e in (((j['relief'] as Map?)?['c'] as Map?) ?? const {}).entries) int.parse('${e.key}'): '${e.value}',
        },
        bridges: {for (final b in (((j['relief'] as Map?)?['b'] as List?) ?? const [])) (b as num).toInt()},
        bridgeLevels: _pairs((j['relief'] as Map?)?['bl']),
        reliefShapes: [
          for (final r in (((j['relief'] as Map?)?['s'] as List?) ?? const [])) ?ReliefShape.fromJson(r),
        ],
        ramps: [
          for (final r in (((j['relief'] as Map?)?['r'] as List?) ?? const [])) ?Ramp.fromJson(r),
        ],
        tints: {for (final e in ((j['tints'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()},
        background: MapBackground.fromJson(j['bg']),
        drawLayers: [for (final l in ((j['drawLayers'] as List?) ?? const [])) ?DrawLayer.fromJson(l)],
        gridAlpha: (j['gridAlpha'] as num?)?.toDouble() ?? defaultGridAlpha,
        darkCells: _pairs(j['dark']),
        fogCells: _pairs(j['fogFx']),
        iceCells: _pairs(j['iceFx']),
        fxClock: (j['fxClock'] as num?)?.toInt() ?? 0,
      )
        ..gridless = j['gridless'] == true
        ..freePx = (j['freePx'] as num?)?.toDouble() ?? 30
        ..freeDist = (j['freeDist'] as num?)?.toDouble() ?? 1
        ..freeUnit = j['freeUnit'] == 'ft' ? 'ft' : 'm';

  // ---------- Imagem de fundo

  /// Mapa de imagem (importada): só zonas, muros invisíveis e objetos.
  bool get imageMode => background != null;

  /// Algo de tileset normal desenhado (chão, líquido, relevo, muro visível,
  /// tiles por casa)?
  bool get hasTileContent =>
      floors.any((f) => f.tile.isNotEmpty && !(tileDef(f.tile)?.hidden ?? false)) ||
      liquids.isNotEmpty ||
      hasRelief ||
      bridges.isNotEmpty ||
      reliefShapes.isNotEmpty ||
      tiles.isNotEmpty ||
      walls.any((w) => !(tileDef(w.tile)?.hidden ?? false));

  /// Tira tudo do tileset normal (fica o "vazio"): zonas e muros invisíveis,
  /// portas, baús, luzes e tokens continuam.
  void clearTileContent() {
    floors.removeWhere((f) => !(tileDef(f.tile)?.hidden ?? false));
    liquids.clear();
    elev = null;
    reliefShapes.clear();
    cliffTiles.clear();
    bridges.clear();
    bridgeLevels.clear();
    darkCells.clear();
    fogCells.clear();
    iceCells.clear();
    ramps.clear();
    tiles.clear();
    walls.removeWhere((w) => !(tileDef(w.tile)?.hidden ?? false));
    layersChanged();
  }

  /// A grade cresce/encolhe para cobrir a imagem inteira.
  void fitGridToBackground() {
    final b = background;
    if (b == null || b.imgW == 0) return;
    final right = b.x + b.w, bottom = b.y + b.h;
    final w = hex ? (right / cell - 0.5).ceil() : (right / cell).ceil();
    final h = hex ? ((bottom / _r - 2) / 1.5 + 1).ceil() : (bottom / cell).ceil();
    resize(w.clamp(1, 400), h.clamp(1, 400));
  }

  /// A imagem estica (ou, com [keepAspect], cresce sem deformar e centraliza)
  /// para caber na grade.
  void fitBackgroundToGrid({bool keepAspect = false}) {
    final b = background;
    if (b == null || b.imgW == 0 || b.imgH == 0) return;
    final t = pixelSize;
    if (keepAspect) {
      final s = min(t.width / b.imgW, t.height / b.imgH);
      b.sx = b.sy = s;
      b.x = (t.width - b.w) / 2;
      b.y = (t.height - b.h) / 2;
    } else {
      b.sx = t.width / b.imgW;
      b.sy = t.height / b.imgH;
      b.x = b.y = 0;
    }
  }

  /// Um quadrado da grade = [px] (× [py]) pixels da imagem.
  void setPxPerSquare(double px, [double? py]) {
    final b = background;
    if (b == null || px <= 0) return;
    final vy = py ?? px;
    b.sx = cell / px;
    b.sy = cell / (vy <= 0 ? px : vy);
  }

  /// Calibra pela caixa [box] (px do mapa) desenhada sobre UM quadrado da
  /// imagem: a escala faz esse quadrado virar uma casa e o canto dele cai
  /// num canto da grade.
  void calibrateBackground(Rect box, {bool centered = true}) {
    final b = background;
    if (b == null || box.width < 4 || box.height < 4) return;
    // Casas que a imagem não cobre inteiras (cortadas) ficam fora do jogo.
    b.cut = true;
    _cut = null;
    // Tamanho de uma casa (quadrado ou hexágono): o grid não muda, a imagem estica.
    final p = polygon(0, 0);
    final cw = hex ? p.map((q) => q.dx).reduce(max) - p.map((q) => q.dx).reduce(min) : cell;
    final ch = hex ? p.map((q) => q.dy).reduce(max) - p.map((q) => q.dy).reduce(min) : cell;
    // Ponto da imagem que fica preso a uma casa: o centro da caixa
    // (centralizar) ou o canto superior esquerdo dela.
    final anchor = centered ? box.center : box.topLeft;
    final u = (anchor.dx - b.x) / b.sx, v = (anchor.dy - b.y) / b.sy;
    b.sx = b.sx * cw / box.width;
    b.sy = b.sy * ch / box.height;
    final now = Offset(b.x + u * b.sx, b.y + v * b.sy);
    final c = cellAt(centered ? now : now + Offset(cw / 2, ch / 2));
    final p0 = polygon(c.x, c.y);
    final target = centered
        ? center(c.x, c.y)
        : Offset(p0.map((q) => q.dx).reduce(min), p0.map((q) => q.dy).reduce(min));
    b.x += target.dx - now.dx;
    b.y += target.dy - now.dy;
    // A imagem anda casas inteiras (o encaixe não muda) até o canto dela
    // ficar na primeira casa, e a grade cresce ou encolhe para cobri-la toda.
    final px = hex ? cw : cell, py = hex ? 3 * _r : cell;
    b.x -= (b.x / px).floor() * px;
    b.y -= (b.y / py).floor() * py;
    if (b.x > 0.5) b.x -= px;
    if (b.y > 0.5) b.y -= py;
    fitGridToBackground();
  }
}

/// Forma de relevo desenhada: [level] dentro de [shape], com a parede [tile].
class ReliefShape {
  ReliefShape(this.shape, this.level, this.tile);
  final FloorShape shape;
  final int level;
  final String tile;

  Map<String, dynamic> toJson() => {'f': shape.toJson(), 'l': level, 't': tile};

  static ReliefShape? fromJson(Object? j) {
    if (j is! Map || j['f'] is! Map) return null;
    return ReliefShape(FloorShape.fromJson(Map<String, dynamic>.from(j['f'] as Map)), (j['l'] as num?)?.toInt() ?? 0, '${j['t'] ?? 'relief/rock'}');
  }
}

/// Imagem do mapa por baixo da grade. [x],[y] em px do mapa; [sx],[sy] =
/// px do mapa por px da imagem (esticar em cada eixo).
class MapBackground {
  MapBackground(
      {required this.path, this.x = 0, this.y = 0, this.sx = 1, this.sy = 1, this.opacity = 1, this.imgW = 0, this.imgH = 0, this.cut = false});
  String path;
  double x, y, sx, sy, opacity;

  /// Calibrada desenhando a casa do grid: as casas cortadas pela borda da
  /// imagem ficam bloqueadas.
  bool cut;

  /// Tamanho original da imagem (px), lido ao importar.
  int imgW, imgH;

  double get w => imgW * sx;
  double get h => imgH * sy;
  Rect get rect => Rect.fromLTWH(x, y, w, h);

  /// Pixels da imagem por quadrado da grade.
  double get pxPerSquareX => TableMap.cell / sx;
  double get pxPerSquareY => TableMap.cell / sy;

  Map<String, dynamic> toJson() => {
        'path': path,
        'x': x,
        'y': y,
        'sx': sx,
        'sy': sy,
        if (opacity != 1) 'opacity': opacity,
        'w': imgW,
        'h': imgH,
        if (cut) 'cut': true,
      };

  static MapBackground? fromJson(Object? j) {
    if (j is! Map || j['path'] is! String) return null;
    double d(String k, double def) => (j[k] as num?)?.toDouble() ?? def;
    return MapBackground(
      path: j['path'] as String,
      x: d('x', 0),
      y: d('y', 0),
      sx: d('sx', 1),
      sy: d('sy', 1),
      opacity: d('opacity', 1),
      imgW: (j['w'] as num?)?.toInt() ?? 0,
      imgH: (j['h'] as num?)?.toInt() ?? 0,
      cut: j['cut'] == true,
    );
  }
}

// ---------------------------------------------------------------- Distância

/// Distância percorrida em quadrados entre dois pontos.
/// `standard`: cada diagonal vale 1 quadrado (alcance e adjacência).
/// `alternate5-10` (movimento PF2e/SF2e): diagonais alternam 1 e 2 quadrados.
int squaresBetween(int x1, int y1, int x2, int y2, {String diagonal = 'standard'}) {
  final dx = (x2 - x1).abs(), dy = (y2 - y1).abs();
  final diag = min(dx, dy), straight = max(dx, dy) - diag;
  if (diagonal == 'alternate5-10') return straight + diag + diag ~/ 2;
  return straight + diag;
}

// ---------------------------------------------------------------- Visão e névoa

/// Linha de visão entre o centro de dois quadrados (Bresenham). Paredes no
/// caminho bloqueiam; a parede de destino em si é visível.
bool hasLineOfSight(TableMap map, int x0, int y0, int x1, int y1, {int? fromLevel, int? toLevel}) {
  final path = map.line(x0, y0, x1, y1);
  for (var i = 1; i < path.length - 1; i++) {
    if (map.blocksSight(path[i].x, path[i].y)) return false;
  }
  if (map.hasRelief && reliefBlocksShot(map, x0, y0, x1, y1, fromLevel: fromLevel, toLevel: toLevel)) return false;
  if (map.walls.isEmpty && map.doors.isEmpty) return true;
  return !map.geo.crosses(map.center(x0, y0), map.center(x1, y1), sight: true);
}

/// O relevo tapa a linha de tiro? A linha vai dos olhos de quem ataca (0,8
/// acima do chão dele) até o alvo; uma casa no caminho mais alta que a linha
/// tapa. Por isso quem está no alto precisa ir até a beira para acertar
/// quem se encosta na parede de baixo (e vice-versa). Cada nível conta como
/// uma casa de altura.
bool reliefBlocksShot(TableMap map, int x0, int y0, int x1, int y1, {int? fromLevel, int? toLevel}) {
  final za = (fromLevel ?? map.topLevel(x0, y0)) + 0.8;
  final zt = (toLevel ?? map.topLevel(x1, y1)) + 0.8;
  final path = map.line(x0, y0, x1, y1);
  final n = path.length - 1;
  if (n < 2) return false;
  final total = sqrt(pow(x1 - x0, 2) + pow(y1 - y0, 2));
  double z(double s) => za + (zt - za) * (s / total).clamp(0.0, 1.0);
  for (var i = 1; i < n; i++) {
    final p = path[i];
    final g = map.topLevel(p.x, p.y);
    if (g <= min(za, zt) - 0.8) continue; // mais baixo que os dois: não tapa
    final s = sqrt(pow(p.x - x0, 2) + pow(p.y - y0, 2));
    if (g > min(z(s - 0.5), z(s + 0.5))) return true;
  }
  return false;
}

/// Cobertura do alvo contra um tiro de [a] (Pathfinder/Starfinder):
/// - nenhuma: linha livre;
/// - parcial: muro, sólido ou criatura do tamanho de quem atira (ou maior)
///   encostado na linha, na diagonal;
/// - completa: criatura (ou objeto) bem no meio da linha.
enum Cover { none, partial, full }

const _sizeRank = {'tiny': 0, 'small': 1, 'medium': 2, 'large': 3, 'huge': 4, 'gargantuan': 5};

/// Tokens (sem quem atira e o alvo) que ocupam a casa (x,y).
Iterable<MapToken> _tokensAt(TableMap map, int x, int y, MapToken a, MapToken t) => map.tokens.where((o) =>
    o.id != a.id && o.id != t.id && o.covers(x, y));

/// Casas do caminho do tiro, sem as casas de quem atira e do alvo.
List<Point<int>> _shotCells(TableMap map, MapToken a, MapToken t) {
  final path = map.line(a.x, a.y, t.x, t.y);
  bool own(MapToken o, Point<int> p) => o.covers(p.x, p.y);
  return [for (final p in path) if (!own(a, p) && !own(t, p)) p];
}

Cover coverBetween(TableMap map, MapToken a, MapToken t) {
  final cells = _shotCells(map, a, t);
  // Bem no meio: criatura na linha.
  for (final p in cells) {
    if (_tokensAt(map, p.x, p.y, a, t).isNotEmpty) return Cover.full;
  }
  final rank = _sizeRank[a.sizeCategory] ?? 2;
  final line = {for (final p in cells) map.key(p.x, p.y)};
  bool own(MapToken o, int x, int y) => o.covers(x, y);
  // Na diagonal: casas vizinhas da linha.
  for (final p in cells) {
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final x = p.x + dx, y = p.y + dy;
        if (!map.inside(x, y) || line.contains(map.key(x, y)) || own(a, x, y) || own(t, x, y)) continue;
        final tile = map.tileAt(x, y);
        if (tile != null && (tile.solid || tile.blocksSight)) return Cover.partial;
        if (_tokensAt(map, x, y, a, t).any((o) => (_sizeRank[o.sizeCategory] ?? 2) >= rank)) return Cover.partial;
      }
    }
  }
  // Muros desenhados rente à linha (a linha passa, mas encosta neles).
  if (map.walls.isNotEmpty || map.doors.isNotEmpty) {
    final from = map.center(a.x, a.y), to = map.center(t.x, t.y);
    final d = to - from;
    if (d.distance > 0) {
      final n = Offset(-d.dy, d.dx) / d.distance * (TableMap.cell * 0.45);
      final g = map.geo;
      if (g.crosses(from + n, to + n, sight: true) || g.crosses(from - n, to - n, sight: true)) return Cover.partial;
    }
  }
  return Cover.none;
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
  // Luz carregada (tocha, lamparina, lanterna, luz do token): plena até o
  // alcance em casas e penumbra por mais 7 depois (antes o alcance virava
  // o nível da luz, e uma tocha não clareava nada na penumbra do ambiente).
  for (final t in map.tokens) {
    if (t.light > 0) seed(t.x, t.y, min(15, t.light + 7));
  }
  for (final e in map.tiles.entries) {
    final lv = tileById(e.value, map.customTiles)?.light ?? 0;
    if (lv > 0) seed(e.key % map.width, e.key ~/ map.width, lv);
  }
  // Lava (10) e ácido (5): emitem luz e ficam sempre claros (fullbright).
  final glow = map.liquids.isEmpty ? null : map.cells.glow;
  if (glow != null) {
    for (var k = 0; k < glow.length; k++) {
      if (glow[k] > 0) seed(k % map.width, k ~/ map.width, glow[k]);
    }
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
  if (glow != null) {
    for (var k = 0; k < glow.length; k++) {
      if (glow[k] > 0) level[k] = 15;
    }
  }
  for (final e in map.tiles.entries) {
    if ((tileById(e.value, map.customTiles)?.light ?? 0) > 0) level[e.key] = 15;
  }
  return level;
}

/// Informações por casa tiradas das camadas desenhadas (em cache por versão
/// do mapa): espaço, chão difícil, cobertura de líquido, brilho e rampas.
class CellInfo {
  CellInfo._(this.space, this.difficultFloor, this.liquidCover, this.liquidTile, this.glow, this.rampIndex);

  final Set<int> space;
  final Set<int> difficultFloor;

  /// Fração da casa coberta por líquido (0 a 1).
  final Float32List liquidCover;

  /// Líquido que mais cobre a casa (null = nenhum).
  final List<String?> liquidTile;

  /// Luz emitida pelo líquido da casa (lava 10, ácido 5; 0 = nenhuma).
  final Uint8List glow;

  /// Casa → (rampa, posição na rampa).
  final Map<int, List<(int, int)>> rampIndex;

  static CellInfo build(TableMap m) {
    final n = m.width * m.height;
    final space = <int>{};
    final hard = <int>{};
    final cover = Float32List(n);
    final liquidTile = List<String?>.filled(n, null);
    final glow = Uint8List(n);
    if (m.floors.isNotEmpty) {
      // De cima para baixo: a forma mais alta da camada decide; borracha
      // abre só a própria camada (passa para a de baixo).
      final layers = m.floorsByLayer.reversed.toList();
      for (var y = 0; y < m.height; y++) {
        for (var x = 0; x < m.width; x++) {
          final c = m.center(x, y);
          var done = false;
          for (final layer in layers) {
            for (final f in layer.reversed) {
              if (!f.bounds.contains(c) || !f.contains(c)) continue;
              if (f.tile.isEmpty) break; // borracha: olha a camada de baixo
              final def = tileDef(f.tile);
              if (f.tile == spaceTile || (def?.blocks ?? false)) space.add(m.key(x, y));
              if (def?.difficult ?? false) hard.add(m.key(x, y));
              done = true;
              break;
            }
            if (done) break;
          }
        }
      }
    }
    if (m.liquids.isNotEmpty) {
      // 3×3 amostras por casa: quanto da casa está no líquido.
      const s = TableMap.cell / 3;
      final bodies = [for (final b in m.liquids) (b, b.bounds)];
      for (var y = 0; y < m.height; y++) {
        for (var x = 0; x < m.width; x++) {
          final c = m.center(x, y);
          final cellRect = Rect.fromCenter(center: c, width: TableMap.cell, height: TableMap.cell);
          final hits = <String, int>{};
          var total = 0;
          for (var j = -1; j <= 1; j++) {
            for (var i = -1; i <= 1; i++) {
              final p = c + Offset(i * s, j * s);
              for (final (b, r) in bodies.reversed) {
                if (!r.overlaps(cellRect) || !b.contains(p)) continue;
                hits[b.tile] = (hits[b.tile] ?? 0) + 1;
                total++;
                break;
              }
            }
          }
          if (total == 0) continue;
          final k = m.key(x, y);
          cover[k] = total / 9;
          final top = hits.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
          liquidTile[k] = top;
          final lv = tileDef(top)?.light ?? 0;
          if (lv > 0 && total >= 3) glow[k] = lv;
        }
      }
    }
    final rampIndex = <int, List<(int, int)>>{};
    for (var r = 0; r < m.ramps.length; r++) {
      final cells = m.ramps[r].cells;
      for (var i = 0; i < cells.length; i++) {
        final (x, y) = cells[i];
        if (!m.inside(x, y)) continue;
        (rampIndex[m.key(x, y)] ??= []).add((r, i));
      }
    }
    return CellInfo._(space, hard, cover, liquidTile, glow, rampIndex);
  }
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
    if (t.light > 0) light(t.x, t.y, t.light);
  }
  return lit;
}

/// Visões especiais (casas) lidas dos sentidos de uma criatura ou ficha:
/// "darkvision", "greater darkvision" (também enxerga na escuridão mágica),
/// "truesight 60 feet", "devil's sight". Sem alcance escrito: visão no
/// escuro e do diabo 24 casas (36 m), verdadeira 12 (18 m).
({int dark, int devil, int truth}) sightFromSenses(Iterable<(String sense, num? feet)> senses) {
  var dark = 0, devil = 0, truth = 0;
  int sq(num? feet, int fallback) => feet == null ? fallback : max(1, (feet / 5).floor());
  for (final (raw, feet) in senses) {
    final s = raw.toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');
    if (RegExp(r'true ?sight|true ?seeing|visão verdadeira').hasMatch(s)) truth = max(truth, sq(feet, 12));
    if (RegExp(r"devil'?s? ?sight|visão do diabo|see in magical darkness").hasMatch(s)) devil = max(devil, sq(feet, 24));
    if (RegExp(r'greater darkvision|visão no escuro maior').hasMatch(s)) {
      devil = max(devil, sq(feet, 24));
      dark = max(dark, sq(feet, 24));
    } else if (RegExp(r'darkvision|visão no escuro').hasMatch(s)) {
      dark = max(dark, sq(feet, 24));
    }
  }
  return (dark: dark, devil: devil, truth: truth);
}

/// Sentidos escritos ("darkvision, truesight 60 feet") → (sentido, pés).
List<(String, num?)> parseSensesText(String text) => [
      for (final part in text.split(RegExp(r'[,;]')))
        if (part.trim().isNotEmpty)
          (part.trim(), num.tryParse(RegExp(r'(\d+)\s*(feet|ft|pés)').firstMatch(part)?[1] ?? '')),
    ];

/// Próxima parada da patrulha rumo a [goal]: anda em linha reta no máximo
/// [speed] casas, para antes do que não cabe ([ok]) e só fica numa casa
/// livre ([free]). Null = não sai do lugar.
Point<int>? patrolStep(TableMap map, MapToken t, Point<int> goal, int speed,
    {required bool Function(int x, int y) ok, required bool Function(int x, int y) free}) {
  final line = map.line(t.x, t.y, goal.x, goal.y);
  Point<int>? stop;
  for (var j = 1; j < line.length; j++) {
    final p = line[j];
    if (map.distance(t.x, t.y, p.x, p.y) > speed || !ok(p.x, p.y)) break;
    if (free(p.x, p.y)) stop = p;
  }
  return stop;
}

/// Alcance (casas) da visão comum na penumbra: mais longe, só o que uma
/// fonte de luz clareia acima da penumbra do ambiente.
const dimSightRange = 8;

/// Quadrados que os [viewers] enxergam agora. Com luz plena, tudo em linha de
/// visão (até [maxRange]). Na penumbra, a visão comum vai até
/// [dimSightRange] (quem tem visão na penumbra, [lowLight], vê tudo); no
/// escuro, só o que está iluminado ou dentro da visão no escuro de cada
/// token. Escuridão mágica e névoa tapam a visão (a escuridão não tapa
/// quem tem visão do diabo/verdadeira no alcance); dentro delas, sem visão
/// especial, só se vê a casa ao lado.
Set<int> visibleCells(TableMap map, Iterable<MapToken> viewers,
    {int maxRange = 60, Uint8List? light, bool Function(MapToken v)? lowLight}) {
  final levels = map.ambient == Ambient.bright ? null : (light ?? lightLevels(map));
  final ambientBase = map.ambient == Ambient.dim ? 7 : 0;
  final visible = <int>{};
  final relief = map.hasRelief;
  final fx = map.hasFx;
  for (final v in viewers) {
    final r = maxRange;
    final lv = relief ? map.tokenLevel(v) : 0;
    final night = lowLight?.call(v) ?? false;
    // Relevo só esconde algo de quem está perto do pé de um desnível.
    final nearCliff = relief && _nearHigher(map, v.x, v.y, lv);
    final through = v.magicSight;
    bool obscured(int x, int y) {
      final k = map.key(x, y);
      if (map.fogCells.containsKey(k)) return true;
      return map.darkCells.containsKey(k) && !(through > 0 && map.within(v.x, v.y, x, y, through));
    }

    final blind = fx && obscured(v.x, v.y);
    for (var y = max(0, v.y - r); y <= min(map.height - 1, v.y + r); y++) {
      for (var x = max(0, v.x - r); x <= min(map.width - 1, v.x + r); x++) {
        final k = map.key(x, y);
        if (visible.contains(k)) continue;
        bool near(int radius) => map.within(v.x, v.y, x, y, radius);
        final adjacent = near(1); // sempre se enxerga a casa ao lado
        if (fx && !adjacent && (blind || obscured(x, y) || _fxBlocks(map, v.x, v.y, x, y, obscured))) continue;
        final lvl = levels == null ? 15 : levels[k];
        final seenByLight = levels == null ||
            adjacent ||
            lvl >= 8 ||
            (lvl > 0 && (night || lvl > ambientBase || near(dimSightRange))) ||
            (v.darkvision > 0 && near(v.darkvision)) ||
            (v.trueSight > 0 && near(v.trueSight));
        if (!seenByLight) continue;
        if (nearCliff && _cliffHides(map, v.x, v.y, lv, x, y)) continue;
        if (cellSeen(map, v.x, v.y, x, y)) visible.add(k);
      }
    }
  }
  return visible;
}

/// Alguma casa no meio do caminho (sem contar as pontas) tapa a visão?
bool _fxBlocks(TableMap map, int x0, int y0, int x1, int y1, bool Function(int x, int y) obscured) {
  final path = map.line(x0, y0, x1, y1);
  for (var i = 1; i < path.length - 1; i++) {
    if (obscured(path[i].x, path[i].y)) return true;
  }
  return false;
}

/// Casas no alcance da visão verdadeira de algum token: vistas como em luz
/// plena (cor normal, sem escurecer).
Set<int> trueSightCells(TableMap map, Iterable<MapToken> viewers, Set<int> visible) {
  final ts = viewers.where((v) => v.trueSight > 0).toList();
  if (ts.isEmpty) return const {};
  return {
    for (final k in visible)
      if (ts.any((v) => map.within(v.x, v.y, k % map.width, k ~/ map.width, v.trueSight))) k,
  };
}

/// Casas vistas só pela visão no escuro (sem luz nenhuma): ficam em preto e
/// branco. As da visão verdadeira ficam de fora (cor normal).
Set<int> monoCells(TableMap map, Iterable<MapToken> viewers, Set<int> visible, Uint8List? light) {
  if (light == null) return const {};
  final dv = viewers.where((v) => v.darkvision > 0).toList();
  if (dv.isEmpty) return const {};
  final out = <int>{};
  for (final k in visible) {
    if (light[k] > 0) continue;
    final x = k % map.width, y = k ~/ map.width;
    if (viewers.any((v) => v.trueSight > 0 && map.within(v.x, v.y, x, y, v.trueSight))) continue;
    if (dv.any((v) => map.within(v.x, v.y, x, y, v.darkvision) && !map.within(v.x, v.y, x, y, 1))) out.add(k);
  }
  return out;
}

/// Há uma casa mais alta (até 7 casas: maior desnível possível) perto do token?
bool _nearHigher(TableMap map, int x0, int y0, int level) {
  for (var y = y0 - 7; y <= y0 + 7; y++) {
    for (var x = x0 - 7; x <= x0 + 7; x++) {
      if (!map.inside(x, y)) continue;
      final e = map.topLevel(x, y);
      if (e > level && max((x - x0).abs(), (y - y0).abs()) <= e - level) return true;
    }
  }
  return false;
}

/// O relevo esconde (x,y) de quem está em (x0,y0) no nível [level]? A parede
/// de relevo só tapa a visão de quem está perto dela, vendo de baixo para
/// cima: um desnível de +1 tapa só da casa ao lado; +3, de até 3 casas.
bool _cliffHides(TableMap map, int x0, int y0, int level, int x, int y) {
  if (map.topLevel(x, y) <= level) return false;
  final path = map.line(x0, y0, x, y);
  for (var i = 1; i < path.length; i++) {
    final p = path[i];
    final e = map.topLevel(p.x, p.y);
    if (e <= level) continue;
    // Primeira casa mais alta no caminho: a beira do desnível.
    final dist = max((p.x - x0).abs(), (p.y - y0).abs());
    if (map.rampStep(path[i - 1].x, path[i - 1].y, p.x, p.y)) return false;
    return dist <= e - level && map.topLevel(x, y) >= e;
  }
  return false;
}

/// Alcance corpo a corpo de um golpe de criatura, em casas: o "reach 10
/// feet" escrito no golpe ou, sem ele, o padrão do tamanho no PF2e e no
/// SF2e (até médio 5 pés, grande 10, enorme 15, colossal 20).
int creatureMeleeReach(MapToken t, Map strike) {
  final m = RegExp(r'reach (\d+)', caseSensitive: false).firstMatch('$strike');
  if (m != null) return max(1, int.parse(m[1]!) ~/ 5);
  return switch (t.sizeCategory) { 'large' => 2, 'huge' => 3, 'gargantuan' => 4, _ => 1 };
}
