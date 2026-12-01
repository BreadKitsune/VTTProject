import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/image_store.dart';
import '../../core/l10n.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'world_map.dart';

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
  });

  final WorldState world;
  final bool stars;
  final bool viewing;
  final ValueChanged<bool> onView;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final String? drawingRegion;
  final ValueChanged<String?> onDraw;
  final VoidCallback onChanged;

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
    final sel = world.regions.where((r) => r['id'] == selectedId).firstOrNull;
    return [
      SectionTitle(s.t('world.map')),
      Row(
        children: [
          if (world.image != null && File(world.image!).existsSync())
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.file(File(world.image!), width: 90, height: 60, fit: BoxFit.cover),
              ),
            ),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final dest = await ImageStore.pickAndImport('world');
                if (dest == null) return;
                world.data['image'] = dest;
                onChanged();
              },
              icon: const Icon(Icons.image_outlined),
              label: Text(s.t('world.importMap')),
            ),
          ),
        ],
      ),
      SectionTitle(s.t('world.regions')),
      for (final r in world.regions)
        Card(
          color: r['id'] == selectedId ? HubColors.panelLight : null,
          child: ListTile(
            dense: true,
            leading: Icon(Icons.crop_square, color: r['id'] == selectedId ? HubColors.gold : HubColors.textMuted),
            title: Text('${r['name'] ?? ''}'),
            subtitle: Text(
              '${((r['points'] as List?) ?? const []).length} ${s.t('world.points')}${r['image'] != null ? ' · ${s.t('world.hasMap')}' : ''}',
            ),
            onTap: () => onSelect(r['id'] as String),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () {
            final r = {
              'id': WorldState.newId(),
              'name': '${s.t('world.region')} ${world.regions.length + 1}',
              'points': <List<double>>[],
            };
            world.regions.add(r);
            onSelect(r['id'] as String);
            onDraw(r['id'] as String);
            onView(true);
            onChanged();
          },
          icon: const Icon(Icons.add),
          label: Text(s.t('world.newRegion')),
        ),
      ),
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
          maxLines: 5,
          decoration: InputDecoration(labelText: s.t('planet.description'), isDense: true),
          onChanged: (v) {
            sel['description'] = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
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
                onChanged();
              },
              icon: const Icon(Icons.layers_clear_outlined),
              label: Text(s.t('world.clearOutline')),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final dest = await ImageStore.pickAndImport('world');
                if (dest == null) return;
                sel['image'] = dest;
                onChanged();
              },
              icon: const Icon(Icons.map_outlined),
              label: Text(s.t('world.regionMap')),
            ),
            TextButton.icon(
              onPressed: () {
                world.regions.remove(sel);
                onSelect(null);
                onDraw(null);
                onChanged();
              },
              icon: const Icon(Icons.delete_outline, color: HubColors.ember),
              label: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(s.t('world.outlineHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      ],
    ];
  }

  // ---------------------------------------------------------------- Mapa estelar

  List<Widget> _starsSection(BuildContext context, AppStrings s) {
    final sel = world.planets.where((p) => p['id'] == selectedId).firstOrNull;
    final names = {for (final p in world.planets) p['id']: '${p['name']}'};

    Widget swatches(String key, Map<String, dynamic> p) => Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (final c in colors)
          InkWell(
            onTap: () {
              p[key] = c;
              onChanged();
            },
            child: Container(
              width: 24,
              height: 24,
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
        Center(
          child: SizedBox(
            width: 96,
            height: 96,
            child: CelestialBody(point: sel, resolve: (p) => p != null && File(p).existsSync() ? p : null),
          ),
        ),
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
