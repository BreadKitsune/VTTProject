import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/dice.dart';
import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../../table/table_map.dart';
import '../theme.dart';
import 'table_painter.dart';

enum TableTool { move, paint, erase, light }

/// A mesa virtual: mapa em grade com tiles, tokens ligados às fichas, régua de
/// movimento, névoa de guerra, luzes e ordem de iniciativa no combate.
class TableView extends StatefulWidget {
  const TableView({
    super.key,
    required this.engine,
    required this.campaign,
    required this.campaignId,
    required this.characters,
    required this.mode,
    required this.selectedCharacterId,
    required this.onSelectCharacter,
    required this.onChanged,
    required this.onLog,
  });

  final RulesEngine engine;

  /// Estado da campanha (save.campaign): mapas, mapa ativo, combate.
  final Map<String, dynamic> campaign;
  final String campaignId;
  final List<Character> characters;
  final TableMode mode;
  final String? selectedCharacterId;
  final ValueChanged<String?> onSelectCharacter;
  final VoidCallback onChanged;
  final void Function(Map<String, dynamic> entry) onLog;

  @override
  State<TableView> createState() => _TableViewState();
}

class _TableViewState extends State<TableView> {
  late final List<TableMap> _maps;
  late String _activeId;
  TableTool _tool = TableTool.move;
  String _paint = 'stone';
  bool _playerView = false;
  String? _selectedToken;
  final _transform = TransformationController();
  final _roller = DiceRoller();

  // Arrasto de token.
  String? _dragToken;
  Point<int>? _dragStart;
  Offset? _dragPos;

  TableMap get map => _maps.firstWhere((m) => m.id == _activeId);
  Map<String, dynamic> get _combat =>
      (widget.campaign['combat'] as Map<String, dynamic>?) ?? (widget.campaign['combat'] = <String, dynamic>{});
  String get _unit => ((widget.campaign['settings'] as Map?)?['distanceUnit'] as String?) ?? 'm';

  @override
  void initState() {
    super.initState();
    _maps = ((widget.campaign['maps'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => TableMap.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    if (_maps.isEmpty) _maps.add(_blankMap('Mapa 1'));
    _activeId = widget.campaign['activeMap'] as String? ?? _maps.first.id;
    if (!_maps.any((m) => m.id == _activeId)) _activeId = _maps.first.id;
    _transform.value = Matrix4.identity()..scaleByDouble(0.9, 0.9, 1, 1);
  }

  @override
  void didUpdateWidget(covariant TableView old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode) {
      // Depois do frame: estas ações avisam a tela da campanha (setState).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.mode == TableMode.combat && ((_combat['order'] as List?) ?? const []).isEmpty) {
          _rollInitiative();
        } else if (widget.mode == TableMode.exploration && _combat.isNotEmpty) {
          _combat.clear();
          _changed();
        }
      });
    }
  }

  TableMap _blankMap(String name) {
    final m = TableMap(id: TableMap.newId(), name: name);
    for (var y = 0; y < m.height; y++) {
      for (var x = 0; x < m.width; x++) {
        m.tiles[m.key(x, y)] = 'stone';
      }
    }
    return m;
  }

  /// Muda a cada alteração do mapa; a névoa e a camada do mapa só são
  /// recalculadas/redesenhadas quando ela muda (não a cada quadro de arrasto).
  int _version = 0;
  String? _visKey;
  Set<int>? _visCache;
  final Map<String, bool> _imageExists = {};

  void _save() {
    _version++;
    widget.campaign['maps'] = _maps.map((m) => m.toJson()).toList();
    widget.campaign['activeMap'] = _activeId;
    widget.onChanged();
  }

  void _changed() {
    setState(() {});
    _save();
  }

  Character? _characterOf(MapToken t) => widget.characters.where((c) => c.id == t.characterId).firstOrNull;

  /// Tokens cuja visão revela o mapa para os jogadores.
  Iterable<MapToken> get _viewers {
    final players = map.tokens.where((t) {
      final c = _characterOf(t);
      return c != null && c.owner != 'DM';
    }).toList();
    if (players.isNotEmpty) return players;
    return map.tokens.where((t) => t.characterId != null);
  }

  Set<int>? _visibleNow() {
    if (!map.fog) return null;
    final viewers = _viewers.toList();
    if (viewers.isEmpty) return _playerView ? <int>{} : null;
    final key = '$_version|$_activeId|${viewers.map((t) => '${t.id}@${t.x},${t.y}').join(';')}';
    if (key == _visKey && _visCache != null) return _visCache;
    final v = visibleCells(map, viewers);
    map.explored.addAll(v);
    _visKey = key;
    return _visCache = v;
  }

  bool _hasImage(String path) => _imageExists[path] ??= File(path).existsSync();

  // ---------------------------------------------------------------- Ferramentas

  Point<int> _cellAt(Offset local) => Point(local.dx ~/ cellSize, local.dy ~/ cellSize);

  void _applyTool(Offset local) {
    final c = _cellAt(local);
    if (!map.inside(c.x, c.y)) return;
    final k = map.key(c.x, c.y);
    switch (_tool) {
      case TableTool.paint:
        if (map.tiles[k] == _paint) return;
        map.tiles[k] = _paint;
      case TableTool.erase:
        if (!map.tiles.containsKey(k)) return;
        map.tiles.remove(k);
      case TableTool.light:
        final existing = map.lights.where((l) => l.x == c.x && l.y == c.y).firstOrNull;
        if (existing != null) {
          map.lights.remove(existing);
        } else {
          map.lights.add(LightSource(id: TableMap.newId(), x: c.x, y: c.y));
        }
      case TableTool.move:
        setState(() => _selectedToken = null);
        return;
    }
    setState(() => _version++);
  }

  // ---------------------------------------------------------------- Tokens

  Future<void> _addToken() async {
    final s = context.strings;
    final onMap = map.tokens.map((t) => t.characterId).toSet();
    final choice = await showDialog<Object>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.t('table.addToken')),
        children: [
          for (final c in widget.characters.where((c) => !onMap.contains(c.id)))
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, c), child: Text(c.name)),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'generic'),
            child: Text(s.t('table.genericToken'), style: const TextStyle(color: HubColors.gold)),
          ),
        ],
      ),
    );
    if (choice == null) return;
    // Posição livre perto do centro do mapa.
    var x = map.width ~/ 2, y = map.height ~/ 2;
    for (var r = 0; r < 10; r++) {
      final free = [
        for (var dy = -r; dy <= r; dy++)
          for (var dx = -r; dx <= r; dx++) Point(x + dx, y + dy),
      ].where((pt) => map.inside(pt.x, pt.y) && !map.tokens.any((t) => t.x == pt.x && t.y == pt.y) &&
          !(map.tileAt(pt.x, pt.y)?.blocksMove ?? false));
      if (free.isNotEmpty) {
        x = free.first.x;
        y = free.first.y;
        break;
      }
    }
    final palette = [0xFFB0812F, 0xFF7B4DFF, 0xFF2E86AB, 0xFFC0392B, 0xFF27AE60, 0xFFD35400];
    final t = choice is Character
        ? MapToken(
            id: TableMap.newId(),
            name: choice.name,
            x: x,
            y: y,
            characterId: choice.id,
            color: palette[map.tokens.length % palette.length])
        : MapToken(id: TableMap.newId(), name: s.t('table.creature'), x: x, y: y, color: 0xFF8B1E1E);
    map.tokens.add(t);
    _selectedToken = t.id;
    _changed();
  }

  void _selectToken(MapToken t) {
    setState(() => _selectedToken = t.id);
    if (t.characterId != null) widget.onSelectCharacter(t.characterId);
  }

  /// Importação de imagem para token: só o mestre (copiada para a pasta da campanha).
  Future<void> _importImage(MapToken t) async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    final path = files.firstOrNull?.path;
    if (path == null) return;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'HubAugusto', 'assets', widget.campaignId));
    await dir.create(recursive: true);
    final dest = p.join(dir.path, '${TableMap.newId()}${p.extension(path)}');
    await File(path).copy(dest);
    t.image = dest;
    _changed();
  }

  int _squares(Point<int> a, Point<int> b) => squaresBetween(a.x, a.y, b.x, b.y,
      diagonal: (widget.engine.system.mapOf('movement')['diagonal'] as String?) ?? 'standard');

  String _distanceLabel(int squares) {
    final mv = widget.engine.system.mapOf('movement');
    if (_unit == 'ft') return '${squares * ((mv['gridSquareFeet'] as num?) ?? 5)} ft';
    final m = squares * ((mv['gridSquare'] as num?) ?? 1.5);
    return '${m == m.roundToDouble() ? m.toInt() : m.toStringAsFixed(1).replaceAll('.', ',')} m';
  }

  /// Deslocamento do personagem em quadrados (para avisar quando passa do limite).
  int? _speedSquares(MapToken t) {
    final c = _characterOf(t);
    if (c == null) return null;
    final speed = widget.engine.derived(c)['speed'];
    final grid = (widget.engine.system.mapOf('movement')['gridSquare'] as num?) ?? 1.5;
    return speed == null ? null : (speed / grid).floor();
  }

  // ---------------------------------------------------------------- Iniciativa

  void _rollInitiative() {
    final order = <Map<String, dynamic>>[];
    final initDef = widget.engine.derivedDefs.where((d) => d['affectedAs'] == 'initiative').firstOrNull;
    for (final t in map.tokens) {
      final c = _characterOf(t);
      var expr = '1d20';
      if (c != null && initDef != null) {
        expr = widget.engine.derivedLine(c, initDef, widget.engine.derived(c)).rollExpression(widget.engine.checkDice);
      }
      final r = _roller.roll(expr);
      order.add({'tokenId': t.id, 'name': t.name, 'init': r.total});
      widget.onLog({'label': '${t.name} · ${context.tr('campaign.initiative')}', 'expr': expr, 'total': r.total, 'detail': r.breakdown});
    }
    order.sort((a, b) => (b['init'] as int).compareTo(a['init'] as int));
    _combat
      ..['order'] = order
      ..['current'] = 0
      ..['round'] = 1;
    _focusCurrent();
    _changed();
  }

  void _nextTurn() {
    final order = (_combat['order'] as List?) ?? const [];
    if (order.isEmpty) return;
    var cur = ((_combat['current'] as int?) ?? 0) + 1;
    if (cur >= order.length) {
      cur = 0;
      _combat['round'] = ((_combat['round'] as int?) ?? 1) + 1;
    }
    _combat['current'] = cur;
    _focusCurrent();
    _changed();
  }

  void _focusCurrent() {
    final order = (_combat['order'] as List?) ?? const [];
    if (order.isEmpty) return;
    final id = (order[(_combat['current'] as int?) ?? 0] as Map)['tokenId'];
    final t = map.tokens.where((t) => t.id == id).firstOrNull;
    if (t == null) return;
    _selectedToken = t.id;
    final c = _characterOf(t);
    if (c != null) {
      c.actionsUsed.clear(); // começa o turno com todas as ações
      widget.onSelectCharacter(c.id);
    }
  }

  // ---------------------------------------------------------------- Mapas

  Future<void> _mapSettings({bool create = false}) async {
    final s = context.strings;
    final m = create ? _blankMap('${s.t('table.map')} ${_maps.length + 1}') : map;
    final name = TextEditingController(text: m.name);
    final w = TextEditingController(text: '${m.width}');
    final h = TextEditingController(text: '${m.height}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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
          ]),
        ),
        actions: [
          if (!create && _maps.length > 1)
            TextButton(
              onPressed: () {
                _maps.remove(m);
                _activeId = _maps.first.id;
                Navigator.pop(ctx, false);
                _changed();
              },
              child: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.save'))),
        ],
      ),
    );
    if (ok != true) return;
    m.name = name.text.trim().isEmpty ? m.name : name.text.trim();
    final nw = (int.tryParse(w.text) ?? m.width).clamp(5, 120);
    final nh = (int.tryParse(h.text) ?? m.height).clamp(5, 120);
    if (nw != m.width || nh != m.height) m.resize(nw, nh);
    if (create) {
      _maps.add(m);
      _activeId = m.id;
    }
    _changed();
  }

  // ---------------------------------------------------------------- Layout

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final m = map;
    final visible = _visibleNow();
    final selected = m.tokens.where((t) => t.id == _selectedToken).firstOrNull;
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().toList();

    return Column(children: [
      // Alinhada à esquerda para os botões não mudarem de lugar ao trocar de ferramenta.
      Align(alignment: Alignment.centerLeft, child: _toolbar(s)),
      const SizedBox(height: 6),
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(children: [
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: _transform,
                constrained: false,
                minScale: 0.25,
                maxScale: 3,
                boundaryMargin: const EdgeInsets.all(400),
                panEnabled: _tool == TableTool.move && _dragToken == null,
                child: SizedBox(
                  width: m.width * cellSize,
                  height: m.height * cellSize,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _applyTool(d.localPosition),
                        onPanStart: _tool == TableTool.move || _tool == TableTool.light
                            ? null
                            : (d) => _applyTool(d.localPosition),
                        onPanUpdate: _tool == TableTool.move || _tool == TableTool.light
                            ? null
                            : (d) => _applyTool(d.localPosition),
                        onPanEnd: _tool == TableTool.move ? null : (_) => _save(),
                        // Camada própria: arrastar tokens não redesenha o mapa.
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: TablePainter(
                              version: _version,
                              map: m,
                              visible: visible,
                              playerView: _playerView,
                              showLights: !_playerView,
                            ),
                          ),
                        ),
                      ),
                    ),
                    for (final t in m.tokens)
                      if (_tokenShown(t, visible)) _token(t, visible),
                    if (_dragToken != null && _dragStart != null && _dragPos != null) _ruler(m),
                  ]),
                ),
              ),
            ),
            if (widget.mode == TableMode.combat && order.isNotEmpty)
              Positioned(left: 8, top: 8, child: _initiativePanel(s, order)),
            if (selected != null && !_playerView)
              Positioned(right: 8, top: 8, child: _tokenPanel(s, selected)),
          ]),
        ),
      ),
    ]);
  }

  bool _tokenShown(MapToken t, Set<int>? visible) {
    if (!_playerView) return true;
    if (t.hidden) return false;
    if (visible == null) return true;
    return visible.contains(map.key(t.x, t.y)) || t.characterId != null && _viewers.contains(t);
  }

  Widget _toolbar(AppStrings s) {
    final m = map;
    Widget tool(TableTool t, IconData icon, String key) => IconButton(
          tooltip: s.t(key),
          isSelected: _tool == t,
          style: IconButton.styleFrom(
            backgroundColor: _tool == t ? HubColors.gold.withValues(alpha: 0.25) : null,
          ),
          icon: Icon(icon, color: _tool == t ? HubColors.gold : HubColors.text),
          onPressed: () => setState(() => _tool = t),
        );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        DropdownButton<String>(
          value: _activeId,
          underline: const SizedBox.shrink(),
          items: [for (final mp in _maps) DropdownMenuItem(value: mp.id, child: Text(mp.name))],
          onChanged: (v) => setState(() {
            _activeId = v!;
            _selectedToken = null;
            _save();
          }),
        ),
        IconButton(tooltip: s.t('table.mapSettings'), icon: const Icon(Icons.tune), onPressed: _mapSettings),
        IconButton(tooltip: s.t('table.newMap'), icon: const Icon(Icons.add_box_outlined), onPressed: () => _mapSettings(create: true)),
        const SizedBox(width: 8),
        tool(TableTool.move, Icons.pan_tool_alt_outlined, 'table.tool.move'),
        tool(TableTool.paint, Icons.brush, 'table.tool.paint'),
        tool(TableTool.erase, Icons.auto_fix_off, 'table.tool.erase'),
        tool(TableTool.light, Icons.light_mode_outlined, 'table.tool.light'),
        if (_tool == TableTool.paint)
          PopupMenuButton<String>(
            tooltip: s.t('table.tileset'),
            onSelected: (v) => setState(() => _paint = v),
            itemBuilder: (_) => [
              for (final t in tileTypes)
                PopupMenuItem(
                  value: t.id,
                  child: Row(children: [
                    Container(width: 18, height: 18, color: Color(t.color)),
                    const SizedBox(width: 8),
                    Text(s.language == AppLanguage.pt ? t.pt : t.en),
                  ]),
                ),
            ],
            child: Chip(
              avatar: Container(width: 16, height: 16, color: Color(tileById(_paint)!.color)),
              label: Text(s.language == AppLanguage.pt ? tileById(_paint)!.pt : tileById(_paint)!.en),
            ),
          ),
        const SizedBox(width: 8),
        FilledButton.tonalIcon(
          onPressed: _addToken,
          icon: const Icon(Icons.person_pin_circle_outlined),
          label: Text(s.t('table.addToken')),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: s.t('table.ambient'),
          child: DropdownButton<Ambient>(
            value: m.ambient,
            underline: const SizedBox.shrink(),
            items: [
              for (final a in Ambient.values)
                DropdownMenuItem(value: a, child: Text(s.t('table.ambient.${a.name}'))),
            ],
            onChanged: (v) {
              m.ambient = v!;
              _changed();
            },
          ),
        ),
        IconButton(
          tooltip: s.t('table.fog'),
          icon: Icon(m.fog ? Icons.cloud : Icons.cloud_off, color: m.fog ? HubColors.gold : HubColors.textMuted),
          onPressed: () {
            m.fog = !m.fog;
            _changed();
          },
        ),
        IconButton(
          tooltip: s.t('table.resetFog'),
          icon: const Icon(Icons.restart_alt),
          onPressed: () {
            m.explored.clear();
            _changed();
          },
        ),
        IconButton(
          tooltip: s.t('table.playerView'),
          icon: Icon(_playerView ? Icons.visibility : Icons.visibility_outlined,
              color: _playerView ? HubColors.gold : HubColors.text),
          onPressed: () => setState(() => _playerView = !_playerView),
        ),
        TextButton(
          onPressed: () {
            final settings = (widget.campaign['settings'] as Map?) ?? (widget.campaign['settings'] = <String, dynamic>{});
            settings['distanceUnit'] = _unit == 'm' ? 'ft' : 'm';
            _changed();
          },
          child: Text(_unit == 'm' ? s.t('table.meters') : s.t('table.feet')),
        ),
      ]),
    );
  }

  Widget _token(MapToken t, Set<int>? visible) {
    final c = _characterOf(t);
    final selected = t.id == _selectedToken;
    final dragging = t.id == _dragToken;
    final hp = c == null ? null : (c.hp / widget.engine.maxHp(c)).clamp(0.0, 1.0);
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().toList();
    final isTurn = widget.mode == TableMode.combat &&
        order.isNotEmpty &&
        order[((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1)]['tokenId'] == t.id;
    final initials = t.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase();

    final avatar = Container(
      width: cellSize - 6,
      height: cellSize - 6,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Color(t.color),
        border: Border.all(
          color: isTurn ? Colors.white : (selected ? HubColors.gold : Colors.black54),
          width: selected || isTurn ? 3 : 2,
        ),
        boxShadow: [
          BoxShadow(color: (isTurn ? Colors.white : Colors.black).withValues(alpha: 0.6), blurRadius: isTurn ? 12 : 4),
        ],
        image: t.image != null && _hasImage(t.image!)
            ? DecorationImage(image: FileImage(File(t.image!)), fit: BoxFit.cover)
            : null,
      ),
      alignment: Alignment.center,
      child: t.image == null
          ? Text(initials, style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white))
          : null,
    );

    final pos = dragging && _dragPos != null
        ? _dragPos! - const Offset(cellSize / 2, cellSize / 2)
        : Offset(t.x * cellSize, t.y * cellSize);

    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: cellSize,
      height: cellSize,
      child: Opacity(
        opacity: t.hidden ? 0.45 : 1,
        child: Tooltip(
          message: t.name,
          waitDuration: const Duration(milliseconds: 600),
          child: GestureDetector(
            onTap: () => _selectToken(t),
            onPanStart: _tool == TableTool.move
                ? (d) {
                    _selectToken(t);
                    setState(() {
                      _dragToken = t.id;
                      _dragStart = Point(t.x, t.y);
                      _dragPos = Offset((t.x + 0.5) * cellSize, (t.y + 0.5) * cellSize);
                    });
                  }
                : null,
            onPanUpdate: _tool == TableTool.move
                ? (d) => setState(() => _dragPos = (_dragPos ?? Offset.zero) + d.delta)
                : null,
            onPanEnd: _tool == TableTool.move
                ? (_) {
                    final cell = _cellAt(_dragPos!);
                    if (map.inside(cell.x, cell.y) && !(map.tileAt(cell.x, cell.y)?.blocksMove ?? false)) {
                      t.x = cell.x;
                      t.y = cell.y;
                    }
                    setState(() {
                      _dragToken = null;
                      _dragStart = null;
                      _dragPos = null;
                    });
                    _save();
                  }
                : null,
            child: Stack(alignment: Alignment.center, children: [
              avatar,
              if (hp != null)
                Positioned(
                  bottom: 0,
                  left: 6,
                  right: 6,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: hp,
                      minHeight: 4,
                      color: Color.lerp(HubColors.ember, const Color(0xFF4CAF50), hp),
                      backgroundColor: Colors.black54,
                    ),
                  ),
                ),
              if (c != null && c.conditions.isNotEmpty)
                const Positioned(top: 0, right: 2, child: Icon(Icons.warning_amber, size: 14, color: HubColors.ember)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _ruler(TableMap m) {
    final start = _dragStart!;
    final cell = _cellAt(_dragPos!);
    final squares = _squares(start, cell);
    final t = m.tokens.firstWhere((t) => t.id == _dragToken);
    final limit = widget.mode == TableMode.exploration ? null : _speedSquares(t);
    final over = limit != null && squares > limit;
    final label = limit == null ? _distanceLabel(squares) : '${_distanceLabel(squares)} / ${_distanceLabel(limit)}';
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: RulerPainter(
            from: Offset((start.x + 0.5) * cellSize, (start.y + 0.5) * cellSize),
            to: Offset((cell.x + 0.5) * cellSize, (cell.y + 0.5) * cellSize),
            label: label,
            overLimit: over,
          ),
        ),
      ),
    );
  }

  Widget _initiativePanel(AppStrings s, List<Map> order) {
    final cur = ((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1);
    return Container(
      width: 220,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: HubColors.panel.withValues(alpha: 0.93),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.5)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(s.t('table.round', {'n': '${_combat['round'] ?? 1}'}),
            style: const TextStyle(fontFamily: headingFont, fontWeight: FontWeight.w700, color: HubColors.gold)),
        const SizedBox(height: 6),
        for (var i = 0; i < order.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 3),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: i == cur ? HubColors.gold.withValues(alpha: 0.25) : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(children: [
              SizedBox(width: 28, child: Text('${order[i]['init']}', style: const TextStyle(fontWeight: FontWeight.w800))),
              Expanded(child: Text('${order[i]['name']}', overflow: TextOverflow.ellipsis)),
              if (i == cur) const Icon(Icons.play_arrow, size: 16, color: HubColors.gold),
            ]),
          ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: FilledButton(onPressed: _nextTurn, child: Text(s.t('table.nextTurn'))),
          ),
          IconButton(tooltip: s.t('table.rerollInit'), onPressed: _rollInitiative, icon: const Icon(Icons.casino)),
        ]),
      ]),
    );
  }

  Widget _tokenPanel(AppStrings s, MapToken t) {
    final name = TextEditingController(text: t.name);
    Widget stepper(String label, int value, ValueChanged<int> on) => Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove, size: 16), onPressed: () => on(max(0, value - 1))),
          Text('$value'),
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add, size: 16), onPressed: () => on(value + 1)),
        ]);
    return Material(
      color: HubColors.panel.withValues(alpha: 0.93),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: HubColors.gold.withValues(alpha: 0.5)),
      ),
      child: Container(
      width: 240,
      padding: const EdgeInsets.all(10),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextField(
              key: ValueKey('tok-${t.id}'),
              controller: name,
              decoration: InputDecoration(isDense: true, labelText: s.t('sheet.name')),
              onSubmitted: (v) {
                if (v.trim().isEmpty) return;
                t.name = v.trim();
                _changed();
              },
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => setState(() => _selectedToken = null),
          ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 4, children: [
          for (final col in [0xFFB0812F, 0xFF7B4DFF, 0xFF2E86AB, 0xFFC0392B, 0xFF27AE60, 0xFF8B1E1E, 0xFF555555])
            InkWell(
              onTap: () {
                t.color = col;
                _changed();
              },
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Color(col),
                  shape: BoxShape.circle,
                  border: Border.all(color: t.color == col ? Colors.white : Colors.transparent, width: 2),
                ),
              ),
            ),
        ]),
        stepper(s.t('table.lightRadius'), t.lightRadius, (v) {
          t.lightRadius = v;
          _changed();
        }),
        stepper(s.t('table.darkvision'), t.darkvision, (v) {
          t.darkvision = v;
          _changed();
        }),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.t('table.hidden'), style: const TextStyle(fontSize: 12)),
          value: t.hidden,
          onChanged: (v) {
            t.hidden = v;
            _changed();
          },
        ),
        Tooltip(
          message: s.t('table.dmOnlyImage'),
          child: OutlinedButton.icon(
            onPressed: () => _importImage(t),
            icon: const Icon(Icons.image_outlined),
            label: Text(s.t('table.importImage')),
          ),
        ),
        TextButton.icon(
          onPressed: () {
            map.tokens.remove(t);
            _selectedToken = null;
            _changed();
          },
          icon: const Icon(Icons.delete_outline, color: HubColors.ember),
          label: Text(s.t('table.removeToken'), style: const TextStyle(color: HubColors.ember)),
        ),
      ]),
      ),
    );
  }
}
