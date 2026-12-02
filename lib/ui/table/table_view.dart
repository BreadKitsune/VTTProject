import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/dice.dart';
import '../../core/l10n.dart';
import '../../core/settings.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../../table/table_map.dart';
import '../bestiary_panel.dart';
import '../theme.dart';
import 'table_controller.dart';
import 'table_painter.dart';

export 'table_controller.dart' show TableController, TableTool;

/// A mesa virtual: mapa em grade, tokens ligados às fichas, régua de
/// movimento, névoa de guerra, luzes e ordem de iniciativa. As ferramentas de
/// edição do mapa ficam no painel do mestre (barra lateral).
class TableView extends StatefulWidget {
  const TableView({
    super.key,
    required this.controller,
    required this.engine,
    required this.campaign,
    required this.campaignId,
    required this.characters,
    required this.mode,
    required this.selectedCharacterId,
    required this.onSelectCharacter,
    required this.onLog,
    this.onSelectToken,
    this.isDm = true,
    this.playerName = 'DM',
  });

  final TableController controller;
  final RulesEngine engine;
  final Map<String, dynamic> campaign;
  final String campaignId;
  final List<Character> characters;
  final TableMode mode;
  final String? selectedCharacterId;
  final ValueChanged<String?> onSelectCharacter;
  final void Function(Map<String, dynamic> entry) onLog;

  /// Token selecionado mudou (a hotbar do mestre segue o token).
  final ValueChanged<String?>? onSelectToken;

  /// Mestre vê tudo e edita; jogadores só movem os próprios tokens.
  final bool isDm;
  final String playerName;

  @override
  State<TableView> createState() => _TableViewState();
}

class _TableViewState extends State<TableView> {
  String? _selectedToken;
  String? _notifiedToken;
  final _transform = TransformationController();
  final _roller = DiceRoller();

  // Arrasto de token.
  String? _dragToken;
  Point<int>? _dragStart;
  Offset? _dragPos;

  // Ctrl+C / Ctrl+V do mestre: token copiado e casa sob o mouse.
  MapToken? _clipboard;
  Offset? _hover;
  final _mapKey = GlobalKey();

  String? _visKey;
  Set<int>? _visCache;
  final Map<String, bool> _imageExists = {};

  TableController get ctl => widget.controller;
  TableMap get map => ctl.map;
  bool get _playerView => !widget.isDm || ctl.playerView;
  Map<String, dynamic> get _combat =>
      (widget.campaign['combat'] as Map<String, dynamic>?) ?? (widget.campaign['combat'] = <String, dynamic>{});
  String get _unit => AppSettingsScope.of(context).distanceUnit;

  @override
  void initState() {
    super.initState();
    ctl.addListener(_onController);
    _transform.value = Matrix4.identity()..scaleByDouble(0.9, 0.9, 1, 1);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    ctl.removeListener(_onController);
    super.dispose();
  }

  /// Ctrl+C copia o token selecionado; Ctrl+V cola na casa mais próxima do
  /// mouse. Só o mestre, e nunca enquanto digita num campo de texto.
  bool _onKey(KeyEvent event) {
    if (!widget.isDm || event is! KeyDownEvent || !mounted) return false;
    final kb = HardwareKeyboard.instance;
    if (!kb.isControlPressed && !kb.isMetaPressed) return false;
    final typing = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (typing) return false;
    if (event.logicalKey == LogicalKeyboardKey.keyC) {
      final t = map.tokens.where((t) => t.id == _selectedToken).firstOrNull;
      if (t == null) return false;
      _clipboard = t.copyAt(t.x, t.y, t.id);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyV) {
      final src = _clipboard;
      if (src == null) return false;
      _pasteToken(src);
      return true;
    }
    return false;
  }

  void _pasteToken(MapToken src) {
    final target = _hover == null ? Point(src.x, src.y) : _cellAt(_hover!);
    final spot = _freeSpotNear(target, translucent: src.translucent);
    if (spot == null) return;
    final t = src.copyAt(spot.x, spot.y, TableMap.newId());
    // Cópia de personagem vira token genérico (a ficha continua com um só token).
    if (t.characterId != null && map.tokens.any((o) => o.characterId == t.characterId)) t.characterId = null;
    if (t.creature != null) t.creature!['hpNow'] = t.creature!['hp'];
    map.tokens.add(t);
    if (AppSettingsScope.of(context).clearOnPaste) {
      _selectedToken = null;
      _clipboard = null;
    } else {
      _selectedToken = t.id;
    }
    ctl.save();
  }

  /// Casa livre e permitida mais próxima de [c] (busca em anéis).
  Point<int>? _freeSpotNear(Point<int> c, {bool translucent = false}) {
    final cx = c.x.clamp(0, map.width - 1), cy = c.y.clamp(0, map.height - 1);
    for (var r = 0; r < max(map.width, map.height); r++) {
      for (var dy = -r; dy <= r; dy++) {
        for (var dx = -r; dx <= r; dx++) {
          if (max(dx.abs(), dy.abs()) != r) continue;
          final x = cx + dx, y = cy + dy;
          if (map.canEnter(x, y, translucent: translucent) && !map.tokens.any((t) => t.x == x && t.y == y)) {
            return Point(x, y);
          }
        }
      }
    }
    return null;
  }

  /// Criatura solta do compêndio: vira token na casa sob o ponteiro.
  void _dropCreature(Map<String, dynamic> creature, Offset global) {
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final spot = _freeSpotNear(_cellAt(box.globalToLocal(global)));
    if (spot == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('table.noSpace'))));
      return;
    }
    final name = '${(creature['name'] as Map?)?['en'] ?? creature['name']}';
    final same = map.tokens.where((t) => t.creature != null && t.name.startsWith(name)).length;
    final t = MapToken(
      id: TableMap.newId(),
      name: same == 0 ? name : '$name ${same + 1}',
      x: spot.x,
      y: spot.y,
      color: creature['adjust'] == 'elite' ? 0xFFC0392B : (creature['adjust'] == 'weak' ? 0xFF4A6FA5 : 0xFF8B1E1E),
      creature: {...creature, 'hpNow': creature['hp']},
    );
    map.tokens.add(t);
    _selectedToken = t.id;
    ctl.save();
  }

  void _onController() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant TableView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onController);
      widget.controller.addListener(_onController);
    }
    if (old.mode != widget.mode && widget.isDm) {
      // Depois do frame: estas ações avisam a tela da campanha (setState).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.mode == TableMode.combat && ((_combat['order'] as List?) ?? const []).isEmpty) {
          _rollInitiative();
        } else if (widget.mode == TableMode.exploration && _combat.isNotEmpty) {
          _combat.clear();
          ctl.save();
        }
      });
    }
  }

  /// Token translúcido (fantasma): pela opção do token ou pela tag da ficha.
  bool _translucent(MapToken t) => t.translucent || (_characterOf(t)?.tags.contains('translucent') ?? false);

  Character? _characterOf(MapToken t) => widget.characters.where((c) => c.id == t.characterId).firstOrNull;

  /// O usuário atual pode mover este token?
  bool _canMove(MapToken t) {
    if (widget.isDm) return true;
    final c = _characterOf(t);
    return c != null && c.owner == widget.playerName;
  }

  /// Tokens cuja visão revela o mapa para os jogadores.
  Iterable<MapToken> get _viewers {
    if (!widget.isDm) {
      final mine = map.tokens.where((t) => _characterOf(t)?.owner == widget.playerName).toList();
      if (mine.isNotEmpty) return mine;
    }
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
    final key = '${ctl.version}|${ctl.activeId}|${viewers.map((t) => '${t.id}@${t.x},${t.y}').join(';')}';
    if (key == _visKey && _visCache != null) return _visCache;
    final v = visibleCells(map, viewers);
    map.explored.addAll(v);
    _visKey = key;
    return _visCache = v;
  }

  bool _hasImage(String path) => _imageExists[path] ??= File(path).existsSync();

  // ---------------------------------------------------------------- Ferramentas

  Point<int> _cellAt(Offset local) => map.cellAt(local);

  bool get _editing => widget.isDm && ctl.tool != TableTool.move;

  void _applyTool(Offset local) {
    final c = _cellAt(local);
    if (!_editing) {
      setState(() => _selectedToken = null);
      return;
    }
    if (!map.inside(c.x, c.y)) return;
    final k = map.key(c.x, c.y);
    switch (ctl.tool) {
      case TableTool.paint:
        if (map.tiles[k] == ctl.paint) return;
        // Não pinta sólido/intransitável embaixo de um token que não pode ficar ali.
        final tile = tileById(ctl.paint, map.customTiles);
        final occupant = map.tokens.where((t) => t.x == c.x && t.y == c.y).firstOrNull;
        if (tile != null && occupant != null && (tile.impassable || (tile.solid && !_translucent(occupant)))) {
          return;
        }
        map.tiles[k] = ctl.paint;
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
        ctl.save();
        return;
      case TableTool.move:
        return;
    }
    ctl.touch();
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
    if (choice == null || !mounted) return;
    final ghost = choice is Character && choice.tags.contains('translucent');
    // Posição livre (e permitida) perto do centro do mapa.
    Point<int>? spot;
    final cx = map.width ~/ 2, cy = map.height ~/ 2;
    for (var r = 0; r < max(map.width, map.height) && spot == null; r++) {
      for (var dy = -r; dy <= r && spot == null; dy++) {
        for (var dx = -r; dx <= r; dx++) {
          final x = cx + dx, y = cy + dy;
          if (map.canEnter(x, y, translucent: ghost) && !map.tokens.any((t) => t.x == x && t.y == y)) {
            spot = Point(x, y);
            break;
          }
        }
      }
    }
    if (spot == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('table.noSpace'))));
      return;
    }
    final palette = [0xFFB0812F, 0xFF7B4DFF, 0xFF2E86AB, 0xFFC0392B, 0xFF27AE60, 0xFFD35400];
    final t = choice is Character
        ? MapToken(
            id: TableMap.newId(),
            name: choice.name,
            x: spot.x,
            y: spot.y,
            characterId: choice.id,
            color: palette[map.tokens.length % palette.length],
          )
        : MapToken(id: TableMap.newId(), name: s.t('table.creature'), x: spot.x, y: spot.y, color: 0xFF8B1E1E);
    map.tokens.add(t);
    _selectedToken = t.id;
    ctl.save();
  }

  void _selectToken(MapToken t) {
    setState(() => _selectedToken = t.id);
    if (t.characterId != null) widget.onSelectCharacter(t.characterId);
  }

  /// Importação de imagem para token: só o mestre (copiada para a pasta da campanha).
  Future<void> _importImage(MapToken t) async {
    if (!widget.isDm) return;
    final files = await FilePicker.pickFiles(type: FileType.image);
    final path = files.firstOrNull?.path;
    if (path == null) return;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'HubAugusto', 'assets', widget.campaignId));
    await dir.create(recursive: true);
    final dest = p.join(dir.path, '${TableMap.newId()}${p.extension(path)}');
    await File(path).copy(dest);
    t.image = dest;
    _imageExists.remove(dest);
    ctl.save();
  }

  int _squares(Point<int> a, Point<int> b) => map.distance(
    a.x,
    a.y,
    b.x,
    b.y,
    diagonal: (widget.engine.system.mapOf('movement')['diagonal'] as String?) ?? 'standard',
  );

  String _distanceLabel(int squares) {
    final mv = widget.engine.system.mapOf('movement');
    if (_unit == 'ft') return '${squares * ((mv['gridSquareFeet'] as num?) ?? 5)} ft';
    final m = squares * ((mv['gridSquare'] as num?) ?? 1.5);
    return '${m == m.roundToDouble() ? m.toInt() : m.toStringAsFixed(1).replaceAll('.', ',')} m';
  }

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
      } else if (t.creature != null) {
        final cr = t.creature!;
        final bonus = widget.engine.runeModel
            ? ((cr['perception'] as num?) ?? 0).toInt()
            : ((((cr['attrs'] as Map?)?['dex']) as num?) ?? 0).toInt();
        expr = bonus == 0 ? '1d20' : (bonus > 0 ? '1d20+$bonus' : '1d20$bonus');
      }
      final r = _roller.roll(expr);
      order.add({'tokenId': t.id, 'name': t.name, 'init': r.total});
      widget.onLog({
        'label': '${t.name} · ${context.tr('campaign.initiative')}',
        'expr': expr,
        'total': r.total,
        'detail': r.breakdown,
      });
    }
    order.sort((a, b) => (b['init'] as int).compareTo(a['init'] as int));
    _combat
      ..['order'] = order
      ..['current'] = 0
      ..['round'] = 1;
    _focusCurrent();
    ctl.save();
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
    ctl.save();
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

  // ---------------------------------------------------------------- Layout

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final m = map;
    final visible = _visibleNow();
    final selected = m.tokens.where((t) => t.id == _selectedToken).firstOrNull;
    if (selected?.id != _notifiedToken) {
      _notifiedToken = selected?.id;
      final id = _notifiedToken;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSelectToken?.call(id);
      });
    }
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().toList();
    final painting = _editing && ctl.tool != TableTool.light;

    return Column(
      children: [
        Align(alignment: Alignment.centerLeft, child: _toolbar(s)),
        const SizedBox(height: 6),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    transformationController: _transform,
                    constrained: false,
                    minScale: 0.25,
                    maxScale: 3,
                    boundaryMargin: const EdgeInsets.all(400),
                    panEnabled: !_editing && _dragToken == null,
                    child: SizedBox(
                      key: _mapKey,
                      width: m.pixelSize.width,
                      height: m.pixelSize.height,
                      child: MouseRegion(
                        onHover: (e) => _hover = e.localPosition,
                        child: DragTarget<CreatureDrag>(
                          onWillAcceptWithDetails: (_) => widget.isDm,
                          onAcceptWithDetails: (d) => _dropCreature(d.data.creature, d.offset),
                          builder: (context, cand, _) => Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapUp: (d) => _applyTool(d.localPosition),
                                  onPanStart: painting ? (d) => _applyTool(d.localPosition) : null,
                                  onPanUpdate: painting ? (d) => _applyTool(d.localPosition) : null,
                                  onPanEnd: painting ? (_) => ctl.save() : null,
                                  // Camada própria: arrastar tokens não redesenha o mapa.
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: TablePainter(
                                        version: ctl.version,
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
                                if (_tokenShown(t, visible)) _token(t),
                              if (_dragToken != null && _dragStart != null && _dragPos != null) _ruler(m),
                              if (cand.isNotEmpty)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: Container(
                                      decoration: BoxDecoration(border: Border.all(color: HubColors.ember, width: 3)),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.mode == TableMode.combat && order.isNotEmpty)
                  Positioned(left: 8, top: 8, child: _initiativePanel(s, order)),
                if (selected != null && widget.isDm && !ctl.playerView)
                  Positioned(right: 8, top: 8, child: _tokenPanel(s, selected)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  bool _tokenShown(MapToken t, Set<int>? visible) {
    if (!_playerView) return true;
    if (t.hidden) return false;
    if (visible == null) return true;
    return visible.contains(map.key(t.x, t.y)) || _viewers.contains(t);
  }

  Widget _toolbar(AppStrings s) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (widget.isDm)
            DropdownButton<String>(
              value: ctl.activeId,
              underline: const SizedBox.shrink(),
              items: [for (final mp in ctl.maps) DropdownMenuItem(value: mp.id, child: Text(mp.name))],
              onChanged: (v) {
                _selectedToken = null;
                ctl.selectMap(v!);
              },
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                map.name,
                style: const TextStyle(fontFamily: headingFont, color: HubColors.gold),
              ),
            ),
          if (widget.isDm && ctl.tool != TableTool.move)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: ActionChip(
                avatar: const Icon(Icons.pan_tool_alt_outlined, size: 18),
                label: Text(s.t('table.backToMove')),
                onPressed: () => ctl.setTool(TableTool.move),
              ),
            ),
          const SizedBox(width: 8),
          if (widget.isDm)
            FilledButton.tonalIcon(
              onPressed: _addToken,
              icon: const Icon(Icons.person_pin_circle_outlined),
              label: Text(s.t('table.addToken')),
            ),
        ],
      ),
    );
  }

  Widget _token(MapToken t) {
    final c = _characterOf(t);
    final selected = t.id == _selectedToken;
    final dragging = t.id == _dragToken;
    final cr = t.creature;
    final hp = c != null
        ? (c.hp / widget.engine.maxHp(c)).clamp(0.0, 1.0)
        : (cr == null
              ? null
              : (((cr['hpNow'] as num?) ?? (cr['hp'] as num?) ?? 1) / ((cr['hp'] as num?) ?? 1))
                    .clamp(0.0, 1.0)
                    .toDouble());
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().toList();
    final isTurn =
        widget.mode == TableMode.combat &&
        order.isNotEmpty &&
        order[((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1)]['tokenId'] == t.id;
    final initials = t.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase();
    final movable = _canMove(t) && !_editing;
    // Imagem do token: a do token, ou a imagem de token da ficha ligada.
    final tokenImg = t.image ?? c?.tokenImage;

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
        image: tokenImg != null && _hasImage(tokenImg)
            ? DecorationImage(image: FileImage(File(tokenImg)), fit: BoxFit.cover)
            : null,
      ),
      alignment: Alignment.center,
      child: tokenImg == null
          ? Text(
              initials,
              style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
            )
          : null,
    );

    final pos = dragging && _dragPos != null
        ? _dragPos! - const Offset(cellSize / 2, cellSize / 2)
        : map.center(t.x, t.y) - const Offset(cellSize / 2, cellSize / 2);

    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: cellSize,
      height: cellSize,
      child: Opacity(
        opacity: t.hidden || _translucent(t) ? 0.5 : 1,
        child: Tooltip(
          message: t.name,
          waitDuration: const Duration(milliseconds: 600),
          child: GestureDetector(
            onTap: () => _selectToken(t),
            onPanStart: movable
                ? (d) {
                    _selectToken(t);
                    setState(() {
                      _dragToken = t.id;
                      _dragStart = Point(t.x, t.y);
                      _dragPos = map.center(t.x, t.y);
                    });
                  }
                : null,
            onPanUpdate: movable ? (d) => setState(() => _dragPos = (_dragPos ?? Offset.zero) + d.delta) : null,
            onPanEnd: movable
                ? (_) {
                    final cell = _cellAt(_dragPos!);
                    final ghost = _translucent(t);
                    final ok =
                        map.canEnter(cell.x, cell.y, translucent: ghost) &&
                        map.pathClear(t.x, t.y, cell.x, cell.y, translucent: ghost);
                    if (ok) {
                      t.x = cell.x;
                      t.y = cell.y;
                    } else if (cell != Point(t.x, t.y)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(context.tr('table.blocked')), duration: const Duration(seconds: 2)),
                      );
                    }
                    setState(() {
                      _dragToken = null;
                      _dragStart = null;
                      _dragPos = null;
                    });
                    if (ok) ctl.save();
                  }
                : null,
            child: Stack(
              alignment: Alignment.center,
              children: [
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
                  const Positioned(
                    top: 0,
                    right: 2,
                    child: Icon(Icons.warning_amber, size: 14, color: HubColors.ember),
                  ),
              ],
            ),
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
    final ghost = _translucent(t);
    final blocked =
        !m.canEnter(cell.x, cell.y, translucent: ghost) ||
        !m.pathClear(start.x, start.y, cell.x, cell.y, translucent: ghost);
    final limit = widget.mode == TableMode.exploration ? null : _speedSquares(t);
    final over = blocked || (limit != null && squares > limit);
    final label = blocked
        ? '✕ ${_distanceLabel(squares)}'
        : limit == null
        ? _distanceLabel(squares)
        : '${_distanceLabel(squares)} / ${_distanceLabel(limit)}';
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: RulerPainter(
            from: m.center(start.x, start.y),
            to: m.center(cell.x, cell.y),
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.t('table.round', {'n': '${_combat['round'] ?? 1}'}),
            style: const TextStyle(fontFamily: headingFont, fontWeight: FontWeight.w700, color: HubColors.gold),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < order.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 3),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: i == cur ? HubColors.gold.withValues(alpha: 0.25) : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text('${order[i]['init']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  Expanded(child: Text('${order[i]['name']}', overflow: TextOverflow.ellipsis)),
                  if (i == cur) const Icon(Icons.play_arrow, size: 16, color: HubColors.gold),
                ],
              ),
            ),
          if (widget.isDm) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: FilledButton(onPressed: _nextTurn, child: Text(s.t('table.nextTurn'))),
                ),
                IconButton(
                  tooltip: s.t('table.rerollInit'),
                  onPressed: _rollInitiative,
                  icon: const Icon(Icons.casino),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _changeHp(MapToken t, int delta) {
    final cr = t.creature!;
    final max = ((cr['hp'] as num?) ?? 1).toInt();
    cr['hpNow'] = (((cr['hpNow'] as num?) ?? max).toInt() + delta).clamp(0, max);
    ctl.save();
  }

  Widget _tokenPanel(AppStrings s, MapToken t) {
    final name = TextEditingController(text: t.name);
    Widget stepper(String label, int value, ValueChanged<int> on) => Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove, size: 16),
          onPressed: () => on(max(0, value - 1)),
        ),
        Text('$value'),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add, size: 16),
          onPressed: () => on(value + 1),
        ),
      ],
    );
    return Material(
      color: HubColors.panel.withValues(alpha: 0.93),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: HubColors.gold.withValues(alpha: 0.5)),
      ),
      child: Container(
        width: 240,
        padding: const EdgeInsets.all(10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: ValueKey('tok-${t.id}'),
                    controller: name,
                    decoration: InputDecoration(isDense: true, labelText: s.t('sheet.name')),
                    onSubmitted: (v) {
                      if (v.trim().isEmpty) return;
                      t.name = v.trim();
                      ctl.save();
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() => _selectedToken = null),
                ),
              ],
            ),
            if (t.creature != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.favorite, size: 16, color: HubColors.ember),
                  const SizedBox(width: 4),
                  Expanded(child: Text('${t.creature!['hpNow'] ?? t.creature!['hp']} / ${t.creature!['hp']}')),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.remove, size: 16),
                    onPressed: () => _changeHp(t, -1),
                    onLongPress: () => _changeHp(t, -5),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add, size: 16),
                    onPressed: () => _changeHp(t, 1),
                    onLongPress: () => _changeHp(t, 5),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: () => showCreatureSheet(
                  context,
                  t.creature!,
                  paizo: widget.engine.runeModel,
                  onRoll: (label, expr) {
                    final r = _roller.roll(expr);
                    widget.onLog({'label': label, 'expr': expr, 'total': r.total, 'detail': r.breakdown});
                  },
                ),
                icon: const Icon(Icons.description_outlined),
                label: Text(s.t('bestiary.sheet')),
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              children: [
                for (final col in [0xFFB0812F, 0xFF7B4DFF, 0xFF2E86AB, 0xFFC0392B, 0xFF27AE60, 0xFF8B1E1E, 0xFF555555])
                  InkWell(
                    onTap: () {
                      t.color = col;
                      ctl.save();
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
              ],
            ),
            stepper(s.t('table.lightRadius'), t.lightRadius, (v) {
              t.lightRadius = v;
              ctl.save();
            }),
            stepper(s.t('table.darkvision'), t.darkvision, (v) {
              t.darkvision = v;
              ctl.save();
            }),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(s.t('table.hidden'), style: const TextStyle(fontSize: 12)),
              value: t.hidden,
              onChanged: (v) {
                t.hidden = v;
                ctl.save();
              },
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(s.t('table.translucent'), style: const TextStyle(fontSize: 12)),
              subtitle: Text(s.t('table.translucentHint'), style: const TextStyle(fontSize: 10)),
              value: t.translucent,
              onChanged: (v) {
                t.translucent = v;
                // Ao deixar de ser translúcido dentro de uma parede, não pode ficar ali.
                if (!v && !map.canEnter(t.x, t.y)) {
                  t.translucent = true;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('table.blocked'))));
                  return;
                }
                ctl.save();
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
                ctl.save();
              },
              icon: const Icon(Icons.delete_outline, color: HubColors.ember),
              label: Text(s.t('table.removeToken'), style: const TextStyle(color: HubColors.ember)),
            ),
          ],
        ),
      ),
    );
  }
}
