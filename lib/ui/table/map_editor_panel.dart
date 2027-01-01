import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/image_store.dart';

import '../../core/l10n.dart';
import '../../table/map_generator.dart';
import '../../table/table_map.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'draw_hotbar.dart';
import 'grid_pick.dart' show FreeScaleFields, askFreeScale, askGridCenter, askGridMode, initialGridPick, setFreeScale;
import 'table_controller.dart';
import 'table_view.dart' show ambientIcon;
import 'tile_textures.dart';
import '../widgets/color_wheel.dart';

/// Editor de mapas do mestre (ícone de paleta): camadas de chão, muros e
/// objetos com texturas, gerador aleatório, terreno especial em casas,
/// iluminação e névoa. A escolha do mapa fica no navegador de mapas.
class MapEditorPanel extends StatefulWidget {
  const MapEditorPanel({super.key, required this.controller, this.section = 'map'});

  final TableController controller;

  /// Tópico da hotbar de desenho mostrado: `map` (mapa, grade, imagem),
  /// `options` (ferramenta e texturas), `generate`, `terrain` (casas) ou
  /// `ambient` (luz, névoa e clima).
  final String section;

  /// Rótulo de uma tag de tile (com "Luz X" para luz:X).
  static String tagLabel(AppStrings s, String tag) {
    final m = RegExp(r'^(?:light|luz):(\d+)$').firstMatch(tag);
    return m != null ? s.t('editor.tileLightShort', {'n': m[1]!}) : s.t('tile.tag.$tag');
  }

  static const tagColors = {
    'opaque': Color(0xFF7FB8D8),
    'common': Color(0xFF6FA86A),
    'difficult': Color(0xFFD9A441),
    'solid': Color(0xFF9E9E9E),
    'impassable': Color(0xFFE5533D),
  };

  /// Configurações do mapa / mapa novo (usado também pelo navegador de mapas).
  Future<void> mapSettings(BuildContext context, {bool create = false}) =>
      _MapEditorPanelState.mapSettingsFor(controller, context, create: create);

  @override
  State<MapEditorPanel> createState() => _MapEditorPanelState();
}

/// Ferramentas da camada de objetos que não são portas.
const _noDoorTools = {'chest', 'furniture', 'tree', 'treeBrush'};

class _MapEditorPanelState extends State<MapEditorPanel> {
  TableController get controller => widget.controller;

  /// Árvores: textura da copa e do tronco (podem ser de estilos diferentes),
  /// tamanho da copa, tronco sólido, variação e o pincel.
  List<Widget> _treeSection(BuildContext context, AppStrings s, bool pt, bool drawing) {
    final ctl = controller;
    Widget pick(String label, String current, String Function(TreeStyle) asset, ValueChanged<String> on, String keyPrefix) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final t in treeStyles)
                Tooltip(
                  message: t.name(pt),
                  child: InkWell(
                    key: ValueKey('$keyPrefix-${t.id}'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      on(t.id);
                      if (ctl.shapeTool != 'tree' && ctl.shapeTool != 'treeBrush') ctl.setShapeTool('tree');
                      ctl.touch();
                    },
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: current == t.id ? HubColors.gold : Colors.transparent, width: 2),
                      ),
                      child: Image.asset(asset(t), width: 40, height: 40, filterQuality: FilterQuality.medium),
                    ),
                  ),
                ),
            ]),
          ],
        );
    final treeTool = ctl.shapeTool == 'tree' || ctl.shapeTool == 'treeBrush';
    return [
      SectionTitle(s.t('editor.trees')),
      Wrap(spacing: 6, children: [
        for (final tl in const ['tree', 'treeBrush'])
          ChoiceChip(
            key: ValueKey('editor-$tl'),
            avatar: Icon(tl == 'tree' ? Icons.park_outlined : Icons.forest_outlined, size: 16),
            label: Text(s.t('editor.tool.$tl')),
            selected: drawing && ctl.shapeTool == tl,
            onSelected: (_) => ctl.setShapeTool(tl),
          ),
      ]),
      const SizedBox(height: 6),
      pick(s.t('editor.treeTop'), ctl.treeTop, (t) => t.canopyAsset, (v) => ctl.treeTop = v, 'tree-top'),
      const SizedBox(height: 6),
      pick(s.t('editor.treeBottom'), ctl.treeBottom, (t) => t.trunkAsset, (v) => ctl.treeBottom = v, 'tree-bottom'),
      Row(children: [
        Text(s.t('editor.treeCanopy')),
        Expanded(
          child: Slider(
            value: ctl.treeCanopy,
            min: treeCanopyMin,
            max: treeCanopyMax,
            divisions: 12,
            label: ctl.treeCanopy.toStringAsFixed(1),
            onChanged: (v) {
              ctl.treeCanopy = v;
              ctl.touch();
            },
          ),
        ),
      ]),
      SwitchListTile(
        key: const ValueKey('tree-solid'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(s.t('editor.treeSolid')),
        subtitle: Text(s.t('editor.treeSolidHint'), style: const TextStyle(fontSize: 11)),
        value: ctl.treeSolid,
        onChanged: (v) {
          ctl.treeSolid = v;
          ctl.touch();
        },
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(s.t('editor.treeVary')),
        value: ctl.treeVary,
        onChanged: (v) {
          ctl.treeVary = v;
          ctl.touch();
        },
      ),
      if (treeTool && ctl.shapeTool == 'treeBrush') ...[
        Row(children: [
          Text(s.t('editor.brush')),
          Expanded(
            child: Slider(
              value: ctl.brush.clamp(32, 320),
              min: 32,
              max: 320,
              divisions: 18,
              label: (ctl.brush / TableMap.cell * 2).toStringAsFixed(1),
              onChanged: (v) {
                ctl.brush = v;
                ctl.touch();
              },
            ),
          ),
        ]),
        Row(children: [
          Text(s.t('editor.treeDensity')),
          Expanded(
            child: Slider(
              value: ctl.treeDensity,
              min: 0.03,
              max: 0.4,
              divisions: 37,
              label: '${(ctl.treeDensity * 100).round()}%',
              onChanged: (v) {
                ctl.treeDensity = v;
                ctl.touch();
              },
            ),
          ),
        ]),
      ],
      Text(s.t('editor.treesHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
    ];
  }

  /// Filtro de texturas pela tag de geração (null = todas).
  String? _genFilter;
  bool _showGridTiles = true;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final s = context.strings;
    final ctl = controller;
    final m = ctl.map;
    final pt = s.language == AppLanguage.pt;
    final drawing = ctl.tool == TableTool.draw;
    final sec = widget.section;
    final imageMode = m.background != null;
    void setRelief(int? lv) => setReliefLevel(ctl, lv);

    Widget tool(TableTool t, IconData icon, String key) => Tooltip(
          message: s.t(key),
          child: ChoiceChip(
            avatar: Icon(icon, size: 18),
            label: Text(s.t('$key.short')),
            selected: ctl.tool == t,
            onSelected: (_) => ctl.setTool(t),
          ),
        );

    final layer = ctl.layer;
    final tileLayer = switch (layer) {
      EditLayer.floor => TileLayer.floor,
      EditLayer.liquid => TileLayer.liquid,
      EditLayer.relief => TileLayer.relief,
      EditLayer.wall => TileLayer.wall,
      EditLayer.object => TileLayer.door,
    };
    final selectedTile = switch (layer) {
      EditLayer.floor => ctl.floorTile,
      EditLayer.liquid => ctl.liquidTile,
      EditLayer.relief => ctl.reliefTile,
      EditLayer.wall => ctl.wallTile,
      EditLayer.object => ctl.doorTile,
    };
    final genLayer = tileLayer == TileLayer.floor || tileLayer == TileLayer.wall || tileLayer == TileLayer.door;
    // Mapa de imagem: só zonas e muros invisíveis (nada de tileset normal).
    final textures = tilesOf(tileLayer, gen: genLayer && !imageMode ? _genFilter : null)
        .where((t) => imageMode ? t.forImage : !t.forImage)
        .toList();
    final areaLayer = layer == EditLayer.floor || layer == EditLayer.liquid || (layer == EditLayer.relief && ctl.shapeTool == 'erase');

    return ListView(
      padding: const EdgeInsets.all(12),
      shrinkWrap: true,
      children: [
        if (sec == 'map') ...[
        Row(children: [
          const Icon(Icons.palette_outlined, color: HubColors.gold),
          const SizedBox(width: 8),
          Expanded(child: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)),
          IconButton(
              tooltip: s.t('table.mapSettings'),
              icon: const Icon(Icons.tune),
              onPressed: () => widget.mapSettings(context)),
        ]),
        Text(s.t('editor.browserHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        const SizedBox(height: 6),
        _backgroundSection(context, s, m),
        ],
        if (sec == 'options') ...[
        Text('${s.t('editor.layer.${layer.name}')} · ${s.t('editor.tool.${ctl.shapeTool}')}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        // ---------- Opções da ferramenta
        if (layer == EditLayer.relief && !imageMode && ctl.shapeTool != 'ramp') ...[
          Text(s.t('editor.reliefLevel'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final lv in const <int?>[TableMap.abyssLevel, TableMap.bridgeBrush, -3, -2, -1, 0, 1, 2, 3])
              ChoiceChip(
                label: Text(lv == null
                    ? s.t('editor.reliefKeep')
                    : lv == TableMap.abyssLevel
                        ? s.t('editor.relief.abyss')
                        : lv == TableMap.bridgeBrush
                            ? s.t('editor.relief.bridge')
                            : (lv > 0 ? '+$lv' : '$lv')),
                selected: ctl.reliefLevel == lv,
                onSelected: (_) => setRelief(lv),
              ),
          ]),
          // Qualquer nível de -10 a +50: passo a passo ou arrastando.
          Builder(builder: (_) {
            final lv = ctl.reliefLevel;
            final numeric = lv != null && lv >= TableMap.minLevel && lv <= TableMap.maxLevel;
            final v = numeric ? lv : 0;
            return Row(children: [
              IconButton(
                key: const ValueKey('relief-minus'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove),
                onPressed: v > TableMap.minLevel ? () => setRelief(v - 1) : null,
              ),
              SizedBox(
                width: 34,
                child: Text(numeric ? (v > 0 ? '+$v' : '$v') : '—',
                    key: const ValueKey('relief-value'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              IconButton(
                key: const ValueKey('relief-plus'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add),
                onPressed: v < TableMap.maxLevel ? () => setRelief(v + 1) : null,
              ),
              Expanded(
                child: Slider(
                  min: TableMap.minLevel.toDouble(),
                  max: TableMap.maxLevel.toDouble(),
                  divisions: TableMap.maxLevel - TableMap.minLevel,
                  value: v.toDouble(),
                  label: v > 0 ? '+$v' : '$v',
                  onChanged: (x) => setRelief(x.round()),
                ),
              ),
            ]);
          }),
          Text(s.t('editor.reliefHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          const SizedBox(height: 6),
          // Textura da parede de relevo que o chão vai montar.
          Text(s.t('editor.cliffTextures'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final t in tilesOf(TileLayer.relief))
              Tooltip(
                message: '${t.name(pt)} · ${s.t(t.natural ? 'editor.cliffNatural' : 'editor.cliffStraight')}',
                child: InkWell(
                  onTap: () {
                    ctl.reliefTile = t.id;
                    ctl.touch();
                  },
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: ctl.reliefTile == t.id ? HubColors.gold : Colors.transparent, width: 2),
                    ),
                    child: TileSwatch(t.id, size: 30, tint: m.tints[t.id]),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 6),
        ],
        if (layer == EditLayer.relief)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(s.t('editor.rampHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          ),
        if (areaLayer)
          Row(children: [
            Text(s.t('editor.brush')),
            Expanded(
              child: Slider(
                value: ctl.brush,
                min: 8,
                max: 96,
                divisions: 11,
                label: (ctl.brush / TableMap.cell * 2).toStringAsFixed(1),
                onChanged: (v) {
                  ctl.brush = v;
                  ctl.touch();
                },
              ),
            ),
          ]),
        if (layer == EditLayer.floor && (ctl.shapeTool == 'brush' || ctl.shapeTool == 'line'))
          Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message: s.t('editor.softHint'),
              child: FilterChip(
                avatar: const Icon(Icons.blur_on, size: 18),
                label: Text(s.t('editor.soft')),
                selected: ctl.softBrush,
                onSelected: (v) {
                  ctl.softBrush = v;
                  ctl.touch();
                },
              ),
            ),
          ),
        if (layer == EditLayer.wall || (layer == EditLayer.object && !_noDoorTools.contains(ctl.shapeTool)))
          Row(children: [
            Text(s.t('editor.thickness')),
            Expanded(
              child: Slider(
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
            ),
          ]),
        if (layer == EditLayer.wall)
          Tooltip(
            message: s.t('editor.wallFlyHint'),
            child: SwitchListTile(
              key: const ValueKey('wall-blocks-fly'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              secondary: const Icon(Icons.flight, size: 18),
              title: Text(s.t('editor.wallFly')),
              value: ctl.wallBlocksFly,
              onChanged: (v) {
                ctl.wallBlocksFly = v;
                ctl.touch();
              },
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(s.t('editor.snap')),
          value: ctl.snap,
          onChanged: (v) {
            ctl.snap = v;
            ctl.touch();
          },
        ),
        if (layer == EditLayer.object && !_noDoorTools.contains(ctl.shapeTool)) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(s.t('door.double')),
            value: ctl.doubleDoor,
            onChanged: (v) {
              ctl.doubleDoor = v;
              ctl.touch();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(s.t('door.openable')),
            subtitle: Text(s.t('door.openableHint'), style: const TextStyle(fontSize: 11)),
            value: ctl.doorOpenable,
            onChanged: (v) {
              ctl.doorOpenable = v;
              ctl.touch();
            },
          ),
        ],
        // ---------- Texturas
        if (layer != EditLayer.relief) SectionTitle(s.t('editor.textures')),
        if (genLayer) Wrap(spacing: 4, runSpacing: 4, children: [
          ChoiceChip(
            label: Text(s.t('editor.gen.all')),
            selected: _genFilter == null,
            onSelected: (_) => setState(() => _genFilter = null),
          ),
          for (final g in genModes)
            ChoiceChip(
              label: Text(s.t('editor.gen.$g')),
              selected: _genFilter == g,
              onSelected: (_) => setState(() => _genFilter = _genFilter == g ? null : g),
            ),
        ]),
        const SizedBox(height: 8),
        if (layer != EditLayer.relief) Wrap(spacing: 6, runSpacing: 6, children: [
          for (final t in textures)
            Tooltip(
              message: '${t.name(pt)}${t.seeThrough ? ' · ${s.t('tile.tag.opaque')}' : ''}'
                  '${t.layer == TileLayer.relief ? ' · ${s.t(t.natural ? 'editor.cliffNatural' : 'editor.cliffStraight')}' : ''}'
                  '${t.difficult ? ' · ${s.t('tile.tag.difficult')}' : ''}'
                  '${t.light > 0 ? ' · ${s.t('editor.glow', {'n': '${t.light}'})}' : ''}',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => selectTile(ctl, layer, t.id),
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: selectedTile == t.id ? HubColors.gold : Colors.transparent, width: 2),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Stack(children: [
                      TileSwatch(t.id, size: 52, tint: m.tints[t.id]),
                      if (t.layer == TileLayer.relief)
                        Positioned(
                          right: 2,
                          bottom: 2,
                          child: Icon(t.natural ? Icons.waves : Icons.horizontal_rule,
                              size: 14, color: Colors.white, shadows: const [Shadow(blurRadius: 3)]),
                        ),
                      if (t.light > 0)
                        const Positioned(
                          left: 2,
                          top: 2,
                          child: Icon(Icons.wb_sunny, size: 13, color: Color(0xFFFFD27A), shadows: [Shadow(blurRadius: 3)]),
                        ),
                    ]),
                    SizedBox(
                      width: 56,
                      child: Text(t.name(pt),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10)),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
        // Objetos de uma casa (baús): o mestre abre a qualquer momento; jogadores
        // só em alcance corpo a corpo.
        if (layer == EditLayer.object) ...[
          SectionTitle(s.t('editor.objects')),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in objectCatalog)
              Tooltip(
                message: o.name(pt),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    ctl.chestTile = o.id;
                    ctl.setShapeTool('chest');
                  },
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: drawing && ctl.shapeTool == 'chest' && ctl.chestTile == o.id ? HubColors.gold : Colors.transparent, width: 2),
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Image.asset(o.asset, width: 52, height: 52, filterQuality: FilterQuality.medium),
                      SizedBox(
                        width: 56,
                        child: Text(o.name(pt),
                            maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10)),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
          Text(s.t('editor.objectsHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          SectionTitle(s.t('editor.furniture')),
          furnitureGrid(
              controller,
              pt,
              (f, on) => Tooltip(
                    message: f.name(pt),
                    child: InkWell(
                      key: ValueKey('editor-furn-${f.id}'),
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => controller.pickFurniture(f.id),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: drawing && on ? HubColors.gold : Colors.transparent, width: 2),
                        ),
                        child: Image.asset(f.asset, width: 44, height: 44, filterQuality: FilterQuality.medium),
                      ),
                    ),
                  )),
          const SizedBox(height: 6),
          FurnitureOptions(ctl: controller),
          ..._treeSection(context, s, pt, drawing),
        ],
        // Tonalidade da textura escolhida (vale para o mapa todo).
        if (selectedTile.isNotEmpty && selectedTile != spaceTile)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              OutlinedButton.icon(
                icon: Icon(Icons.palette, color: m.tints[selectedTile] == null ? null : Color(m.tints[selectedTile]!).withValues(alpha: 1)),
                label: Text(s.t('editor.tint')),
                onPressed: () => _pickTint(context, selectedTile),
              ),
              if (m.tints.containsKey(selectedTile))
                TextButton.icon(
                  icon: const Icon(Icons.restart_alt),
                  label: Text(s.t('editor.tintReset')),
                  onPressed: () {
                    ctl.pushUndo();
                    m.tints.remove(selectedTile);
                    m.layersChanged();
                    ctl.save();
                  },
                ),
            ]),
          ),
        ],
        if (sec == 'generate') ...[
        if (!imageMode) Row(children: [
          Expanded(
            child: FilledButton.icon(
              icon: const Icon(Icons.auto_awesome),
              label: Text(s.t('editor.generate')),
              onPressed: () => _generate(context),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.layers_clear_outlined),
            label: Text(s.t('editor.clearLayer')),
            onPressed: () => _clearLayer(context),
          ),
        ]),
        ],
        if (sec == 'map') ...[
        // ---------- Grade
        SectionTitle(s.t('editor.grid')),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'square', icon: const Icon(Icons.grid_4x4, size: 18), label: Text(s.t('editor.grid.square'))),
            ButtonSegment(value: 'hex', icon: const Icon(Icons.hexagon_outlined, size: 18), label: Text(s.t('editor.grid.hex'))),
          ],
          selected: {m.grid},
          onSelectionChanged: (v) {
            m.grid = v.first;
            m.layersChanged();
            ctl.save();
          },
        ),
        _gridlessSwitch(s, m),
        ],
        if (sec == 'terrain') ...[
        // ---------- Terreno especial em casas (água, lava, abismo...)
        const SizedBox(height: 8),
        InkWell(
          onTap: () => setState(() => _showGridTiles = !_showGridTiles),
          child: Row(children: [
            Expanded(child: SectionTitle(s.t('editor.gridTiles'))),
            Icon(_showGridTiles ? Icons.expand_less : Icons.expand_more),
          ]),
        ),
        if (_showGridTiles) ...[
          Text(s.t('editor.gridTilesHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            tool(TableTool.paint, Icons.brush, 'table.tool.paint'),
            tool(TableTool.erase, Icons.auto_fix_off, 'table.tool.erase'),
            tool(TableTool.light, Icons.light_mode_outlined, 'table.tool.light'),
          ]),
          const SizedBox(height: 6),
          for (final t in m.allTiles)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => ctl.setPaint(t.id),
              onLongPress: t.custom ? () => _editTile(context, t) : null,
              child: Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: ctl.paint == t.id && ctl.tool == TableTool.paint
                      ? HubColors.gold.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: ctl.paint == t.id ? HubColors.gold.withValues(alpha: 0.7) : Colors.transparent),
                ),
                child: Row(children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: Color(t.color),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: Colors.white24),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(t.name(pt), overflow: TextOverflow.ellipsis)),
                  // Etiquetas encolhem em tela estreita (sem estourar a linha).
                  for (final tag in t.tags)
                    Flexible(
                      child: Container(
                      margin: const EdgeInsets.only(left: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: (MapEditorPanel.tagColors[tag] ?? Colors.grey).withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(MapEditorPanel.tagLabel(s, tag),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10, color: MapEditorPanel.tagColors[tag] ?? const Color(0xFFFFD27A))),
                    )),
                  if (t.custom)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit, size: 16),
                      onPressed: () => _editTile(context, t),
                    ),
                ]),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _editTile(context, null),
              icon: const Icon(Icons.add),
              label: Text(s.t('editor.newTile')),
            ),
          ),
        ],
        ],
        if (sec == 'ambient') ...[
        SectionTitle(s.t('editor.mood')),
        Text(s.t('editor.moodHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, children: [
          for (final mood in const ['calm', 'city', 'exploration'])
            ChoiceChip(
              label: Text(s.t('mood.$mood')),
              selected: m.mood == mood,
              onSelected: (on) {
                m.mood = on ? mood : null;
                ctl.save();
              },
            ),
        ]),
        SectionTitle(s.t('editor.light')),
        DropdownButton<Ambient>(
          value: m.ambient,
          isExpanded: true,
          items: [
            for (final a in Ambient.values)
              DropdownMenuItem(
                value: a,
                child: Row(children: [
                  Icon(ambientIcon(a), size: 18, color: HubColors.gold),
                  const SizedBox(width: 8),
                  Text(s.t('table.ambient.${a.name}')),
                ]),
              ),
          ],
          onChanged: (v) {
            m.ambient = v!;
            ctl.save();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.t('table.fog')),
          value: m.fog,
          onChanged: (v) {
            m.fog = v;
            ctl.save();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.t('table.playerView')),
          value: ctl.playerView,
          onChanged: ctl.setPlayerView,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () {
              m.explored.clear();
              ctl.save();
            },
            icon: const Icon(Icons.restart_alt),
            label: Text(s.t('table.resetFog')),
          ),
        ),
        ],
      ],
    );
  }

  /// Tonalidade da textura: roda de cores + força. Vale para o mapa todo.
  Future<void> _pickTint(BuildContext context, String tileId) async {
    final s = context.strings;
    final ctl = controller;
    final m = ctl.map;
    final cur = m.tints[tileId];
    var color = cur == null ? Color(tileDef(tileId)?.color ?? 0xFF888888) : Color(cur).withValues(alpha: 1);
    var strength = cur == null ? 0.6 : Color(cur).a;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('${s.t('editor.tint')} · ${tileDef(tileId)?.name(s.language == AppLanguage.pt) ?? tileId}'),
          content: SizedBox(
            width: 260,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ColorWheel(color: color, onChanged: (c) => setLocal(() => color = c)),
              Row(children: [
                Text(s.t('editor.tintStrength')),
                Expanded(child: Slider(value: strength, min: 0.1, max: 1, onChanged: (v) => setLocal(() => strength = v))),
              ]),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: TileSwatch(tileId, size: 96, tint: color.withValues(alpha: strength).toARGB32()),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.confirm'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    ctl.pushUndo();
    m.tints[tileId] = color.withValues(alpha: strength).toARGB32();
    m.layersChanged();
    ctl.save();
  }

  Future<void> _clearLayer(BuildContext context) async {
    final s = context.strings;
    final ctl = controller;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('editor.clearLayer')),
        content: Text(s.t('editor.clearLayerConfirm', {'layer': s.t('editor.layer.${ctl.layer.name}')})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('editor.clearLayer'))),
        ],
      ),
    );
    if (ok != true) return;
    ctl.pushUndo();
    final m = ctl.map;
    switch (ctl.layer) {
      case EditLayer.liquid:
        m.liquids.clear();
      case EditLayer.floor:
        m.floors.clear();
        m.elev = null;
        m.reliefShapes.clear();
        m.cliffTiles.clear();
        m.bridges.clear();
      case EditLayer.relief:
        m.ramps.clear();
      case EditLayer.wall:
        m.walls.clear();
      case EditLayer.object:
        m.doors.clear();
        m.chests.clear();
        m.trees.clear();
        m.furniture.clear();
    }
    m.layersChanged();
    ctl.save();
  }

  Future<void> _generate(BuildContext context) async {
    final s = context.strings;
    var mode = 'masmorra';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(scrollable: true,
          title: Text(s.t('editor.generate')),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.t('editor.generateConfirm')),
              const SizedBox(height: 12),
              for (final g in genModes)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(mode == g ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: HubColors.gold),
                  title: Text(s.t('editor.gen.$g')),
                  subtitle: Text(s.t('editor.gen.$g.hint'), style: const TextStyle(fontSize: 11)),
                  onTap: () => setLocal(() => mode = g),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('editor.dungeonGo'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    controller.pushUndo();
    generateMap(controller.map, mode, layerNames: {
      'terrain': s.t('gen.layer.terrain'),
      'build': s.t('gen.layer.build'),
      'veg': s.t('gen.layer.veg'),
    });
    if (!controller.map.drawLayers.any((l) => l.id == controller.drawLayer)) controller.drawLayer = '';
    controller.save();
  }

  Future<void> _editTile(BuildContext context, TileType? tile) async {
    final s = context.strings;
    final m = controller.map;
    final namePt = TextEditingController(text: tile?.pt ?? '');
    final nameEn = TextEditingController(text: tile?.en ?? '');
    final tagField = TextEditingController();
    var color = tile?.color ?? 0xFF6B6B7A;
    var pattern = tile?.pattern ?? 'plain';
    final tags = {...?tile?.tags};
    const patterns = ['plain', 'bricks', 'planks', 'grass', 'water', 'dots', 'metal', 'steel', 'glass', 'lava', 'void'];
    // Luz emitida (tag luz:X).
    var light = tags.map((t) => RegExp(r'^(?:light|luz):(\d+)$').firstMatch(t)).whereType<RegExpMatch>().map((m) => int.parse(m[1]!)).firstOrNull ?? 0;
    tags.removeWhere((t) => t.startsWith('light:') || t.startsWith('luz:') || t == 'common');
    // Propriedades com regra no motor; o resto são tags e subtags livres (tag:subtag).
    const props = ['difficult', 'solid', 'impassable', 'opaque', 'deadly'];
    const propIcons = {
      'difficult': Icons.hiking,
      'solid': Icons.square,
      'impassable': Icons.block,
      'opaque': Icons.window,
      'deadly': Icons.dangerous_outlined,
    };

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final free = tags.where((t) => !props.contains(t)).toList()..sort();
        void addTag() {
          final raw = tagField.text.trim().toLowerCase().replaceAll(' ', '_');
          if (raw.isEmpty) return;
          setLocal(() {
            tags.add(raw);
            tagField.clear();
          });
        }

        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                color: HubColors.panelLight,
                child: Row(children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Color(color),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: HubColors.gold),
                    ),
                    child: Icon(propIcons[props.where(tags.contains).firstOrNull] ?? Icons.grid_on, size: 18, color: Colors.white70),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(s.t(tile == null ? 'editor.newTile' : 'editor.editTile'),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                ]),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: namePt,
                          decoration: InputDecoration(labelText: '${s.t('editor.tileName')} (PT)'),
                          onChanged: (_) => setLocal(() {}),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: nameEn,
                          decoration: InputDecoration(labelText: '${s.t('editor.tileName')} (EN)'),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 14),
                    SectionTitle(s.t('editor.tileLook')),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(
                        width: 170,
                        child: ColorWheel(
                          size: 150,
                          color: Color(color),
                          onChanged: (c) => setLocal(() => color = c.toARGB32()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.t('editor.tilePattern'), style: const TextStyle(color: HubColors.textMuted)),
                          DropdownButton<String>(
                            value: pattern,
                            isExpanded: true,
                            items: [for (final p in patterns) DropdownMenuItem(value: p, child: Text(s.t('editor.pattern.$p')))],
                            onChanged: (v) => setLocal(() => pattern = v!),
                          ),
                          const SizedBox(height: 8),
                          Row(children: [
                            const Icon(Icons.light_mode_outlined, size: 18, color: HubColors.gold),
                            const SizedBox(width: 6),
                            Expanded(child: Text(s.t('editor.tileLight', {'n': '$light'}))),
                          ]),
                          Slider(
                            value: light.toDouble(),
                            max: 15,
                            divisions: 15,
                            label: '$light',
                            onChanged: (v) => setLocal(() => light = v.round()),
                          ),
                          if (light > 0)
                            Text(s.t('editor.tileLightHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    SectionTitle(s.t('editor.tileProps')),
                    for (final prop in props)
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(propIcons[prop], color: prop == 'deadly' ? HubColors.ember : HubColors.gold),
                        title: Text(s.t('tile.tag.$prop')),
                        subtitle: Text(s.t('tile.hint.$prop'), style: const TextStyle(fontSize: 11)),
                        value: tags.contains(prop),
                        onChanged: (on) => setLocal(() => on ? tags.add(prop) : tags.remove(prop)),
                      ),
                    const SizedBox(height: 8),
                    SectionTitle(s.t('editor.tileTags')),
                    Text(s.t('editor.tileTagsHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final t in free)
                        InputChip(
                          label: Text(t.contains(':') ? '${t.split(':').first} › ${t.split(':').skip(1).join(':')}' : t),
                          onDeleted: () => setLocal(() => tags.remove(t)),
                        ),
                    ]),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: tagField,
                          decoration: InputDecoration(hintText: s.t('editor.tileTagAdd')),
                          onSubmitted: (_) => addTag(),
                        ),
                      ),
                      IconButton(onPressed: addTag, icon: const Icon(Icons.add_circle_outline, color: HubColors.gold)),
                    ]),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(children: [
                  if (tile != null)
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, 'delete'),
                      child: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
                    ),
                  const Spacer(),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: namePt.text.trim().isEmpty ? null : () => Navigator.pop(ctx, 'save'),
                    child: Text(s.t('common.save')),
                  ),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
    if (result == null) return;
    if (tile != null) m.customTiles.removeWhere((t) => t.id == tile.id);
    if (result == 'delete') {
      m.tiles.removeWhere((_, v) => v == tile!.id);
    } else {
      final pt = namePt.text.trim();
      final en = nameEn.text.trim().isEmpty ? pt : nameEn.text.trim();
      final t = TileType(tile?.id ?? 'custom_${TableMap.newId()}', pt, en, color,
          tags: {if (tags.isEmpty) 'common', ...tags, if (light > 0) 'luz:$light'}, pattern: pattern, custom: true);
      m.customTiles.add(t);
      controller.paint = t.id;
      controller.tool = TableTool.paint;
    }
    controller.save();
  }

  // ---------------------------------------------------------------- Imagem do mapa

  final _pxX = TextEditingController(), _pxY = TextEditingController();
  final _freePx = TextEditingController(), _freeDist = TextEditingController();
  String _freeFor = '';
  bool _pxLinked = true;
  bool _bigStep = false;
  String _pxFor = '';

  @override
  void dispose() {
    _pxX.dispose();
    _pxY.dispose();
    _freePx.dispose();
    _freeDist.dispose();
    super.dispose();
  }

  /// Grid invisível (movimento sem grid): no desenho (tiles) só liga e
  /// desliga; na imagem pede a escala em pixels por distância.
  Widget _gridlessSwitch(AppStrings s, TableMap m) => SwitchListTile(
        key: const ValueKey('map-gridless'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(s.t('editor.gridless')),
        subtitle: Text(s.t('editor.gridlessHint'), style: const TextStyle(fontSize: 11)),
        value: m.gridless,
        onChanged: (v) async {
          if (v && m.background != null) {
            if (!await askFreeScale(context, m)) return;
          } else {
            m.gridless = v;
            m.layersChanged();
          }
          if (m.background != null) _syncPx(m.background!);
          controller.save();
          if (mounted) setState(() {});
        },
      );

  /// Campos da escala sem grid no painel da imagem.
  Widget _freeScaleRow(AppStrings s, TableMap m) {
    final sig = '${m.freePx}|${m.freeDist}';
    if (_freeFor != sig) {
      _freeFor = sig;
      String f(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
      _freePx.text = f(m.freePx);
      _freeDist.text = f(m.freeDist);
    }
    void go() {
      controller.pushUndo();
      if (!setFreeScale(m, _freePx.text, _freeDist.text, m.freeUnit)) return;
      _syncPx(m.background!);
      controller.save();
      setState(() {});
    }

    return Row(children: [
      Expanded(
        child: FreeScaleFields(
          px: _freePx,
          dist: _freeDist,
          unit: m.freeUnit,
          onUnit: (u) => setState(() => m.freeUnit = u),
          onSubmit: go,
        ),
      ),
      IconButton(key: const ValueKey('free-scale-apply'), icon: const Icon(Icons.check, color: HubColors.gold), onPressed: go),
    ]);
  }

  void _syncPx(MapBackground b) {
    _pxFor = '${b.path}|${b.sx}|${b.sy}';
    String f(double v) => v.toStringAsFixed(v.truncateToDouble() == v ? 0 : 1);
    _pxX.text = f(b.pxPerSquareX);
    _pxY.text = f(b.pxPerSquareY);
  }

  /// Importa uma imagem para o fundo do mapa: ela cobre a largura atual da
  /// grade e a altura da grade se ajusta (depois dá para calibrar).
  Future<void> _importBackground(TableMap m) async {
    final path = await ImageStore.pickAndImport('maps');
    if (path == null) return;
    int w = 0, h = 0;
    try {
      final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
      final img = (await codec.getNextFrame()).image;
      w = img.width;
      h = img.height;
      img.dispose();
    } catch (_) {
      return;
    }
    // Sair do tileset: o que foi desenhado com texturas normais some.
    if (m.background == null && m.hasTileContent) {
      if (!mounted) return;
      final s = context.strings;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.t('bg.toImage')),
          content: Text(s.t('bg.toImageConfirm')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.confirm'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    controller.pushUndo();
    m.clearTileContent();
    enterImageMode(controller);
    m.background = MapBackground(path: path, imgW: w, imgH: h);
    m.setPxPerSquare(w / m.width);
    m.fitGridToBackground();
    // Grid comum ou sem grid (dá para trocar depois no editor).
    if (mounted) {
      final free = await askGridMode(context);
      if (free == true && mounted) {
        await askFreeScale(context, m);
      } else {
        m.gridless = false;
      }
      m.layersChanged();
    }
    _syncPx(m.background!);
    controller.save();
    if (mounted) setState(() {});
  }

  Widget _backgroundSection(BuildContext context, AppStrings s, TableMap m) {
    final b = m.background;
    void apply(VoidCallback f, {bool undo = false}) {
      if (undo) controller.pushUndo();
      f();
      if (m.background != null) _syncPx(m.background!);
      controller.save();
    }

    if (b != null && _pxFor != '${b.path}|${b.sx}|${b.sy}') _syncPx(b);
    final step = _bigStep ? TableMap.cell / 4 : 1.0;
    Widget nudge(IconData icon, String key, double dx, double dy) => IconButton(
          key: ValueKey('bg-$key'),
          visualDensity: VisualDensity.compact,
          icon: Icon(icon, size: 20),
          onPressed: () => apply(() {
            b!.x += dx * step;
            b.y += dy * step;
          }),
        );
    Widget scale(String key, double f) => IconButton(
          key: ValueKey('bg-$key'),
          visualDensity: VisualDensity.compact,
          tooltip: s.t(f > 1 ? 'bg.grow' : 'bg.shrink'),
          icon: Icon(f > 1 ? Icons.zoom_in : Icons.zoom_out, size: 20),
          onPressed: () => apply(() {
            b!.sx *= f;
            b.sy *= f;
          }),
        );
    void setPx() {
      final x = double.tryParse(_pxX.text.replaceAll(',', '.'));
      final y = _pxLinked ? x : double.tryParse(_pxY.text.replaceAll(',', '.'));
      if (x == null || x <= 0) return;
      apply(() => m.setPxPerSquare(x, y), undo: true);
    }

    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        key: const ValueKey('bg-section'),
        initiallyExpanded: b != null,
        leading: const Icon(Icons.image_outlined, color: HubColors.gold),
        title: Text(s.t('bg.title'), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(s.t(b == null ? 'bg.none' : 'bg.size', {'w': '${b?.imgW ?? 0}', 'h': '${b?.imgH ?? 0}'}),
            style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Modo do mapa: tiles (texturas) ou imagem importada.
          SegmentedButton<bool>(
            key: const ValueKey('map-mode'),
            segments: [
              ButtonSegment(value: false, icon: const Icon(Icons.grid_view, size: 18), label: Text(s.t('bg.modeTiles'))),
              ButtonSegment(value: true, icon: const Icon(Icons.image_outlined, size: 18), label: Text(s.t('bg.modeImage'))),
            ],
            selected: {b != null},
            onSelectionChanged: (v) => v.first ? _importBackground(m) : apply(() => m.background = null, undo: true),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            FilledButton.tonalIcon(
              key: const ValueKey('bg-import'),
              icon: const Icon(Icons.upload_file, size: 18),
              label: Text(s.t(b == null ? 'bg.import' : 'bg.replace')),
              onPressed: () => _importBackground(m),
            ),
            if (b != null)
              TextButton.icon(
                key: const ValueKey('bg-remove'),
                icon: const Icon(Icons.delete_outline, size: 18, color: HubColors.ember),
                label: Text(s.t('bg.remove'), style: const TextStyle(color: HubColors.ember)),
                onPressed: () => apply(() => m.background = null, undo: true),
              ),
          ]),
          if (b != null) _gridlessSwitch(s, m),
          if (b != null && m.gridless) ...[
            Text(s.t('bg.freeScaleHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
            const SizedBox(height: 6),
            _freeScaleRow(s, m),
          ],
          if (b != null) ...[
            const SizedBox(height: 8),
            Text(s.t('bg.scaleHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('bg-px-x'),
                  controller: _pxX,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: s.t(_pxLinked ? 'bg.pxSquare' : 'bg.pxX'), isDense: true),
                  onSubmitted: (_) => setPx(),
                ),
              ),
              IconButton(
                key: const ValueKey('bg-link'),
                tooltip: s.t('bg.link'),
                icon: Icon(_pxLinked ? Icons.link : Icons.link_off, size: 20),
                onPressed: () => setState(() => _pxLinked = !_pxLinked),
              ),
              if (!_pxLinked)
                Expanded(
                  child: TextField(
                    key: const ValueKey('bg-px-y'),
                    controller: _pxY,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: s.t('bg.pxY'), isDense: true),
                    onSubmitted: (_) => setPx(),
                  ),
                ),
              IconButton(key: const ValueKey('bg-px-apply'), icon: const Icon(Icons.check, color: HubColors.gold), onPressed: setPx),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              ActionChip(
                key: const ValueKey('bg-fit-grid'),
                avatar: const Icon(Icons.grid_on, size: 18),
                label: Text(s.t('bg.gridToImage')),
                onPressed: () => apply(m.fitGridToBackground, undo: true),
              ),
              ActionChip(
                key: const ValueKey('bg-stretch'),
                avatar: const Icon(Icons.open_in_full, size: 18),
                label: Text(s.t('bg.imageToGrid')),
                onPressed: () => apply(m.fitBackgroundToGrid, undo: true),
              ),
              ActionChip(
                key: const ValueKey('bg-contain'),
                avatar: const Icon(Icons.fit_screen, size: 18),
                label: Text(s.t('bg.imageContain')),
                onPressed: () => apply(() => m.fitBackgroundToGrid(keepAspect: true), undo: true),
              ),
              Tooltip(
                message: s.t('bg.calibrateHint'),
                child: ChoiceChip(
                  key: const ValueKey('bg-calibrate'),
                  avatar: const Icon(Icons.crop_free, size: 18),
                  label: Text(s.t('bg.calibrate')),
                  selected: controller.tool == TableTool.draw && controller.shapeTool == 'calibrate',
                  onSelected: (_) async {
                    if (controller.shapeTool == 'calibrate' && controller.tool == TableTool.draw) return;
                    final c = await askGridCenter(context);
                    if (c == null) return;
                    controller.gridCenter = c;
                    controller.setShapeTool('calibrate');
                  },
                ),
              ),
              Tooltip(
                message: s.t('bg.gridPickTip'),
                child: ChoiceChip(
                  key: const ValueKey('bg-grid-pick'),
                  avatar: const Icon(Icons.grid_goldenratio, size: 18),
                  label: Text(s.t('bg.gridPick')),
                  selected: controller.gridPick != null,
                  onSelected: (_) async {
                    if (controller.gridPick == null) {
                      final c = await askGridCenter(context);
                      if (c == null) return;
                      controller.gridCenter = c;
                    }
                    controller.gridPick = controller.gridPick == null ? initialGridPick(m) : null;
                    controller.touch();
                  },
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(s.t('bg.move'), style: const TextStyle(fontSize: 12)),
              nudge(Icons.arrow_back, 'left', -1, 0),
              nudge(Icons.arrow_upward, 'up', 0, -1),
              nudge(Icons.arrow_downward, 'down', 0, 1),
              nudge(Icons.arrow_forward, 'right', 1, 0),
              Tooltip(
                message: s.t('bg.bigStep'),
                child: FilterChip(
                  key: const ValueKey('bg-big'),
                  label: Text(_bigStep ? '¼' : '1px'),
                  selected: _bigStep,
                  onSelected: (v) => setState(() => _bigStep = v),
                ),
              ),
            ]),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(s.t('bg.zoom'), style: const TextStyle(fontSize: 12)),
              scale('shrink', 1 / 1.01),
              scale('grow', 1.01),
              TextButton(
                key: const ValueKey('bg-origin'),
                onPressed: () => apply(() => b.x = b.y = 0, undo: true),
                child: Text(s.t('bg.origin')),
              ),
            ]),
            Row(children: [
              SizedBox(width: 90, child: Text(s.t('bg.opacity'), style: const TextStyle(fontSize: 12))),
              Expanded(
                child: Slider(
                  key: const ValueKey('bg-opacity'),
                  value: b.opacity,
                  min: 0.1,
                  onChanged: (v) {
                    b.opacity = v;
                    controller.touch();
                  },
                  onChangeEnd: (_) => apply(() {}),
                ),
              ),
            ]),
          ],
          Row(children: [
            SizedBox(width: 90, child: Text(s.t('bg.grid'), style: const TextStyle(fontSize: 12))),
            Expanded(
              child: Slider(
                key: const ValueKey('bg-grid'),
                value: m.gridAlpha.clamp(0.0, 0.6),
                max: 0.6,
                onChanged: (v) {
                  m.gridAlpha = v;
                  m.layersChanged();
                  controller.touch();
                },
                onChangeEnd: (_) => apply(() {}),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  static Future<void> mapSettingsFor(TableController controller, BuildContext context, {bool create = false}) async {
    final s = context.strings;
    final ctl = controller;
    var fill = '';
    final m = create ? ctl.blankMap('${s.t('table.map')} ${ctl.maps.length + 1}') : ctl.map;
    final name = TextEditingController(text: m.name);
    final w = TextEditingController(text: '${m.width}');
    final h = TextEditingController(text: '${m.height}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        return AlertDialog(
          title: Text(s.t(create ? 'table.newMap' : 'table.mapSettings')),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: InputDecoration(labelText: s.t('table.mapName'))),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(controller: w, decoration: InputDecoration(labelText: s.t('table.width')))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: h, decoration: InputDecoration(labelText: s.t('table.height')))),
              ]),
              if (create) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: fill,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('editor.fill')),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Row(children: [
                        const SizedBox(width: 22, height: 22, child: ColoredBox(color: Color(0xFF14111A))),
                        const SizedBox(width: 8),
                        Text(s.t('editor.fillBlank')),
                      ]),
                    ),
                    for (final t in tilesOf(TileLayer.floor).where((t) => !t.hidden))
                      DropdownMenuItem(
                        value: t.id,
                        child: Row(children: [
                          TileSwatch(t.id, size: 22),
                          const SizedBox(width: 8),
                          Text(t.name(s.language == AppLanguage.pt)),
                        ]),
                      ),
                  ],
                  onChanged: (v) => setLocal(() => fill = v!),
                ),
              ],
            ]),
          ),
          actions: [
            if (!create && ctl.maps.length > 1)
              TextButton(
                onPressed: () {
                  ctl.maps.remove(m);
                  ctl.activeId = ctl.maps.first.id;
                  Navigator.pop(ctx, false);
                  ctl.save();
                },
                child: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.save'))),
          ],
        );
      }),
    );
    if (ok != true) return;
    m.name = name.text.trim().isEmpty ? m.name : name.text.trim();
    final nw = (int.tryParse(w.text) ?? m.width).clamp(5, 120);
    final nh = (int.tryParse(h.text) ?? m.height).clamp(5, 120);
    if (nw != m.width || nh != m.height) m.resize(nw, nh);
    if (create) {
      m.tiles.clear();
      m.floors.clear();
      if (fill.isNotEmpty) {
        m.floors.add(FloorShape(
            id: TableMap.newId(), tile: fill, kind: 'rect', pts: [Offset.zero, Offset(m.pixelSize.width, m.pixelSize.height)]));
      }
      ctl.maps.add(m);
      ctl.activeId = m.id;
    }
    ctl.save();
  }
}
