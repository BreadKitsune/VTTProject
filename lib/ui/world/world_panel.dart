import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/image_store.dart';
import '../../core/l10n.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'star_extras.dart';
import 'world_map.dart';
import 'zones.dart';

/// Painel do mestre para o mapa-mundi (regiões) ou mapa estelar (planetas).
class WorldPanel extends StatelessWidget {
  const WorldPanel({
    super.key,
    required this.world,
    required this.stars,
    required this.viewing,
    required this.onView,
    required this.selectedId,
    required this.onSelect,
    required this.drawingRegion,
    required this.onDraw,
    required this.onChanged,
    this.path = const [],
    this.onPath = _noPath,
  });

  static void _noPath(List<String> _) {}

  final WorldState world;
  final bool stars;
  final bool viewing;
  final ValueChanged<bool> onView;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final String? drawingRegion;
  final ValueChanged<String?> onDraw;
  final VoidCallback onChanged;

  /// Mapa-mundi: zonas com mapa abertas, do mundo para dentro.
  final List<String> path;
  final ValueChanged<List<String>> onPath;

  static const colors = [
    0xFF2B5C8A,
    0xFF1F6F8B,
    0xFF3E6B35,
    0xFF6B4F34,
    0xFFC2A66B,
    0xFF8E2C2C,
    0xFF7B4DFF,
    0xFFE8E8E8,
    0xFF1A1A1A,
    0xFFD35400,
    0xFF2E7D32,
    0xFF9E9E9E,
  ];

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.t(stars ? 'world.viewStars' : 'world.view')),
          subtitle: Text(s.t('world.viewHint'), style: const TextStyle(fontSize: 12)),
          value: viewing,
          onChanged: onView,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.t('world.show')),
          subtitle: Text(s.t('world.showHint'), style: const TextStyle(fontSize: 12)),
          value: world.shown,
          onChanged: (v) {
            world.data['shown'] = v;
            if (v) onView(true);
            onChanged();
          },
        ),
        const Divider(),
        if (stars) ..._starsSection(context, s) else ..._worldSection(context, s),
      ],
    );
  }

  // ---------------------------------------------------------------- Mapa-mundi

  List<Widget> _worldSection(BuildContext context, AppStrings s) {
    final at = validPath(world.data, path);
    final node = nodeAt(world.data, at);
    final root = identical(node, world.data);
    final zones = nodeList(node, 'regions');
    final pois = nodeList(node, 'pois');
    final sel = zones.where((r) => r['id'] == selectedId).firstOrNull;
    final poi = pois.where((r) => r['id'] == selectedId).firstOrNull;
    final image = root ? world.image : node['image'] as String?;

    Widget colorDots(Map<String, dynamic> z) => Wrap(spacing: 5, runSpacing: 5, children: [
          for (final c in zoneColors)
            InkWell(
              onTap: () {
                z['color'] = c;
                onChanged();
              },
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(color: z['color'] == c ? HubColors.gold : Colors.white24, width: z['color'] == c ? 3 : 1),
                ),
              ),
            ),
        ]);

    Widget iconPicker(Map<String, dynamic> z, String keyPrefix) => Wrap(spacing: 4, runSpacing: 4, children: [
          for (final id in [null, ...zoneIconIds])
            Tooltip(
              message: id == null ? s.t('zone.noIcon') : s.t('zone.icon.$id'),
              child: InkWell(
                key: ValueKey('$keyPrefix-$id'),
                borderRadius: BorderRadius.circular(6),
                onTap: () {
                  if (id == null) {
                    z.remove('icon');
                  } else {
                    z['icon'] = id;
                  }
                  onChanged();
                },
                child: Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: z['icon'] == id ? HubColors.gold : HubColors.panelLight, width: z['icon'] == id ? 2 : 1),
                  ),
                  child: id == null ? const Icon(Icons.block, size: 16, color: HubColors.textMuted) : ZoneIcon(id, size: 20),
                ),
              ),
            ),
        ]);

    return [
      // ---------- Mapa aberto (o mundo ou o de uma zona) e o caminho até ele.
      SectionTitle(root ? s.t('world.map') : '${s.t('zone.mapOf')} ${node['name'] ?? ''}'),
      if (!root)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('zone-up'),
            onPressed: () => onPath(at.sublist(0, at.length - 1)),
            icon: const Icon(Icons.arrow_upward, size: 16),
            label: Text(s.t('zone.up')),
          ),
        ),
      Row(children: [
        if (image != null && File(image).existsSync())
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(File(image), width: 90, height: 60, fit: BoxFit.cover),
            ),
          ),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () async {
              final dest = await ImageStore.pickAndImport('world');
              if (dest == null) return;
              node['image'] = dest;
              onChanged();
            },
            icon: const Icon(Icons.image_outlined),
            label: Text(s.t('world.importMap')),
          ),
        ),
      ]),
      // ---------- Zonas deste mapa
      SectionTitle(s.t('world.regions')),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final z in zones)
          ChoiceChip(
            key: ValueKey('zone-chip-${z['id']}'),
            avatar: ZoneIcon((z['icon'] as String?) ?? 'star', size: 16, color: Color((z['color'] as num?)?.toInt() ?? zoneColors.first)),
            label: Text('${z['name'] ?? ''}${z['image'] != null ? ' ▸' : ''}'),
            selected: z['id'] == selectedId,
            onSelected: (_) => onSelect(z['id'] == selectedId ? null : z['id'] as String),
          ),
        ActionChip(
          key: const ValueKey('zone-new'),
          avatar: const Icon(Icons.add, size: 16),
          label: Text(s.t('world.newRegion')),
          onPressed: () {
            final z = <String, dynamic>{
              'id': WorldState.newId(),
              'name': '${s.t('world.region')} ${zones.length + 1}',
              'color': zoneColors[zones.length % zoneColors.length],
              'points': <List<double>>[],
            };
            zones.add(z);
            onSelect(z['id'] as String);
            onDraw(z['id'] as String);
            onView(true);
            onChanged();
          },
        ),
      ]),
      if (sel != null) ...[
        const Divider(),
        TextFormField(
          key: ValueKey('rn-${sel['id']}'),
          initialValue: '${sel['name'] ?? ''}',
          decoration: InputDecoration(labelText: s.t('inv.name'), isDense: true),
          onChanged: (v) {
            sel['name'] = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('rd-${sel['id']}'),
          initialValue: '${sel['description'] ?? ''}',
          minLines: 2,
          maxLines: 6,
          decoration: InputDecoration(labelText: s.t('planet.description'), isDense: true),
          onChanged: (v) {
            sel['description'] = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        Text(s.t('world.sectorColor'), style: const TextStyle(color: HubColors.textMuted)),
        colorDots(sel),
        const SizedBox(height: 8),
        Text(s.t('zone.iconLabel'), style: const TextStyle(color: HubColors.textMuted)),
        iconPicker(sel, 'zone-icon'),
        const SizedBox(height: 8),
        // Forma do contorno e ímã nos cantos/bordas das zonas vizinhas.
        ListenableBuilder(
          listenable: Listenable.merge([shapeTool, shapeSnap]),
          builder: (context, _) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (id, icon) in const [
              ('poly', Icons.polyline_outlined),
              ('rect', Icons.crop_square),
              ('circle', Icons.circle_outlined),
              ('semi', Icons.contrast),
            ])
              ChoiceChip(
                key: ValueKey('zone-shape-$id'),
                avatar: Icon(icon, size: 16),
                label: Text(s.t('sector.shape.$id')),
                selected: shapeTool.value == id,
                onSelected: (_) {
                  shapeTool.value = id;
                  shapeAnchor.value = null;
                },
              ),
            FilterChip(
              avatar: const Icon(Icons.join_inner, size: 16),
              label: Text(s.t('sector.snap')),
              selected: shapeSnap.value,
              tooltip: s.t('zone.snapHint'),
              onSelected: (v) => shapeSnap.value = v,
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            key: const ValueKey('zone-draw'),
            onPressed: () {
              onView(true);
              onDraw(drawingRegion == sel['id'] ? null : sel['id'] as String);
            },
            icon: Icon(drawingRegion == sel['id'] ? Icons.check : Icons.gesture),
            label: Text(s.t(drawingRegion == sel['id'] ? 'world.finishOutline' : 'world.drawOutline')),
          ),
          OutlinedButton.icon(
            onPressed: () {
              sel['points'] = <List<double>>[];
              sel.remove('cut');
              onChanged();
            },
            icon: const Icon(Icons.layers_clear_outlined),
            label: Text(s.t('world.clearOutline')),
          ),
          // Mapa próprio da zona: vira um mapa com sub-zonas e pontos.
          OutlinedButton.icon(
            key: const ValueKey('zone-map'),
            onPressed: () async {
              final dest = await ImageStore.pickAndImport('world');
              if (dest == null) return;
              sel['image'] = dest;
              onChanged();
            },
            icon: const Icon(Icons.map_outlined),
            label: Text(s.t(sel['image'] == null ? 'world.regionMap' : 'zone.changeMap')),
          ),
          if (sel['image'] != null) ...[
            FilledButton.icon(
              key: const ValueKey('zone-enter'),
              onPressed: () {
                onView(true);
                onSelect(null);
                onPath([...at, sel['id'] as String]);
              },
              icon: const Icon(Icons.zoom_in_map),
              label: Text(s.t('zone.enter')),
            ),
            TextButton.icon(
              onPressed: () {
                sel.remove('image');
                onChanged();
              },
              icon: const Icon(Icons.hide_image_outlined),
              label: Text(s.t('zone.removeMap')),
            ),
          ],
          TextButton.icon(
            onPressed: () {
              zones.remove(sel);
              onSelect(null);
              onDraw(null);
              onChanged();
            },
            icon: const Icon(Icons.delete_outline, color: HubColors.ember),
            label: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(s.t('zone.hint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      ],
      // ---------- Pontos de interesse deste mapa
      SectionTitle(s.t('zone.pois')),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final p in pois)
          ChoiceChip(
            key: ValueKey('poi-chip-${p['id']}'),
            avatar: ZoneIcon((p['icon'] as String?) ?? 'star', size: 16),
            label: Text('${p['name'] ?? ''}'),
            selected: p['id'] == selectedId,
            onSelected: (_) => onSelect(p['id'] == selectedId ? null : p['id'] as String),
          ),
        ActionChip(
          key: const ValueKey('poi-new'),
          avatar: const Icon(Icons.add_location_alt_outlined, size: 16),
          label: Text(s.t('zone.newPoi')),
          onPressed: () {
            final p = <String, dynamic>{
              'id': WorldState.newId(),
              'name': '${s.t('zone.poi')} ${pois.length + 1}',
              'icon': 'star',
              'x': 0.5,
              'y': 0.5,
            };
            pois.add(p);
            onSelect(p['id'] as String);
            onDraw('poi:${p['id']}');
            onView(true);
            onChanged();
          },
        ),
      ]),
      if (poi != null) ...[
        const Divider(),
        TextFormField(
          key: ValueKey('pn-${poi['id']}'),
          initialValue: '${poi['name'] ?? ''}',
          decoration: InputDecoration(labelText: s.t('inv.name'), isDense: true),
          onChanged: (v) {
            poi['name'] = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('pd-${poi['id']}'),
          initialValue: '${poi['description'] ?? ''}',
          minLines: 2,
          maxLines: 6,
          decoration: InputDecoration(labelText: s.t('planet.description'), isDense: true),
          onChanged: (v) {
            poi['description'] = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        iconPicker(poi, 'poi-icon'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            onPressed: () {
              onView(true);
              onDraw(drawingRegion == 'poi:${poi['id']}' ? null : 'poi:${poi['id']}');
            },
            icon: const Icon(Icons.open_with),
            label: Text(s.t('zone.movePoi')),
          ),
          TextButton.icon(
            onPressed: () {
              pois.remove(poi);
              onSelect(null);
              onDraw(null);
              onChanged();
            },
            icon: const Icon(Icons.delete_outline, color: HubColors.ember),
            label: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
          ),
        ]),
      ],
    ];
  }

  // ---------------------------------------------------------------- Mapa estelar

  List<Widget> _starsSection(BuildContext context, AppStrings s) {
    final sel = world.planets.where((p) => p['id'] == selectedId).firstOrNull;
    final sector = world.sectors.where((x) => x['id'] == selectedId).firstOrNull;
    final names = {for (final p in world.planets) p['id']: '${p['name']}'};

    Widget swatches(String key, Map<String, dynamic> p, {List<int> palette = colors, double dot = 24}) => Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (final c in palette)
          InkWell(
            onTap: () {
              p[key] = c;
              onChanged();
            },
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                color: Color(c),
                shape: BoxShape.circle,
                border: Border.all(color: p[key] == c ? HubColors.gold : Colors.white24, width: p[key] == c ? 3 : 1),
              ),
            ),
          ),
      ],
    );

    Widget field(Map<String, dynamic> p, String key, String label, {int lines = 1}) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        key: ValueKey('$key-${p['id']}'),
        initialValue: '${p[key] ?? ''}',
        minLines: lines,
        maxLines: lines == 1 ? 1 : 6,
        decoration: InputDecoration(labelText: label, isDense: true),
        onChanged: (v) {
          p[key] = v;
          onChanged();
        },
      ),
    );

    final kind = (sel?['kind'] as String?) ?? 'planet';
    final partyAt = world.data['partyAt'];
    return [
      SectionTitle(s.t('world.celestial')),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final p in world.planets)
            ChoiceChip(
              avatar: SizedBox(width: 18, height: 18, child: CelestialBody(point: p)),
              label: Text('${p['name']}', style: TextStyle(color: p['id'] == partyAt ? partyGreen : null)),
              selected: p['id'] == selectedId,
              onSelected: (_) => onSelect(p['id'] as String),
            ),
          PopupMenuButton<String>(
            tooltip: s.t('world.newPoint'),
            onSelected: (k) => _newPoint(s, k),
            itemBuilder: (_) => [
              for (final k in celestialKinds)
                PopupMenuItem(
                  value: k,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CelestialBody(point: {'kind': k, 'primary': _defaultPrimary(k), 'seed': 3}),
                      ),
                      const SizedBox(width: 8),
                      Text(s.t('world.kind.$k')),
                    ],
                  ),
                ),
            ],
            child: Chip(avatar: const Icon(Icons.add, size: 16), label: Text(s.t('world.newPoint'))),
          ),
        ],
      ),
      if (sel != null) ...[
        const Divider(),
        Center(child: celestialPreview(sel, 120, resolve: (p) => p != null && File(p).existsSync() ? p : null)),
        Text(
          s.t('planet.dragHint'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: HubColors.textMuted),
        ),
        const SizedBox(height: 8),
        field(sel, 'name', s.t('inv.name')),
        DropdownButtonFormField<String>(
          key: ValueKey('kind-${sel['id']}'),
          initialValue: kind,
          isDense: true,
          decoration: InputDecoration(labelText: s.t('world.kind'), isDense: true),
          items: [for (final k in celestialKinds) DropdownMenuItem(value: k, child: Text(s.t('world.kind.$k')))],
          onChanged: (k) {
            sel['kind'] = k;
            if (k != 'wormhole') _unlink(sel);
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          style: FilledButton.styleFrom(foregroundColor: partyAt == sel['id'] ? partyGreen : null),
          onPressed: () {
            if (partyAt == sel['id']) {
              world.data.remove('partyAt');
            } else {
              world.data['partyAt'] = sel['id'];
            }
            onChanged();
          },
          icon: Icon(partyAt == sel['id'] ? Icons.location_off_outlined : Icons.groups),
          label: Text(s.t(partyAt == sel['id'] ? 'world.partyClear' : 'world.partyHere')),
        ),
        if (kind == 'wormhole') ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            key: ValueKey('link-${sel['id']}-${sel['link']}'),
            initialValue: world.planets.any((p) => p['id'] == sel['link']) ? sel['link'] as String? : null,
            decoration: InputDecoration(labelText: s.t('world.linkTo'), isDense: true),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('—')),
              for (final p in world.planets.where((p) => p['kind'] == 'wormhole' && p['id'] != sel['id']))
                DropdownMenuItem<String?>(value: p['id'] as String, child: Text('${p['name']}')),
            ],
            onChanged: (id) {
              _unlink(sel);
              final other = world.planets.where((p) => p['id'] == id).firstOrNull;
              if (other != null) {
                _unlink(other);
                sel['link'] = other['id'];
                other['link'] = sel['id'];
              }
              onChanged();
            },
          ),
          Text(s.t('world.wormholeHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ],
        const SizedBox(height: 8),
        if (kind == 'planet' || kind == 'nebula' || kind == 'wormhole') ...[
          Text(s.t('planet.primary'), style: const TextStyle(color: HubColors.textMuted)),
          swatches('primary', sel),
          const SizedBox(height: 8),
        ],
        if (kind == 'planet' || kind == 'nebula') ...[
          Text(s.t('planet.secondary'), style: const TextStyle(color: HubColors.textMuted)),
          swatches('secondary', sel),
        ],
        Row(
          children: [
            Text(s.t('planet.size')),
            Expanded(
              child: Slider(
                value: ((sel['size'] as num?) ?? 22).toDouble(),
                min: 10,
                max: kind == 'nebula' ? 160 : 60,
                onChanged: (v) {
                  sel['size'] = v;
                  onChanged();
                },
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            if (kind == 'planet')
              OutlinedButton.icon(
                onPressed: () async {
                  final dest = await ImageStore.pickAndImport('world');
                  if (dest == null) return;
                  sel['image'] = dest;
                  onChanged();
                },
                icon: const Icon(Icons.image_outlined),
                label: Text(s.t('planet.image')),
              ),
            if (kind == 'planet' && sel['image'] != null)
              TextButton(
                onPressed: () {
                  sel.remove('image');
                  onChanged();
                },
                child: Text(s.t('planet.defaultImage')),
              ),
            TextButton(
              onPressed: () {
                sel['seed'] = Random().nextInt(1 << 20);
                onChanged();
              },
              child: Text(s.t('planet.reroll')),
            ),
          ],
        ),
        if (kind == 'planet') ..._extras(s, sel, swatches),
        const SizedBox(height: 8),
        field(sel, 'description', s.t('planet.description'), lines: 3),
        if (kind == 'planet') ...[
          field(sel, 'fauna', s.t('planet.fauna'), lines: 2),
          field(sel, 'satellites', s.t('planet.satellites'), lines: 2),
        ],
        TextButton.icon(
          onPressed: () {
            _unlink(sel);
            if (world.data['partyAt'] == sel['id']) world.data.remove('partyAt');
            world.planets.remove(sel);
            world.lanes.removeWhere((l) => l['a'] == sel['id'] || l['b'] == sel['id']);
            onSelect(null);
            onChanged();
          },
          icon: const Icon(Icons.delete_outline, color: HubColors.ember),
          label: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
        ),
      ],
      ..._sectors(context, s, sector, swatches),
      SectionTitle(s.t('lane.lanes')),
      for (final l in world.lanes)
        Row(
          children: [
            Container(width: 18, height: 4, color: laneColor(l['type'] as String?)),
            const SizedBox(width: 6),
            Expanded(child: Text('${names[l['a']] ?? '?'} ↔ ${names[l['b']] ?? '?'}', overflow: TextOverflow.ellipsis)),
            DropdownButton<String>(
              value: (l['type'] as String?) ?? 'common',
              underline: const SizedBox.shrink(),
              items: [for (final t in laneTypes) DropdownMenuItem(value: t, child: Text(s.t('lane.$t')))],
              onChanged: (v) {
                l['type'] = v;
                onChanged();
              },
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 16),
              onPressed: () {
                world.lanes.remove(l);
                onChanged();
              },
            ),
          ],
        ),
      if (world.planets.length >= 2) _NewLane(world: world, onChanged: onChanged),
    ];
  }
}

extension on WorldPanel {
  static const _kindPrimary = {'nebula': 0xFF7B4DFF, 'wormhole': 0xFF7B4DFF, 'blackhole': 0xFF1A1A1A};

  int _defaultPrimary(String kind) => _kindPrimary[kind] ?? WorldPanel.colors[0];

  static const _moonTones = [0xFF9E9E9E, 0xFF6B4F34, 0xFFC2A66B, 0xFFE8E8E8, 0xFF1A1A1A, 0xFF8E2C2C];

  /// Extras do planeta: anéis, cinturão de meteoritos e luas (até 6).
  List<Widget> _extras(
    AppStrings s,
    Map<String, dynamic> p,
    Widget Function(String key, Map<String, dynamic> p, {List<int> palette, double dot}) swatches,
  ) {
    final moons = moonsOf(p);
    void setMoons(List<Map<String, dynamic>> l) {
      if (l.isEmpty) {
        p.remove('moons');
      } else {
        p['moons'] = l;
      }
      onChanged();
    }

    Widget toggle(String key, String label, String colorKey, int color) => Column(children: [
          SwitchListTile(
            key: ValueKey('extra-$key'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(label),
            value: p[key] == true,
            onChanged: (v) {
              if (v) {
                p[key] = true;
                p[colorKey] ??= color;
              } else {
                p.remove(key);
              }
              onChanged();
            },
          ),
          if (p[key] == true) Align(alignment: Alignment.centerLeft, child: swatches(colorKey, p, dot: 20)),
        ]);

    return [
      SectionTitle(s.t('planet.extras')),
      toggle('ring', s.t('planet.ring'), 'ringColor', 0xFFC2A66B),
      toggle('belt', s.t('planet.belt'), 'beltColor', 0xFF9E9E9E),
      Row(children: [
        Expanded(child: Text(s.t('planet.moons'))),
        IconButton(
          key: const ValueKey('moon-minus'),
          icon: const Icon(Icons.remove),
          onPressed: moons.isEmpty ? null : () => setMoons(moons..removeLast()),
        ),
        Text('${moons.length}', key: const ValueKey('moon-count'), style: const TextStyle(fontWeight: FontWeight.w800)),
        IconButton(
          key: const ValueKey('moon-plus'),
          icon: const Icon(Icons.add),
          onPressed: moons.length >= 6
              ? null
              : () {
                  final rnd = Random();
                  setMoons(moons
                    ..add({
                      'primary': _moonTones[rnd.nextInt(_moonTones.length)],
                      'secondary': _moonTones[rnd.nextInt(_moonTones.length)],
                      'seed': rnd.nextInt(1 << 20),
                    }));
                },
        ),
      ]),
      for (var i = 0; i < moons.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tooltip(
              message: s.t('planet.moonReroll'),
              child: InkWell(
                key: ValueKey('moon-$i'),
                customBorder: const CircleBorder(),
                onTap: () {
                  moons[i]['seed'] = Random().nextInt(1 << 20);
                  setMoons(moons);
                },
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: ClipOval(
                    child: CustomPaint(
                      painter: PlanetPainter(
                        primary: Color((moons[i]['primary'] as num?)?.toInt() ?? 0xFF9E9E9E),
                        secondary: Color((moons[i]['secondary'] as num?)?.toInt() ?? 0xFF6B4F34),
                        seed: (moons[i]['seed'] as num?)?.toInt() ?? i + 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final key in const ['primary', 'secondary'])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Wrap(spacing: 3, runSpacing: 3, children: [
                      for (final c in WorldPanel.colors)
                        InkWell(
                          onTap: () {
                            moons[i][key] = c;
                            setMoons(moons);
                          },
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: Border.all(color: moons[i][key] == c ? HubColors.gold : Colors.white24, width: moons[i][key] == c ? 2 : 1),
                            ),
                          ),
                        ),
                    ]),
                  ),
              ]),
            ),
          ]),
        ),
    ];
  }

  /// Setores galácticos: contorno marcado no mapa, cor, nome e descrição.
  List<Widget> _sectors(
    BuildContext context,
    AppStrings s,
    Map<String, dynamic>? sel,
    Widget Function(String key, Map<String, dynamic> p, {List<int> palette, double dot}) swatches,
  ) {
    return [
      SectionTitle(s.t('world.sectors')),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final x in world.sectors)
          ChoiceChip(
            avatar: Icon(Icons.hexagon_outlined, size: 16, color: Color((x['color'] as num?)?.toInt() ?? sectorColors.first)),
            label: Text('${x['name'] ?? ''}'),
            selected: x['id'] == selectedId,
            onSelected: (_) => onSelect(x['id'] == selectedId ? null : x['id'] as String),
          ),
        ActionChip(
          key: const ValueKey('sector-new'),
          avatar: const Icon(Icons.add, size: 16),
          label: Text(s.t('world.newSector')),
          onPressed: () {
            final x = <String, dynamic>{
              'id': WorldState.newId(),
              'name': '${s.t('world.sector')} ${world.sectors.length + 1}',
              'color': sectorColors[world.sectors.length % sectorColors.length],
              'points': <List<double>>[],
            };
            world.sectors.add(x);
            onSelect(x['id'] as String);
            onDraw(x['id'] as String);
            onView(true);
            onChanged();
          },
        ),
      ]),
      if (sel != null) ...[
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('sn-${sel['id']}'),
          initialValue: '${sel['name'] ?? ''}',
          decoration: InputDecoration(labelText: s.t('inv.name'), isDense: true),
          onChanged: (v) {
            sel['name'] = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('sd-${sel['id']}'),
          initialValue: '${sel['description'] ?? ''}',
          minLines: 2,
          maxLines: 6,
          decoration: InputDecoration(labelText: s.t('planet.description'), isDense: true),
          onChanged: (v) {
            sel['description'] = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        Text(s.t('world.sectorColor'), style: const TextStyle(color: HubColors.textMuted)),
        swatches('color', sel, palette: sectorColors),
        const SizedBox(height: 8),
        // Forma do contorno e ímã nos cantos/bordas dos setores vizinhos.
        ListenableBuilder(
          listenable: Listenable.merge([sectorTool, sectorSnap]),
          builder: (context, _) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (id, icon) in const [
              ('poly', Icons.polyline_outlined),
              ('rect', Icons.crop_square),
              ('circle', Icons.circle_outlined),
              ('semi', Icons.contrast),
            ])
              ChoiceChip(
                key: ValueKey('sector-shape-$id'),
                avatar: Icon(icon, size: 16),
                label: Text(s.t('sector.shape.$id')),
                selected: sectorTool.value == id,
                onSelected: (_) {
                  sectorTool.value = id;
                  sectorAnchor.value = null;
                },
              ),
            FilterChip(
              key: const ValueKey('sector-snap'),
              avatar: const Icon(Icons.join_inner, size: 16),
              label: Text(s.t('sector.snap')),
              selected: sectorSnap.value,
              tooltip: s.t('sector.snapHint'),
              onSelected: (v) => sectorSnap.value = v,
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            key: const ValueKey('sector-draw'),
            onPressed: () {
              onView(true);
              onDraw(drawingRegion == sel['id'] ? null : sel['id'] as String);
            },
            icon: Icon(drawingRegion == sel['id'] ? Icons.check : Icons.gesture),
            label: Text(s.t(drawingRegion == sel['id'] ? 'world.finishOutline' : 'world.drawOutline')),
          ),
          OutlinedButton.icon(
            onPressed: () {
              sel['points'] = <List<double>>[];
              sel.remove('cut');
              onChanged();
            },
            icon: const Icon(Icons.layers_clear_outlined),
            label: Text(s.t('world.clearOutline')),
          ),
          TextButton.icon(
            onPressed: () {
              world.sectors.remove(sel);
              onSelect(null);
              onDraw(null);
              onChanged();
            },
            icon: const Icon(Icons.delete_outline, color: HubColors.ember),
            label: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
          ),
        ]),
        const SizedBox(height: 4),
        Text('${s.t('world.sectorHint')} ${s.t('world.sectorBodiesN', {'n': '${sectorBodies(world, sel).length}'})}',
            style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      ],
    ];
  }

  /// Desfaz a ligação de um buraco de minhoca (dos dois lados).
  void _unlink(Map<String, dynamic> p) {
    final other = world.planets.where((o) => o['id'] == p['link']).firstOrNull;
    if (other != null && other['link'] == p['id']) other.remove('link');
    p.remove('link');
  }

  void _newPoint(AppStrings s, String kind) {
    final rnd = Random();
    // Perto do centro dos pontos que já existem, para aparecer na vista.
    var cx = 0.5, cy = 0.5;
    if (world.planets.isNotEmpty) {
      cx =
          world.planets.map((p) => ((p['x'] as num?) ?? 0.5).toDouble()).reduce((a, b) => a + b) / world.planets.length;
      cy =
          world.planets.map((p) => ((p['y'] as num?) ?? 0.5).toDouble()).reduce((a, b) => a + b) / world.planets.length;
    }
    final p = <String, dynamic>{
      'id': WorldState.newId(),
      'kind': kind,
      'name':
          '${s.t('world.kind.$kind')} ${world.planets.where((p) => ((p['kind'] as String?) ?? 'planet') == kind).length + 1}',
      'x': (cx + (rnd.nextDouble() - 0.5) * 0.15).clamp(0.02, 0.98),
      'y': (cy + (rnd.nextDouble() - 0.5) * 0.15).clamp(0.02, 0.98),
      'size': switch (kind) {
        'nebula' => 70,
        'blackhole' => 26,
        'wormhole' => 24,
        _ => 22,
      },
      'primary': kind == 'planet' ? WorldPanel.colors[rnd.nextInt(3)] : _defaultPrimary(kind),
      'secondary': kind == 'nebula' ? 0xFFD35400 : WorldPanel.colors[2 + rnd.nextInt(4)],
      'seed': rnd.nextInt(1 << 20),
    };
    world.planets.add(p);
    onSelect(p['id'] as String);
    onView(true);
    onChanged();
  }
}

class _NewLane extends StatefulWidget {
  const _NewLane({required this.world, required this.onChanged});
  final WorldState world;
  final VoidCallback onChanged;

  @override
  State<_NewLane> createState() => _NewLaneState();
}

class _NewLaneState extends State<_NewLane> {
  String? _a, _b;
  String _type = 'common';

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final planets = widget.world.planets;
    DropdownButton<String> pick(String? v, ValueChanged<String?> on) => DropdownButton<String>(
      value: v,
      hint: Text(s.t('planet.planet')),
      items: [for (final p in planets) DropdownMenuItem(value: p['id'] as String, child: Text('${p['name']}'))],
      onChanged: on,
    );
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        pick(_a, (v) => setState(() => _a = v)),
        const Text('↔'),
        pick(_b, (v) => setState(() => _b = v)),
        DropdownButton<String>(
          value: _type,
          items: [for (final t in laneTypes) DropdownMenuItem(value: t, child: Text(s.t('lane.$t')))],
          onChanged: (v) => setState(() => _type = v!),
        ),
        FilledButton.tonal(
          onPressed: _a == null || _b == null || _a == _b
              ? null
              : () {
                  widget.world.lanes.add({'id': WorldState.newId(), 'a': _a, 'b': _b, 'type': _type});
                  setState(() => _a = _b = null);
                  widget.onChanged();
                },
          child: Text(s.t('lane.add')),
        ),
      ],
    );
  }
}
