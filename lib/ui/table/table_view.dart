import 'dart:async';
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
import '../../games/bestiary.dart';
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

  // Centralização: ao abrir a campanha e quando o mapa muda.
  String? _centeredFor;
  Size _viewport = Size.zero;

  /// Centraliza a vista: jogador no próprio token (se houver), senão o mapa inteiro.
  void _centerView() {
    if (_viewport.isEmpty) return;
    final m = map;
    final size = m.pixelSize;
    final fit = min(_viewport.width / (size.width + 40), _viewport.height / (size.height + 40));
    var scale = fit.clamp(0.4, 1.2).toDouble();
    Offset focus = Offset(size.width / 2, size.height / 2);
    if (!widget.isDm) {
      final mine = m.tokens.where(_isPlayerToken).where((t) => _characterOf(t)?.owner == widget.playerName).firstOrNull;
      if (mine != null) {
        focus = m.center(mine.x, mine.y);
        scale = max(scale, 0.9);
      }
    }
    _transform.value = Matrix4.identity()
      ..translateByDouble(_viewport.width / 2 - focus.dx * scale, _viewport.height / 2 - focus.dy * scale, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  // Ctrl+C / Ctrl+V do mestre: token copiado e casa sob o mouse.
  MapToken? _clipboard;
  Offset? _hover;
  final _mapKey = GlobalKey();

  // Luz (estilo Minecraft), recalculada só quando o mapa ou as tochas mudam.
  String? _lightKey;
  Uint8List? _lightCache;

  // Caminhos programados: passo automático a cada 6 s na exploração.
  Timer? _pathTimer;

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
    if (widget.isDm) {
      // Alinhado ao relógio do sistema (múltiplos de 6 s), igual ao relógio
      // de turno da hotbar: a volta completa coincide com o passo da patrulha.
      final wait = 6000 - DateTime.now().millisecondsSinceEpoch % 6000;
      _pathTimer = Timer(Duration(milliseconds: wait), () {
        if (!mounted) return;
        void step() {
          if (mounted && widget.mode == TableMode.exploration && _dragToken == null) _stepPaths();
        }

        step();
        _pathTimer = Timer.periodic(const Duration(seconds: 6), (_) => step());
      });
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _pathTimer?.cancel();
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
    final name = Bestiary.nameOf(creature);
    final same = map.tokens.where((t) => t.creature != null && t.name.startsWith(name)).length;
    final t = MapToken(
      id: TableMap.newId(),
      // NPCs começam neutros; monstros do compêndio começam hostis.
      disposition: creature['npc'] == true ? 'neutral' : 'hostile',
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

  /// Nível de luz por casa (null com o mapa claro). Cache por versão do mapa e
  /// posição das tochas: arrastar tokens sem luz não recalcula nada.
  Uint8List? _lightNow() {
    if (map.ambient == Ambient.bright) return null;
    final key =
        '${ctl.version}|${ctl.activeId}|${map.ambient.name}|${map.tokens.where((t) => t.lightRadius > 0).map((t) => '${t.x},${t.y},${t.lightRadius}').join(';')}';
    if (key == _lightKey && _lightCache != null) return _lightCache;
    _lightKey = key;
    return _lightCache = lightLevels(map);
  }

  int _lightAt(int x, int y) {
    final l = _lightNow();
    return l == null ? 15 : l[map.key(x, y)];
  }

  /// Token de jogador (ficha de alguém que não é o mestre).
  bool _isPlayerToken(MapToken t) {
    if (t.isPlayer) return true;
    final c = _characterOf(t);
    if (c == null || c.owner == 'DM') return false;
    // Token antigo de jogador: recebe a tag "Jogador" (salva no próximo save).
    t.disposition = 'player';
    t.path.clear();
    return true;
  }

  /// Mestre editando o token (menu aberto ou token selecionado): ele não anda.
  String? _menuToken;
  bool _beingEdited(MapToken t, {bool ignoreSelection = false}) =>
      _editing || t.id == _menuToken || (!ignoreSelection && widget.isDm && t.id == _selectedToken);

  Set<int>? _visibleNow() {
    if (!map.fog) return null;
    final viewers = _viewers.toList();
    if (viewers.isEmpty) return _playerView ? <int>{} : null;
    final key = '${ctl.version}|${ctl.activeId}|${viewers.map((t) => '${t.id}@${t.x},${t.y}').join(';')}|$_lightKey';
    if (key == _visKey && _visCache != null) return _visCache;
    final v = visibleCells(map, viewers, light: _lightNow());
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

  /// O token cabe em (x, y)? Considera o tamanho (2x2, 3x3...) e paredes.
  bool _fits(MapToken t, int x, int y) {
    final f = t.footprint;
    for (var dy = 0; dy < f; dy++) {
      for (var dx = 0; dx < f; dx++) {
        if (!map.canEnter(x + dx, y + dy, translucent: _translucent(t))) return false;
      }
    }
    return true;
  }

  /// Ficha arrastada da barra lateral: cria (ou move) o token do personagem.
  void _dropCharacter(String characterId, Offset global) {
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    final ch = widget.characters.where((c) => c.id == characterId).firstOrNull;
    if (box == null || ch == null) return;
    final ghost = ch.tags.contains('translucent');
    final spot = _freeSpotNear(_cellAt(box.globalToLocal(global)), translucent: ghost);
    if (spot == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('table.noSpace'))));
      return;
    }
    final existing = map.tokens.where((t) => t.characterId == ch.id).firstOrNull;
    if (existing != null) {
      existing.x = spot.x;
      existing.y = spot.y;
      _selectedToken = existing.id;
    } else {
      const palette = [0xFFB0812F, 0xFF7B4DFF, 0xFF2E86AB, 0xFFC0392B, 0xFF27AE60, 0xFFD35400];
      final t = MapToken(
        id: TableMap.newId(),
        name: ch.name,
        x: spot.x,
        y: spot.y,
        characterId: ch.id,
        // Ficha arrastada pelo mestre = token de jogador, controlado ou não.
        disposition: 'player',
        color: palette[map.tokens.length % palette.length],
      );
      map.tokens.add(t);
      _selectedToken = t.id;
    }
    ctl.save();
  }

  // ---------------------------------------------------------------- Caminhos

  /// Um passo de cada token com caminho (ou só de [only]).
  void _stepPaths({MapToken? only}) {
    var moved = false;
    for (final t in only == null ? map.tokens : [only]) {
      // Tokens de jogadores nunca andam sozinhos.
      if (t.path.length < 2 || t.id == _dragToken || _isPlayerToken(t) || _beingEdited(t, ignoreSelection: only != null)) continue;
      final i = (t.pathIndex + 1) % t.path.length;
      final next = t.path[i];
      final busy = map.tokens.any((o) => o != t && o.x == next.x && o.y == next.y);
      if (busy || !_fits(t, next.x, next.y)) continue;
      t.x = next.x;
      t.y = next.y;
      t.pathIndex = i;
      moved = true;
    }
    if (moved) ctl.save();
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

  /// Lado do token no combate: party (jogadores e aliados), hostile, neutral.
  String _side(MapToken t) {
    // Tokens de jogadores são sempre aliados.
    if (_isPlayerToken(t)) return 'party';
    if (t.characterId != null) return t.disposition == 'hostile' ? 'hostile' : 'party';
    return switch (t.attitude) { 'friendly' => 'friendly', 'hostile' => 'hostile', _ => 'neutral' };
  }

  void _rollInitiative() {
    final order = <Map<String, dynamic>>[];
    final initDef = widget.engine.derivedDefs.where((d) => d['affectedAs'] == 'initiative').firstOrNull;
    // Combate só começa com jogadores no mapa. Entram: jogadores, aliados,
    // hostis a até 12 casas de algum jogador e quem o mestre forçou.
    final players = map.tokens.where((t) => t.characterId != null && _side(t) == 'party').toList();
    if (players.isEmpty) {
      _combat.clear();
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(context.tr('table.noPlayersForCombat'))));
      ctl.save();
      return;
    }
    bool nearPlayers(MapToken t) => players.any((p) => map.distance(p.x, p.y, t.x, t.y) <= 12);
    final fighters = map.tokens.where((t) {
      final side = _side(t);
      if (side == 'party' || side == 'friendly') return true;
      if (t.forceCombat) return true;
      return side == 'hostile' && nearPlayers(t);
    });
    for (final t in fighters) {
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
      order.add({'tokenId': t.id, 'name': t.name, 'init': r.total, 'side': _side(t)});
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
    // No combate, quem tem caminho programado anda um passo no próprio turno.
    final id = (order[cur] as Map)['tokenId'];
    final t = map.tokens.where((t) => t.id == id).firstOrNull;
    if (t != null) _stepPaths(only: t);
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
    final light = _lightNow();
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
          child: LayoutBuilder(builder: (context, box) {
            _viewport = Size(box.maxWidth, box.maxHeight);
            if (_centeredFor != ctl.activeId) {
              _centeredFor = ctl.activeId;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(_centerView);
              });
            }
            return ClipRRect(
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
                        child: DragTarget<Object>(
                          onWillAcceptWithDetails: (d) =>
                              widget.isDm && (d.data is CreatureDrag || d.data is CharacterDrag),
                          onAcceptWithDetails: (d) {
                            final data = d.data;
                            if (data is CreatureDrag) _dropCreature(data.creature, d.offset);
                            if (data is CharacterDrag) _dropCharacter(data.characterId, d.offset);
                          },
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
                                        light: light,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (widget.isDm && !ctl.playerView && selected != null && selected.path.isNotEmpty)
                                Positioned.fill(
                                  child: IgnorePointer(child: CustomPaint(painter: _PathPainter(map: m, token: selected))),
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
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: IconButton.filledTonal(
                    tooltip: s.t('table.center'),
                    icon: const Icon(Icons.center_focus_strong),
                    onPressed: () => setState(_centerView),
                  ),
                ),
              ],
            ),
          );
          }),
        ),
      ],
    );
  }

  bool _tokenShown(MapToken t, Set<int>? visible) {
    if (!_playerView) return true;
    if (t.hidden) return false;
    // No escuro (luz 0) só aparecem aliados e tokens de jogadores.
    final ally = _isPlayerToken(t) || t.attitude == 'friendly';
    if (!ally && map.ambient != Ambient.bright && _lightAt(t.x, t.y) == 0) return false;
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
            ),
          // Mapa ativo para os jogadores: o mestre pode olhar outro sem trocar o deles.
          if (widget.isDm)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ctl.viewingPlayerMap
                  ? Chip(
                      avatar: const Icon(Icons.visibility, size: 16, color: Color(0xFF4CD964)),
                      label: Text(s.t('table.playersSeeThis')),
                    )
                  : ActionChip(
                      avatar: const Icon(Icons.visibility_off, size: 16, color: HubColors.ember),
                      label: Text(s.t('table.showToPlayers', {
                        'map': ctl.maps.where((m) => m.id == ctl.playerMapId).firstOrNull?.name ?? '?',
                      })),
                      onPressed: () => ctl.setPlayerMap(ctl.activeId),
                    ),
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
          // Iluminação do mapa: sol (claro), meio sol (penumbra), sol apagado (escuro).
          Tooltip(
            message: s.t('table.ambient.${map.ambient.name}'),
            child: Icon(ambientIcon(map.ambient), color: HubColors.gold),
          ),
          if (widget.isDm && widget.mode == TableMode.turns) ...[
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.redo, size: 18),
              label: Text(s.t('table.advanceTurn')),
              onPressed: () => _stepPaths(),
            ),
          ],
          if (widget.isDm) ...[
            const SizedBox(width: 8),
            Text(s.t('table.dragSheetHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          ],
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

    final f = t.footprint;
    final box = t.sizeCategory == 'tiny' ? cellSize * 0.6 : cellSize * f;
    // PV como contorno: verde (cheio) → vermelho → preto (caído, com caveira).
    final down = hp != null && hp <= 0;
    final ring = hp == null
        ? (c == null ? dispositionColor(t.attitude) : Colors.black54)
        : (down ? Colors.black : Color.lerp(const Color(0xFFE5332A), const Color(0xFF4CD964), hp)!);
    final band = map.ambient == Ambient.bright ? 'bright' : lightBand(_lightAt(t.x, t.y));
    final avatar = Container(
      width: hp == null ? box - 6 : box - 13,
      height: hp == null ? box - 6 : box - 13,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Color(t.color),
        border: hp == null ? Border.all(color: ring, width: selected || isTurn ? 3 : 2) : null,
        boxShadow: [
          // Seleção (dourado) e turno (branco) viram brilho por fora do contorno de PV.
          if (isTurn) const BoxShadow(color: Colors.white, blurRadius: 12, spreadRadius: 2),
          if (selected && !isTurn) const BoxShadow(color: HubColors.gold, blurRadius: 10, spreadRadius: 2),
          BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 4),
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

    // Centro do token: no meio das casas que ele ocupa.
    final home = (map.center(t.x, t.y) + map.center(t.x + f - 1, t.y + f - 1)) / 2;
    final pos = (dragging && _dragPos != null ? _dragPos! : home) - Offset(box / 2, box / 2);

    // Movimento fluido (patrulha, clique ou arrasto confirmado); durante o
    // arrasto o token segue o dedo/mouse sem atraso.
    return AnimatedPositioned(
      duration: dragging ? Duration.zero : const Duration(milliseconds: 420),
      curve: Curves.easeInOutCubic,
      left: pos.dx,
      top: pos.dy,
      width: box,
      height: box,
      // Camada própria por token: arrastar um token (ou mudar outro) não
      // redesenha os outros, que reaproveitam a imagem já pronta.
      child: RepaintBoundary(
        child: Opacity(
        opacity: t.hidden || _translucent(t) ? 0.5 : 1,
        child: Tooltip(
          message: t.name,
          waitDuration: const Duration(milliseconds: 600),
          child: GestureDetector(
            onTap: () => _selectToken(t),
            onDoubleTap: widget.isDm ? () => _tokenMenu(t) : null,
            onPanStart: movable
                ? (d) {
                    _selectToken(t);
                    setState(() {
                      _dragToken = t.id;
                      _dragStart = Point(t.x, t.y);
                      _dragPos = home;
                    });
                  }
                : null,
            onPanUpdate: movable ? (d) => setState(() => _dragPos = (_dragPos ?? Offset.zero) + d.delta) : null,
            onPanEnd: movable
                ? (_) {
                    // Casa de referência (canto superior esquerdo) para tokens grandes.
                    final cell = _cellAt(_dragPos! - Offset((f - 1) * cellSize / 2, (f - 1) * cellSize / 2));
                    final ghost = _translucent(t);
                    final ok = _fits(t, cell.x, cell.y) && map.pathClear(t.x, t.y, cell.x, cell.y, translucent: ghost);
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
              clipBehavior: Clip.none,
              children: [
                // Anel de PV: preto por baixo; a parte cheia começa no topo e
                // diminui em sentido anti-horário conforme o dano.
                if (hp != null) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _HpRingPainter(hp)))),
                avatar,
                // Caído/morto: caveira cinza no canto superior direito.
                if (down)
                  Positioned(
                    top: -2,
                    right: -2,
                    width: box * 0.42,
                    height: box * 0.42,
                    child: IgnorePointer(child: CustomPaint(painter: _SkullPainter())),
                  ),
                // Tag "Jogador": selo azul com bonequinho.
                if (_isPlayerToken(t))
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: dispositionColor('player'),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.black, width: 1),
                      ),
                      child: const Icon(Icons.person, size: 10, color: Colors.white),
                    ),
                  )
                // Disposição de criaturas: ponto colorido (verde/amarelo/vermelho).
                else if (hp != null && (c == null || t.disposition != null))
                  Positioned(
                    bottom: 1,
                    right: 1,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: dispositionColor(t.attitude),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.black, width: 1),
                      ),
                    ),
                  ),
                if (c != null && c.conditions.isNotEmpty)
                  const Positioned(
                    top: 0,
                    right: 2,
                    child: Icon(Icons.warning_amber, size: 14, color: HubColors.ember),
                  ),
                // Na penumbra o token mostra o meio sol.
                if (band == 'dim')
                  const Positioned(
                    top: 0,
                    left: 2,
                    child: Icon(Icons.wb_twilight, size: 14, color: Color(0xFFFFD27A)),
                  ),
                if (t.path.length >= 2 && widget.isDm && !ctl.playerView)
                  const Positioned(
                    bottom: 4,
                    right: 2,
                    child: Icon(Icons.route, size: 12, color: Colors.white70),
                  ),
              ],
            ),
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
            // Perto do topo visível, o rótulo vai para baixo do token.
            below: m.center(cell.x, cell.y).dy - 60 < _transform.toScene(Offset.zero).dy,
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
                  Expanded(
                    child: Builder(builder: (_) {
                      final side = '${order[i]['side'] ?? 'party'}';
                      final col = side == 'party' ? null : dispositionColor(side);
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: col == null
                            ? null
                            : BoxDecoration(
                                border: Border.all(color: col, width: 1.5),
                                borderRadius: BorderRadius.circular(4),
                              ),
                        child: Text('${order[i]['name']}', overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ),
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

  /// Duplo clique (mestre) em criatura/NPC: ficha, disposição, forçar no
  /// combate e caminho programado.
  Future<void> _tokenMenu(MapToken t) async {
    _selectToken(t);
    _menuToken = t.id;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final s = ctx.strings;
        void changed() {
          ctl.save();
          setLocal(() {});
        }

        return AlertDialog(
          title: Text(t.name),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (t.creature != null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.description_outlined),
                  label: Text(s.t('bestiary.sheet')),
                  onPressed: () => showCreatureSheet(ctx, t.creature!, paizo: widget.engine.runeModel, onRoll: (label, expr) {
                    final r = _roller.roll(expr);
                    widget.onLog({'label': label, 'expr': expr, 'total': r.total, 'detail': r.breakdown});
                  }),
                ),
              const SizedBox(height: 10),
              Text(s.t('token.disposition'), style: const TextStyle(color: HubColors.textMuted)),
              const SizedBox(height: 4),
              SegmentedButton<String>(
                segments: [
                  for (final d in [if (t.characterId != null) 'player', 'friendly', 'neutral', 'hostile'])
                    ButtonSegment(
                      value: d,
                      label: Text(s.t('token.$d'), style: TextStyle(color: dispositionColor(d))),
                    ),
                ],
                selected: {t.isPlayer ? 'player' : t.attitude},
                onSelectionChanged: (v) {
                  final c = _characterOf(t);
                  // Ficha de jogador: a tag "Jogador" não sai.
                  if (c != null && c.owner != 'DM' && v.first != 'player') return;
                  t.disposition = v.first;
                  if (v.first != 'neutral') t.forceCombat = false;
                  if (v.first == 'player') {
                    t.path.clear();
                    t.pathIndex = 0;
                  }
                  changed();
                },
              ),
              if (t.isPlayer)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(s.t('token.playerHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                ),
              if (t.attitude == 'neutral' && !t.isPlayer)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t('token.forceCombat')),
                  subtitle: Text(s.t('token.forceCombatHint'), style: const TextStyle(fontSize: 11)),
                  value: t.forceCombat,
                  onChanged: (v) {
                    t.forceCombat = v;
                    changed();
                  },
                ),
              if (!t.isPlayer) ...[
              const Divider(),
              Text(s.t('token.path', {'n': '${t.path.length}'}), style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(s.t('token.pathHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: Text(s.t('token.addPath')),
                  onPressed: () {
                    if (t.path.isEmpty || t.path.last != Point(t.x, t.y)) t.path.add(Point(t.x, t.y));
                    t.pathIndex = t.path.length - 1;
                    changed();
                  },
                ),
                if (t.path.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.wrong_location_outlined),
                    label: Text(s.t('token.clearPath')),
                    onPressed: () {
                      t.path.clear();
                      t.pathIndex = 0;
                      changed();
                    },
                  ),
              ]),
              ],
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
        );
      }),
    );
    _menuToken = null;
    if (mounted) setState(() {});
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


/// Arrasto de uma ficha da barra lateral para o mapa (cria o token do personagem).
class CharacterDrag {
  const CharacterDrag(this.characterId);
  final String characterId;
}

/// Cor da disposição: aliado verde, hostil vermelho, neutro amarelo.
Color dispositionColor(String d) => switch (d) {
      'player' => const Color(0xFF3D8BFF),
      'friendly' => const Color(0xFF4CD964),
      'hostile' => const Color(0xFFE5332A),
      _ => const Color(0xFFF2C94C),
    };

/// Ícone da iluminação do mapa: sol, meio sol (penumbra) e sol apagado (escuro).
IconData ambientIcon(Ambient a) => switch (a) {
      Ambient.bright => Icons.wb_sunny,
      Ambient.dim => Icons.wb_twilight,
      Ambient.dark => Icons.wb_sunny_outlined,
    };

/// Caminho programado do token selecionado (pontos numerados ligados).
class _PathPainter extends CustomPainter {
  _PathPainter({required this.map, required this.token});
  final TableMap map;
  final MapToken token;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [for (final p in token.path) map.center(p.x, p.y)];
    final line = Paint()
      ..color = const Color(0xFF5CE1E6).withValues(alpha: 0.8)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < pts.length; i++) {
      canvas.drawLine(pts[i], pts[(i + 1) % pts.length], line);
    }
    for (var i = 0; i < pts.length; i++) {
      canvas.drawCircle(pts[i], 9, Paint()..color = const Color(0xFF0B3A40));
      final tp = TextPainter(
        text: TextSpan(text: '${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pts[i] - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _PathPainter old) => true;
}


/// Caveira simples desenhada em código (token caído ou morto).
class _SkullPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide * 0.26;
    final bone = Paint()..color = const Color(0xFF8E8E93);
    canvas.drawCircle(c.translate(0, -r * 0.15), r, bone);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: c.translate(0, r * 0.8), width: r * 1.1, height: r * 0.7), Radius.circular(r * 0.15)),
      bone,
    );
    final hole = Paint()..color = Colors.black;
    canvas.drawCircle(c.translate(-r * 0.42, -r * 0.1), r * 0.27, hole);
    canvas.drawCircle(c.translate(r * 0.42, -r * 0.1), r * 0.27, hole);
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy + r * 0.2)
        ..lineTo(c.dx - r * 0.12, c.dy + r * 0.42)
        ..lineTo(c.dx + r * 0.12, c.dy + r * 0.42)
        ..close(),
      hole,
    );
    final teeth = Paint()
      ..color = Colors.black
      ..strokeWidth = 1.2;
    for (final dx in [-0.25, 0.0, 0.25]) {
      canvas.drawLine(c.translate(r * dx, r * 0.55), c.translate(r * dx, r * 1.1), teeth);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}


/// Anel de PV ao redor do token: fundo preto e arco colorido (verde → amarelo
/// → vermelho) do topo no sentido horário, encolhendo no anti-horário.
class _HpRingPainter extends CustomPainter {
  _HpRingPainter(this.ratio);
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 5.0;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.shortestSide / 2 - w / 2 - 1);
    canvas.drawArc(rect, 0, 2 * pi, false,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = w);
    if (ratio <= 0) return;
    final color = ratio > 0.5
        ? Color.lerp(const Color(0xFFF2D21B), const Color(0xFF2EB82E), (ratio - 0.5) * 2)!
        : Color.lerp(const Color(0xFFE5332A), const Color(0xFFF2D21B), ratio * 2)!;
    canvas.drawArc(rect, -pi / 2, 2 * pi * ratio, false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = w - 1);
  }

  @override
  bool shouldRepaint(covariant _HpRingPainter old) => old.ratio != ratio;
}
