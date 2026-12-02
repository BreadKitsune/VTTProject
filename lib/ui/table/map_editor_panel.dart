import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../table/dungeon.dart';
import '../../table/table_map.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'table_controller.dart';
import 'table_view.dart' show ambientIcon;

/// Painel do mestre na barra lateral: ferramentas, tileset com tags, tiles
/// personalizados, iluminação, névoa e configurações do mapa.
class MapEditorPanel extends StatelessWidget {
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

    Widget tool(TableTool t, IconData icon, String key) => Tooltip(
          message: s.t(key),
          child: ChoiceChip(
            avatar: Icon(icon, size: 18),
            label: Text(s.t('$key.short')),
            selected: ctl.tool == t,
            onSelected: (_) => ctl.setTool(t),
          ),
        );

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(children: [
          Expanded(
            child: DropdownButton<String>(
              value: ctl.activeId,
              isExpanded: true,
              items: [for (final mp in ctl.maps) DropdownMenuItem(value: mp.id, child: Text(mp.name))],
              onChanged: (v) => ctl.selectMap(v!),
            ),
          ),
          IconButton(
              tooltip: s.t('table.mapSettings'), icon: const Icon(Icons.tune), onPressed: () => mapSettings(context)),
          IconButton(
              tooltip: s.t('table.newMap'),
              icon: const Icon(Icons.add_box_outlined),
              onPressed: () => mapSettings(context, create: true)),
        ]),
        SectionTitle(s.t('editor.grid')),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'square', icon: const Icon(Icons.grid_4x4, size: 18), label: Text(s.t('editor.grid.square'))),
            ButtonSegment(value: 'hex', icon: const Icon(Icons.hexagon_outlined, size: 18), label: Text(s.t('editor.grid.hex'))),
          ],
          selected: {m.grid},
          onSelectionChanged: (v) {
            m.grid = v.first;
            ctl.save();
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.castle_outlined),
          label: Text(s.t('editor.dungeon')),
          onPressed: () => _dungeon(context),
        ),
        SectionTitle(s.t('editor.tools')),
        Wrap(spacing: 6, runSpacing: 6, children: [
          tool(TableTool.move, Icons.pan_tool_alt_outlined, 'table.tool.move'),
          tool(TableTool.paint, Icons.brush, 'table.tool.paint'),
          tool(TableTool.erase, Icons.auto_fix_off, 'table.tool.erase'),
          tool(TableTool.light, Icons.light_mode_outlined, 'table.tool.light'),
        ]),
        SectionTitle(s.t('table.tileset')),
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
                      color: (tagColors[tag] ?? Colors.grey).withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(tagLabel(s, tag), style: TextStyle(fontSize: 10, color: tagColors[tag] ?? const Color(0xFFFFD27A))),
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

  Future<void> _dungeon(BuildContext context) async {
    final s = context.strings;
    final pt = s.language == AppLanguage.pt;
    final m = controller.map;
    final walkable = m.allTiles.where((t) => !t.blocksMove).toList();
    final walls = m.allTiles.where((t) => t.solid).toList();
    var floor = walkable.any((t) => t.id == 'stone') ? 'stone' : walkable.first.id;
    var wall = walls.any((t) => t.id == 'wall') ? 'wall' : walls.first.id;
    Widget swatch(TileType t) => Row(children: [
          Container(width: 18, height: 18, color: Color(t.color)),
          const SizedBox(width: 8),
          Flexible(child: Text(t.name(pt), overflow: TextOverflow.ellipsis)),
        ]);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(s.t('editor.dungeon')),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.t('editor.dungeonConfirm')),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: floor,
                isExpanded: true,
                decoration: InputDecoration(labelText: s.t('editor.dungeonFloor')),
                items: [for (final t in walkable) DropdownMenuItem(value: t.id, child: swatch(t))],
                onChanged: (v) => setLocal(() => floor = v!),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: wall,
                isExpanded: true,
                decoration: InputDecoration(labelText: s.t('editor.dungeonWall')),
                items: [for (final t in walls) DropdownMenuItem(value: t.id, child: swatch(t))],
                onChanged: (v) => setLocal(() => wall = v!),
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
    generateDungeon(m, floor: floor, wall: wall);
    m.mood = 'exploration'; // masmorra = música de exploração
    controller.save();
  }

  Future<void> mapSettings(BuildContext context, {bool create = false}) async {
    final s = context.strings;
    final ctl = controller;
    var fill = 'stone';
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
                  decoration: InputDecoration(labelText: s.t('editor.fill')),
                  items: [
                    for (final t in tileTypes)
                      DropdownMenuItem(value: t.id, child: Text(t.name(s.language == AppLanguage.pt))),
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
      for (var y = 0; y < m.height; y++) {
        for (var x = 0; x < m.width; x++) {
          m.tiles[m.key(x, y)] = fill;
        }
      }
      ctl.maps.add(m);
      ctl.activeId = m.id;
    }
    ctl.save();
  }
}
