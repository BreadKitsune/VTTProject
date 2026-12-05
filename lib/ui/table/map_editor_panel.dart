import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../table/map_generator.dart';
import '../../table/table_map.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'table_controller.dart';
import 'table_view.dart' show ambientIcon;
import 'tile_textures.dart';

/// Editor de mapas do mestre (ícone de paleta): camadas de chão, muros e
/// objetos com texturas, gerador aleatório, terreno especial em casas,
/// iluminação e névoa. A escolha do mapa fica no navegador de mapas.
class MapEditorPanel extends StatefulWidget {
  const MapEditorPanel({super.key, required this.controller});

  final TableController controller;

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

class _MapEditorPanelState extends State<MapEditorPanel> {
  TableController get controller => widget.controller;

  /// Filtro de texturas pela tag de geração (null = todas).
  String? _genFilter;
  bool _showGridTiles = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _build(context),
    );
  }

  static const _toolIcons = {
    'brush': Icons.brush,
    'rect': Icons.crop_square,
    'circle': Icons.circle_outlined,
    'poly': Icons.pentagon_outlined,
    'erase': Icons.auto_fix_off,
    'line': Icons.timeline,
    'curve': Icons.gesture,
    'door': Icons.door_front_door_outlined,
    'select': Icons.ads_click,
  };

  Widget _build(BuildContext context) {
    final s = context.strings;
    final ctl = controller;
    final m = ctl.map;
    final pt = s.language == AppLanguage.pt;
    final drawing = ctl.tool == TableTool.draw;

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
      EditLayer.wall => TileLayer.wall,
      EditLayer.object => TileLayer.door,
    };
    final selectedTile = switch (layer) {
      EditLayer.floor => ctl.floorTile,
      EditLayer.wall => ctl.wallTile,
      EditLayer.object => ctl.doorTile,
    };
    final textures = tilesOf(tileLayer, gen: _genFilter).toList();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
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
        const SizedBox(height: 10),
        // ---------- Camadas
        SegmentedButton<EditLayer>(
          segments: [
            ButtonSegment(value: EditLayer.floor, icon: const Icon(Icons.layers_outlined, size: 18), label: Text(s.t('editor.layer.floor'))),
            ButtonSegment(value: EditLayer.wall, icon: const Icon(Icons.fence, size: 18), label: Text(s.t('editor.layer.wall'))),
            ButtonSegment(value: EditLayer.object, icon: const Icon(Icons.door_front_door_outlined, size: 18), label: Text(s.t('editor.layer.object'))),
          ],
          selected: {layer},
          emptySelectionAllowed: false,
          onSelectionChanged: (v) => ctl.setLayer(v.first),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final t in layerTools[layer]!)
            Tooltip(
              message: s.t('editor.hint.$t'),
              child: ChoiceChip(
                avatar: Icon(_toolIcons[t], size: 18),
                label: Text(s.t('editor.tool.$t')),
                selected: drawing && ctl.shapeTool == t,
                onSelected: (_) => ctl.setShapeTool(t),
              ),
            ),
          ActionChip(
            avatar: const Icon(Icons.undo, size: 18),
            label: Text(s.t('editor.undo')),
            onPressed: ctl.canUndo ? ctl.undo : null,
          ),
        ]),
        const SizedBox(height: 6),
        // ---------- Opções da ferramenta
        if (layer == EditLayer.floor)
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
        if (layer != EditLayer.floor)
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
        if (layer == EditLayer.object) ...[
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
        SectionTitle(s.t('editor.textures')),
        Wrap(spacing: 4, runSpacing: 4, children: [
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
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final t in textures)
            Tooltip(
              message: '${t.name(pt)}${t.seeThrough ? ' · ${s.t('tile.tag.opaque')}' : ''}',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  switch (layer) {
                    case EditLayer.floor:
                      ctl.floorTile = t.id;
                      if (!['brush', 'rect', 'circle', 'poly'].contains(ctl.shapeTool)) ctl.shapeTool = 'brush';
                    case EditLayer.wall:
                      ctl.wallTile = t.id;
                      if (ctl.shapeTool == 'erase') ctl.shapeTool = 'line';
                    case EditLayer.object:
                      ctl.doorTile = t.id;
                      ctl.shapeTool = 'door';
                  }
                  ctl.setTool(TableTool.draw);
                },
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: selectedTile == t.id ? HubColors.gold : Colors.transparent, width: 2),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TileSwatch(t.id, size: 52),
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
        const SizedBox(height: 10),
        Row(children: [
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
                  for (final tag in t.tags)
                    Container(
                      margin: const EdgeInsets.only(left: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: (MapEditorPanel.tagColors[tag] ?? Colors.grey).withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(MapEditorPanel.tagLabel(s, tag),
                          style: TextStyle(fontSize: 10, color: MapEditorPanel.tagColors[tag] ?? const Color(0xFFFFD27A))),
                    ),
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
    );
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
      case EditLayer.floor:
        m.floors.clear();
      case EditLayer.wall:
        m.walls.clear();
      case EditLayer.object:
        m.doors.clear();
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
        builder: (ctx, setLocal) => AlertDialog(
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
    generateMap(controller.map, mode);
    controller.save();
  }

  Future<void> _editTile(BuildContext context, TileType? tile) async {
    final s = context.strings;
    final m = controller.map;
    final name = TextEditingController(text: tile?.pt ?? '');
    var color = tile?.color ?? 0xFF6B6B7A;
    var pattern = tile?.pattern ?? 'plain';
    final tags = {...?tile?.tags};
    if (tags.isEmpty) tags.add('common');
    const colors = [0xFF6B6B7A, 0xFF8C6239, 0xFF3E6B35, 0xFF2B5C8A, 0xFFC2A66B, 0xFF7A2E2E, 0xFF4B2E6B, 0xFF1A1A1A, 0xFFB7B7B7];
    const patterns = ['plain', 'bricks', 'planks', 'grass', 'water', 'dots', 'metal', 'steel', 'glass', 'lava', 'void'];
    // Luz emitida (tag luz:X).
    var light = tags.map((t) => RegExp(r'^(?:light|luz):(\d+)$').firstMatch(t)).whereType<RegExpMatch>().map((m) => int.parse(m[1]!)).firstOrNull ?? 0;
    tags.removeWhere((t) => t.startsWith('light:') || t.startsWith('luz:'));

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        return AlertDialog(
          title: Text(s.t(tile == null ? 'editor.newTile' : 'editor.editTile')),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                controller: name,
                decoration: InputDecoration(labelText: s.t('editor.tileName')),
                onChanged: (_) => setLocal(() {}),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 6, children: [
                for (final c in colors)
                  InkWell(
                    onTap: () => setLocal(() => color = c),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(c),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: color == c ? HubColors.gold : Colors.white24, width: 2),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 12),
              DropdownButton<String>(
                value: pattern,
                isExpanded: true,
                items: [for (final p in patterns) DropdownMenuItem(value: p, child: Text(s.t('editor.pattern.$p')))],
                onChanged: (v) => setLocal(() => pattern = v!),
              ),
              const SizedBox(height: 8),
              Text(s.t('editor.tags'), style: const TextStyle(color: HubColors.textMuted)),
              Wrap(spacing: 6, children: [
                for (final tag in tileTags)
                  FilterChip(
                    label: Text(s.t('tile.tag.$tag')),
                    selected: tags.contains(tag),
                    onSelected: (on) => setLocal(() {
                      on ? tags.add(tag) : tags.remove(tag);
                      // "Solo comum" exclui as outras; as outras excluem "comum".
                      if (on && tag == 'common') tags.removeWhere((t) => t != 'common');
                      if (on && tag != 'common') tags.remove('common');
                      if (tags.isEmpty) tags.add('common');
                    }),
                  ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                const Icon(Icons.light_mode_outlined, size: 18, color: HubColors.gold),
                const SizedBox(width: 6),
                Text(s.t('editor.tileLight', {'n': '$light'})),
                Expanded(
                  child: Slider(
                    value: light.toDouble(),
                    max: 15,
                    divisions: 15,
                    label: '$light',
                    onChanged: (v) => setLocal(() => light = v.round()),
                  ),
                ),
              ]),
            ]),
          ),
          actions: [
            if (tile != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'delete'),
                child: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
            FilledButton(
              onPressed: name.text.trim().isEmpty ? null : () => Navigator.pop(ctx, 'save'),
              child: Text(s.t('common.save')),
            ),
          ],
        );
      }),
    );
    if (result == null) return;
    if (tile != null) m.customTiles.removeWhere((t) => t.id == tile.id);
    if (result == 'delete') {
      m.tiles.removeWhere((_, v) => v == tile!.id);
    } else {
      final t = TileType(tile?.id ?? 'custom_${TableMap.newId()}', name.text.trim(), name.text.trim(), color,
          tags: {...tags, if (light > 0) 'luz:$light'}, pattern: pattern, custom: true);
      m.customTiles.add(t);
      controller.paint = t.id;
      controller.tool = TableTool.paint;
    }
    controller.save();
  }

  static Future<void> mapSettingsFor(TableController controller, BuildContext context, {bool create = false}) async {
    final s = context.strings;
    final ctl = controller;
    var fill = 'floor/green_grass';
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
                    for (final t in tilesOf(TileLayer.floor))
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
      m.floors.add(FloorShape(
          id: TableMap.newId(), tile: fill, kind: 'rect', pts: [Offset.zero, Offset(m.pixelSize.width, m.pixelSize.height)]));
      ctl.maps.add(m);
      ctl.activeId = m.id;
    }
    ctl.save();
  }
}
