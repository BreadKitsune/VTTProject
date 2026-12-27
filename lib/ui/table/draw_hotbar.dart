import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../table/table_map.dart';
import '../theme.dart';
import 'map_draw.dart';
import 'map_editor_panel.dart';
import 'table_controller.dart';
import 'tile_textures.dart';

/// Ícones das ferramentas de desenho (hotbar e painel do editor).
const drawToolIcons = {
  'brush': Icons.brush,
  'rect': Icons.crop_square,
  'circle': Icons.circle_outlined,
  'poly': Icons.pentagon_outlined,
  'erase': Icons.auto_fix_off,
  'line': Icons.timeline,
  'curve': Icons.gesture,
  'door': Icons.door_front_door_outlined,
  'chest': Icons.inventory_2_outlined,
  'furniture': Icons.chair_outlined,
  'tree': Icons.park_outlined,
  'treeBrush': Icons.forest_outlined,
  'select': Icons.ads_click,
  'river': Icons.water,
  'ramp': Icons.stairs_outlined,
};

/// Camada de objetos: que tipo de objeto a ferramenta atual coloca
/// ('door', 'chest' ou 'tree'). Cada tipo tem as suas texturas; objetos
/// novos (mesas, cadeiras...) entram como outro tipo, pelo prefixo do id
/// no catálogo de objetos.
String objectKindOf(TableController ctl) => switch (ctl.shapeTool) {
      'chest' => 'chest',
      'furniture' => 'furniture',
      'tree' || 'treeBrush' => 'tree',
      _ => 'door',
    };

/// Textura do objeto (baú, árvore) em miniatura.
Widget objectSwatch(String asset, double size) =>
    Image.asset(asset, width: size, height: size, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => SizedBox(width: size, height: size));

/// Nome da textura ativa do objeto (null = é porta, usa a textura comum).
String? objectTextureName(TableController ctl, bool pt) => switch (objectKindOf(ctl)) {
      'chest' => objectDef(ctl.chestTile)?.name(pt),
      'furniture' => furnitureDef(ctl.furnitureTile)?.name(pt),
      'tree' => [treeStyle(ctl.treeTop)?.name(pt), if (ctl.treeBottom != ctl.treeTop) treeStyle(ctl.treeBottom)?.name(pt)]
          .whereType<String>()
          .join(' / '),
      _ => null,
    };

/// Opções da mobília: girar a peça (90°) e se ela bloqueia a passagem.
class FurnitureOptions extends StatelessWidget {
  const FurnitureOptions({super.key, required this.ctl});
  final TableController ctl;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      OutlinedButton.icon(
        key: const ValueKey('furn-rotate'),
        icon: const Icon(Icons.rotate_90_degrees_cw_outlined, size: 16),
        label: Text('${s.t('editor.furnitureRotate')} (${ctl.furnitureRot * 90}°)'),
        onPressed: () {
          ctl.furnitureRot = (ctl.furnitureRot + 1) % 4;
          ctl.touch();
        },
      ),
      FilterChip(
        key: const ValueKey('furn-solid'),
        label: Text(s.t('editor.furnitureSolid')),
        tooltip: s.t('editor.furnitureSolidHint'),
        selected: ctl.furnitureSolid,
        onSelected: (v) {
          ctl.furnitureSolid = v;
          ctl.touch();
        },
      ),
    ]);
  }
}

/// Peças de mobília por estilo (medieval, sci-fi), com miniatura.
Widget furnitureGrid(TableController ctl, bool pt, Widget Function(FurnitureDef f, bool on) tile) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final st in furnitureStyles) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(st == 'scifi' ? 'Sci-fi' : 'Medieval', style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          ),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final f in furnitureCatalog)
              if (f.style == st) tile(f, ctl.shapeTool == 'furniture' && ctl.furnitureTile == f.id),
          ]),
        ],
      ],
    );

/// Textura da camada atual do editor.
String selectedTileOf(TableController ctl) => switch (ctl.layer) {
      EditLayer.floor => ctl.floorTile,
      EditLayer.liquid => ctl.liquidTile,
      EditLayer.relief => ctl.reliefTile,
      EditLayer.wall => ctl.wallTile,
      EditLayer.object => ctl.doorTile,
    };

TileLayer tileLayerOf(EditLayer l) => switch (l) {
      EditLayer.floor => TileLayer.floor,
      EditLayer.liquid => TileLayer.liquid,
      EditLayer.relief => TileLayer.relief,
      EditLayer.wall => TileLayer.wall,
      EditLayer.object => TileLayer.door,
    };

/// Escolhe a textura [id] na camada [layer] e já deixa uma ferramenta de
/// desenho que pinta com ela.
void selectTile(TableController ctl, EditLayer layer, String id) {
  ctl.layer = layer;
  switch (layer) {
    case EditLayer.floor:
      ctl.floorTile = id;
      if (!['brush', 'line', 'rect', 'circle', 'poly'].contains(ctl.shapeTool)) ctl.shapeTool = 'brush';
    case EditLayer.liquid:
      ctl.liquidTile = id;
      if (!layerTools[layer]!.contains(ctl.shapeTool) || ctl.shapeTool == 'erase') ctl.shapeTool = 'brush';
    case EditLayer.relief:
      ctl.reliefTile = id;
      if (ctl.shapeTool == 'erase') ctl.shapeTool = 'brush';
    case EditLayer.wall:
      ctl.wallTile = id;
      if (!layerTools[layer]!.contains(ctl.shapeTool) || ctl.shapeTool == 'erase') ctl.shapeTool = 'line';
    case EditLayer.object:
      ctl.doorTile = id;
      ctl.shapeTool = 'door';
  }
  ctl.setTool(TableTool.draw);
}

/// Mapa virou imagem: as ferramentas passam para zonas e muros invisíveis.
void enterImageMode(TableController ctl) {
  ctl.reliefLevel = null;
  if (!(tileDef(ctl.floorTile)?.hidden ?? false)) ctl.floorTile = 'floor/zone_difficult';
  if (!(tileDef(ctl.wallTile)?.hidden ?? false)) ctl.wallTile = 'wall/invisible';
  if (!(tileDef(ctl.doorTile)?.plain ?? false)) ctl.doorTile = 'door/plain';
  if (ctl.layer == EditLayer.liquid || ctl.layer == EditLayer.relief) {
    ctl.layer = EditLayer.floor;
    ctl.shapeTool = 'brush';
  }
}

/// Nível de relevo que o chão leva (null = mantém o relevo).
void setReliefLevel(TableController ctl, int? lv) {
  ctl.reliefLevel = lv;
  ctl.layer = EditLayer.relief;
  if (ctl.shapeTool == 'erase' || ctl.shapeTool == 'ramp' || !layerTools[EditLayer.relief]!.contains(ctl.shapeTool)) {
    ctl.shapeTool = 'brush';
  }
  ctl.setTool(TableTool.draw);
}

/// "Chão · Pincel · Grama": camada, ferramenta e textura ativas.
String activeToolLabel(AppStrings s, TableController ctl) {
  if (ctl.tool == TableTool.move) return s.t('editor.tool.view');
  if (ctl.tool != TableTool.draw) return s.t('editor.tool.cells');
  final pt = s.language == AppLanguage.pt;
  final layer = ctl.map.imageMode && ctl.layer == EditLayer.floor ? s.t('editor.layer.zones') : s.t('editor.layer.${ctl.layer.name}');
  final tex = (ctl.layer == EditLayer.object ? objectTextureName(ctl, pt) : null) ?? tileDef(selectedTileOf(ctl))?.name(pt);
  final relief = ctl.layer == EditLayer.relief && ctl.shapeTool != 'ramp' && ctl.shapeTool != 'erase'
      ? ' (${reliefLabel(s, ctl.reliefLevel)}${ctl.reliefLevel == TableMap.bridgeBrush && ctl.bridgeHeight != null ? ' ${ctl.bridgeHeight}' : ''})'
      : '';
  return [layer, '${s.t('editor.tool.${ctl.shapeTool}')}$relief', if (tex != null && ctl.shapeTool != 'erase') tex].join(' · ');
}

String reliefLabel(AppStrings s, int? lv) => lv == null
    ? s.t('editor.reliefKeep')
    : lv == TableMap.abyssLevel
        ? s.t('editor.relief.abyss')
        : lv == TableMap.bridgeBrush
            ? s.t('editor.relief.bridge')
            : (lv > 0 ? '+$lv' : '$lv');

/// Zonas e muros invisíveis (regras por cima de um mapa importado).
const _zones = [
  (EditLayer.floor, 'floor/zone_difficult'),
  (EditLayer.floor, 'floor/zone_blocked'),
  (EditLayer.floor, 'floor/zone_clear'),
  (EditLayer.wall, 'wall/invisible'),
  (EditLayer.wall, 'wall/invisible_glass'),
];

/// Tópicos da hotbar que abrem um painel por cima dela (o antigo painel
/// lateral do editor, dividido por assunto).
const _topics = [
  ('layers', Icons.layers_outlined),
  ('map', Icons.map_outlined),
  ('options', Icons.tune),
  ('generate', Icons.auto_awesome),
  ('terrain', Icons.grid_on),
  ('ambient', Icons.wb_twilight),
];

/// Hotbar de desenho do mestre (no estilo de um app de desenho): é o editor
/// de mapas inteiro. Tópicos (mapa e imagem, opções, gerar, casas, ambiente)
/// abrem um painel por cima; depois vêm as camadas em ícones, as ferramentas
/// da camada, a textura, o tamanho do pincel e desfazer/concluir/sair.
/// Em mapa de imagem só aparecem zonas, muros invisíveis e objetos.
class DrawHotbar extends StatefulWidget {
  const DrawHotbar({super.key, required this.ctl, required this.draw});
  final TableController ctl;
  final MapDrawSession draw;

  @override
  State<DrawHotbar> createState() => _DrawHotbarState();
}

class _DrawHotbarState extends State<DrawHotbar> {
  /// Painel aberto por cima da hotbar (tópico, ferramentas, texturas, zonas,
  /// relevo, pincel) e se está reduzido (ativo, só escondido).
  String? _panel;
  bool _min = false;
  TableController get ctl => widget.ctl;
  MapDrawSession get draw => widget.draw;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([draw, ctl]),
        builder: (context, _) => _build(context),
      );

  /// Texturas do objeto escolhido: baús, ou copa e tronco das árvores (cada
  /// parte com a sua textura).
  Widget _objectTextures(AppStrings s, bool pt, String kind, Widget Function(String, String, bool, VoidCallback, Widget) tile40) {
    if (kind == 'tree') {
      Widget part(String label, String current, String Function(TreeStyle) asset, ValueChanged<String> on, String key) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
              const SizedBox(height: 4),
              Wrap(spacing: 4, runSpacing: 4, children: [
                for (final t in treeStyles)
                  tile40('dh-$key-${t.id}', t.name(pt), current == t.id, () {
                    on(t.id);
                    ctl.touch();
                  }, objectSwatch(asset(t), 34)),
              ]),
            ],
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        part(s.t('editor.treeTop'), ctl.treeTop, (t) => t.canopyAsset, (v) => ctl.treeTop = v, 'tree-top'),
        const SizedBox(height: 8),
        part(s.t('editor.treeBottom'), ctl.treeBottom, (t) => t.trunkAsset, (v) => ctl.treeBottom = v, 'tree-bottom'),
      ]);
    }
    if (kind == 'furniture') {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        furnitureGrid(ctl, pt, (f, on) => tile40('dh-furn-${f.id}', f.name(pt), on, () => ctl.pickFurniture(f.id), objectSwatch(f.asset, 34))),
        const SizedBox(height: 8),
        FurnitureOptions(ctl: ctl),
      ]);
    }
    final items = objectCatalog.where((o) => o.id.startsWith('$kind/')).toList();
    if (items.isEmpty) return Text(s.t('editor.noTextures'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted));
    return Wrap(spacing: 4, runSpacing: 4, children: [
      for (final o in items)
        tile40('dh-obj-${o.id}', o.name(pt), ctl.chestTile == o.id, () {
          ctl.chestTile = o.id;
          ctl.setShapeTool(kind);
        }, objectSwatch(o.asset, 34)),
    ]);
  }

  /// Mapa de imagem com uma textura normal escolhida: troca (depois do quadro).
  void _guardImageMode() {
    final bad = !(tileDef(ctl.floorTile)?.hidden ?? false) ||
        !(tileDef(ctl.wallTile)?.hidden ?? false) ||
        !(tileDef(ctl.doorTile)?.plain ?? false) ||
        ctl.reliefLevel != null ||
        ctl.layer == EditLayer.liquid ||
        ctl.layer == EditLayer.relief;
    if (!bad) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ctl.map.imageMode) return;
      enterImageMode(ctl);
      ctl.touch();
    });
  }

  Widget _build(BuildContext context) {
    final s = context.strings;
    final pt = s.language == AppLanguage.pt;
    final imageMode = ctl.map.imageMode;
    if (imageMode) _guardImageMode();
    final layer = ctl.layer;
    final tile = selectedTileOf(ctl);
    final zone = !imageMode && (tileDef(tile)?.hidden ?? false);
    final multi = ['poly', 'line', 'river'].contains(ctl.shapeTool);
    final area = layer == EditLayer.floor || layer == EditLayer.liquid;

    Widget sep() => Container(width: 1, height: 30, margin: const EdgeInsets.symmetric(horizontal: 6), color: HubColors.panelLight);

    Widget layerBtn(EditLayer l, Widget icon) => _HotButton(
          key: ValueKey('dh-layer-${l.name}'),
          tooltip: s.t('editor.layer.${l.name}'),
          selected: layer == l && !zone && ctl.tool == TableTool.draw,
          onTap: () {
            // Relevo começa em +1 (sem nível, o pincel não faria nada).
            if (l == EditLayer.relief) ctl.reliefLevel ??= 1;
            ctl.setLayer(l);
          },
          child: icon,
        );

    // Escuridão mágica aparece nos dois modos (é efeito, não textura).
    final textures = tilesOf(tileLayerOf(layer)).where((t) => t.id == magicDarkTile || (imageMode ? t.forImage : !t.forImage)).toList();
    // Objetos: baús e árvores têm texturas próprias (portas usam as comuns).
    final objKind = layer == EditLayer.object ? objectKindOf(ctl) : 'door';
    final size = MediaQuery.sizeOf(context);
    final panel = _panel != null && imageMode && (_panel == 'generate' || _panel == 'terrain') ? null : _panel;
    final view = ctl.tool == TableTool.move;

    // Botão que abre um painel por cima da hotbar. Painel aberto: tocar de
    // novo reduz (fica ativo, só escondido); reduzido: tocar mostra de novo.
    void togglePanel(String id) => setState(() {
          if (_panel == id) {
            _min = !_min;
          } else {
            _panel = id;
            _min = false;
          }
        });
    bool panelOn(String id) => panel == id;

    Widget tile40(String key, String tip, bool on, VoidCallback tap, Widget child) => Tooltip(
          message: tip,
          child: InkWell(
            key: ValueKey(key),
            borderRadius: BorderRadius.circular(8),
            onTap: tap,
            child: Container(
              width: 40,
              height: 40,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: on ? HubColors.gold.withValues(alpha: 0.25) : null,
                border: Border.all(color: on ? HubColors.gold : HubColors.panelLight, width: on ? 2 : 1),
              ),
              child: Center(child: child),
            ),
          ),
        );

    Widget panelBody(String id) => switch (id) {
          'layers' => _LayersPanel(ctl: ctl),
          'tools' => Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(spacing: 4, runSpacing: 4, children: [
                for (final t in layerTools[layer]!)
                  tile40('dh-tool-$t', s.t('editor.tool.$t'), ctl.tool == TableTool.draw && ctl.shapeTool == t, () => ctl.setShapeTool(t),
                      Icon(drawToolIcons[t], size: 20)),
              ]),
            ),
          'textures' => Padding(
              padding: const EdgeInsets.all(8),
              child: objKind != 'door'
                  ? _objectTextures(s, pt, objKind, tile40)
                  : textures.isEmpty
                  ? Text(s.t('editor.noTextures'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted))
                  : Wrap(spacing: 4, runSpacing: 4, children: [
                      for (final t in textures)
                        tile40('dh-tex-${t.id}', t.name(pt), tile == t.id, () => selectTile(ctl, layer, t.id),
                            TileSwatch(t.id, size: 34, tint: ctl.map.tints[t.id])),
                    ]),
            ),
          'zones' => Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (l, id) in _zones)
                ListTile(
                  dense: true,
                  selected: selectedTileOf(ctl) == id && ctl.layer == l,
                  leading: TileSwatch(id, size: 26),
                  title: Text(tileDef(id)!.name(pt), overflow: TextOverflow.ellipsis),
                  onTap: () => selectTile(ctl, l, id),
                ),
            ]),
          'relief' => Padding(padding: const EdgeInsets.all(8), child: _reliefBody(s)),
          'size' => Padding(
              padding: const EdgeInsets.all(8),
              child: area
                  ? Slider(
                      value: ctl.brush,
                      min: 8,
                      max: 96,
                      divisions: 11,
                      label: (ctl.brush / TableMap.cell * 2).toStringAsFixed(1),
                      onChanged: (v) {
                        ctl.brush = v;
                        ctl.touch();
                      },
                    )
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      Slider(
                        value: ctl.wallThickness,
                        min: 0.5,
                        max: 3,
                        divisions: 10,
                        label: ctl.wallThickness.toStringAsFixed(2),
                        onChanged: (v) {
                          ctl.wallThickness = v;
                          ctl.touch();
                        },
                      ),
                      if (ctl.layer == EditLayer.wall)
                        Tooltip(
                          message: s.t('editor.wallFlyHint'),
                          child: FilterChip(
                            key: const ValueKey('hb-wall-blocks-fly'),
                            avatar: const Icon(Icons.flight, size: 16),
                            label: Text(s.t('editor.wallFly')),
                            selected: ctl.wallBlocksFly,
                            onSelected: (v) {
                              ctl.wallBlocksFly = v;
                              ctl.touch();
                            },
                          ),
                        ),
                    ]),
            ),
          _ => MapEditorPanel(key: ValueKey('panel-$id'), controller: ctl, section: id),
        };

    String panelTitle(String id) => switch (id) {
          'tools' => s.t('editor.tools'),
          'textures' => s.t('editor.textures'),
          'zones' => s.t('editor.zones'),
          'relief' => s.t('editor.reliefLevel'),
          'size' => s.t(area ? 'editor.brush' : 'editor.thickness'),
          _ => s.t('editor.topic.$id'),
        };

    return Material(
      color: HubColors.panel.withValues(alpha: 0.95),
      elevation: 6,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (panel != null && !_min)
            Container(
              key: ValueKey('dh-panel-$panel'),
              constraints: BoxConstraints(maxWidth: 460, maxHeight: size.height * 0.5),
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: HubColors.panelLight.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // X (esquerda): fecha e volta a só visualizar o mapa.
                  // Traço (direita): reduz para a hotbar, a ferramenta segue ativa.
                  Row(children: [
                    IconButton(
                      key: const ValueKey('dh-panel-close'),
                      tooltip: s.t('editor.panelClose'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 18, color: HubColors.ember),
                      onPressed: () {
                        setState(() => _panel = null);
                        ctl.setTool(TableTool.move);
                      },
                    ),
                    Expanded(
                      child: Text(panelTitle(panel),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: HubColors.gold)),
                    ),
                    IconButton(
                      key: const ValueKey('dh-panel-min'),
                      tooltip: s.t('editor.panelMin'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.minimize, size: 18),
                      onPressed: () => setState(() => _min = true),
                    ),
                  ]),
                  Flexible(child: SingleChildScrollView(child: panelBody(panel))),
                ]),
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              // ---------- Só olhar: arrasta e aproxima o mapa sem pintar nada.
              _HotButton(
                key: const ValueKey('dh-view'),
                tooltip: s.t('editor.view'),
                selected: view,
                onTap: () => ctl.setTool(TableTool.move),
                child: const Icon(Icons.pan_tool_outlined),
              ),
              sep(),
              // ---------- Tópicos (painel por cima)
              for (final (id, icon) in _topics)
                if (!imageMode || (id != 'generate' && id != 'terrain'))
                  _HotButton(
                    key: ValueKey('dh-topic-$id'),
                    tooltip: s.t('editor.topic.$id'),
                    selected: panelOn(id),
                    reduced: panelOn(id) && _min,
                    onTap: () => togglePanel(id),
                    child: Icon(icon),
                  ),
              sep(),
              // ---------- Camadas
              if (imageMode)
                _HotButton(
                  key: const ValueKey('dh-layer-floor'),
                  tooltip: s.t('editor.layer.zones'),
                  selected: layer == EditLayer.floor && !view,
                  onTap: () => selectTile(ctl, EditLayer.floor, ctl.floorTile),
                  child: const Icon(Icons.visibility_off_outlined),
                )
              else ...[
                layerBtn(EditLayer.floor, const Icon(Icons.view_in_ar)),
                layerBtn(EditLayer.liquid, const Icon(Icons.water_drop_outlined)),
                layerBtn(EditLayer.relief, const Icon(Icons.terrain)),
              ],
              layerBtn(EditLayer.wall, const _BrickIcon()),
              layerBtn(EditLayer.object, const Icon(Icons.door_front_door_outlined)),
              if (!imageMode)
                _HotButton(
                  key: const ValueKey('dh-zones'),
                  tooltip: s.t('editor.zones'),
                  selected: (zone && !view) || panelOn('zones'),
                  reduced: panelOn('zones') && _min,
                  onTap: () => togglePanel('zones'),
                  child: const Icon(Icons.visibility_off_outlined),
                ),
              sep(),
              // ---------- Ferramenta da camada
              _HotButton(
                key: const ValueKey('dh-tool'),
                tooltip: s.t('editor.tools'),
                selected: panelOn('tools'),
                reduced: panelOn('tools') && _min,
                onTap: () => togglePanel('tools'),
                child: Icon(drawToolIcons[ctl.shapeTool] ?? Icons.edit),
              ),
              // ---------- Textura (pop-up próprio)
              Tooltip(
                message: s.t('editor.textures'),
                child: InkWell(
                  key: const ValueKey('dh-texture'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => togglePanel('textures'),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: panelOn('textures') ? HubColors.gold : HubColors.panelLight, width: 2),
                      ),
                      child: objKind == 'chest' || objKind == 'furniture'
                          ? objectSwatch((objKind == 'chest' ? objectDef(ctl.chestTile)?.asset : furnitureDef(ctl.furnitureTile)?.asset) ?? '', 32)
                          : objKind == 'tree'
                              ? objectSwatch(treeStyle(ctl.treeTop)?.canopyAsset ?? '', 32)
                              : textures.isEmpty
                                  ? const SizedBox(width: 32, height: 32)
                                  : TileSwatch(tile, size: 32, tint: ctl.map.tints[tile]),
                    ),
                  ),
                ),
              ),
              // ---------- Relevo do chão
              if (layer == EditLayer.relief && ctl.shapeTool != 'ramp' && !imageMode)
                _HotButton(
                  key: const ValueKey('dh-relief'),
                  tooltip: s.t('editor.reliefLevel'),
                  selected: ctl.reliefLevel != null || panelOn('relief'),
                  reduced: panelOn('relief') && _min,
                  onTap: () => togglePanel('relief'),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.terrain, size: 20),
                    const SizedBox(width: 2),
                    Text(ctl.reliefLevel == null ? '—' : reliefLabel(s, ctl.reliefLevel),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                  ]),
                ),
              // ---------- Tamanho do pincel / espessura do muro
              if (area || layer == EditLayer.wall)
                _HotButton(
                  key: const ValueKey('dh-size'),
                  tooltip: s.t(area ? 'editor.brush' : 'editor.thickness'),
                  selected: panelOn('size'),
                  reduced: panelOn('size') && _min,
                  onTap: () => togglePanel('size'),
                  child: Icon(Icons.line_weight, size: 18 + (area ? ctl.brush / 96 : ctl.wallThickness / 3) * 8),
                ),
              _HotButton(
                key: const ValueKey('dh-snap'),
                tooltip: s.t('editor.snap'),
                selected: ctl.snap,
                onTap: () {
                  ctl.snap = !ctl.snap;
                  ctl.touch();
                },
                child: const Icon(Icons.grid_4x4),
              ),
              sep(),
              // ---------- Desfazer / concluir / sair
              _HotButton(
                key: const ValueKey('dh-undo'),
                tooltip: s.t('editor.undo'),
                onTap: ctl.canUndo ? ctl.undo : null,
                child: const Icon(Icons.undo),
              ),
              if (multi && draw.busy)
                _HotButton(
                  key: const ValueKey('dh-finish'),
                  tooltip: s.t('editor.finish'),
                  onTap: draw.finish,
                  child: const Icon(Icons.check, color: HubColors.gold),
                ),
              if (draw.busy)
                _HotButton(
                  key: const ValueKey('dh-cancel'),
                  tooltip: s.t('common.cancel'),
                  onTap: draw.cancel,
                  child: const Icon(Icons.backspace_outlined),
                ),
              _HotButton(
                key: const ValueKey('dh-close'),
                tooltip: s.t('editor.closeDraw'),
                onTap: ctl.onExitEditor ?? () => ctl.setTool(TableTool.move),
                child: const Icon(Icons.close, color: HubColors.ember),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  /// Nível do relevo (e altura da ponte) no painel da hotbar.
  Widget _reliefBody(AppStrings s) {
    final lv = ctl.reliefLevel;
    final numeric = lv != null && lv >= TableMap.minLevel && lv <= TableMap.maxLevel;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final v in const <int?>[TableMap.abyssLevel, TableMap.bridgeBrush, -3, -2, -1, 0, 1, 2, 3])
          ChoiceChip(
            label: Text(reliefLabel(s, v)),
            selected: lv == v,
            onSelected: (_) => setReliefLevel(ctl, v),
          ),
      ]),
      if (lv == TableMap.bridgeBrush) ...[
        const SizedBox(height: 6),
        // Altura da ponte: só quem está nela ou acima a vê.
        Text(
          ctl.bridgeHeight == null ? s.t('editor.bridgeAuto') : s.t('editor.bridgeHeight', {'n': '${ctl.bridgeHeight}'}),
          style: const TextStyle(fontSize: 12),
        ),
        Row(children: [
          Checkbox(
            key: const ValueKey('dh-bridge-auto'),
            value: ctl.bridgeHeight == null,
            onChanged: (v) {
              ctl.bridgeHeight = v == true ? null : 1;
              ctl.touch();
            },
          ),
          Text(s.t('editor.bridgeAutoShort'), style: const TextStyle(fontSize: 12)),
          Expanded(
            child: Slider(
              key: const ValueKey('dh-bridge-height'),
              min: TableMap.minLevel.toDouble(),
              max: TableMap.maxLevel.toDouble(),
              divisions: TableMap.maxLevel - TableMap.minLevel,
              value: (ctl.bridgeHeight ?? 0).toDouble(),
              label: '${ctl.bridgeHeight ?? 0}',
              onChanged: (x) {
                ctl.bridgeHeight = x.round();
                ctl.touch();
              },
            ),
          ),
        ]),
      ] else
        Slider(
          min: TableMap.minLevel.toDouble(),
          max: TableMap.maxLevel.toDouble(),
          divisions: TableMap.maxLevel - TableMap.minLevel,
          value: (numeric ? lv : 0).toDouble(),
          label: reliefLabel(s, numeric ? lv : 0),
          onChanged: (x) => setReliefLevel(ctl, x.round()),
        ),
    ]);
  }
}

/// Ferramenta ativa do desenho, no canto superior direito da mesa (o relógio
/// de turnos some enquanto o mestre desenha).
class ActiveToolBadge extends StatelessWidget {
  const ActiveToolBadge({super.key, required this.ctl});
  final TableController ctl;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ctl,
        builder: (context, _) {
          final s = context.strings;
          final icon = switch (ctl.tool) {
            TableTool.draw => drawToolIcons[ctl.shapeTool] ?? Icons.edit,
            TableTool.move => Icons.pan_tool_outlined,
            _ => Icons.grid_on,
          };
          return Tooltip(
            message: s.t(switch (ctl.tool) {
              TableTool.draw => 'editor.hint.${ctl.shapeTool}',
              TableTool.move => 'editor.hint.view',
              _ => 'editor.hint.cells',
            }),
            child: Material(
              key: const ValueKey('dh-active'),
              color: HubColors.panel.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 16, color: HubColors.gold),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Text(
                      activeToolLabel(s, ctl),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: HubColors.gold),
                    ),
                  ),
                ]),
              ),
            ),
          );
        },
      );
}

/// Camadas de desenho do mapa: a ativa recebe o chão novo; olho esconde;
/// setas mudam a ordem; lápis renomeia; lixeira apaga a camada e o chão dela.
class _LayersPanel extends StatelessWidget {
  const _LayersPanel({required this.ctl});
  final TableController ctl;

  void _changed() {
    ctl.map.layersChanged();
    ctl.save();
  }

  Future<String?> _askName(BuildContext context, String title, String initial) {
    final field = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: field, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.strings.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, field.text), child: Text(context.strings.t('common.save'))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final m = ctl.map;
    final layers = m.drawLayers;
    Widget row(String id, String name, int index) {
      final active = ctl.drawLayer == id || (id.isEmpty && !layers.any((l) => l.id == ctl.drawLayer));
      final visible = m.layerVisible(id);
      final count = m.floors.where((f) => f.layer == id).length;
      return Material(
        color: active ? HubColors.gold.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: ValueKey('layer-row-${id.isEmpty ? 'base' : id}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            ctl.drawLayer = id;
            ctl.touch();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Row(children: [
              Icon(active ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 18, color: HubColors.gold),
              const SizedBox(width: 6),
              Expanded(
                child: Text('$name · $count', overflow: TextOverflow.ellipsis, style: TextStyle(color: visible ? null : HubColors.textMuted)),
              ),
              IconButton(
                key: ValueKey('layer-eye-${id.isEmpty ? 'base' : id}'),
                visualDensity: VisualDensity.compact,
                tooltip: s.t('layers.toggle'),
                icon: Icon(visible ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                onPressed: id.isEmpty
                    ? null
                    : () {
                        final l = layers[index];
                        l.visible = !l.visible;
                        _changed();
                      },
              ),
              if (id.isNotEmpty) ...[
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: s.t('layers.rename'),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () async {
                    final v = await _askName(context, s.t('layers.rename'), name);
                    if (v == null || v.trim().isEmpty) return;
                    layers[index].name = v.trim();
                    _changed();
                  },
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: s.t('layers.up'),
                  icon: const Icon(Icons.arrow_upward, size: 18),
                  onPressed: index < layers.length - 1
                      ? () {
                          ctl.pushUndo();
                          layers.insert(index + 1, layers.removeAt(index));
                          _changed();
                        }
                      : null,
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: s.t('layers.down'),
                  icon: const Icon(Icons.arrow_downward, size: 18),
                  onPressed: index > 0
                      ? () {
                          ctl.pushUndo();
                          layers.insert(index - 1, layers.removeAt(index));
                          _changed();
                        }
                      : null,
                ),
                IconButton(
                  key: ValueKey('layer-del-$id'),
                  visualDensity: VisualDensity.compact,
                  tooltip: s.t('layers.delete'),
                  icon: const Icon(Icons.delete_outline, size: 18, color: HubColors.ember),
                  onPressed: () {
                    ctl.pushUndo();
                    layers.removeAt(index);
                    m.floors.removeWhere((f) => f.layer == id);
                    if (ctl.drawLayer == id) ctl.drawLayer = '';
                    _changed();
                  },
                ),
              ],
            ]),
          ),
        ),
      );
    }

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(10),
      children: [
        Row(children: [
          Expanded(child: Text(s.t('layers.title'), style: const TextStyle(fontWeight: FontWeight.w700))),
          TextButton.icon(
            key: const ValueKey('layer-add'),
            icon: const Icon(Icons.add, size: 18),
            label: Text(s.t('layers.add')),
            onPressed: () {
              ctl.pushUndo();
              final l = DrawLayer(id: TableMap.newId(), name: s.t('layers.default', {'n': '${layers.length + 1}'}));
              layers.add(l);
              ctl.drawLayer = l.id;
              _changed();
            },
          ),
        ]),
        Text(s.t('layers.hint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        const SizedBox(height: 6),
        // De cima para baixo, como num app de desenho.
        for (var i = layers.length - 1; i >= 0; i--) row(layers[i].id, layers[i].name, i),
        row('', s.t('layers.base'), -1),
      ],
    );
  }
}

class _HotButton extends StatelessWidget {
  const _HotButton({super.key, required this.tooltip, required this.child, this.selected = false, this.reduced = false, this.onTap});
  final String? tooltip;

  /// Painel deste botão reduzido: pontinho dourado no canto.
  final bool reduced;
  final Widget child;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      decoration: BoxDecoration(
        color: selected ? HubColors.gold.withValues(alpha: 0.22) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: selected ? HubColors.gold : Colors.transparent, width: 1.5),
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: selected ? HubColors.gold : (onTap == null && tooltip != null ? HubColors.textMuted : null), size: 22),
        child: Center(widthFactor: 1, child: child),
      ),
    );
    final marked = !reduced
        ? box
        : Stack(clipBehavior: Clip.none, children: [
            box,
            const Positioned(right: 4, top: 2, child: Icon(Icons.circle, size: 7, color: HubColors.gold)),
          ]);
    final tappable = onTap == null && tooltip == null
        ? marked
        : InkWell(borderRadius: BorderRadius.circular(10), onTap: onTap, child: marked);
    return tooltip == null ? tappable : Tooltip(message: tooltip!, child: tappable);
  }
}

/// Ícone de muro de tijolos (camada "Muros").
class _BrickIcon extends StatelessWidget {
  const _BrickIcon();

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color ?? Colors.white;
    final size = IconTheme.of(context).size ?? 24;
    return CustomPaint(size: Size.square(size), painter: _BrickPainter(color));
  }
}

class _BrickPainter extends CustomPainter {
  _BrickPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width / 12;
    final w = size.width, h = size.height;
    final top = h * 0.18, rowH = h * 0.64 / 3;
    canvas.drawRect(Rect.fromLTWH(w * 0.08, top, w * 0.84, rowH * 3), p);
    for (var r = 1; r < 3; r++) {
      canvas.drawLine(Offset(w * 0.08, top + rowH * r), Offset(w * 0.92, top + rowH * r), p);
    }
    for (var r = 0; r < 3; r++) {
      final xs = r.isEven ? [0.5] : [0.3, 0.7];
      for (final x in xs) {
        canvas.drawLine(Offset(w * x, top + rowH * r), Offset(w * x, top + rowH * (r + 1)), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BrickPainter old) => old.color != color;
}
