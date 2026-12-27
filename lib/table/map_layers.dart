import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import '../rules/shared_stash.dart' show ItemContainer;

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
// - `seeThrough`: muro que bloqueia o movimento mas deixa ver (vidro);
// - `difficult`: terreno difícil (escombros, teias, líquidos);
// - `light`: luz emitida (lava 10, ácido 5); a textura fica sempre clara;
// - `opacity`: líquidos transparentes (água rasa);
// - `natural`: paredes de relevo com borda ondulada (rocha, terra, areia);
//   sem a tag, a borda é reta (aço, concreto);
// - `hidden`: zona/muro invisível para os jogadores (o mestre vê tracejado),
//   para marcar regras por cima de um mapa importado;
// - `blocks`: zona intransitável (ninguém entra, como o Vazio);
// - `plain`: desenho simples, sem textura, que os jogadores veem (porta do
//   mapa de imagem). Vale no mapa de imagem junto dos `hidden`.
// Para adicionar um tile: ponha o PNG na pasta da camada e uma linha aqui.

enum TileLayer { floor, wall, door, liquid, relief }

/// Tags de geração (modos do gerador aleatório).
const genModes = ['cidade', 'masmorra', 'caverna', 'laboratorio', 'gruta', 'tundra', 'deserto'];

/// Textura de chão que pinta escuridão mágica (casas de efeito, sem chão).
const magicDarkTile = 'floor/magic_darkness';

class TileDef {
  const TileDef(this.id, this.pt, this.en, this.color,
      {this.gen = const {},
      this.roles = const {},
      this.seeThrough = false,
      this.difficult = false,
      this.light = 0,
      this.opacity = 1,
      this.natural = false,
      this.hidden = false,
      this.blocks = false,
      this.plain = false,
      this.flow = 1});

  /// `camada/nome` (também é o caminho da textura).
  final String id;
  final String pt;
  final String en;

  /// Cor média (miniaturas e enquanto a textura carrega).
  final int color;
  final Set<String> gen;
  final Set<String> roles;
  final bool seeThrough;
  final bool difficult;
  final int light;
  final double opacity;
  final bool natural;
  final bool hidden;
  final bool blocks;
  final bool plain;

  /// Pode ser usado no mapa de imagem (zonas, muros invisíveis, porta simples).
  bool get forImage => hidden || plain;

  /// Velocidade da correnteza/ondulação dos líquidos (lava é lenta).
  final double flow;

  TileLayer get layer => TileLayer.values.byName(id.split('/').first);
  String get asset => 'assets/tiles/$id.png';
  String name(bool pt) => pt ? this.pt : en;
}

/// Camada de desenho do mapa (como num app de desenho): cada uma guarda seu
/// chão; a borracha só apaga dentro da camada ativa, e as de cima cobrem as
/// de baixo. Camada escondida não aparece nem vale para as regras.
class DrawLayer {
  DrawLayer({required this.id, required this.name, this.visible = true});
  final String id;
  String name;
  bool visible;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, if (!visible) 'hidden': true};
  static DrawLayer? fromJson(Object? j) =>
      j is Map && j['id'] != null ? DrawLayer(id: '${j['id']}', name: '${j['name'] ?? ''}', visible: j['hidden'] != true) : null;
}

/// Tile "Vazio": buraco para o espaço, sem textura.
const spaceTile = 'floor/space';

const tileCatalog = <TileDef>[
  // ---------- Chão: fantasia
  TileDef('floor/green_grass', 'Grama verde', 'Green grass', 0xFF4C7A35, gen: {'cidade', 'gruta'}, roles: {'outdoor'}),
  TileDef('floor/dead_grass', 'Grama seca', 'Dead grass', 0xFF9A6B32, gen: {'cidade', 'gruta'}, roles: {'outdoor'}),
  TileDef('floor/mystic_grass', 'Grama mística', 'Mystic grass', 0xFF3F6E66, gen: {'cidade', 'caverna', 'gruta'}, roles: {'outdoor', 'accent'}),
  TileDef('floor/wasteland_dirt', 'Terra batida', 'Wasteland dirt', 0xFF7A5E43, gen: {'cidade', 'caverna', 'gruta'}, roles: {'road', 'outdoor'}),
  TileDef('floor/clear_sand', 'Areia clara', 'Clear sand', 0xFFC9B07A, gen: {'cidade', 'caverna', 'deserto'}, roles: {'road', 'outdoor'}),
  TileDef('floor/red_sand', 'Dunas vermelhas', 'Red sand dunes', 0xFFA4583A, gen: {'caverna', 'deserto'}, roles: {'outdoor'}),
  TileDef('floor/cave_rocks', 'Rocha de caverna', 'Cave rocks', 0xFF5E5852, gen: {'caverna', 'masmorra', 'gruta'}, roles: {'outdoor', 'indoor'}),
  TileDef('floor/mossy_stone', 'Pedra com musgo', 'Mossy stone tiles', 0xFF5C6650, gen: {'masmorra', 'cidade'}, roles: {'indoor', 'road'}),
  TileDef('floor/old_temple', 'Piso de templo', 'Old temple tiles', 0xFF8A7F6C, gen: {'masmorra'}, roles: {'indoor', 'accent'}),
  TileDef('floor/sandstone', 'Arenito', 'Sandstone', 0xFFB8986A, gen: {'masmorra', 'cidade', 'deserto'}, roles: {'indoor', 'road'}),
  TileDef('floor/wooden_floor', 'Assoalho de madeira', 'Wooden floor', 0xFF7D5533, gen: {'cidade', 'masmorra'}, roles: {'indoor'}),
  // ---------- Chão: ficção científica
  TileDef('floor/concrete_tiles', 'Piso de concreto', 'Concrete tiled floor', 0xFF85878A, gen: {'laboratorio'}, roles: {'indoor', 'road'}),
  TileDef('floor/urban_concrete', 'Concreto urbano', 'Urban concrete tiles', 0xFF77736D, gen: {'laboratorio'}, roles: {'road', 'outdoor'}),
  TileDef('floor/quartz_mech', 'Quartzo mecânico', 'Holy quartz mechanic floor', 0xFFB9B4AA, gen: {'laboratorio'}, roles: {'indoor', 'accent'}),
  TileDef('floor/iron_grate', 'Grade de ferro', 'Iron grate floor', 0xFF4D5257, gen: {'laboratorio'}, roles: {'road'}),
  TileDef('floor/power_tube_steel', 'Aço com tubos', 'Power tube steel floor', 0xFF5C6670, gen: {'laboratorio'}, roles: {'indoor'}),
  TileDef('floor/rusted_plate', 'Placas enferrujadas', 'Rusted plate floor', 0xFF7A5A44, gen: {'laboratorio'}, roles: {'indoor', 'road'}),
  TileDef('floor/warning_stripes', 'Faixas de alerta', 'Warning stripes', 0xFFB8A030, gen: {'laboratorio'}, roles: {'accent'}),
  // ---------- Chão: sombrio, pântano e gelo
  TileDef('floor/broken_wood', 'Madeira quebrada', 'Broken-down wooden floor', 0xFF5E4630,
      gen: {'masmorra', 'cidade'}, roles: {'accent'}),
  TileDef('floor/rubble', 'Escombros', 'Rubble', 0xFF6E665C, gen: {'masmorra', 'caverna'}, roles: {'accent'}, difficult: true),
  TileDef('floor/scrap_rubble', 'Sucata', 'Scrap metal rubble', 0xFF6A5444, gen: {'laboratorio'}, roles: {'accent'}, difficult: true),
  TileDef('floor/spiderweb', 'Teias', 'Spiderweb cocoons', 0xFF55524F, gen: {'caverna', 'masmorra'}, difficult: true),
  TileDef('floor/flesh_bones', 'Carne e ossos', 'Flesh and bones', 0xFF7A2C2A),
  TileDef('floor/hell_rocks', 'Rocha ígnea infernal', 'Igneous hell rocks', 0xFF3A2A26, gen: {'caverna'}),
  TileDef('floor/volcanic_ash', 'Rocha de cinzas vulcânicas', 'Volcanic ash rock', 0xFF3B3533, gen: {'caverna'}),
  TileDef('floor/death_grass', 'Grama amaldiçoada', 'Shadowcursed death grasslands', 0xFF3E3348),
  TileDef('floor/swamp_grass', 'Grama de pântano', 'Swampy grass', 0xFF4A5A33, gen: {'gruta'}),
  TileDef('floor/icy_grass', 'Grama congelada', 'Icy grasslands', 0xFFB8C8C0, gen: {'tundra'}),
  TileDef('floor/snow', 'Neve fofa', 'Soft snow', 0xFFDCE4F0, gen: {'tundra'}),
  // Vazio: o chão some e aparece o espaço (estrelas em parallax). Intransitável.
  TileDef(spaceTile, 'Vazio (espaço)', 'Void (space)', 0xFF070814),
  // Escuridão mágica: não vira chão, vai para as casas de efeito do mapa.
  TileDef(magicDarkTile, 'Escuridão mágica', 'Magical darkness', 0xFF050308, hidden: true),
  // Zonas invisíveis (regras por cima de mapas importados).
  TileDef('floor/zone_difficult', 'Zona: terreno difícil', 'Zone: difficult terrain', 0xFFD9A441, difficult: true, hidden: true),
  TileDef('floor/zone_blocked', 'Zona: intransitável', 'Zone: impassable', 0xFFE5533D, blocks: true, hidden: true),
  TileDef('floor/zone_clear', 'Zona: terreno normal', 'Zone: normal terrain', 0xFF6FA86A, hidden: true),
  // ---------- Líquidos (sempre acima do chão, animados)
  TileDef('liquid/shallow_water', 'Água rasa', 'Shallow river water', 0xFF4F9AA8, difficult: true, opacity: 0.62),
  TileDef('liquid/deep_water', 'Água funda', 'Deep water', 0xFF1F5E7A, difficult: true),
  TileDef('liquid/ocean', 'Oceano', 'Ocean', 0xFF183E6A, difficult: true),
  TileDef('liquid/bog', 'Água de pântano', 'Bog swamp water', 0xFF4A5A2E, difficult: true, opacity: 0.85, flow: 0.4),
  TileDef('liquid/lava', 'Lava', 'Lava', 0xFFE0581A, difficult: true, light: 10, flow: 0.35),
  TileDef('liquid/acid', 'Ácido', 'Acid', 0xFF8CD62A, difficult: true, light: 5, opacity: 0.9, flow: 0.5),
  // ---------- Paredes de relevo (borda ondulada = natural)
  TileDef('relief/rock', 'Rocha', 'Rock wall', 0xFF6E6D6A, natural: true),
  TileDef('relief/dirt', 'Terra', 'Dirt wall', 0xFF7A5434, natural: true),
  TileDef('relief/sand', 'Areia', 'Sand wall', 0xFFC09A62, natural: true),
  TileDef('relief/evil_rock', 'Rocha maligna', 'Evil rock', 0xFF4A3658, natural: true),
  TileDef('relief/concrete', 'Fundação de concreto', 'Concrete foundation', 0xFF8C8A84),
  TileDef('relief/steel', 'Aço', 'Steel wall', 0xFF5C626A),
  TileDef('relief/rusted_steel', 'Aço enferrujado', 'Rust bucket steel', 0xFF7A5238),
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
  // Muros invisíveis: bloqueiam como um muro, sem aparecer para os jogadores.
  TileDef('wall/invisible', 'Muro invisível', 'Invisible wall', 0xFFB04ACF, hidden: true),
  TileDef('wall/invisible_glass', 'Vidro invisível', 'Invisible glass', 0xFF4FC3F7, hidden: true, seeThrough: true),
  // ---------- Portas
  TileDef('door/plain', 'Porta simples (mapa de imagem)', 'Plain door (image map)', 0xFF8B5A2B, plain: true),
  TileDef('door/wooden', 'Porta de madeira', 'Wooden door', 0xFF7A5230, gen: {'cidade', 'masmorra'}),
  TileDef('door/elven', 'Porta élfica', 'Ornate elven door', 0xFF8A6A3E, gen: {'cidade'}),
  TileDef('door/iron_bunker', 'Porta de bunker', 'Iron bunker door', 0xFF5A5C5E, gen: {'laboratorio', 'masmorra'}),
  TileDef('door/scifi', 'Porta sci-fi', 'Sci-fi door', 0xFF6A7682, gen: {'laboratorio'}),
];

// ============================================================================
// Objetos numa casa do mapa (baús)
// ============================================================================
//
// Textura fechada em `assets/objects/<id>.png` e aberta em
// `assets/objects/<id>_open.png`. Para um objeto novo: os dois PNGs e uma
// linha aqui.

class ObjectDef {
  const ObjectDef(this.id, this.pt, this.en, {this.slots = 16});

  /// `tipo/nome` (também é o caminho da textura).
  final String id;
  final String pt;
  final String en;

  /// Espaços de inventário (baús: 16).
  final int slots;

  String get asset => 'assets/objects/$id.png';
  String get openAsset => 'assets/objects/${id}_open.png';
  String name(bool pt) => pt ? this.pt : en;
}

const objectCatalog = <ObjectDef>[
  ObjectDef('chest/wood', 'Baú de madeira', 'Wooden chest'),
  ObjectDef('chest/steel', 'Baú de aço', 'Steel chest'),
  ObjectDef('chest/royal', 'Baú real', 'Royal chest'),
  ObjectDef('chest/scifi', 'Baú sci-fi', 'Sci-fi chest'),
  ObjectDef('chest/scifi_weapons', 'Baú de armas sci-fi', 'Sci-fi weapons chest'),
];

ObjectDef? objectDef(String? id) => objectCatalog.where((o) => o.id == id).firstOrNull;

// ============================================================================
// Árvores: tronco (sólido, embaixo dos tokens) e copa (cobre o que estiver
// embaixo; fica semitransparente para quem está sob ela).
// ============================================================================
//
// Texturas em `assets/objects/tree/<estilo>_trunk.png` e `_canopy.png`
// (560 px na origem, centro no meio). O tronco e a copa podem vir de estilos
// diferentes (ex.: tronco de pinheiro adulto com copa de neve intensa).

class TreeStyle {
  const TreeStyle(this.id, this.pt, this.en, this.trunkPx);
  final String id;
  final String pt;
  final String en;

  /// Raio sugerido do tronco na textura de 560 px (colisao.json).
  final int trunkPx;

  String get kind => id.split('_').first;
  String get canopyAsset => 'assets/objects/tree/${id}_canopy.png';
  String get trunkAsset => 'assets/objects/tree/${id}_trunk.png';
  String name(bool pt) => pt ? this.pt : en;
}

const treeStyles = <TreeStyle>[
  TreeStyle('oak_spring', 'Carvalho (primavera)', 'Oak (spring)', 17),
  TreeStyle('oak_forest', 'Carvalho (floresta)', 'Oak (forest)', 29),
  TreeStyle('oak_autumn', 'Carvalho (outono)', 'Oak (autumn)', 23),
  TreeStyle('oak_ancient', 'Carvalho antigo', 'Ancient oak', 35),
  TreeStyle('pine_young', 'Pinheiro jovem', 'Young pine', 26),
  TreeStyle('pine_mature', 'Pinheiro adulto', 'Mature pine', 41),
  TreeStyle('pine_light_snow', 'Pinheiro (neve leve)', 'Pine (light snow)', 30),
  TreeStyle('pine_heavy_snow', 'Pinheiro (neve intensa)', 'Pine (heavy snow)', 40),
];

TreeStyle? treeStyle(String? id) => treeStyles.where((t) => t.id == id).firstOrNull;

/// Copa mínima e máxima, em casas de diâmetro.
const treeCanopyMin = 1.0, treeCanopyMax = 7.0;

/// Tamanho da caixa do tronco (as raízes ocupam ~metade da textura, então o
/// tronco desenhado cobre a própria casa).
const treeTrunkCells = 2.0;

class TreeObj {
  TreeObj({
    required this.id,
    required this.x,
    required this.y,
    this.top = 'oak_forest',
    this.bottom = 'oak_forest',
    this.canopy = 3,
    this.solid = true,
    this.dx = 0,
    this.dy = 0,
    this.rot = 0,
    this.layer = '',
  });

  final String id;

  /// Casa do tronco (a que bloqueia, se [solid]).
  int x;
  int y;

  /// Estilo da copa ([top]) e do tronco ([bottom]).
  String top;
  String bottom;

  /// Diâmetro da copa em casas.
  double canopy;

  /// O tronco bloqueia a casa para os tokens (quem voa passa).
  bool solid;

  /// Deslocamento dentro da casa (−0,4 a 0,4), para o pincel não parecer grade.
  double dx;
  double dy;

  /// Giro da copa em voltas (0 a 1), para árvores iguais não ficarem idênticas.
  double rot;

  /// Camada de desenho ('' = Base).
  String layer;

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        't': top,
        'b': bottom,
        'c': double.parse(canopy.toStringAsFixed(2)),
        if (!solid) 's': false,
        if (dx != 0) 'dx': double.parse(dx.toStringAsFixed(2)),
        if (dy != 0) 'dy': double.parse(dy.toStringAsFixed(2)),
        if (rot != 0) 'r': double.parse(rot.toStringAsFixed(3)),
        if (layer.isNotEmpty) 'l': layer,
      };

  factory TreeObj.fromJson(Map<String, dynamic> j) {
    String style(Object? v) => treeStyle('$v') == null ? 'oak_forest' : '$v';
    double n(Object? v, double d) => v is num ? v.toDouble() : d;
    return TreeObj(
      id: '${j['id'] ?? ''}',
      x: n(j['x'], 0).toInt(),
      y: n(j['y'], 0).toInt(),
      top: style(j['t']),
      bottom: style(j['b'] ?? j['t']),
      canopy: n(j['c'], 3).clamp(treeCanopyMin, treeCanopyMax),
      solid: j['s'] != false,
      dx: n(j['dx'], 0).clamp(-0.45, 0.45),
      dy: n(j['dy'], 0).clamp(-0.45, 0.45),
      rot: n(j['r'], 0),
      layer: '${j['l'] ?? ''}',
    );
  }
}

// ============================================================================
// Mobília (mesas, cadeiras, camas...): ocupa [w]×[h] casas, gira de 90 em
// 90 graus e pode bloquear a passagem (como o baú; quem voa passa).
// ============================================================================
//
// Texturas em `assets/objects/furniture/<estilo>_<peça>.png` (quadradas,
// peça no meio). A imagem é desenhada num quadrado do maior lado da peça,
// centrado nas casas dela. Para uma peça nova: o PNG e uma linha aqui.

class FurnitureDef {
  const FurnitureDef(this.id, this.pt, this.en, {this.w = 1, this.h = 1, this.solid = false});

  /// `estilo_peça` (também é o nome da textura).
  final String id;
  final String pt;
  final String en;

  /// Casas ocupadas sem giro (largura × altura).
  final int w;
  final int h;

  /// Bloqueia a passagem por padrão (mesas, camas); cadeiras não.
  final bool solid;

  String get style => id.split('_').first;
  String get asset => 'assets/objects/furniture/$id.png';
  String name(bool pt) => pt ? this.pt : en;
}

const furnitureStyles = ['medieval', 'scifi'];

const furnitureCatalog = <FurnitureDef>[
  FurnitureDef('medieval_cadeira', 'Cadeira', 'Chair'),
  FurnitureDef('medieval_poltrona', 'Poltrona', 'Armchair'),
  FurnitureDef('medieval_pufe', 'Pufe', 'Pouf'),
  FurnitureDef('medieval_pedestal', 'Pedestal', 'Pedestal', solid: true),
  FurnitureDef('medieval_cama', 'Cama', 'Bed', h: 2, solid: true),
  FurnitureDef('medieval_mesa_redonda', 'Mesa redonda', 'Round table', w: 2, h: 2, solid: true),
  FurnitureDef('medieval_mesa_redonda_servida', 'Mesa redonda servida', 'Round table (served)', w: 2, h: 2, solid: true),
  FurnitureDef('medieval_mesa_retangular', 'Mesa retangular', 'Rectangular table', w: 3, h: 2, solid: true),
  FurnitureDef('medieval_mesa_retangular_servida', 'Mesa retangular servida', 'Rectangular table (served)', w: 3, h: 2, solid: true),
  FurnitureDef('scifi_cadeira', 'Cadeira sci-fi', 'Sci-fi chair'),
  FurnitureDef('scifi_poltrona', 'Poltrona sci-fi', 'Sci-fi armchair'),
  FurnitureDef('scifi_pufe', 'Pufe sci-fi', 'Sci-fi pouf'),
  FurnitureDef('scifi_pedestal', 'Pedestal sci-fi', 'Sci-fi pedestal', solid: true),
  FurnitureDef('scifi_cama', 'Cama sci-fi', 'Sci-fi bed', h: 2, solid: true),
  FurnitureDef('scifi_mesa_redonda', 'Mesa redonda sci-fi', 'Sci-fi round table', w: 2, h: 2, solid: true),
  FurnitureDef('scifi_mesa_redonda_servida', 'Mesa redonda servida sci-fi', 'Sci-fi round table (served)', w: 2, h: 2, solid: true),
  FurnitureDef('scifi_mesa_retangular', 'Mesa retangular sci-fi', 'Sci-fi rectangular table', w: 3, h: 2, solid: true),
  FurnitureDef('scifi_mesa_retangular_servida', 'Mesa retangular servida sci-fi', 'Sci-fi rectangular table (served)', w: 3, h: 2, solid: true),
];

FurnitureDef? furnitureDef(String? id) => furnitureCatalog.where((f) => f.id == id).firstOrNull;

/// Peça de mobília no mapa: casa de cima à esquerda ([x], [y]) e giro em
/// quartos de volta ([rot] 0 a 3; ímpar troca largura e altura).
class FurnitureObj {
  FurnitureObj({required this.id, required this.tile, required this.x, required this.y, this.rot = 0, bool? solid, this.layer = ''})
      : solid = solid ?? furnitureDef(tile)?.solid ?? false;

  final String id;
  String tile;
  int x;
  int y;
  int rot;
  bool solid;

  /// Camada de desenho ('' = Base).
  String layer;

  FurnitureDef? get def => furnitureDef(tile);
  int get w => rot.isOdd ? (def?.h ?? 1) : (def?.w ?? 1);
  int get h => rot.isOdd ? (def?.w ?? 1) : (def?.h ?? 1);

  bool covers(int cx, int cy) => cx >= x && cx < x + w && cy >= y && cy < y + h;

  Iterable<(int, int)> get cells sync* {
    for (var j = 0; j < h; j++) {
      for (var i = 0; i < w; i++) {
        yield (x + i, y + j);
      }
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        't': tile,
        'x': x,
        'y': y,
        if (rot != 0) 'r': rot,
        's': solid,
        if (layer.isNotEmpty) 'l': layer,
      };

  factory FurnitureObj.fromJson(Map<String, dynamic> j) => FurnitureObj(
        id: '${j['id'] ?? ''}',
        tile: '${j['t'] ?? furnitureCatalog.first.id}',
        x: (j['x'] as num?)?.toInt() ?? 0,
        y: (j['y'] as num?)?.toInt() ?? 0,
        rot: ((j['r'] as num?)?.toInt() ?? 0) % 4,
        solid: j['s'] is bool ? j['s'] as bool : null,
        layer: '${j['l'] ?? ''}',
      );
}

/// "Textura" dos itens largados no chão: pilha sem imagem, desenhada como
/// uma estrela branca girando. Não ocupa a casa (dá para passar por cima).
const dropTile = 'drop';

/// Baú colocado numa casa: guarda itens (até [slots] pilhas) e moeda. O
/// mestre mexe direto; jogadores pedem operações (só em alcance corpo a
/// corpo), aplicadas pelo mestre como as do baú do viajante.
class ChestObj implements ItemContainer {
  ChestObj({
    required this.id,
    required this.tile,
    required this.x,
    required this.y,
    List<Map<String, dynamic>>? items,
    this.money = 0,
    this.rev = 0,
    this.name = '',
    this.locked = false,
  }) : items = items ?? [];

  /// Itens largados/arremessados no chão (não é um baú de verdade).
  bool get isDrop => tile == dropTile;

  /// Mestre bloqueou: jogadores olham o que há, mas não pegam.
  bool locked;

  @override
  bool get pickupLocked => locked;

  final String id;
  String tile;
  int x;
  int y;

  /// Nome dado pelo mestre (vazio = nome da textura).
  String name;

  @override
  final List<Map<String, dynamic>> items;
  @override
  int money;
  @override
  int rev;

  @override
  /// Pilha no chão: sempre cabe mais uma fileira.
  int get slots => isDrop ? max(8, (items.length ~/ 4 + 1) * 4) : objectDef(tile)?.slots ?? 16;

  @override
  String label(bool pt) => name.isNotEmpty ? name : (isDrop ? (pt ? 'Itens no chão' : 'Items on the ground') : objectDef(tile)?.name(pt) ?? tile);

  Map<String, dynamic> toJson() => {
        'id': id,
        'tile': tile,
        'x': x,
        'y': y,
        if (name.isNotEmpty) 'name': name,
        if (items.isNotEmpty) 'items': items,
        if (money != 0) 'money': money,
        if (rev != 0) 'rev': rev,
        if (locked) 'locked': true,
      };

  factory ChestObj.fromJson(Map<String, dynamic> j) => ChestObj(
        id: '${j['id']}',
        tile: '${j['tile'] ?? objectCatalog.first.id}',
        x: (j['x'] as num?)?.toInt() ?? 0,
        y: (j['y'] as num?)?.toInt() ?? 0,
        name: '${j['name'] ?? ''}',
        items: ((j['items'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList(),
        money: (j['money'] as num?)?.toInt() ?? 0,
        rev: (j['rev'] as num?)?.toInt() ?? 0,
        locked: j['locked'] == true,
      );
}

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
/// Suaviza uma linha (Chaikin): as quinas viram curvas, mantendo o primeiro
/// e o último ponto (rios sem pedaços soltos nas curvas).
List<Offset> smoothPolyline(List<Offset> pts, {int passes = 2}) {
  var cur = List<Offset>.of(pts);
  for (var k = 0; k < passes && cur.length >= 3; k++) {
    final next = <Offset>[cur.first];
    for (var i = 0; i + 1 < cur.length; i++) {
      final a = cur[i], b = cur[i + 1];
      next
        ..add(Offset.lerp(a, b, 0.25)!)
        ..add(Offset.lerp(a, b, 0.75)!);
    }
    next.add(cur.last);
    cur = next;
  }
  return cur;
}

class FloorShape {
  FloorShape({required this.id, required this.tile, required this.kind, required this.pts, this.r = 0, this.soft = false, this.layer = ''});

  /// Camada de desenho do mapa ('' = a de baixo, "Base").
  String layer;

  final String id;
  final String tile;

  /// `rect` (2 cantos), `circle` (centro + raio), `poly` (vértices),
  /// `stroke` (pincel: pontos + raio) ou `river` (rio: pontos em ordem, a
  /// correnteza segue do primeiro ao último, + meia largura).
  final String kind;
  final List<Offset> pts;
  final double r;

  /// Pincelada com borda suave (transição de terreno).
  final bool soft;

  bool get isStroke => kind == 'stroke' || kind == 'river';

  Map<String, dynamic> toJson() =>
      {'id': id, 'tile': tile, 'kind': kind, 'pts': _flat(pts), if (r > 0) 'r': _r1(r), if (soft) 'soft': true, if (layer.isNotEmpty) 'ly': layer};
  factory FloorShape.fromJson(Map<String, dynamic> j) => FloorShape(
        id: '${j['id']}',
        tile: '${j['tile'] ?? ''}',
        kind: '${j['kind'] ?? 'poly'}',
        pts: _unflat(j['pts']),
        r: (j['r'] as num?)?.toDouble() ?? 0,
        soft: j['soft'] == true,
        layer: '${j['ly'] ?? ''}',
      );

  Rect get bounds {
    if (kind == 'circle' && pts.isNotEmpty) return Rect.fromCircle(center: pts.first, radius: r);
    if (pts.isEmpty) return Rect.zero;
    var b = Rect.fromPoints(pts.first, pts.first);
    for (final p in pts) {
      b = b.expandToInclude(Rect.fromPoints(p, p));
    }
    return isStroke ? b.inflate(r) : b;
  }

  /// O ponto está dentro da forma?
  bool contains(Offset p) {
    switch (kind) {
      case 'rect':
        return pts.length >= 2 && Rect.fromPoints(pts[0], pts[1]).contains(p);
      case 'circle':
        return pts.isNotEmpty && (p - pts.first).distance <= r;
      case 'stroke' || 'river':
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

/// Líquido (água, lava, ácido...): várias partes da mesma textura unidas num
/// único objeto. Partes com `tile` vazio recortam (borracha). Desenhos que se
/// tocam viram um só corpo (um rio com afluentes, um lago com o rio...).
class LiquidBody {
  LiquidBody({required this.id, required this.tile, List<FloorShape>? parts}) : parts = parts ?? [];

  final String id;
  String tile;
  final List<FloorShape> parts;

  TileDef? get def => tileDef(tile);

  Rect get bounds {
    Rect? b;
    for (final p in parts.where((p) => p.tile.isNotEmpty)) {
      b = b == null ? p.bounds : b.expandToInclude(p.bounds);
    }
    return b ?? Rect.zero;
  }

  /// O ponto está no líquido (as partes de borracha que vêm depois recortam)?
  bool contains(Offset p) {
    var inside = false;
    for (final part in parts) {
      if (!part.bounds.contains(p) || !part.contains(p)) continue;
      inside = part.tile.isNotEmpty;
    }
    return inside;
  }

  Map<String, dynamic> toJson() => {'id': id, 'tile': tile, 'parts': parts.map((p) => p.toJson()).toList()};
  factory LiquidBody.fromJson(Map<String, dynamic> j) => LiquidBody(
        id: '${j['id']}',
        tile: '${j['tile'] ?? 'liquid/shallow_water'}',
        parts: ((j['parts'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => FloorShape.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
      );
}

/// Rampa de relevo: do centro de uma casa ao centro de outra. As casas no
/// caminho perdem as paredes de relevo e deixam subir e descer.
class Ramp {
  const Ramp(this.ax, this.ay, this.bx, this.by);
  final int ax, ay, bx, by;

  /// Casas da rampa, sempre ligadas pelos lados (sem pular na diagonal).
  List<(int, int)> get cells {
    final out = <(int, int)>[];
    var x = ax, y = ay;
    final dx = (bx - ax).abs(), dy = -(by - ay).abs();
    final sx = ax < bx ? 1 : -1, sy = ay < by ? 1 : -1;
    var err = dx + dy;
    out.add((x, y));
    while (x != bx || y != by) {
      final e2 = 2 * err;
      final stepX = e2 >= dy, stepY = e2 <= dx;
      if (stepX) {
        err += dy;
        x += sx;
      }
      if (stepY) {
        err += dx;
        // Passo diagonal vira dois passos pelos lados.
        if (stepX) out.add((x, y));
        y += sy;
      }
      out.add((x, y));
    }
    return out;
  }

  List<int> toJson() => [ax, ay, bx, by];
  static Ramp? fromJson(Object? j) {
    if (j is! List || j.length != 4) return null;
    final v = [for (final e in j) (e as num).toInt()];
    return Ramp(v[0], v[1], v[2], v[3]);
  }
}

/// Muro: linha com vértices (aberta ou fechada) ou curva (início, controle, fim).
class WallLine {
  WallLine(
      {required this.id,
      required this.tile,
      required this.pts,
      this.closed = false,
      this.curve = false,
      this.thickness = 1,
      this.blocksFly = false});

  final String id;
  String tile;
  final List<Offset> pts;
  final bool closed;
  final bool curve;

  /// Escala da espessura: 1 = 12 px (1/4 de casa).
  double thickness;

  /// Vai até o teto (cavernas, masmorras): quem voa também não passa. Sem
  /// isso, quem voa passa por cima (muros e casas da cidade).
  bool blocksFly;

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
        if (blocksFly) 'fly': true,
      };
  factory WallLine.fromJson(Map<String, dynamic> j) => WallLine(
        id: '${j['id']}',
        tile: '${j['tile'] ?? 'wall/stone_brick'}',
        pts: _unflat(j['pts']),
        closed: j['closed'] == true,
        curve: j['curve'] == true,
        thickness: (j['thickness'] as num?)?.toDouble() ?? 1,
        blocksFly: j['fly'] == true,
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

  /// Porta simples do mapa de imagem (muro marrom; aberta, pontilhado branco).
  bool get plain => tileDef(tile)?.plain ?? false;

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
  const WallSeg(this.a, this.b, this.half, {required this.sight, required this.move, this.doorId, this.fly = true});
  final Offset a, b;
  final double half;
  final bool sight;
  final bool move;

  /// Também barra quem voa.
  final bool fly;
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
        segs.add(WallSeg(p[i], p[i + 1], w.width / 2, sight: !w.seeThrough, move: true, fly: w.blocksFly));
      }
    }
    // Porta fechada barra o voo se estiver presa num muro que barra.
    final flyEnds = [for (final w in walls) if (w.blocksFly) ...w.vertices];
    bool flyDoor(DoorObj d) => flyEnds.any((v) => (v - d.a).distance < 2 || (v - d.b).distance < 2);
    for (final d in doors) {
      if (d.open) {
        openDoors.add(d);
        continue;
      }
      segs.add(WallSeg(d.a, d.b, d.width / 2, sight: true, move: true, doorId: d.id, fly: flyDoor(d)));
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
  bool passable(int k, String sizeCategory, {bool fly = false}) {
    if (solid[k] == 0) return true;
    // Voando: só os muros até o teto contam.
    if (fly && solidFly[k] == 0) return true;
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

  /// O mesmo, só com os muros que barram o voo.
  late final Uint8List solidFly = segs.every((s) => s.fly) ? solid : _computeCover(flyOnly: true);

  bool get isEmpty => segs.isEmpty;

  void _computeSolid() => solid = _computeCover();

  Uint8List _computeCover({bool flyOnly = false}) {
    final solid = Uint8List(cellCenters.length);
    if (segs.isEmpty) return solid;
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
            if (s.move && (!flyOnly || s.fly) && distToSegment(p, s.a, s.b) <= s.half) {
              covered++;
              break;
            }
          }
        }
      }
      if (covered >= n * n * 0.4) solid[k] = 1;
    }
    return solid;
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
  bool crosses(Offset p, Offset q, {required bool sight, bool fly = false}) {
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
          if (fly && !sight && !s.fly) continue;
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

/// Copa variada em volta de [base] (casas): umas só cobrem o tronco, a
/// maioria fica perto do tamanho escolhido e algumas abrem bem largas.
double randomCanopy(Random r, double base) {
  final roll = r.nextDouble();
  final f = roll < 0.2
      ? 0.4 + r.nextDouble() * 0.25
      : roll < 0.8
          ? 0.8 + r.nextDouble() * 0.45
          : 1.3 + r.nextDouble() * 0.6;
  return (base * f).clamp(treeCanopyMin, treeCanopyMax);
}
