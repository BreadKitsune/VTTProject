import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior, PointerDeviceKind, kPrimaryMouseButton, kSecondaryMouseButton, kMiddleMouseButton;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../combat/ability_actions.dart' show rollRecharges;
import '../../combat/combat.dart' show creatureImmune;
import '../../combat/movement_modes.dart';
import '../../combat/targeting.dart';
import '../../core/dice.dart';
import '../../core/identity.dart' show PlayerNames;
import '../../core/l10n.dart';
import '../../core/platform.dart';
import '../../core/settings.dart';
import '../../rules/creature_art.dart';
import '../../rules/character.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/rules_engine.dart';
import '../../games/bestiary.dart';
import '../../table/jump.dart';
import '../../table/table_map.dart';
import '../bestiary_panel.dart';
import '../../core/image_store.dart';
import '../items/item_drag.dart';
import '../theme.dart';
import 'liquid_layer.dart';
import 'magic_fx_layer.dart';
import 'draw_hotbar.dart';
import 'grid_pick.dart';
import 'map_draw.dart';
import 'space_backdrop.dart';
import 'table_controller.dart';
import 'table_painter.dart';
import 'tile_textures.dart';
import 'ping_layer.dart';
import 'turn_banner.dart';
import 'view_cull.dart';
import '../widgets/damage_wheel.dart';
import '../widgets/turn_clock.dart';
import '../sheet/attribute_menu.dart';
import 'token_animations.dart';
import 'token_ring.dart';
import 'sensed_marker.dart';
import 'stealth_veil.dart';
import '../../table/stealth.dart';
import '../../rules/creature_traits.dart';
import '../widgets/color_picker.dart';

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
    this.onApplyValue,
    this.onOpenChest,
    this.onOpenSheet,
    this.onRollLine,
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

  /// Mestre: valor de dado arrastado da barra lateral para um token
  /// (dano ou cura de efeitos que a engine não cuida, como armadilhas).
  /// [type] = tipo do dano escolhido no seletor (null = genérico).
  final void Function(MapToken token, int damage, int heal, {String? type})? onApplyValue;

  /// Abre a interface de um baú do mapa (a tela da campanha monta). A mesa
  /// deixa o baú selecionado (contorno branco) até a janela fechar.
  final Future<void> Function(ChestObj chest)? onOpenChest;

  /// Abre a ficha do personagem ligado ao token (anel do token).
  final ValueChanged<Character>? onOpenSheet;

  /// Rolagem de atributo/perícia da ficha feita pelo anel do token.
  final void Function(Character c, String label, StatLine line)? onRollLine;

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

  /// Token com o círculo de opções aberto (fechado ao trocar de seleção).
  String? _ringOpenFor;

  /// Token com a roda de condições aberta (no lugar do anel).
  String? _wheelToken;
  String? _notifiedToken;
  final _transform = TransformationController();
  late final _vp = TableViewport(_transform);
  final _roller = DiceRoller();

  // Régua (botão da barra ou Alt) e seleção múltipla do mestre.
  bool _altDown = false;
  Point<int>? _rulerFrom, _rulerTo;
  Offset? _rulerDown; // onde o botão desceu (ponto A da régua)
  final Set<String> _multi = {};
  Offset? _boxA, _boxB;
  /// Régua ligada: pelo botão da barra (só no modo "ligada") ou segurando
  /// Alt (fora do modo "desligada"; José, 31/12).
  bool get _rulerOn => switch (AppSettingsScope.of(context).rulerMode) {
        'off' => false,
        'hotkey' => _altDown,
        _ => ctl.ruler || _altDown,
      };
  bool get _toolActive => widget.isDm && ctl.tool != TableTool.move;

  // Arrasto de itens no chão (mestre): id da pilha e posição em pixels.
  String? _dragDrop;
  Offset? _dragDropPos;

  // Arrasto de token.
  String? _dragToken;
  Point<int>? _dragStart;

  /// Mapa sem grid: centro exato do token no começo do arrasto e destino
  /// livre do movimento em andamento (o resto das regras usa a casa).
  Offset? _dragFrom, _freeTo;
  bool get _free => map.gridless && !map.hex;
  /// Posição do token arrastado: muda a cada movimento do ponteiro e só o
  /// token e a régua escutam (a mesa não é reconstruída a cada quadro).
  final ValueNotifier<Offset?> _dragPosN = ValueNotifier<Offset?>(null);
  static final ValueNotifier<Offset?> _noDrag = ValueNotifier<Offset?>(null);
  Offset? get _dragPos => _dragPosN.value;
  set _dragPos(Offset? v) => _dragPosN.value = v;

  // Centralização: ao abrir a campanha e quando o mapa muda.
  String? _centeredFor;
  Size _viewport = Size.zero;

  /// Dedos na tela (celular): a vista só anda com dois (José, 30/12).
  int _touches = 0;

  /// Zoom pelos botões (celular): em volta do centro da tela.
  void _zoomBy(double f) {
    final m = _transform.value.clone();
    final s = m.getMaxScaleOnAxis();
    final to = (s * f).clamp(0.25, 3.0);
    final k = to / s;
    final c = Offset(_viewport.width / 2, _viewport.height / 2);
    _transform.value = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..scaleByDouble(k, k, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1)
      ..multiply(m);
    _onViewMoved();
  }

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

  /// Computador: o mouse está sobre algo que dá para usar agora (porta ao
  /// alcance): aparece o ícone de interação ao lado do cursor.
  bool _canInteract = false;
  final _interactPos = ValueNotifier<Offset?>(null);
  static final _pointerDevice = Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  void _hoverInteract(Offset local) {
    var can = false;
    if (_pointerDevice && !_editing && ctl.targeting == null && !_rulerOn) {
      final door = map.doorAt(local, tol: 16);
      if (door != null && door.openable && !(door.locked && !door.open)) {
        can = widget.isDm ||
            map.tokens.any((t) => _characterOf(t)?.owner == widget.playerName && map.nearDoor(door, t.x, t.y));
      }
      final cc = map.cellAt(local);
      final chest = door == null ? map.chestAt(cc.x, cc.y) : null;
      if (chest != null) can = widget.isDm || _reachesChest(chest);
    }
    _interactPos.value = can ? local : null;
    if (can != _canInteract) setState(() => _canInteract = can);
  }
  final _mapKey = GlobalKey();

  // Luz (estilo Minecraft), recalculada só quando o mapa ou as tochas mudam.
  String? _lightKey;
  Uint8List? _lightCache;

  // Caminhos programados: passo automático a cada 6 s na exploração.
  Timer? _pathTimer;

  String? _visKey;
  Set<int>? _visCache;

  /// Sentidos de cada token que agem na mesa além da visão (preciso,
  /// impreciso, sem visão), lidos em [_syncSenses].
  final Map<String, List<TraitMention>> _tableSenses = {};
  List<List<Offset>>? _visPolys;

  /// Rascunho do editor de mapas por camadas (paleta).
  late final MapDrawSession _draw = MapDrawSession(ctl)
    ..onMessage = ((key) => _snack(context.tr(key)))
    ..onEditDoor = _editDoor
    ..onEditChest = _openChest;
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
    ctl.requestNextTurn = _nextTurn;
    ctl.fallCheck = _fallCheck;
    _transform.value = Matrix4.identity()..scaleByDouble(0.9, 0.9, 1, 1);
    _transform.addListener(_onViewMoved);
    HardwareKeyboard.instance.addHandler(_onKey);
    // Janela perdeu o foco (Alt+Tab): o Alt solto pode não chegar, então a
    // régua do Alt desliga aqui (José, 31/12: régua "presa" ligada).
    _life = AppLifecycleListener(onInactive: _releaseAlt, onHide: _releaseAlt, onPause: _releaseAlt);
    if (widget.isDm) {
      // Alinhado ao relógio do sistema (múltiplos de 6 s), igual ao relógio
      // de turno da hotbar: a volta completa coincide com o passo da patrulha.
      final wait = 6000 - DateTime.now().millisecondsSinceEpoch % 6000;
      _pathTimer = Timer(Duration(milliseconds: wait), () {
        if (!mounted) return;
        void step() {
          if (!mounted || TurnClock.paused) return;
          if (widget.mode == TableMode.exploration && _dragToken == null) {
            _stepPaths();
            // Efeitos de magia contam os turnos pelo mesmo relógio (6 s).
            if (map.hasFx && map.tickFx()) ctl.save();
            if (widget.isDm) ctl.onClockTick?.call();
          }
          _rechargeTick();
        }

        step();
        _pathTimer = Timer.periodic(const Duration(seconds: 6), (_) => step());
      });
    }
  }

  AppLifecycleListener? _life;

  void _releaseAlt() {
    if (!_altDown || !mounted) return;
    setState(() {
      _altDown = false;
      if (!ctl.ruler) _rulerFrom = _rulerTo = null;
    });
  }

  @override
  void dispose() {
    _life?.dispose();
    _dragPosN.dispose();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _transform.removeListener(_onViewMoved);
    _pathTimer?.cancel();
    _pingTimer?.cancel();
    ctl.removeListener(_onController);
    _draw.dispose();
    _interactPos.dispose();
    super.dispose();
  }

  // ------------------------------------------------- Só o que está na tela

  /// Tokens fora da tela (com folga) não são montados. Ao arrastar/ampliar a
  /// vista, só redesenha a mesa quando o conjunto de tokens à vista muda.
  String _shownSig = '';

  bool _tokenOnScreen(MapToken t, Rect? view) {
    if (view == null || t.id == _dragToken || t.id == _selectedToken || _multi.contains(t.id)) return true;
    const c = TableMap.cell;
    final center = _tokenCenter(t);
    // Token que acabou de mudar de casa fica montado até a animação acabar
    // (anda primeiro, depois some se saiu da vista).
    final last = _lastCenter[t.id];
    if (last == null || last.$1 != center) {
      if (last != null) _movedAt[t.id] = DateTime.now();
      _lastCenter[t.id] = (center, last?.$1 ?? center);
    }
    final moved = _movedAt[t.id];
    if (moved != null && DateTime.now().difference(moved) < _moveKeep) {
      final from = _lastCenter[t.id]!.$2;
      if (view.overlaps(Rect.fromCenter(center: from, width: c * t.footW, height: c * t.footH))) return true;
    }
    return view.overlaps(Rect.fromCenter(center: center, width: c * t.footW, height: c * t.footH));
  }

  /// Centro atual e o anterior de cada token, e quando mudou de casa.
  final Map<String, (Offset, Offset)> _lastCenter = {};
  final Map<String, DateTime> _movedAt = {};

  /// Tempo da animação mais longa de andar (salto e escavação incluídos).
  static const _moveKeep = Duration(milliseconds: 1600);

  String _onScreenSig() {
    final v = _vp.scene(margin: 160);
    if (v == null) return '*';
    final b = StringBuffer();
    for (final t in map.tokens) {
      if (_tokenOnScreen(t, v)) b.write('${t.id},');
    }
    return b.toString();
  }

  void _onViewMoved() {
    if (!mounted) return;
    final sig = _onScreenSig();
    if (sig != _shownSig) setState(() {});
  }

  /// Alt segurado liga a régua. Confere também pelo estado do teclado (ao
  /// mexer o mouse), porque o Windows às vezes engole o aperto ou a soltura
  /// do Alt (Alt+Tab, janela sem foco).
  void _syncAlt() {
    final kb = HardwareKeyboard.instance;
    // AltGr (teclado ABNT2: Ctrl+Alt) não liga a régua.
    final down = kb.isAltPressed && !kb.isControlPressed;
    if (down == _altDown || !mounted) return;
    setState(() {
      _altDown = down;
      if (!down && !ctl.ruler) _rulerFrom = _rulerTo = null;
    });
  }

  /// Ctrl+C copia o token selecionado; Ctrl+V cola na casa mais próxima do
  /// mouse. Só o mestre, e nunca enquanto digita num campo de texto.
  bool _onKey(KeyEvent event) {
    // Alt segurado: régua de distância (todos).
    if (mounted &&
        (event.logicalKey == LogicalKeyboardKey.altLeft || event.logicalKey == LogicalKeyboardKey.altRight)) {
      // AltGr (Ctrl+Alt no Windows) é para digitar, não para a régua.
      final down = event is! KeyUpEvent && !HardwareKeyboard.instance.isControlPressed;
      if (down != _altDown) {
        setState(() {
          _altDown = down;
          if (!down && !ctl.ruler) _rulerFrom = _rulerTo = null;
        });
      }
      return false;
    }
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
          if (map.canEnter(x, y, translucent: translucent) &&
              !map.tokens.any((t) => t.covers(x, y))) {
            return Point(x, y);
          }
        }
      }
    }
    return null;
  }

  /// Valor de dado solto num token de criatura/personagem: pergunta se é
  /// dano ou cura. Botão direito ou o X (canto superior esquerdo) cancelam.
  Future<void> _dropDiceValue(int value, Offset global) async {
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || widget.onApplyValue == null) return;
    final cell = _cellAt(box.globalToLocal(global));
    final t = map.tokens.where((t) => t.covers(cell.x, cell.y)).lastOrNull;
    if (t == null || (t.creature == null && t.characterId == null)) return;
    final heal = await showDialog<bool>(
      context: context,
      builder: (ctx) => Listener(
        // Botão direito em qualquer lugar cancela.
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.mouse && (e.buttons & kSecondaryMouseButton) != 0) Navigator.pop(ctx);
        },
        child: AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(8, 8, 24, 0),
          title: Row(children: [
            IconButton(
              tooltip: ctx.tr('common.cancel'),
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(ctx),
            ),
            const SizedBox(width: 4),
            Expanded(child: Text('${t.name} · $value')),
          ]),
          content: Text(ctx.tr('dice.dropAsk', {'n': '$value', 'name': t.name})),
          actions: [
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: HubColors.ember),
              onPressed: () => Navigator.pop(ctx, false),
              icon: const Icon(Icons.heart_broken),
              label: Text(ctx.tr('dice.damage')),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E9E5B)),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.healing),
              label: Text(ctx.tr('dice.heal')),
            ),
          ],
        ),
      ),
    );
    if (heal == null || !mounted) return;
    if (heal) {
      widget.onApplyValue!(t, 0, value);
      return;
    }
    // Dano: escolhe o tipo no seletor radial em volta do ponto solto.
    final type = await showDamageTypeWheel(context, at: global, types: (widget.engine.system.raw['damageTypes'] as Map?) ?? const {});
    if (type == null || !mounted) return;
    widget.onApplyValue!(t, value, 0, type: type.isEmpty ? null : type);
  }

  /// Criatura solta do compêndio: vira token na casa sob o ponteiro.
  /// Mestre: item arrastado do compêndio vira uma pilha no chão da casa.
  void _dropCompendiumItem(ItemDrag drag, Offset global) {
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final cell = _cellAt(box.globalToLocal(global));
    if (map.dropItem(cell.x, cell.y, drag.build()) != null) ctl.save();
  }

  // ------------------------------------------------------ Tokens em branco

  /// Mestre soltou o peão: escolhe formato, título e imagem; o token vira
  /// um objeto (sem ficha, fora do combate, só o mestre move).
  Future<void> _dropBlank(Offset global) async {
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final spot = _freeSpotNear(_cellAt(box.globalToLocal(global)));
    if (spot == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('table.noSpace'))));
      return;
    }
    final t = MapToken(id: TableMap.newId(), name: '', x: spot.x, y: spot.y, shape: 'circle', disposition: 'neutral', color: 0xFF6B6B6B);
    if (!await _blankDialog(t, creating: true) || !mounted) return;
    map.tokens.add(t);
    _selectedToken = t.id;
    ctl.save();
  }

  /// Toque duplo do mestre num token em branco: editar ou apagar.
  Future<void> _editBlank(MapToken t) async {
    _selectToken(t);
    await _blankDialog(t, creating: false);
    if (mounted) ctl.save();
  }

  /// Configuração simples do token em branco. True = confirmou.
  Future<bool> _blankDialog(MapToken t, {required bool creating}) async {
    final s = context.strings;
    final title = TextEditingController(text: t.name);
    var shape = t.shape ?? 'circle';
    var image = t.image;
    var color = t.color;
    var w = t.footW, h = t.footH;
    const colors = [0xFF6B6B6B, 0xFF8B5A2B, 0xFF2F6B3A, 0xFF2F4F8B, 0xFF8B1E1E, 0xFFB0812F];
    const maxC = MapToken.maxBlankCells;
    Widget stepper(String key, int v, ValueChanged<int> set) => Row(mainAxisSize: MainAxisSize.min, children: [
          Text(s.t(key)),
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove), onPressed: v <= 1 ? null : () => set(v - 1)),
          Text('$v', key: ValueKey('blank-$key'), style: const TextStyle(fontWeight: FontWeight.w800)),
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add), onPressed: v >= maxC ? null : () => set(v + 1)),
        ]);
    // Celular (José, 30/12: seletor de cores amassado): tela cheia, em duas
    // colunas quando deitado; no PC continua o diálogo.
    List<Widget> left(StateSetter setLocal) => [
          TextField(
            key: const ValueKey('blank-title'),
            controller: title,
            autofocus: !phoneLayout,
            maxLength: 40,
            decoration: InputDecoration(labelText: s.t('blank.title')),
          ),
          Text(s.t('blank.shape'), style: const TextStyle(color: HubColors.textMuted)),
          const SizedBox(height: 4),
          SegmentedButton<String>(
            segments: [
              for (final sh in MapToken.blankShapes)
                ButtonSegment(
                  value: sh,
                  icon: SizedBox(width: 18, height: 18, child: CustomPaint(painter: BlankShapePainter(sh, const Color(0xFFD9C48F)))),
                  label: Text(s.t('blank.shape.$sh')),
                ),
            ],
            selected: {shape},
            onSelectionChanged: (v) => setLocal(() => shape = v.first),
          ),
          const SizedBox(height: 10),
          Text(s.t('blank.size', {'max': '$maxC'}), style: const TextStyle(color: HubColors.textMuted)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (var n = 1; n <= maxC; n++)
              ChoiceChip(
                key: ValueKey('blank-size-$n'),
                label: Text('$n×$n'),
                selected: w == n && h == n,
                onSelected: (_) => setLocal(() => w = h = n),
              ),
          ]),
          Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            stepper('blank.width', w, (v) => setLocal(() => w = v)),
            stepper('blank.height', h, (v) => setLocal(() => h = v)),
          ]),
        ];
    List<Widget> right(StateSetter setLocal) => [
          ColorSwatchPicker(
            colors: colors,
            value: color,
            dot: phoneLayout ? 30 : 26,
            ring: Colors.white,
            keyPrefix: 'blank-color',
            onChanged: (c) => setLocal(() => color = c),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Color(color),
                borderRadius: BorderRadius.circular(6),
                image: image != null && File(image!).existsSync() ? DecorationImage(image: FileImage(File(image!)), fit: BoxFit.cover) : null,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.image_outlined),
                label: Text(s.t('blank.image'), overflow: TextOverflow.ellipsis),
                onPressed: () async {
                  final dest = await ImageStore.pickAndImport('tokens');
                  if (dest != null) setLocal(() => image = dest);
                },
              ),
            ),
            if (image != null) IconButton(icon: const Icon(Icons.close), onPressed: () => setLocal(() => image = null)),
          ]),
          const SizedBox(height: 6),
          Text(s.t('blank.hint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ];
    Widget column(List<Widget> children) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    Widget delete(BuildContext ctx) => TextButton(
          onPressed: () => Navigator.pop(ctx, 'delete'),
          child: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
        );
    Widget confirm(BuildContext ctx) =>
        FilledButton(key: const ValueKey('blank-ok'), onPressed: () => Navigator.pop(ctx, 'ok'), child: Text(s.t('common.confirm')));
    final ok = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => phoneLayout
            ? Dialog.fullscreen(
                child: Scaffold(
                  appBar: AppBar(
                    leading: IconButton(icon: const Icon(Icons.close), tooltip: s.t('common.cancel'), onPressed: () => Navigator.pop(ctx)),
                    title: Text(s.t(creating ? 'blank.new' : 'blank.edit')),
                    actions: [if (!creating) delete(ctx), confirm(ctx), const SizedBox(width: 8)],
                  ),
                  body: SafeArea(
                    top: false,
                    child: LayoutBuilder(
                      builder: (_, box) => box.maxWidth > box.maxHeight
                          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 8, 8, 16), child: column(left(setLocal)))),
                              const VerticalDivider(width: 1),
                              Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(8, 12, 16, 16), child: column(right(setLocal)))),
                            ])
                          : SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                              child: column([...left(setLocal), const SizedBox(height: 12), ...right(setLocal)]),
                            ),
                    ),
                  ),
                ),
              )
            : AlertDialog(
                scrollable: true,
                title: Text(s.t(creating ? 'blank.new' : 'blank.edit')),
                content: SizedBox(width: 380, child: column([...left(setLocal), const SizedBox(height: 10), ...right(setLocal)])),
                actions: [
                  if (!creating) delete(ctx),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
                  confirm(ctx),
                ],
              ),
      ),
    );
    final name = title.text.trim();
    title.dispose();
    if (ok == 'delete') {
      map.tokens.remove(t);
      if (_selectedToken == t.id) _selectedToken = null;
      return true;
    }
    if (ok != 'ok') return false;
    t
      ..name = name
      ..shape = shape
      ..image = image
      ..color = color;
    // Tamanho novo: puxa para dentro do mapa; se bater em outro token, fica o antigo.
    final oldW = t.cellsW, oldH = t.cellsH, oldX = t.x, oldY = t.y;
    t
      ..cellsW = w
      ..cellsH = h
      ..x = t.x.clamp(0, max(0, map.width - w))
      ..y = t.y.clamp(0, max(0, map.height - h));
    if (_occupied(t, t.x, t.y)) {
      t
        ..cellsW = oldW
        ..cellsH = oldH
        ..x = oldX
        ..y = oldY;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('blank.noRoom'))));
    }
    if (image != null) _imageExists.remove(image);
    return true;
  }

  /// Desenho do token em branco: círculo, quadrado ou hexágono, com a cor
  /// ou a imagem escolhida e o título embaixo.
  Widget _blankAvatar(MapToken t, double boxW, double boxH, bool selected) {
    final img = t.image != null && _hasImage(t.image!) ? t.image : null;
    final w = boxW - 6, h = boxH - 6;
    Widget face = Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: Color(t.color),
        image: img == null ? null : DecorationImage(image: FileImage(File(img)), fit: BoxFit.cover),
      ),
    );
    face = ClipPath(clipper: BlankShapeClipper(t.shape!), child: face);
    return SizedBox(
      width: w,
      height: h,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        if (selected)
          Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              shape: t.shape == 'square' || w != h ? BoxShape.rectangle : BoxShape.circle,
              boxShadow: const [BoxShadow(color: HubColors.gold, blurRadius: 10, spreadRadius: 2)],
            ),
          ),
        face,
        IgnorePointer(child: CustomPaint(size: Size(w, h), painter: BlankShapePainter(t.shape!, selected ? HubColors.gold : Colors.black87, stroke: true))),
        if (t.name.isNotEmpty)
          Positioned(
            bottom: -14,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(4)),
                child: Text(t.name, style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
      ]),
    );
  }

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
      // NPC criado com imagem de token.
      image: creature['tokenImage'] is String && File('${creature['tokenImage']}').existsSync() ? '${creature['tokenImage']}' : null,
    );
    map.tokens.add(t);
    _selectedToken = t.id;
    ctl.save();
  }

  String? _drawFor;
  void _onController() {
    // Rascunho do editor some ao trocar de mapa ou de ferramenta.
    if (_draw.busy && (ctl.tool != TableTool.draw || _drawFor != ctl.activeId)) _draw.cancel();
    _drawFor = ctl.activeId;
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
        if (widget.mode != TableMode.exploration) {
          // Turnos ou combate: nova ordem de iniciativa.
          _rollInitiative();
          _tickGmBonuses(start: true);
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
    // Invocação: quem invocou move, no turno dele (com o movimento dela).
    final master = _summonerOf(t);
    if (master != null) {
      if (master.owner != widget.playerName) return false;
      if (widget.mode == TableMode.exploration) return true;
      final mt = map.tokens.where((x) => x.characterId == master.id).firstOrNull;
      return mt != null && _isCurrentTurn(mt) && ((_creatureUsed(t)['moveLeft'] as num?) ?? 0) > 0;
    }
    final c = _characterOf(t);
    if (c == null || c.owner != widget.playerName) return false;
    if (widget.mode == TableMode.exploration || _outsideCombat(t)) return true;
    return _isCurrentTurn(t) && (c.actionsUsed['moveLeft'] ?? 0) > 0;
  }

  /// Ficha de quem invocou o token (null = não é invocação).
  Character? _summonerOf(MapToken t) {
    final id = t.creature?['summoner'];
    return id == null ? null : widget.characters.where((c) => c.id == id).firstOrNull;
  }

  /// É a vez deste token (turnos/combate)?
  bool _isCurrentTurn(MapToken t) {
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().toList();
    if (order.isEmpty) return false;
    return order[((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1)]['tokenId'] == t.id;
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

  /// Altura de onde se olha o mapa (pontes mais altas viram penumbra). Mestre:
  /// a escolhida no seletor de altitude. Jogador: o token dele selecionado,
  /// ou o mais alto dos seus.
  int? _viewLevel(TableMap m) {
    if (m.bridges.isEmpty) return null;
    // Turnos/combate: a altura acompanha o jogador da vez, para todos (o
    // mestre também); na vez de outro token, o ponto mais alto dos jogadores.
    if (widget.mode != TableMode.exploration && ctl.followTurn) {
      final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().toList();
      if (order.isNotEmpty) {
        final id = order[((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1)]['tokenId'];
        final cur = m.tokens.where((t) => t.id == id).firstOrNull;
        if (cur != null && _isPlayerToken(cur)) return m.tokenLevel(cur);
        final top = _playersTop(m);
        if (top != null) return top;
      }
    }
    if (widget.isDm && !_playerView) {
      return switch (ctl.viewMode) {
        'ground' => 0,
        'top' => null,
        'players' => _playersTop(m),
        _ => ctl.viewLevel,
      };
    }
    final mine = m.tokens.where((t) => _characterOf(t)?.owner == widget.playerName || (widget.isDm && t.isPlayer)).toList();
    if (mine.isEmpty) return null;
    final sel = mine.where((t) => t.id == _selectedToken).firstOrNull;
    if (sel != null) return m.tokenLevel(sel);
    return mine.map(m.tokenLevel).reduce(max);
  }

  /// Ponto mais alto onde há um token de jogador (null sem jogadores).
  int? _playersTop(TableMap m) {
    final ps = m.tokens.where(_isPlayerToken).toList();
    return ps.isEmpty ? null : ps.map(m.tokenLevel).reduce(max);
  }

  /// Tokens de personagem: a luz vem das fontes acesas equipadas na ficha
  /// (tocha, lamparina, lanterna). Com luz na mão, ninguém fica escondido.
  void _syncTorches() {
    for (final t in map.tokens) {
      _syncSenses(t);
      if (t.characterId == null) continue;
      final ch = _characterOf(t);
      if (ch == null) continue;
      t.torch = false;
      t.itemLight = ch.heldLight;
      if (t.itemLight > 0) ch.tags.remove('hiding');
    }
  }

  /// Visões especiais que a criatura (bestiário) ou a ficha (ancestralidade,
  /// talentos) dizem ter entram sozinhas no token. O mestre pode aumentar o
  /// alcance no menu do token, mas não deixar abaixo do que a ficha dá.
  void _syncSenses(MapToken t) {
    final ch = _characterOf(t);
    final senses = ch != null
        ? [for (final x in widget.engine.sensesOf(ch)) ('${x['sense']}', (x['range'] as num?) == null ? null : (x['range'] as num) / 1.5 * 5)]
        : parseSensesText('${t.creature?['senses'] ?? ''}');
    final table = ch != null
        ? [
            for (final (id, ft) in senses)
              if (creatureTraitOf(id, kind: 'sense') case final tr? when const {SenseUse.precise, SenseUse.imprecise, SenseUse.blind}.contains(tr.use))
                TraitMention(id, tr, ft?.round()),
          ]
        : tableSensesIn('${t.creature?['senses'] ?? ''}');
    if (table.isEmpty) {
      _tableSenses.remove(t.id);
    } else {
      _tableSenses[t.id] = table;
    }
    if (senses.isEmpty) return;
    final s = sightFromSenses(senses);
    t.darkvision = max(t.darkvision, s.dark);
    t.devilSight = max(t.devilSight, s.devil);
    t.trueSight = max(t.trueSight, s.truth);
  }

  /// Visão verdadeira desfaz na hora o disfarce de quem entra no alcance.
  void _trueSightReveal() {
    final seers = map.tokens.where((t) => t.trueSight > 0).toList();
    if (seers.isEmpty) return;
    var changed = false;
    for (final t in map.tokens) {
      if (!seers.any((v) => v.id != t.id && map.within(v.x, v.y, t.x, t.y, v.trueSight))) continue;
      final ch = _characterOf(t);
      final cr = t.creature;
      if (ch != null && (ch.condition('disguised') != null || ch.form?['kind'] == 'disguise')) {
        widget.engine.setConditionValue(ch, 'disguised', 0);
        if (ch.form?['kind'] == 'disguise') ch.form = null;
      } else if (ch == null && cr != null && ((cr['conditions'] as Map?)?.containsKey('disguised') ?? false)) {
        cr['conditions'] = Map<String, dynamic>.from(cr['conditions'] as Map)..remove('disguised');
      } else {
        continue;
      }
      changed = true;
      widget.onLog({'label': t.name, 'expr': context.tr('sight.disguiseBroken'), 'total': '👁', 'detail': ''});
    }
    if (changed) WidgetsBinding.instance.addPostFrameCallback((_) => ctl.save());
  }

  /// Personagem na água: tochas e lamparinas a óleo acesas apagam (cristais
  /// e lanternas não). Registra no histórico e salva depois do quadro.
  void _douseInWater() {
    var changed = false;
    for (final t in map.tokens) {
      if (t.characterId == null || !map.waterAt(t.x, t.y)) continue;
      final ch = _characterOf(t);
      if (ch == null || douseFlames(ch) == 0) continue;
      changed = true;
      widget.onLog({'label': t.name, 'expr': context.tr('light.doused'), 'total': '💧', 'detail': ''});
    }
    if (changed) WidgetsBinding.instance.addPostFrameCallback((_) => ctl.save());
  }

  /// Nível de luz por casa (null com o mapa claro). Cache por versão do mapa e
  /// posição das tochas: arrastar tokens sem luz não recalcula nada.
  Uint8List? _lightNow() {
    if (map.ambient == Ambient.bright) return null;
    _syncTorches();
    final key =
        '${map.layerSig}|${ctl.activeId}|${map.ambient.name}|${map.lights.map((l) => '${l.x},${l.y},${l.radius}').join(';')}|${map.tokens.where((t) => t.light > 0).map((t) => '${t.x},${t.y},${t.light}').join(';')}';
    if (key == _lightKey && _lightCache != null) return _lightCache;
    _lightKey = key;
    return _lightCache = lightLevels(map);
  }

  /// Luz em cima do token: quem leva uma luz acesa está sempre em luz plena
  /// (nunca na meia-luz que permite o ataque surpresa).
  String _bandOf(MapToken t) =>
      map.ambient == Ambient.bright || t.light > 0 ? 'bright' : lightBand(_lightAt(t.x, t.y));

  int _lightAt(int x, int y) {
    final l = _lightNow();
    return l == null ? 15 : l[map.key(x, y)];
  }

  /// Token de jogador (ficha de alguém que não é o mestre).
  /// Cor do perfil do dono do token (jogador), se houver.
  Color? _ownerColor(MapToken t) {
    final owner = _characterOf(t)?.owner;
    if (owner == null || owner == 'DM') return null;
    final v = PlayerNames.colorOf(owner);
    return v == null ? null : Color(v);
  }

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

  /// Casas vistas só pela visão no escuro (preto e branco), junto da visão.
  Set<int>? _monoCache;

  /// Casas na visão verdadeira (cor normal mesmo no escuro).
  Set<int>? _clearCache;

  Set<int>? _visibleNow() {
    if (!map.fog) return null;
    // Quem não tem visão não revela o mapa (só os outros sentidos dele).
    final viewers = _viewers.where((t) => !_blindViewer(t)).toList();
    if (viewers.isEmpty) return _playerView ? <int>{} : null;
    final key =
        '${map.layerSig}|${map.fog}|${map.fxSig}|${ctl.activeId}|${viewers.map((t) => '${t.id}@${t.x},${t.y},${t.darkvision},${t.magicSight}').join(';')}|$_lightKey';
    if (key == _visKey && _visCache != null) return _visCache;
    final v = visibleCells(map, viewers, light: _lightNow(), lowLight: _nightVision);
    _monoCache = monoCells(map, viewers, v, _lightNow());
    _clearCache = trueSightCells(map, viewers, v);
    map.explored.addAll(v);
    _visKey = key;
    _visPolys = map.walls.isEmpty && map.doors.isEmpty
        ? null
        : [for (final t in viewers) map.geo.visibility(map.center(t.x, t.y), map.pixelRect)];
    return _visCache = v;
  }

  bool _hasImage(String path) => _imageExists[path] ??= File(path).existsSync();

  // ---------------------------------------------------------------- Ferramentas

  Point<int> _cellAt(Offset local) => map.cellAt(local);

  bool get _editing => widget.isDm && (ctl.tool != TableTool.move || ctl.editMode);

  /// Celular: põe o token escolhido (peão) onde se tocou.
  bool _placeAt(Offset local) {
    final p = ctl.placing;
    if (p == null) return false;
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return true;
    final global = box.localToGlobal(local);
    ctl.setPlacing(null);
    if (p is BlankTokenDrag) unawaited(_dropBlank(global));
    if (p is CharacterDrag) _dropCharacter(p.characterId, global);
    if (p is CreatureDrag) _dropCreature(p.creature, global);
    return true;
  }

  void _applyTool(Offset local) {
    if (_placeAt(local)) return;
    final c = _cellAt(local);
    if (ctl.targeting != null) {
      ctl.targeting!.jump != null ? _jumpTap(c) : _areaTap(c);
      return;
    }
    if (!_editing) {
      final door = map.doorAt(local, tol: 16);
      if (door != null && _useDoor(door)) return;
      final chest = map.chestAt(c.x, c.y);
      if (chest != null && _useChest(chest)) return;
      setState(() {
        _selectedToken = null;
        _multi.clear();
      });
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
      case TableTool.draw:
        return;
    }
    ctl.touch();
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));

  /// Toque numa porta fora do editor. Mestre abre/fecha qualquer porta;
  /// jogador só a até 1 casa de um token seu, e se a porta abrir e não
  /// estiver trancada.
  bool _useDoor(DoorObj d) {
    if (widget.isDm) {
      ctl.toggleDoor(d);
      return true;
    }
    final vis = _visCache;
    final mine = map.tokens.where((t) => _characterOf(t)?.owner == widget.playerName).toList();
    if (mine.isEmpty) return false;
    final c = map.cellAt(d.mid);
    if (vis != null && !vis.contains(map.key(c.x, c.y)) && !mine.any((t) => map.nearDoor(d, t.x, t.y, reach: d.plain ? 2 : 1))) return false;
    // Porta simples do mapa de imagem: até 3 m (2 casas).
    final reach = d.plain ? 2 : 1;
    final near = mine.where((t) => map.nearDoor(d, t.x, t.y, reach: reach)).firstOrNull;
    if (near == null) {
      _snack(context.tr(d.plain ? 'door.tooFarPlain' : 'door.tooFar'));
    } else if (!d.openable) {
      _snack(context.tr('door.stuck'));
    } else if (d.locked && !d.open) {
      _snack(context.tr('door.isLocked'));
    } else if (ctl.onDoorAction?.call(near) ?? true) {
      // Abrir/fechar gasta uma ação do jogador (em turnos).
      ctl.toggleDoor(d);
    }
    return true;
  }

  /// Baú selecionado (contorno branco) enquanto a janela dele está aberta.
  String? _selectedChest;

  /// Algum token do jogador está em alcance corpo a corpo do baú?
  bool _reachesChest(ChestObj c) =>
      map.tokens.any((t) => _characterOf(t)?.owner == widget.playerName && map.nearChest(c, t));

  /// Toque num baú fora do editor: mestre abre qualquer um; jogador só em
  /// alcance corpo a corpo de um token seu (e se o baú está à vista).
  bool _useChest(ChestObj c) {
    if (!widget.isDm) {
      final vis = _visCache;
      if (vis != null && !vis.contains(map.key(c.x, c.y)) && !map.explored.contains(map.key(c.x, c.y))) return false;
      if (!_reachesChest(c)) {
        _snack(context.tr('chest.tooFar'));
        return true;
      }
    }
    _openChest(c);
    return true;
  }

  Future<void> _openChest(ChestObj c) async {
    if (widget.onOpenChest == null) return;
    setState(() => _selectedChest = c.id);
    await widget.onOpenChest!(c);
    if (mounted) setState(() => _selectedChest = null);
  }

  /// Baús desenhados acima do chão e abaixo dos tokens. Jogador: só os que
  /// estão à vista ou em casas já exploradas (estas, apagados).
  /// Árvore vista pelo jogador (casa do tronco à vista ou já explorada).
  bool _treeSeen(TableMap m, TreeObj t, Set<int>? visible) {
    if (!_playerView || visible == null) return true;
    final k = m.key(t.x, t.y);
    return visible.contains(k) || m.explored.contains(k);
  }

  Offset _treeCenter(TableMap m, TreeObj t) => m.center(t.x, t.y) + Offset(t.dx, t.dy) * TableMap.cell;

  /// Troncos (embaixo dos tokens).
  List<Widget> _treeTrunks(TableMap m, Set<int>? visible) {
    if (m.trees.isEmpty) return const [];
    const box = TableMap.cell * treeTrunkCells;
    return [
      for (final t in m.shownTrees)
        if (_treeSeen(m, t, visible) && treeStyle(t.bottom) != null)
          Positioned(
            key: ValueKey('trunk-${t.id}'),
            left: _treeCenter(m, t).dx - box / 2,
            top: _treeCenter(m, t).dy - box / 2,
            width: box,
            height: box,
            child: IgnorePointer(
              child: Transform.rotate(
                angle: t.rot * 2 * pi,
                child: Image.asset(treeStyle(t.bottom)!.trunkAsset, filterQuality: FilterQuality.medium, gaplessPlayback: true),
              ),
            ),
          ),
    ];
  }

  /// A copa fica semitransparente? Mestre: filtro "ver dentro das copas" ou
  /// visão do solo (e no editor de objetos); jogador: algum token dele
  /// embaixo dela.
  bool _canopyThin(TableMap m, TreeObj t, List<MapToken> viewers) {
    if (!_playerView) return ctl.seeCanopies || ctl.viewMode == 'ground' || (ctl.editMode && ctl.layer == EditLayer.object);
    final c = _treeCenter(m, t), r = t.canopy * TableMap.cell / 2;
    return viewers.any((v) => (_tokenCenter(v) - c).distance <= r);
  }

  /// Copas (por cima dos tokens: escondem quem está embaixo).
  List<Widget> _canopies(TableMap m, Set<int>? visible) {
    if (m.trees.isEmpty) return const [];
    final viewers = _playerView ? _viewers.toList() : const <MapToken>[];
    return [
      for (final t in m.shownTrees)
        if (_treeSeen(m, t, visible) && treeStyle(t.top) != null)
          Positioned(
            key: ValueKey('canopy-${t.id}'),
            left: _treeCenter(m, t).dx - t.canopy * TableMap.cell / 2,
            top: _treeCenter(m, t).dy - t.canopy * TableMap.cell / 2,
            width: t.canopy * TableMap.cell,
            height: t.canopy * TableMap.cell,
            child: IgnorePointer(
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 250),
                opacity: _canopyThin(m, t, viewers) ? 0.32 : 1,
                child: Transform.rotate(
                  angle: t.rot * 2 * pi,
                  child: Image.asset(treeStyle(t.top)!.canopyAsset, filterQuality: FilterQuality.medium, gaplessPlayback: true),
                ),
              ),
            ),
          ),
    ];
  }

  /// Mobília (embaixo dos tokens). Jogador: peça com alguma casa à vista
  /// ou já explorada (esta, apagada).
  List<Widget> _furniture(TableMap m, Set<int>? visible) {
    if (m.furniture.isEmpty) return const [];
    final out = <Widget>[];
    for (final f in m.shownFurniture) {
      final def = f.def;
      if (def == null) continue;
      var seen = true;
      if (_playerView && visible != null) {
        final keys = [for (final (x, y) in f.cells) if (m.inside(x, y)) m.key(x, y)];
        seen = keys.any(visible.contains);
        if (!seen && !keys.any(m.explored.contains)) continue;
      }
      final box = max(def.w, def.h) * TableMap.cell;
      final c = m.furnitureCenter(f);
      out.add(Positioned(
        key: ValueKey('furn-${f.id}'),
        left: c.dx - box / 2,
        top: c.dy - box / 2,
        width: box,
        height: box,
        child: IgnorePointer(
          child: Opacity(
            opacity: seen ? 1 : 0.55,
            child: Transform.rotate(
              angle: f.rot * pi / 2,
              child: Image.asset(def.asset, filterQuality: FilterQuality.medium, gaplessPlayback: true),
            ),
          ),
        ),
      ));
    }
    return out;
  }

  List<Widget> _chests(TableMap m, Set<int>? visible) {
    if (m.chests.isEmpty) return const [];
    const size = TableMap.cell;
    final out = <Widget>[];
    for (final c in m.chests) {
      final k = m.key(c.x, c.y);
      final seen = !_playerView || visible == null || visible.contains(k);
      if (!seen && !m.explored.contains(k)) continue;
      if (c.isDrop) {
        // Pilha vazia não brilha (até o mestre retirar do mapa).
        if (c.items.isNotEmpty || c.money > 0) out.add(_dropPile(m, c, seen));
        continue;
      }
      final def = objectDef(c.tile);
      final asset = def == null ? null : (_selectedChest == c.id ? def.openAsset : def.asset);
      final center = m.center(c.x, c.y);
      Widget img(Color? tint) => asset == null
          ? Icon(Icons.inventory_2, size: size * 0.8, color: tint ?? HubColors.gold)
          : Image.asset(asset, width: size, height: size, filterQuality: FilterQuality.medium, color: tint, colorBlendMode: tint == null ? null : BlendMode.srcIn);
      final selected = _selectedChest == c.id;
      out.add(Positioned(
        left: center.dx - size / 2,
        top: center.dy - size / 2,
        width: size,
        height: size,
        child: IgnorePointer(
          child: Opacity(
            opacity: seen ? 1 : 0.55,
            child: Stack(clipBehavior: Clip.none, children: [
              // Contorno branco: a silhueta em branco deslocada em volta.
              if (selected)
                for (final o in const [Offset(-2, 0), Offset(2, 0), Offset(0, -2), Offset(0, 2), Offset(-1.5, -1.5), Offset(1.5, 1.5), Offset(-1.5, 1.5), Offset(1.5, -1.5)])
                  Positioned(left: o.dx, top: o.dy, width: size, height: size, child: img(Colors.white)),
              Positioned.fill(child: img(null)),
            ]),
          ),
        ),
      ));
    }
    return out;
  }

  /// Itens no chão: estrela branca girando com brilho. Toque abre o "baú"
  /// da casa (jogador a até 1,5 m); o mestre arrasta a pilha para outra casa.
  Widget _dropPile(TableMap m, ChestObj c, bool seen) {
    const size = TableMap.cell;
    final dragging = _dragDrop == c.id;
    final center = dragging && _dragDropPos != null ? _dragDropPos! : m.center(c.x, c.y);
    final dm = widget.isDm && !_editing;
    return Positioned(
      key: ValueKey('drop-${c.id}'),
      left: center.dx - size / 2,
      top: center.dy - size / 2,
      width: size,
      height: size,
      child: Opacity(
        opacity: seen ? 1 : 0.5,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _editing ? null : () => _useChest(c),
          onPanStart: dm ? (_) => setState(() {
                _dragDrop = c.id;
                _dragDropPos = m.center(c.x, c.y);
              }) : null,
          onPanUpdate: dm ? (d) => setState(() => _dragDropPos = (_dragDropPos ?? m.center(c.x, c.y)) + d.delta) : null,
          onPanEnd: dm
              ? (_) {
                  final to = _dragDropPos == null ? null : m.cellAt(_dragDropPos!);
                  setState(() {
                    _dragDrop = null;
                    _dragDropPos = null;
                  });
                  if (to == null || !m.inside(to.x, to.y) || (to.x == c.x && to.y == c.y)) return;
                  // Soltou em cima de outra pilha: junta as duas.
                  final other = m.dropAt(to.x, to.y);
                  if (other != null && other != c) {
                    other.items.addAll(c.items);
                    other.money += c.money;
                    other.locked = other.locked || c.locked;
                    other.rev++;
                    m.chests.remove(c);
                  } else {
                    c
                      ..x = to.x
                      ..y = to.y;
                  }
                  ctl.save();
                }
              : null,
          child: Tooltip(
            message: '${c.label(context.strings.language == AppLanguage.pt)} (${c.items.length})',
            waitDuration: const Duration(milliseconds: 500),
            child: DropSparkle(size: size, locked: c.locked, selected: _selectedChest == c.id),
          ),
        ),
      ),
    );
  }

  /// Mestre (camada de objetos, "selecionar"): editar a porta.
  Future<void> _editDoor(DoorObj d) async {
    final s = context.strings;
    final pt = s.language == AppLanguage.pt;
    var openable = d.openable, locked = d.locked, open = d.open, isDouble = d.isDouble, side = d.side;
    var tile = d.tile;
    var thick = d.thickness;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(s.t('door.edit')),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: tile,
                isExpanded: true,
                decoration: InputDecoration(labelText: s.t('editor.texture')),
                items: [
                  for (final t in tilesOf(TileLayer.door))
                    DropdownMenuItem(
                      value: t.id,
                      child: Row(children: [TileSwatch(t.id, size: 22), const SizedBox(width: 8), Text(t.name(pt))]),
                    ),
                ],
                onChanged: (v) => setLocal(() => tile = v!),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t('door.openable')),
                value: openable,
                onChanged: (v) => setLocal(() => openable = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t('door.locked')),
                value: locked,
                onChanged: (v) => setLocal(() => locked = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t('door.open')),
                value: open,
                onChanged: (v) => setLocal(() => open = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t('door.double')),
                value: isDouble,
                onChanged: (v) => setLocal(() => isDouble = v),
              ),
              Builder(builder: (_) {
                // Quem passa pela porta (pelo tamanho dela em % da casa).
                final probe = DoorObj(id: '', tile: tile, a: d.a, b: d.b, thickness: thick);
                final pct = (probe.sizeOfCell(TableMap.cell) * 100).round();
                final biggest = ['large', 'medium', 'small', 'tiny'].where((z) => probe.fits(z, TableMap.cell)).firstOrNull;
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    s.t('door.sizeInfo', {'pct': '$pct', 'who': s.t('door.fits.${biggest ?? 'none'}')}),
                    style: const TextStyle(fontSize: 12, color: HubColors.textMuted),
                  ),
                );
              }),
              Row(children: [
                Text(s.t('editor.thickness')),
                Expanded(
                  child: Slider(
                    value: thick,
                    min: 0.5,
                    max: 3,
                    divisions: 10,
                    label: thick.toStringAsFixed(2),
                    onChanged: (v) => setLocal(() => thick = v),
                  ),
                ),
              ]),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.swap_vert),
                  label: Text(s.t('door.flip')),
                  onPressed: () => setLocal(() => side = -side),
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(s.t('common.save'))),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    ctl.pushUndo();
    if (result == 'delete') {
      map.doors.remove(d);
    } else {
      d
        ..tile = tile
        ..openable = openable
        ..locked = locked
        ..open = open
        ..isDouble = isDouble
        ..side = side
        ..thickness = thick;
    }
    map.layersChanged();
    ctl.save();
  }

  // ---------------------------------------------------------------- Tokens

  /// Modo de movimento atual (voar, nadar, escalar, cavar; null = andando).
  String? _moveMode(MapToken t) => moveModeOf(t, _characterOf(t));

  /// Escavando no combate (ou em turnos): embaixo da terra até o fim do
  /// turno ou até trocar de modo; fica ocultado (teste simples CD 5).
  bool _underground(MapToken t) => widget.mode != TableMode.exploration && _moveMode(t) == 'burrow';

  /// Tamanho (px) do token arrastado que vai escavar até o destino (fora do
  /// combate); null se não for o caso.
  double? _burrowDrag(TableMap m) {
    final t = m.tokens.where((t) => t.id == _dragToken).firstOrNull;
    if (t == null || _flies(t) || _moveMode(t) != 'burrow' || _underground(t)) return null;
    return cellSize * max(t.footW, t.footH);
  }

  /// Sai do solo: volta a andar (fim do turno de quem escavava).
  void _surface(MapToken t) {
    if (_moveMode(t) != 'burrow') return;
    final c = _characterOf(t);
    if (c != null) {
      setCharacterMoveMode(c, null);
    } else {
      t.creature?.remove('moveMode');
    }
  }
  bool _flies(MapToken t) => fliesNow(t, _characterOf(t));
  /// Último salto já visto de cada token (o próximo anima o pulo).
  final Map<String, int> _jumpSeen = {};

  bool _climbs(MapToken t) {
    final c = _characterOf(t);
    return crossesRelief(t, c) || (!_flies(t) && climbsNaturally(widget.engine, t, c));
  }

  /// Escalada automática: casas a mais pelos níveis subidos sem rampa
  /// (cada nível = 1,5 m). Andando por rampa ou cavando não paga.
  int _climbExtra(MapToken t, Point<int> cell) {
    if (!map.hasRelief || _translucent(t) || _flies(t) || _moveMode(t) == 'burrow' || !_climbs(t)) return 0;
    final from = map.tokenLevel(t);
    if (map.walkLevel(t.x, t.y, cell.x, cell.y, size: t.sizeCategory, level: from) != null) return 0;
    final path = map.line(t.x, t.y, cell.x, cell.y);
    var lv = from, up = 0;
    for (var i = 1; i < path.length; i++) {
      final next = map.reliefStep(path[i - 1].x, path[i - 1].y, path[i].x, path[i].y, lv, climb: true);
      if (next == null) break;
      if (next > lv) up += next - lv;
      lv = next;
    }
    return up;
  }

  /// O token cabe em (x, y)? Considera o tamanho (2x2, 3x3...) e paredes.
  bool _fits(MapToken t, int x, int y) {
    for (var dy = 0; dy < t.footH; dy++) {
      for (var dx = 0; dx < t.footW; dx++) {
        if (!map.canEnter(x + dx, y + dy, translucent: _translucent(t), size: t.sizeCategory, fly: _flies(t), burrow: _moveMode(t) == 'burrow')) return false;
      }
    }
    return true;
  }

  /// Outro token ocupa alguma casa do token [t] se ele ficar em (x, y)?
  /// Tokens do mesmo grupo sendo arrastado juntos não contam (andam juntos).
  bool _occupied(MapToken t, int x, int y, {bool ignoreGroup = false}) =>
      map.tokens.any((o) => o.id != t.id && !(ignoreGroup && _multi.contains(o.id)) && o.overlaps(x, y, t.footW, t.footH));

  /// Casa (canto superior esquerdo) onde cai o token arrastado. O deslocamento
  /// é medido pelo centro do token; nos grandes (2×2 ou mais), um arrasto
  /// quase diagonal encaixa na diagonal da grade mais próxima do caminho,
  /// para a contagem de casas não pular de um lado para o outro.
  Point<int> _dragCell(MapToken t) {
    final f = t.footprint, fw = t.footW, fh = t.footH;
    final start = _dragStart ?? Point(t.x, t.y);
    final pos = _dragPos!;
    if (map.hex) return _cellAt(pos - Offset((fw - 1) * cellSize / 2, (fh - 1) * cellSize / 2));
    final home = (map.center(start.x, start.y) + map.center(start.x + fw - 1, start.y + fh - 1)) / 2;
    final dx = (pos.dx - home.dx) / cellSize, dy = (pos.dy - home.dy) / cellSize;
    var cx = dx.round(), cy = dy.round();
    if (f >= 2 && dx != 0 && dy != 0) {
      final n = ((dx.abs() + dy.abs()) / 2).round();
      final ddx = dx.sign * n, ddy = dy.sign * n;
      final toDiag = sqrt(pow(dx - ddx, 2) + pow(dy - ddy, 2));
      final toRound = sqrt(pow(dx - cx, 2) + pow(dy - cy, 2));
      if (n > 0 && toDiag <= toRound + 0.35) {
        cx = ddx.toInt();
        cy = ddy.toInt();
      }
    }
    return Point((start.x + cx).clamp(0, max(0, map.width - fw)), (start.y + cy).clamp(0, max(0, map.height - fh)));
  }

  /// Centro do token [t] com o canto em (x, y).
  Offset _centerAt(MapToken t, int x, int y) => (map.center(x, y) + map.center(x + t.footW - 1, y + t.footH - 1)) / 2;

  /// Metade ou mais das casas do token em (x,y) são abismo ou tile de morte?
  bool _deadlyUnder(MapToken t, int x, int y) {
    var n = 0;
    for (var dy = 0; dy < t.footH; dy++) {
      for (var dx = 0; dx < t.footW; dx++) {
        if (map.inside(x + dx, y + dy) && map.deadlyAt(x + dx, y + dy)) n++;
      }
    }
    return n * 2 >= t.footW * t.footH;
  }

  /// Empurrado (pelo mestre) para abismo ou tile de morte sem voar: cai. A
  /// criatura vai a 0 PV; o personagem de jogador morre na hora.
  void _fallCheck(MapToken t) {
    if (_flies(t) || !_deadlyUnder(t, t.x, t.y)) return;
    final c = _characterOf(t);
    final e = widget.engine;
    if (c != null) {
      final before = c.hp;
      c.tempHp = 0;
      c.hp = 0;
      e.onHpChanged(c, before);
      if (_isPlayerToken(t)) {
        if (e.usesDying) e.setConditionValue(c, 'dying', e.dyingLimit(c));
      }
    } else if (t.creature != null) {
      t.creature!['hpNow'] = 0;
    } else {
      return;
    }
    widget.onLog({'label': t.name, 'expr': context.tr('table.fell'), 'total': '☠', 'detail': ''});
  }

  /// Custo do movimento em casas: distância + terreno difícil (quem voa não
  /// paga o terreno).
  int _moveCost(MapToken t, Point<int> cell) {
    final traits = creatureMoveTraits(t.creature);
    if (_flies(t) || traits.contains('unfettered_movement')) return _squares(Point(t.x, t.y), cell);
    return _squares(Point(t.x, t.y), cell) +
        _climbExtra(t, cell) +
        map.difficultExtra(t.x, t.y, cell.x, cell.y,
            footprint: t.footprint, swim: _moveMode(t) == 'swim' || traits.contains('water_walk'));
  }

  /// Tenta mover o token para [cell] seguindo as regras (muros, relevo,
  /// movimento do turno). Com as trapaças do mestre, vai para qualquer casa
  /// do mapa sem gastar nada. Devolve se o token andou.
  bool _tryMove(MapToken t, Point<int> cell, {bool quiet = false}) {
    final freeTo = _freeTo;
    if (cell == Point(t.x, t.y) && freeTo == null) return false;
    final fw = t.footW, fh = t.footH;
    void say(String key, [Map<String, String>? args]) {
      if (quiet) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr(key, args ?? const {})), duration: const Duration(seconds: 2)),
      );
    }

    // Dois tokens nunca ficam na mesma casa (nem com as trapaças do mestre).
    // Sem grid, quem confere é a distância entre os corpos (_freeMove).
    if (freeTo == null && _occupied(t, cell.x, cell.y, ignoreGroup: t.id == _dragToken && _multi.contains(t.id))) {
      say('table.occupied');
      return false;
    }
    if (widget.isDm && ctl.cheats) {
      if (!map.inside(cell.x, cell.y) || !map.inside(cell.x + fw - 1, cell.y + fh - 1)) return false;
      // Casas cortadas pela borda da imagem: nem com trapaças.
      final cut = map.cutCells;
      if (cut.isNotEmpty) {
        for (var dy = 0; dy < fh; dy++) {
          for (var dx = 0; dx < fw; dx++) {
            if (cut.contains(map.key(cell.x + dx, cell.y + dy))) return false;
          }
        }
      }
      final before = map.tokenLevel(t);
      t.x = cell.x;
      t.y = cell.y;
      t.elev = null;
      _fallCheck(t);
      // Caiu de 4 níveis ou mais (sem voar nem morrer no abismo): dano de queda.
      final drop = before - map.tokenLevel(t);
      if (drop >= fallDamageLevels && !_flies(t) && !_deadlyUnder(t, t.x, t.y)) ctl.onFall?.call(t, drop);
      return true;
    }
    final ghost = _translucent(t);
    final level = _fits(t, cell.x, cell.y)
        ? map.walkLevel(t.x, t.y, cell.x, cell.y,
            translucent: ghost, size: t.sizeCategory, level: map.tokenLevel(t), fly: _flies(t), climb: _climbs(t), burrow: _moveMode(t) == 'burrow')
        : null;
    var ok = level != null;
    // Jogador não pula no abismo sozinho.
    if (ok && !widget.isDm && !_flies(t) && _deadlyUnder(t, cell.x, cell.y)) ok = false;
    // Turnos/combate: a ficha gasta o movimento do turno.
    final mover = _characterOf(t);
    final creatureMove = widget.mode != TableMode.exploration && _isCreature(t) && (_inTurnOrder(t) || _summonerOf(t) != null);
    final budgeted = widget.mode != TableMode.exploration &&
        ((mover != null && _isPlayerToken(t) && !_outsideCombat(t)) || creatureMove);
    // Sem grid: a distância em linha reta (em casas, com fração); a sobra
    // já paga de um passo anterior cobre os passos curtos.
    var walked = _moveCost(t, cell);
    int? credit;
    if (freeTo != null) {
      final extra = walked - _squares(Point(t.x, t.y), cell);
      final d = (freeTo - _tokenCenter(t)).distance / cellSize + max(0, extra);
      final have = _credit(t) / 1000;
      walked = d - have <= 0.001 ? 0 : (d - have).ceil();
      credit = ((walked + have - d) * 1000).round().clamp(0, 999);
    }
    // Só quem tem orçamento de movimento lê o que sobrou (token em branco
    // ou token solto do mestre não tem ficha nem criatura).
    final left = !budgeted
        ? 0
        : mover != null && !creatureMove
            ? (mover.actionsUsed['moveLeft'] ?? 0)
            : ((_creatureUsed(t)['moveLeft'] as num?)?.toInt() ?? 0);
    if (ok && creatureMove && !_turnActive(t)) {
      ok = false;
      say('turn.notYours');
    } else if (ok && budgeted && walked > left) {
      ok = false;
      say('turn.noMovement', {'n': '$left'});
    } else if (ok && budgeted) {
      if (mover != null && !creatureMove) {
        mover.actionsUsed['moveLeft'] = left - walked;
      } else {
        _creatureUsed(t)['moveLeft'] = left - walked;
      }
      if (credit != null) _setCredit(t, credit);
    }
    if (ok) {
      // Quem ameaçava o token antes do passo (ataque de oportunidade).
      final threats = widget.mode == TableMode.exploration || _disengaged(t) ? const <MapToken>[] : _threatsTo(t);
      t.x = cell.x;
      t.y = cell.y;
      t.ox = t.oy = 0;
      t.elev = level;
      final escaped = [for (final o in threats) if (!_inReach(o, t)) o];
      if (escaped.isNotEmpty) ctl.onLeaveReach?.call(t, escaped);
      ctl.onStep?.call(t);
      // Sair do lugar desfaz a cobertura.
      mover?.tags.remove('taking_cover');
      t.creature?.remove('takingCover');
      if (widget.isDm) _fallCheck(t);
    } else if (!budgeted) {
      say('table.blocked');
    }
    return ok;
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
      if (_occupied(t, next.x, next.y) || !_fits(t, next.x, next.y)) continue;
      t.x = next.x;
      t.y = next.y;
      t.pathIndex = i;
      moved = true;
    }
    if (moved) ctl.save();
  }

  /// Patrulha no modo turnos: cada trecho até o próximo ponto gasta uma
  /// ação (3 por turno, menos as que a criatura já usou) e anda no máximo o
  /// deslocamento do token, em linha reta, sem atravessar o que bloqueia
  /// (nada de teletransporte). Ponto longe demais: chega mais perto.
  void _patrolTurn() {
    final perTurn = ((widget.engine.system.combat['actions'] as List?) ?? const [])
            .whereType<Map>()
            .where((d) => d['id'] == 'action')
            .map((d) => (d['perTurn'] as num?)?.toInt())
            .firstOrNull ??
        3;
    var moved = false;
    for (final t in map.tokens) {
      if (t.path.length < 2 || _isPlayerToken(t) || t.id == _dragToken) continue;
      final speed = max(1, _speedSquares(t) ?? 5);
      final used = t.creature == null ? null : _creatureUsed(t);
      var left = perTurn - ((used?['action'] as num?)?.toInt() ?? 0);
      while (left > 0) {
        final i = (t.pathIndex + 1) % t.path.length;
        final goal = t.path[i];
        final step = patrolStep(map, t, goal, speed, ok: (x, y) => _fits(t, x, y), free: (x, y) => !_occupied(t, x, y));
        if (step == null) break;
        t.x = step.x;
        t.y = step.y;
        if (step == goal) t.pathIndex = i;
        left--;
        if (used != null) used['action'] = ((used['action'] as num?)?.toInt() ?? 0) + 1;
        moved = true;
      }
    }
    if (moved) ctl.save();
  }

  void _selectToken(MapToken t) {
    // Clicar num token fora do grupo desfaz a seleção múltipla.
    if (!_multi.contains(t.id)) _multi.clear();
    setState(() => _selectedToken = t.id);
    if (t.characterId != null) widget.onSelectCharacter(t.characterId);
  }

  /// Imagem só deste token: importar ou voltar à da ficha (outros tokens da
  /// mesma criatura ou ficha não mudam).
  Future<void> _imageMenu(BuildContext ctx, MapToken t) async {
    final s = context.strings;
    final v = await _menuAt<String>(ctx, [
      PopupMenuItem(value: 'import', child: Text(s.t('table.importImage'))),
      if (t.image != null) PopupMenuItem(value: 'clear', child: Text(s.t('table.clearImage'))),
    ]);
    if (v == null || !mounted) return;
    if (v == 'import') return _importImage(t);
    setState(() => t.image = null);
    ctl.save();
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
    // Versão leve (tamanho de token, JPEG/PNG compactado); senão, a original.
    final light = await ImageStore.compact(await File(path).readAsBytes(), maxSide: ImageStore.maxSideFor('tokens'));
    final dest = p.join(dir.path, '${TableMap.newId()}${light?.$2 ?? p.extension(path)}');
    if (light != null) {
      await File(dest).writeAsBytes(light.$1);
    } else {
      await File(path).copy(dest);
    }
    if (!mounted) return;
    setState(() => t.image = dest);
    _imageExists.remove(dest);
    ctl.save();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.strings.t('table.imageOnlyThis', {'name': t.name}))));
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
    if (c == null) {
      final ft = t.creature?['speedFt'];
      final feet = ft is num ? ft.toInt() : int.tryParse(RegExp(r'\d+').firstMatch('${ft ?? t.creature?['speed'] ?? ''}')?[0] ?? '');
      return feet == null ? null : feet ~/ 5 + creatureGmBonus(t.creature!, 'speed');
    }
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
    if (widget.mode == TableMode.turns) {
      // Modo por turnos: cada jogador rola; NPCs, monstros e objetos agem
      // juntos no turno do Mundo, ao fim da rodada.
      for (final t in map.tokens.where(_isPlayerToken)) {
        final c = _characterOf(t);
        final expr = c != null && initDef != null
            ? widget.engine.derivedLine(c, initDef, widget.engine.derived(c)).rollExpression(widget.engine.checkDice)
            : '1d20';
        final r = _roller.roll(expr);
        order.add({'tokenId': t.id, 'name': t.name, 'init': r.total, 'side': 'party'});
        widget.onLog({'label': '${t.name} · ${context.tr('campaign.initiative')}', 'expr': expr, 'total': r.total, 'detail': r.breakdown});
      }
      order.sort((a, b) => (b['init'] as int).compareTo(a['init'] as int));
      order.add({'world': true, 'name': context.tr('turn.world'), 'init': '—', 'side': 'world'});
      _combat
        ..['order'] = order
        ..['current'] = 0
        ..['round'] = 1;
      _focusCurrent();
      ctl.save();
      return;
    }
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
    // Quem fez o ataque surpresa rola a iniciativa com vantagem (uma vez).
    final advantaged = ((widget.campaign['initAdvantage'] as List?) ?? const []).map((e) => '$e').toSet();
    widget.campaign.remove('initAdvantage');
    final fighters = map.tokens.where((t) {
      if (_hiding(t)) return false; // escondido: fica de fora até ser visto
      if (t.isBlank) return false; // token em branco é objeto
      if (t.creature?['summoner'] != null) return false; // age no turno de quem invocou
      final side = _side(t);
      if (side == 'party' || side == 'friendly') return true;
      if (t.forceCombat) return true;
      return side == 'hostile' && nearPlayers(t);
    });
    for (final t in fighters) {
      // NPCs que entram em combate largam a patrulha.
      if (t.characterId == null && t.path.isNotEmpty) {
        t.path.clear();
        t.pathIndex = 0;
      }
      final c = _characterOf(t);
      var expr = '1d20';
      if (c != null && initDef != null) {
        expr = widget.engine.derivedLine(c, initDef, widget.engine.derived(c)).rollExpression(widget.engine.checkDice);
      } else if (t.creature != null) {
        final cr = t.creature!;
        final bonus = ((cr['perception'] as num?) ?? 0).toInt();
        expr = bonus == 0 ? '1d20' : (bonus > 0 ? '1d20+$bonus' : '1d20$bonus');
      }
      if (advantaged.contains(t.id)) expr = _withAdvantage(expr);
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
    // Habilidades passivas de quem entrou no combate (ex.: auras).
    ctl.onCombatStart?.call([
      for (final e in order) ?map.tokens.where((t) => t.id == e['tokenId']).firstOrNull,
    ]);
    ctl.save();
  }

  /// Iniciativa com vantagem: 1d20 vira 2d20 (o maior); desvantagem anula.
  String _withAdvantage(String expr) {
    if (expr.startsWith('2d20kl1')) return expr.replaceFirst('2d20kl1', '1d20');
    if (expr.startsWith('2d20kh1')) return expr;
    final m = RegExp(r'^1?d20').firstMatch(expr);
    return m == null ? '2d20kh1+$expr' : expr.replaceFirst(m[0]!, '2d20kh1');
  }

  void _nextTurn() {
    final order = (_combat['order'] as List?) ?? const [];
    if (order.isEmpty) return;
    ctl.beforeTurn?.call();
    final ending = ((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1);
    // Fim do turno do Mundo (o mestre passou): quem patrulha anda agora.
    if ((order[ending] as Map)['world'] == true && widget.mode == TableMode.turns) _patrolTurn();
    _endSurprise(order[ending] as Map);
    // Fim do turno: condições que caem sozinhas e efeitos "até o fim do
    // turno" (os do próprio turno de quem acabou e os de reação de todos).
    final endingToken = map.tokens.where((t) => t.id == (order[ending] as Map)['tokenId']).firstOrNull;
    if (endingToken != null && widget.isDm) ctl.onTurnEnd?.call(endingToken);
    // Quem escavava sai do solo no fim do turno (no turno do Mundo, as criaturas).
    if (endingToken != null) _surface(endingToken);
    if ((order[ending] as Map)['world'] == true) map.tokens.where(_isCreature).forEach(_surface);
    final endingChar = endingToken == null ? null : _characterOf(endingToken);
    if (endingChar != null) {
      widget.engine.endTurn(endingChar);
    } else if (endingToken?.creature != null) {
      _creatureEndTurn(endingToken!.creature!);
    }
    for (final t in map.tokens) {
      final ch = _characterOf(t);
      if (ch != null) widget.engine.expireEffects(ch, 'endOfTurn');
    }
    var cur = ((_combat['current'] as int?) ?? 0) + 1;
    if (cur >= order.length) {
      cur = 0;
      _combat['round'] = ((_combat['round'] as int?) ?? 1) + 1;
      if (map.hasFx) map.tickFx();
    }
    _combat['current'] = cur;
    _tickGmBonuses();
    final entry = order[cur] as Map;
    if (entry['world'] == true) {
      // Turno do Mundo: tudo que não é jogador age; o mestre faz o que
      // precisa e passa o turno (aí a patrulha anda e a vez volta aos
      // jogadores).
      _resetCreatures(map.tokens.where(_isCreature));
      widget.onLog({'label': context.tr('turn.world'), 'expr': context.tr('turn.worldActs'), 'total': '🌍', 'detail': ''});
      ctl.save();
      return;
    }
    _focusCurrent();
    // No combate, quem tem caminho programado anda um passo no próprio turno.
    final id = entry['tokenId'];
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
    if (_isCreature(t)) _resetCreatures([t]);
    if (widget.isDm) ctl.onTurnStart?.call(t);
    final c = _characterOf(t);
    if (c != null) {
      c.actionsUsed.clear(); // começa o turno com todas as ações
      // Benefícios "até o seu próximo turno" acabam agora.
      widget.engine.expireEffects(c, 'nextTurn');
      // "Até o fim do seu próximo turno": passa a acabar no fim deste.
      for (final fx in c.activeEffects) {
        if (fx['until'] == 'nextTurnEnd') fx['until'] = 'ownTurnEnd';
      }
      // Movimento do turno: andar é uma ação (Caminhar), que dá o
      // deslocamento ao ser usada. Regra de casa "Movimentação sem custo":
      // começa com parte do deslocamento grátis.
      c.actionsUsed['moveLeft'] = widget.engine.house.freeSquares(_speedSquares(t) ?? 0);
      c.actionsUsed.remove('moveCredit');
      widget.onSelectCharacter(c.id);
    }
  }

  // ---------------------------------------------------------- Criaturas

  /// Criatura do compêndio controlada pelo mestre (sem ficha de personagem).
  bool _isCreature(MapToken t) => t.creature != null && t.characterId == null;

  static final _rng = Random();

  Map<String, dynamic> _creatureUsed(MapToken t) {
    final cr = t.creature;
    if (cr == null) return <String, dynamic>{}; // sem criatura: nada a gastar
    return (cr['actionsUsed'] as Map<String, dynamic>?) ?? (cr['actionsUsed'] = <String, dynamic>{});
  }

  /// Começo do turno da criatura: todas as ações e o movimento (no PF2e/SF2e
  /// o movimento vem do Caminhar).
  void _resetCreatures(Iterable<MapToken> tokens) {
    for (final t in tokens) {
      // Recarga: 1d6 por ação gasta; volta se cair no valor da ação.
      rollRecharges(t.creature!, () => _rng.nextInt(6) + 1);
      if (t.creature!['surprised'] == true) {
        // Surpresa: nem ações nem movimento neste turno.
        t.creature!['actionsUsed'] = <String, dynamic>{
          for (final d in ((widget.engine.system.combat['actions'] as List?) ?? const []).whereType<Map>())
            if (d['perTurn'] != null) '${d['id']}': d['perTurn'],
          'moveLeft': 0,
        };
        continue;
      }
      // Ações extras guardadas por uma habilidade: valem neste turno.
      final extra = ((t.creature!.remove('extraActions') as num?) ?? 0).toInt();
      t.creature!['actionsUsed'] = <String, dynamic>{
        'moveLeft': widget.engine.house.freeSquares(_speedSquares(t) ?? 0, creature: true),
        if (extra > 0) 'action': -extra,
      };
    }
  }

  /// Recarga fora da ordem de turnos (a cada volta de 6 s do relógio): na
  /// exploração, no modo por turnos sem ordem e para quem está fora do
  /// combate. Quem está na ordem rola no começo do próprio turno (ou no
  /// turno do Mundo). Só o mestre rola; a criatura vai pela rede no save.
  void _rechargeTick() {
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>();
    final inOrder = order.isNotEmpty && widget.mode != TableMode.exploration;
    var changed = false;
    for (final t in map.tokens.where(_isCreature)) {
      final spent = t.creature!['spent'];
      if (spent is! Map || spent.isEmpty) continue;
      // Na ordem: combate (o próprio turno) ou turnos (o turno do Mundo).
      if (inOrder && (widget.mode == TableMode.turns || order.any((e) => e['tokenId'] == t.id))) continue;
      final before = spent.length;
      rollRecharges(t.creature!, () => _rng.nextInt(6) + 1);
      changed = true;
      final back = before - ((t.creature!['spent'] as Map?)?.length ?? 0);
      if (back > 0) widget.onLog({'label': t.name, 'expr': context.tr('recharge.back'), 'total': '↻', 'detail': ''});
    }
    if (changed) ctl.save();
  }

  /// Fim do turno de quem estava surpreso: a surpresa acaba.
  void _endSurprise(Map entry) {
    if (entry['world'] == true) {
      for (final t in map.tokens.where(_isCreature)) {
        t.creature!.remove('surprised');
      }
      return;
    }
    final t = map.tokens.where((t) => t.id == entry['tokenId']).firstOrNull;
    t?.creature?.remove('surprised');
  }

  /// O token está na ordem de iniciativa (no modo turnos, criaturas agem no
  /// turno do Mundo e contam como na ordem).
  bool _inTurnOrder(MapToken t) {
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>();
    // Modo turnos: criaturas do mestre agem livres (o Mundo é automático).
    if (order.isEmpty || widget.mode == TableMode.turns) return false;
    return order.any((e) => e['tokenId'] == t.id);
  }

  /// É a vez deste token agir? (criaturas no modo turnos: no turno do Mundo)
  bool _turnActive(MapToken t) {
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().toList();
    if (widget.mode == TableMode.exploration || order.isEmpty) return true;
    final entry = order[((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1)];
    // Invocação age no turno de quem invocou.
    final master = _summonerOf(t);
    if (master != null) return map.tokens.any((x) => x.characterId == master.id && x.id == entry['tokenId']);
    if (widget.mode == TableMode.turns && _isCreature(t)) return true;
    return entry['tokenId'] == t.id;
  }

  // ---------------------------------------------------------- Iniciativa: mortos

  bool _fallenQueued = false;

  bool _isDown(MapToken t) {
    final c = _characterOf(t);
    if (c != null) return widget.engine.isDead(c);
    final cr = t.creature;
    if (cr == null) return false;
    return (((cr['hpNow'] ?? cr['hp']) as num?) ?? 1) <= 0;
  }

  /// Quem morre sai da iniciativa; quem volta à vida entra no fim da ordem.
  void _syncFallen() {
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (order.isEmpty) return;
    final fallen = ((_combat['fallen'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    var cur = ((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1);
    final curId = order[cur]['tokenId'];
    var changed = false;
    MapToken? tok(Object? id) => map.tokens.where((t) => t.id == id).firstOrNull;
    for (var i = order.length - 1; i >= 0; i--) {
      final e = order[i];
      if (e['world'] == true) continue;
      final t = tok(e['tokenId']);
      if (t == null || !_isDown(t)) continue;
      order.removeAt(i);
      fallen.add(e);
      if (i < cur) cur--;
      changed = true;
      widget.onLog({'label': t.name, 'expr': context.tr('turn.leftOrder'), 'total': '☠', 'detail': ''});
    }
    for (final e in fallen.toList()) {
      final t = tok(e['tokenId']);
      if (t == null) {
        fallen.remove(e);
        changed = true;
        continue;
      }
      if (_isDown(t)) continue;
      fallen.remove(e);
      final world = order.indexWhere((x) => x['world'] == true);
      if (world >= 0) {
        order.insert(world, e);
        if (world <= cur && order.length > 1 && cur >= world) cur++;
      } else {
        order.add(e);
      }
      changed = true;
      widget.onLog({'label': t.name, 'expr': context.tr('turn.backInOrder'), 'total': '✚', 'detail': ''});
    }
    if (!changed) return;
    if (order.isEmpty) {
      _combat
        ..['order'] = order
        ..['fallen'] = fallen
        ..['current'] = 0;
      ctl.save();
      return;
    }
    if (cur >= order.length) {
      cur = 0;
      _combat['round'] = ((_combat['round'] as int?) ?? 1) + 1;
    }
    _combat
      ..['order'] = order
      ..['fallen'] = fallen
      ..['current'] = cur;
    if (order[cur]['tokenId'] != curId) _focusCurrent();
    ctl.save();
  }

  // ---------------------------------------------------------- Esconder-se

  bool _hideQueued = false;

  bool _hiding(MapToken t) => _characterOf(t)?.tags.contains('hiding') ?? false;

  /// Jogador fora da ordem do combate (escondido): anda sem gastar ações.
  bool _outsideCombat(MapToken t) {
    if (widget.mode != TableMode.combat) return false;
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>();
    return order.isNotEmpty && !order.any((e) => e['tokenId'] == t.id);
  }

  /// Visão no escuro ou visão na penumbra (low-light).
  bool _nightVision(MapToken v) {
    if (v.darkvision > 0) return true;
    final ch = _characterOf(v);
    if (ch != null && widget.engine.sensesOf(ch).any((x) => const {'darkvision', 'greater_darkvision', 'low_light_vision'}.contains(x['sense']))) {
      return true;
    }
    final senses = '${v.creature?['senses'] ?? ''}'.toLowerCase();
    return RegExp(r'darkvision|low-light|visão no escuro|penumbra').hasMatch(senses);
  }

  int _perceptionOf(MapToken v) {
    final c = _characterOf(v);
    final e = widget.engine;
    if (c != null) {
      final def = [...e.otherChecks, ...e.saves].where((d) => d['id'] == 'perception').firstOrNull;
      if (def != null) return e.save(c, def).total;
      final sk = e.system.skills.where((d) => d['id'] == 'perception').firstOrNull;
      return sk == null ? 0 : e.skill(c, sk).total;
    }
    final cr = v.creature ?? const {};
    return ((cr['perception'] as num?) ?? 0).toInt();
  }

  String _d20(int b, {bool dis = false}) => '${dis ? '2d20kl1' : '1d20'}${b >= 0 ? '+$b' : '$b'}';

  /// Quem está escondido e entra no campo de visão de uma criatura faz um
  /// teste de Furtividade contra a Percepção dela. Penumbra sem visão noturna:
  /// a criatura rola com desvantagem; escuridão: ela não vê. Visto, o
  /// jogador sai do esconderijo e, em combate, entra no fim da iniciativa.
  void _syncHidden() {
    final watch = Map<String, dynamic>.from((widget.campaign['hideWatch'] as Map?) ?? const {});
    var changed = false;
    final e = widget.engine;
    final stealthDef = e.system.skills.where((d) => d['id'] == 'stealth').firstOrNull;
    for (final t in map.tokens.where(_hiding)) {
      final c = _characterOf(t)!;
      final seenBefore = ((watch[t.id] as List?) ?? const []).map((x) => '$x').toSet();
      final now = <String>{};
      final band = _bandOf(t);
      var revealed = false;
      for (final v in map.tokens) {
        if (v.id == t.id || _friendlySide(v) || _isDown(v) || (v.creature == null && v.characterId == null)) continue;
        if (map.distance(v.x, v.y, t.x, t.y) > 30) continue;
        if (!hasLineOfSight(map, v.x, v.y, t.x, t.y)) continue;
        final night = _nightVision(v);
        if (band == 'dark' && !night) continue; // no escuro, sem visão noturna: não vê
        now.add(v.id);
        if (seenBefore.contains(v.id) || revealed) continue;
        // Entrou no campo de visão agora: Furtividade × Percepção.
        final stealthExpr = stealthDef == null ? '1d20' : e.skill(c, stealthDef).rollExpression(e.checkDice);
        final st = _roller.roll(stealthExpr);
        final perExpr = _d20(_perceptionOf(v), dis: band == 'dim' && !night);
        final per = _roller.roll(perExpr);
        final seen = per.total >= st.total;
        widget.onLog({
          'label': '${v.name} → ${t.name}',
          'expr': '${context.tr('hide.perception')} $perExpr = ${per.total} × ${context.tr('hide.stealth')} ${st.total}',
          'total': seen ? '👁' : '🫥',
          'detail': context.tr(seen ? 'hide.seen' : 'hide.unseen'),
        });
        if (seen) revealed = true;
      }
      if (revealed) {
        c.tags.remove('hiding');
        watch.remove(t.id);
        changed = true;
        continue;
      }
      if (now.length != seenBefore.length || !now.containsAll(seenBefore)) {
        watch[t.id] = now.toList();
        changed = true;
      }
    }
    watch.removeWhere((id, _) => !map.tokens.any((t) => t.id == id && _hiding(t)));
    // Modo turnos: todo jogador tem a sua vez, escondido ou não; quem ficou
    // de fora entra antes do turno do Mundo.
    if (widget.mode == TableMode.turns) {
      final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList();
      if (order.isNotEmpty) {
        var added = false;
        for (final t in map.tokens.where(_isPlayerToken)) {
          if (order.any((x) => x['tokenId'] == t.id)) continue;
          final world = order.indexWhere((x) => x['world'] == true);
          final entry = {'tokenId': t.id, 'name': t.name, 'init': '—', 'side': 'party'};
          if (world >= 0) {
            order.insert(world, entry);
            final cur = (_combat['current'] as int?) ?? 0;
            if (cur >= world) _combat['current'] = cur + 1;
          } else {
            order.add(entry);
          }
          added = true;
        }
        if (added) {
          _combat['order'] = order;
          changed = true;
        }
      }
    }
    // Combate: jogador que não está escondido (foi visto, atacou ou saiu do
    // esconderijo) e ficou fora da ordem entra no fim da iniciativa.
    if (widget.mode == TableMode.combat) {
      final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList();
      final fallen = ((_combat['fallen'] as List?) ?? const []).whereType<Map>().map((x) => x['tokenId']).toSet();
      if (order.isNotEmpty) {
        var added = false;
        for (final t in map.tokens.where(_isPlayerToken)) {
          if (_hiding(t) || _isDown(t) || fallen.contains(t.id) || order.any((x) => x['tokenId'] == t.id)) continue;
          order.add({'tokenId': t.id, 'name': t.name, 'init': '—', 'side': 'party'});
          widget.onLog({'label': t.name, 'expr': context.tr('hide.joins'), 'total': '⚔', 'detail': ''});
          added = true;
        }
        if (added) {
          _combat['order'] = order;
          changed = true;
        }
      }
    }
    if (!changed) return;
    widget.campaign['hideWatch'] = watch;
    ctl.save();
  }

  // ------------------------------------------- Invisibilidade e percepção

  bool _stealthQueued = false;

  /// Ocultação de combate do token: a configurada pelo mestre ou, com a
  /// condição Invisível, o perfil padrão (leve). Null = nenhuma. O "só
  /// mestre" ([MapToken.hidden]) é separado e nunca é revelado por teste.
  StealthConfig? _stealthOf(MapToken t) {
    if (t.stealth != null) return StealthConfig.fromJson(t.stealth);
    return _conditionsOf(t).containsKey('invisible') ? const StealthConfig() : null;
  }

  /// CD do perfil, ou a CD de Furtividade da ficha (10 + Furtividade).
  int _stealthDc(MapToken t, StealthConfig cfg) {
    if (cfg.dc > 0) return cfg.dc;
    final c = _characterOf(t), e = widget.engine;
    if (c != null) {
      final def = e.system.skills.where((d) => d['id'] == 'stealth').firstOrNull;
      if (def != null) return 10 + e.skill(c, def).total;
    }
    final sk = (t.creature?['skills'] as Map?) ?? const {};
    for (final en in sk.entries) {
      if ('${en.key}'.toLowerCase() == 'stealth' && en.value is num) return 10 + (en.value as num).toInt();
    }
    return stealthDefaultDc;
  }

  /// O observador cumpre o alcance (inclusivo) e, se o perfil exigir, a
  /// visão (linha de visão e luz que ele enxerga).
  bool _stealthEligible(MapToken v, MapToken t, StealthConfig cfg) {
    if (v.id == t.id || _isDown(v)) return false;
    if (!map.within(v.x, v.y, t.x, t.y, cfg.radius)) return false;
    if (!cfg.requireSight) return true;
    if (!hasLineOfSight(map, v.x, v.y, t.x, t.y)) return false;
    return _bandOf(t) != 'dark' || _nightVision(v);
  }

  /// Visão verdadeira no alcance enxerga o invisível.
  bool _trueSees(MapToken v, MapToken t) => v.trueSight > 0 && map.within(v.x, v.y, t.x, t.y, v.trueSight);

  Map<String, dynamic> get _stealthSeen => (widget.campaign['stealthSeen'] as Map?)?.cast<String, dynamic>() ?? const {};

  /// Observadores: tokens de personagem do lado oposto ao alvo.
  Iterable<MapToken> _stealthObservers(MapToken t) =>
      map.tokens.where((v) => v.characterId != null && v.id != t.id && _friendlySide(v) != _friendlySide(t));

  /// Mesa (mestre): resolve uma vez por par observador–alvo. O resultado
  /// fica guardado na campanha (reconectar ou recarregar não sorteia de
  /// novo); perder o contato rearma o teste na próxima rodada (combate) ou
  /// depois de 10 s (exploração). Buscar rola de novo para quem buscou.
  void _syncStealth() {
    final seen = Map<String, dynamic>.from(_stealthSeen);
    final done = ((widget.campaign['stealthDone'] as List?) ?? const []).map((x) => '$x').toList();
    var changed = false;
    final combat = widget.mode != TableMode.exploration;
    final round = ((_combat['round'] as int?) ?? 1);
    final now = DateTime.now().millisecondsSinceEpoch;
    // Pedidos vindos das fichas (Buscar, ataque que rompe a fonte); cada
    // pedido tem um id e só vale uma vez.
    final seekers = <String>{};
    for (final t in map.tokens) {
      final c = _characterOf(t);
      if (c == null) continue;
      for (final tag in c.tags.where((x) => x.startsWith('seek:') || x.startsWith('stealthBreak:')).toList()) {
        c.tags.remove(tag);
        changed = true;
        if (done.contains(tag)) continue;
        done.add(tag);
        if (tag.startsWith('seek:')) {
          seekers.add(t.id);
        } else {
          _breakStealth(t);
        }
      }
    }
    final targets = map.tokens.where((t) => !t.hidden && _stealthOf(t) != null).toList();
    for (final t in targets) {
      final cfg = _stealthOf(t)!;
      final dc = _stealthDc(t, cfg);
      for (final v in _stealthObservers(t)) {
        final key = stealthKey(t.id, v.id);
        final rec = seen[key] as Map?;
        final eligible = _stealthEligible(v, t, cfg);
        final seeking = seekers.contains(v.id) && eligible;
        if (!eligible) {
          if (rec != null && rec['lost'] == null) {
            seen[key] = {...rec, 'lost': now};
            changed = true;
          }
          continue;
        }
        if (rec != null && !seeking) {
          if (rec['lost'] == null) continue; // contato mantido: reaproveita
          if (!stealthRearm(rec, combat: combat, round: round, nowMs: now)) {
            seen[key] = Map<String, dynamic>.from(rec)..remove('lost');
            changed = true;
            continue;
          }
        }
        // Novo contato (ou Busca): resolve uma vez.
        final per = _perceptionOf(v);
        final method = seeking && cfg.method != 'auto' ? 'auto' : cfg.method;
        final d20 = method == 'auto' ? _roller.roll('1d20').total : null;
        final ok = stealthPass(method: method, perception: per, dc: dc, d20: d20);
        seen[key] = {'ok': ok, 'round': round, 'at': now, 'cell': [t.x, t.y]};
        changed = true;
        final total = method == 'fixed' ? 10 + per : (d20 == null ? null : d20 + per);
        widget.onLog({
          'label': '${v.name} → ${t.name}',
          'expr': '${context.tr(seeking ? 'stealth.seek' : 'stealth.check')} ${total ?? '—'} × ${context.tr('combat.dc')} $dc',
          'total': ok ? '👁' : '🌫',
          'detail': context.tr(ok ? 'stealth.found' : 'stealth.missed'),
          'hidden': true,
        });
      }
    }
    // Limpa registros de tokens que saíram do mapa ou perderam a ocultação.
    final ids = {for (final t in targets) t.id};
    final before = seen.length;
    seen.removeWhere((k, _) => !ids.contains(k.split('|').first));
    if (seen.length != before) changed = true;
    if (!changed) return;
    widget.campaign['stealthSeen'] = seen;
    widget.campaign['stealthDone'] = done.length > 60 ? done.sublist(done.length - 60) : done;
    ctl.save();
  }

  /// Encerra a fonte (perfil frágil): tira a ocultação e a condição
  /// Invisível. Paredes, neblina e escuridão continuam valendo.
  void _breakStealth(MapToken t) {
    final cfg = _stealthOf(t);
    if (cfg == null || !cfg.breakOnAttack) return;
    t.stealth = null;
    if (_conditionsOf(t).containsKey('invisible')) _setCondition(t, 'invisible', 0);
    widget.onLog({'label': t.name, 'expr': context.tr('stealth.broken'), 'total': '✨', 'detail': ''});
  }

  /// O que os tokens deste jogador sabem do alvo (o mestre vê tudo).
  StealthLook _stealthLook(MapToken t) {
    if (!_playerView || t.hidden) return StealthLook.identified;
    final cfg = _stealthOf(t);
    if (cfg == null) return StealthLook.identified;
    final viewers = _viewers.toList();
    if (viewers.any((v) => v.id == t.id) || _friendlySide(t)) return StealthLook.identified;
    if (_sensed(t) == SenseUse.precise) return StealthLook.identified;
    final seen = _stealthSeen;
    return bestLook([
      for (final v in viewers)
        if (_trueSees(v, t))
          StealthLook.identified
        else
          stealthLookFor(cfg,
              eligible: _stealthEligible(v, t, cfg),
              detected: (seen[stealthKey(t.id, v.id)] as Map?)?['ok'] == true && (seen[stealthKey(t.id, v.id)] as Map?)?['lost'] == null),
    ]);
  }

  /// Casa da pista de região (parcial): onde o contato aconteceu, sem
  /// seguir o token depois.
  Point<int>? _stealthRegion(MapToken t) {
    final seen = _stealthSeen;
    for (final v in _viewers) {
      final cell = (seen[stealthKey(t.id, v.id)] as Map?)?['cell'];
      if (cell is List && cell.length == 2) return Point((cell[0] as num).toInt(), (cell[1] as num).toInt());
    }
    return null;
  }

  /// Token, vulto fosco, pista de região ou nada, conforme o que o jogador sabe.
  Widget? _tokenOrVeil(MapToken t) {
    final look = _stealthLook(t);
    switch (look) {
      case StealthLook.identified:
        return _token(t);
      case StealthLook.frosted:
        final c = _tokenCenter(t);
        final box = cellSize * t.footprint;
        return Positioned(
          key: ValueKey('veil-${t.id}'),
          left: c.dx - box / 2,
          top: c.dy - box / 2,
          width: box,
          height: box,
          child: const IgnorePointer(child: FrostedVeil()),
        );
      case StealthLook.region:
        final p = _stealthRegion(t);
        if (p == null) return null;
        final box = cellSize * 3;
        final c = map.center(p.x, p.y);
        return Positioned(
          key: ValueKey('region-${t.id}'),
          left: c.dx - box / 2,
          top: c.dy - box / 2,
          width: box,
          height: box,
          child: const IgnorePointer(child: RegionHint()),
        );
      case StealthLook.none:
        return null;
    }
  }

  // ---------------------------------------------------------- Flanqueio (Paizo)

  bool _offGuard(MapToken t) {
    final c = _characterOf(t);
    if (c != null) return c.condition('off_guard') != null;
    return ((((t.creature?['conditions'] as Map?)?['off_guard']) ?? 0) as num) > 0;
  }

  bool _flankQueued = false;

  /// Lado para o flanqueio: jogadores e aliados contra neutros e hostis.
  bool _friendlySide(MapToken t) {
    final side = _side(t);
    return side == 'party' || side == 'friendly';
  }

  /// Centro do espaço do token, em casas (tokens grandes ocupam mais).
  Offset _cellCenter(MapToken t) => Offset(t.x + (t.footW - 1) / 2, t.y + (t.footH - 1) / 2);

  /// Casas entre os espaços de [a] e [t] (1 = vizinhos).
  int _gap(MapToken a, MapToken t) => map.tokenGap(a, t);

  /// [a] alcança [t] com ataque corpo a corpo? (casas vizinhas ao espaço)
  bool _adjacent(MapToken a, MapToken t) => _gap(a, t) == 1;

  /// Alcance corpo a corpo em casas: arma com alcance (reach) na mão
  /// principal = 2; criatura com "reach 10 ft." num golpe = 2.
  int _reachOf(MapToken o) {
    final c = _characterOf(o);
    if (c != null) {
      final w = c.item(c.equipped['mainHand']);
      final base = w == null ? null : widget.engine.weaponBase(w['baseId']);
      final traits = [...((base?['traits'] as List?) ?? const []), ...((base?['properties'] as List?) ?? const [])]
          .map((e) => '$e'.toLowerCase());
      return traits.any((e) => e.startsWith('reach')) ? 2 : 1;
    }
    var best = 1;
    for (final st in ((o.creature?['strikes'] as List?) ?? const []).whereType<Map>()) {
      if (st['kind'] == 'ranged') continue;
      best = max(best, creatureMeleeReach(o, st));
    }
    return best;
  }

  /// [o] alcança [t] corpo a corpo agora (mesmo nível do relevo, ou voando).
  bool _inReach(MapToken o, MapToken t) {
    final g = _gap(o, t);
    if (g < 1 || g > _reachOf(o)) return false;
    return !map.hasRelief || _flies(o) || _flies(t) || map.tokenLevel(o) == map.tokenLevel(t);
  }

  /// Inimigos de pé que alcançam [t] corpo a corpo.
  List<MapToken> _threatsTo(MapToken t) => [
        for (final o in map.tokens)
          if (o.id != t.id && _friendlySide(o) != _friendlySide(t) && !_isDown(o) && _inReach(o, t)) o,
      ];

  /// Usou Passo neste turno.
  bool _disengaged(MapToken t) {
    final c = _characterOf(t);
    if (c != null) return (c.actionsUsed['disengaged'] ?? 0) > 0;
    return t.creature != null && _creatureUsed(t)['disengaged'] == true;
  }

  /// Dois inimigos no alcance corpo a corpo, em lados diretamente opostos.
  bool _flanked(MapToken t) {
    final foes = map.tokens
        .where((o) => o.id != t.id && _friendlySide(o) != _friendlySide(t) && !_isDown(o) && _adjacent(o, t))
        .toList();
    final c = _cellCenter(t);
    int sgn(double v) => v > 0.01 ? 1 : (v < -0.01 ? -1 : 0);
    for (var i = 0; i < foes.length; i++) {
      for (var j = i + 1; j < foes.length; j++) {
        final a = _cellCenter(foes[i]) - c, b = _cellCenter(foes[j]) - c;
        if (sgn(a.dx) == -sgn(b.dx) && sgn(a.dy) == -sgn(b.dy)) return true;
      }
    }
    return false;
  }

  /// Desprevenido automático para quem está flanqueado (só o que a mesa pôs
  /// é tirado depois; o que o mestre marcou à mão fica).
  void _syncFlanking() {
    final auto = ((widget.campaign['autoOffGuard'] as List?) ?? const []).map((e) => '$e').toSet();
    final before = Set.of(auto);
    for (final t in map.tokens) {
      final flanked = widget.mode != TableMode.exploration && !_isDown(t) && _flanked(t);
      final c = _characterOf(t);
      final cr = t.creature;
      final has = c != null
          ? c.condition('off_guard') != null
          : (((cr?['conditions'] as Map?)?['off_guard'] ?? 0) as num) > 0;
      if (flanked && !has) {
        if (c != null) {
          widget.engine.setConditionValue(c, 'off_guard', 1);
        } else if (cr != null) {
          if (creatureImmune(cr, 'off_guard')) continue;
          cr['conditions'] = {...((cr['conditions'] as Map?) ?? const {}), 'off_guard': 1};
        } else {
          continue;
        }
        auto.add(t.id);
      } else if (!flanked && has && auto.contains(t.id)) {
        if (c != null) {
          widget.engine.setConditionValue(c, 'off_guard', 0);
        } else if (cr != null) {
          cr['conditions'] = Map<String, dynamic>.from((cr['conditions'] as Map?) ?? const {})..remove('off_guard');
        }
        auto.remove(t.id);
      } else if (!has) {
        auto.remove(t.id);
      }
    }
    if (auto.length == before.length && auto.containsAll(before)) return;
    widget.campaign['autoOffGuard'] = auto.toList();
    ctl.save();
  }

  // ---------------------------------------------------------- Textos flutuantes

  /// Primeira vez (no relógio local) que cada texto flutuante apareceu aqui.
  final Map<String, DateTime> _floatSeen = {};

  List<Widget> _floats(TableMap m) {
    final list = ((widget.campaign['floats'] as List?) ?? const []).whereType<Map>();
    final now = DateTime.now();
    final out = <Widget>[];
    for (final f in list) {
      final id = '${f['id']}';
      final at = DateTime.fromMillisecondsSinceEpoch((f['at'] as num?)?.toInt() ?? 0);
      // Ao abrir a campanha, textos antigos não reaparecem.
      final seen = _floatSeen.putIfAbsent(id, () => now.difference(at).inSeconds.abs() > 15 ? DateTime(2000) : now);
      if (now.difference(seen) > FloatingCombatText.duration) continue;
      final t = m.tokens.where((t) => t.id == f['tokenId']).firstOrNull;
      if (t == null) continue;
      final c = map.center(t.x, t.y) + Offset((t.footW - 1) * cellSize / 2, (t.footH - 1) * cellSize / 2);
      out.add(Positioned(
        key: ValueKey('float-$id'),
        left: c.dx - 90,
        top: c.dy - 30,
        width: 180,
        child: IgnorePointer(
          child: FloatingCombatText(
            text: '${f['text'] ?? ''}',
            color: Color((f['color'] as num?)?.toInt() ?? 0xFFFFFFFF),
            crit: f['crit'] as String?,
          ),
        ),
      ));
    }
    if (_floatSeen.length > 200) _floatSeen.removeWhere((_, v) => now.difference(v) > const Duration(minutes: 1));
    return out;
  }

  // ---------------------------------------------------------------- Alvo

  String? _targetPick;

  /// Alvos já marcados numa magia de vários alvos (ids; repetido quando a
  /// magia deixa escolher o mesmo alvo de novo).
  final List<String> _multiPicks = [];
  TargetRequest? _multiFor;

  /// Vários alvos: marca (ou desmarca, sem repetição) o alvo [t].
  void _multiTap(TargetRequest req, MapToken t) {
    if (req.needsSight && _sightBlocked(Point(t.x, t.y))) {
      _noSight();
      return;
    }
    setState(() {
      if (!req.repeatTargets && _multiPicks.contains(t.id)) {
        _multiPicks.remove(t.id);
      } else if (_multiPicks.length < req.maxTargets) {
        _multiPicks.add(t.id);
      } else {
        _snack(context.tr('target.multiFull', {'n': '${req.maxTargets}'}));
      }
    });
  }

  /// Confirma os alvos marcados (na ordem; repetidos ficam repetidos).
  void _multiConfirm() {
    final req = ctl.targeting;
    if (req == null || _multiPicks.isEmpty) return;
    final byId = {for (final t in map.tokens) t.id: t};
    final targets = [for (final id in _multiPicks) ?byId[id]];
    _multiPicks.clear();
    ctl.finishTargeting();
    req.onConfirm(targets);
  }
  Point<int>? _areaCenter;

  /// Casa sob o cursor durante a mira de área (prévia no computador antes do
  /// primeiro clique; no celular o primeiro toque faz a prévia).
  Point<int>? _areaHover;

  /// Centro da área mostrada: o escolhido, senão o do cursor (se valer).
  Point<int>? get _previewCenter {
    final req = ctl.targeting, a = _actorToken;
    if (req == null || a == null || req.areaRadius <= 0) return null;
    if (req.areaFromSelf && !req.aimed) return Point(a.x, a.y);
    return _areaCenter ?? (_areaHover != null && _areaPointOk(req, a, _areaHover!) ? _areaHover : null);
  }

  /// A casa serve de centro/direção da área? (fora de quem age e no alcance)
  bool _areaPointOk(TargetRequest req, MapToken a, Point<int> cell) {
    final onActor = a.x <= cell.x && cell.x < a.x + a.footprint && a.y <= cell.y && cell.y < a.y + a.footprint;
    if (req.aimed) return !onActor;
    if (req.areaFromSelf) return true;
    return map.gapToCell(a, cell.x, cell.y) <= req.rangeSquares;
  }

  MapToken? get _actorToken {
    final id = ctl.targeting?.actorTokenId;
    return id == null ? null : map.tokens.where((t) => t.id == id).firstOrNull;
  }

  void _cancelTargeting() {
    _targetPick = null;
    _multiPicks.clear();
    _areaCenter = _areaHover = null;
    ctl.cancelTargeting();
  }

  bool _inRange(MapToken t) {
    final a = _actorToken;
    final req = ctl.targeting;
    if (a == null || req == null) return false;
    return map.tokenGap(a, t) <= req.rangeSquares;
  }

  /// Primeiro clique no alvo: destaca e mostra a chance; segundo: confirma.
  void _targetTap(MapToken t) {
    final req = ctl.targeting;
    if (req == null) return;
    if (req.jump != null) {
      _jumpTap(Point(t.x, t.y));
      return;
    }
    if (req.areaRadius > 0) {
      _areaTap(Point(t.x, t.y));
      return;
    }
    if (t.id == req.actorTokenId && !req.allowSelf) return;
    // Vulto ou alvo não detectado: não pode ser mirado diretamente (o chão
    // e as áreas continuam valendo).
    if (_stealthLook(t) != StealthLook.identified) {
      _snack(context.tr('stealth.noTarget'));
      return;
    }
    if (!_inRange(t)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('target.outOfRange')), duration: const Duration(seconds: 2)));
      return;
    }
    final why = req.invalidReason?.call(t) ?? req.blockReason?.call(t);
    if (why != null) {
      _snack(why);
      return;
    }
    if (req.maxTargets > 1) return _multiTap(req, t);
    if (_targetPick == t.id) {
      if (req.needsSight && _sightBlocked(Point(t.x, t.y))) {
        _noSight();
        return;
      }
      _targetPick = null;
      ctl.finishTargeting();
      // Alvo embaixo das copas: meia-luz (ocultado, CD 5) ou oculto (CD 11).
      // Falhar o teste simples perde a ação (como no PF2e/SF2e).
      // Embaixo da terra (escavando): ocultado.
      final cover = t.id == req.actorTokenId ? 0 : max(map.canopyCover(t), _underground(t) ? 1 : 0);
      if (cover > 0) {
        final dc = cover == 2 ? 11 : 5;
        final r = _roller.roll('1d20');
        final ok = r.total >= dc;
        widget.onLog({
          'label': req.label,
          'expr': context.tr('canopy.flat', {'state': context.tr(cover == 2 ? 'canopy.hidden' : 'canopy.concealed'), 'name': t.name, 'dc': '$dc'}),
          'total': '${r.total}',
          'detail': context.tr(ok ? 'anc.success' : 'canopy.miss'),
        });
        if (!ok) {
          _snack(context.tr('canopy.miss'));
          return;
        }
      }
      req.onConfirm([t]);
      return;
    }
    setState(() => _targetPick = t.id);
  }

  // ---------------------------------------------------------------- Salto

  /// Casas de chegada do salto pedido (vazias, cabendo o token).
  List<JumpLanding> _jumpLandings() {
    final j = ctl.targeting?.jump, a = _actorToken;
    if (j == null || a == null) return const [];
    final f = a.footprint;
    bool free(int x, int y) => !map.tokens.any((o) => o.id != a.id && o.overlaps(x, y, f, f));
    return jumpLandings(map,
        x: a.x,
        y: a.y,
        from: map.tokenLevel(a),
        reach: j.reach,
        height: j.height,
        size: a.sizeCategory,
        fits: (x, y) => _fits(a, x, y) && free(x, y));
  }

  /// Chegada mostrada: a escolhida, senão a do cursor.
  JumpLanding? _jumpPreview(List<JumpLanding> all) {
    final c = _areaCenter ?? _areaHover;
    return c == null ? null : all.where((l) => l.x == c.x && l.y == c.y).firstOrNull;
  }

  /// Salto: primeiro clique mostra o arco; segundo salta.
  void _jumpTap(Point<int> cell) {
    final j = ctl.targeting?.jump, a = _actorToken;
    if (j == null || a == null) return;
    final land = _jumpLandings().where((l) => l.x == cell.x && l.y == cell.y).firstOrNull;
    if (land == null) {
      _snack(context.tr('jump.cant'));
      return;
    }
    if (_areaCenter != cell) {
      setState(() => _areaCenter = cell);
      return;
    }
    // Saltar para fora do alcance de quem ameaça provoca, como andar.
    final threats = widget.mode == TableMode.exploration || _disengaged(a) ? const <MapToken>[] : _threatsTo(a);
    a.x = cell.x;
    a.y = cell.y;
    a.elev = land.level;
    a.jumps++;
    _characterOf(a)?.tags.remove('taking_cover');
    a.creature?.remove('takingCover');
    _areaCenter = _areaHover = null;
    ctl.finishTargeting();
    ctl.save();
    final escaped = [for (final o in threats) if (!_inReach(o, a)) o];
    if (escaped.isNotEmpty) ctl.onLeaveReach?.call(a, escaped);
    j.onLand(land);
  }

  // ---------------------------------------------------------- Régua e alerta


  // ---------------------------------------------------------------- Régua

  /// O arrasto passou da folga (mede em vez de fazer ping).
  bool _rulerDragging = false;

  /// A última régua foi feita por toque (A e B ficam até o próximo toque).
  bool _rulerTouchMode = false;

  static const double _rulerSlop = 6;

  bool _isTouch(PointerEvent e) =>
      e.kind == PointerDeviceKind.touch || e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;

  void _rulerPointerDown(PointerDownEvent e) {
    if (!_isTouch(e) && e.buttons != kPrimaryMouseButton) return;
    _rulerDown = e.localPosition;
    _rulerDragging = false;
  }

  void _rulerPointerMove(PointerMoveEvent e) {
    final down = _rulerDown;
    // No toque, arrastar não mede (o dedo pode estar ajustando a vista).
    if (down == null || _isTouch(e)) return;
    if (!_rulerDragging && (e.localPosition - down).distance < _rulerSlop) return;
    final from = _cellAt(down), to = _cellAt(e.localPosition);
    if (_rulerDragging && from == _rulerFrom && to == _rulerTo) return;
    setState(() {
      _rulerDragging = true;
      _rulerTouchMode = false;
      _rulerFrom = from;
      _rulerTo = to;
    });
  }

  void _rulerPointerUp(PointerUpEvent e) {
    final down = _rulerDown;
    _rulerDown = null;
    if (down == null) return;
    if (_isTouch(e)) {
      if ((e.localPosition - down).distance > 18) return; // foi arrasto, não toque
      final c = _cellAt(down);
      setState(() {
        if (!_rulerTouchMode || _rulerFrom == null || _rulerTo != _rulerFrom) {
          // Primeiro toque: ponto A.
          _rulerTouchMode = true;
          _rulerFrom = _rulerTo = c;
        } else if (c == _rulerFrom) {
          // Segundo toque no mesmo ponto: ping.
          _rulerFrom = _rulerTo = null;
          _ping(c);
        } else {
          // Segundo toque em outro ponto: mede de A até B.
          _rulerTo = c;
        }
      });
      return;
    }
    // Mouse: soltou depois de arrastar = a medida some; sem arrastar = ping.
    final dragged = _rulerDragging;
    setState(() {
      _rulerDragging = false;
      _rulerFrom = _rulerTo = null;
    });
    if (!dragged) _ping(_cellAt(down));
  }

  /// Régua livre: distância em casas (pela regra de diagonal do sistema).
  Widget _measure(TableMap m) {
    final a = _rulerFrom!, b = _rulerTo!;
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: RulerPainter(
            color: Color(AppSettingsScope.of(context).pingColor),
            from: m.center(a.x, a.y),
            to: m.center(b.x, b.y),
            label: _distanceLabel(_squares(a, b)),
            overLimit: false,
            below: m.center(b.x, b.y).dy - 60 < _transform.toScene(Offset.zero).dy,
          ),
        ),
      ),
    );
  }

  /// Marca a casa para todos (círculos e um pino por ~3 s).
  void _ping(Point<int> c) {
    if (!map.inside(c.x, c.y)) return;
    final settings = AppSettingsScope.of(context);
    ctl.onPing?.call({
      'id': TableMap.newId(),
      'mapId': map.id,
      'x': c.x,
      'y': c.y,
      'color': settings.pingColor,
      'by': widget.playerName,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Primeira vez (no relógio local) que cada alerta apareceu aqui.
  final Map<String, DateTime> _pingSeen = {};
  Timer? _pingTimer;

  List<PingInfo> _activePings(TableMap m) {
    final now = DateTime.now();
    final out = <PingInfo>[];
    for (final p in ((widget.campaign['pings'] as List?) ?? const []).whereType<Map>()) {
      if (p['mapId'] != m.id) continue;
      final id = '${p['id']}';
      final at = DateTime.fromMillisecondsSinceEpoch((p['at'] as num?)?.toInt() ?? 0);
      final seen = _pingSeen.putIfAbsent(id, () {
        // Alerta novo: um redesenho depois que ele acaba tira as setas.
        _pingTimer?.cancel();
        _pingTimer = Timer(PingInfo.duration + const Duration(milliseconds: 100), () {
          if (mounted) setState(() {});
        });
        return now.difference(at).inSeconds.abs() > 10 ? DateTime(2000) : now;
      });
      if (now.difference(seen) > PingInfo.duration) continue;
      out.add(PingInfo(id, Point((p['x'] as num).toInt(), (p['y'] as num).toInt()),
          Color((p['color'] as num?)?.toInt() ?? 0xFFFFD54F), seen));
    }
    if (_pingSeen.length > 100) _pingSeen.removeWhere((_, v) => now.difference(v) > const Duration(minutes: 1));
    return out;
  }

  List<Widget> _pingMarkers(TableMap m) => [
        for (final p in _activePings(m))
          Positioned(
            key: ValueKey('ping-${p.id}'),
            left: m.center(p.cell.x, p.cell.y).dx - 60,
            top: m.center(p.cell.x, p.cell.y).dy - 60,
            width: 120,
            height: 120,
            child: IgnorePointer(child: PingMarker(color: p.color, start: p.seen)),
          ),
      ];

  // ---------------------------------------------------------- Seleção múltipla

  /// Mestre, mouse: arrastar com o botão esquerdo no vazio desenha uma caixa
  /// (como num RTS) e seleciona os tokens que não são de jogador. Botão
  /// direito ou do meio arrasta a vista.
  /// Botão direito sem arrastar durante a mira: desseleciona a ação.
  Offset? _rightDown;
  bool _rightDragged = false;

  void _boxDown(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.mouse) return;
    if ((e.buttons & kSecondaryMouseButton) != 0 && ctl.targeting != null) {
      _rightDown = e.position;
      _rightDragged = false;
    }
    if ((e.buttons & (kSecondaryMouseButton | kMiddleMouseButton)) != 0) return;
    if (!widget.isDm || _editing || _rulerOn || ctl.targeting != null || e.buttons != kPrimaryMouseButton) return;
    // Caixa só sem token selecionado (José, 28/12): com um token na mão, o
    // arrasto é dele (régua/movimento, também sem grid).
    if (_selectedToken != null || _dragToken != null) return;
    final c = _cellAt(e.localPosition);
    // Sem grid, a casa não diz se o clique pegou o token: mede pelo corpo.
    final onToken = map.tokens.any((t) =>
        _tokenShown(t, _visCache) &&
        (t.covers(c.x, c.y) || (e.localPosition - _tokenCenter(t)).distance <= cellSize * max(t.footW, t.footH) / 2));
    // A pilha de itens no chão se arrasta como token, sem abrir a seleção.
    if (onToken || map.dropAt(c.x, c.y) != null) return;
    setState(() {
      _boxA = e.localPosition;
      _boxB = null;
    });
  }

  void _boxMove(PointerMoveEvent e) {
    if (e.kind == PointerDeviceKind.mouse && (e.buttons & (kSecondaryMouseButton | kMiddleMouseButton)) != 0) {
      // Arrastar a vista com o botão direito/meio.
      if (_rightDown != null && (e.position - _rightDown!).distance > 6) _rightDragged = true;
      _transform.value = _transform.value.clone()..translateByDouble(e.localDelta.dx, e.localDelta.dy, 0, 1);
      return;
    }
    if (_boxA == null) return;
    if (_boxB == null && (e.localPosition - _boxA!).distance < 6) return;
    setState(() => _boxB = e.localPosition);
  }

  void _boxUp() {
    final a = _boxA, b = _boxB;
    if (a == null) return;
    setState(() {
      _boxA = _boxB = null;
      if (b == null) return;
      final r = Rect.fromPoints(a, b);
      _multi
        ..clear()
        ..addAll(map.tokens.where((t) {
          if (_isPlayerToken(t) || !_tokenShown(t, _visCache)) return false;
          return r.contains(_tokenCenter(t));
        }).map((t) => t.id));
      // Grupo não usa a hotbar: nada fica selecionado sozinho.
      _selectedToken = null;
    });
  }

  /// Arrastou um token do grupo: os outros vão junto, na mesma formação.
  void _moveGroup(MapToken leader, int dx, int dy) {
    if (dx == 0 && dy == 0) return;
    final others = map.tokens.where((t) => t.id != leader.id && _multi.contains(t.id)).toList()
      // Quem está na frente anda primeiro (não tropeça no grupo).
      ..sort((a, b) => ((b.x - a.x) * dx + (b.y - a.y) * dy).compareTo(0));
    for (final t in others) {
      final target = Point(t.x + dx, t.y + dy);
      _tryMove(t, target, quiet: true);
    }
  }

  /// Algum sólido entre quem age e a casa [to]? (as pontas não contam)
  bool _sightBlocked(Point<int> to) {
    final a = _actorToken;
    if (a == null) return false;
    final target = map.tokens.where((t) => t.x == to.x && t.y == to.y).firstOrNull;
    return !hasLineOfSight(map, a.x, a.y, to.x, to.y,
        fromLevel: map.tokenLevel(a), toLevel: target == null ? null : map.tokenLevel(target));
  }

  void _noSight() => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(context.tr('target.noSight')), duration: const Duration(seconds: 2)));

  /// Casa para onde vai a linha de visão (alvo ou centro da área).
  Point<int>? get _sightTarget {
    final req = ctl.targeting;
    if (req == null || !req.needsSight) return null;
    if (req.areaRadius > 0) return req.areaFromSelf || req.aimed ? null : _areaCenter;
    final t = map.tokens.where((t) => t.id == _targetPick).firstOrNull;
    return t == null ? null : Point(t.x, t.y);
  }

  /// Área: primeiro clique posiciona (dentro do alcance); segundo confirma.
  void _areaTap(Point<int> cell) {
    final req = ctl.targeting;
    final a = _actorToken;
    if (req == null || a == null || req.areaRadius <= 0) return;
    // Cone/linha: o clique aponta a direção (qualquer casa fora de quem age).
    if (req.aimed && a.x <= cell.x && cell.x < a.x + a.footprint && a.y <= cell.y && cell.y < a.y + a.footprint) return;
    final center = req.areaFromSelf && !req.aimed ? Point(a.x, a.y) : cell;
    if (!req.areaFromSelf && !req.aimed && map.gapToCell(a, cell.x, cell.y) > req.rangeSquares) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('target.outOfRange')), duration: const Duration(seconds: 2)));
      return;
    }
    if (_areaCenter == center) {
      if (req.needsSight && !req.areaFromSelf && !req.aimed && _sightBlocked(center)) {
        _noSight();
        return;
      }
      final inside = _areaTargets(req, a, center);
      final cells = req.onAreaCells == null ? null : _areaCells(req, a, center);
      _areaCenter = _areaHover = null;
      ctl.finishTargeting();
      if (cells != null) req.onAreaCells!({for (final p in cells) map.key(p.x, p.y)});
      req.onConfirm(inside);
      return;
    }
    setState(() => _areaCenter = center);
  }

  /// Centro (pixels) do espaço do token (tokens grandes ocupam várias casas).
  Offset _tokenCenter(MapToken t) {
    final a = map.center(t.x, t.y), b = map.center(t.x + t.footW - 1, t.y + t.footH - 1);
    final c = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    return _free ? c + Offset(t.ox, t.oy) : c;
  }

  /// Sem grid: casa (canto superior esquerdo) e deslocamento livre de um
  /// token com centro em [p].
  (Point<int>, Offset) _freeCell(MapToken t, Offset p) {
    final r = map.pixelRect;
    final hw = t.footW * cellSize / 2, hh = t.footH * cellSize / 2;
    final c = Offset(p.dx.clamp(r.left + hw, r.right - hw), p.dy.clamp(r.top + hh, r.bottom - hh));
    final cx = (c.dx / cellSize - t.footW / 2).round(), cy = (c.dy / cellSize - t.footH / 2).round();
    return (Point(cx, cy), c - _centerAt(t, cx, cy));
  }

  /// Sem grid: outro token encostado demais no centro [p] (os corpos se
  /// sobrepõem mais que um quarto).
  bool _freeBlocked(MapToken t, Offset p) => map.tokens.any((o) {
        if (o.id == t.id || _multi.contains(o.id) && _multi.contains(t.id)) return false;
        final reach = (max(t.footW, t.footH) + max(o.footW, o.footH)) * cellSize / 2 * 0.75;
        return (_tokenCenter(o) - p).distance < reach;
      });

  /// Sem grid: move [t] até o centro [p] (regras da casa de destino, custo
  /// pela distância em linha reta, com sobra fracionária guardada).
  bool _freeMove(MapToken t, Offset p) {
    final (cell, off) = _freeCell(t, p);
    final dest = _centerAt(t, cell.x, cell.y) + off;
    if (_freeBlocked(t, dest)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('table.occupied')), duration: const Duration(seconds: 2)),
      );
      return false;
    }
    _freeTo = dest;
    final ok = _tryMove(t, cell);
    _freeTo = null;
    if (ok) {
      t.ox = off.dx;
      t.oy = off.dy;
    }
    return ok;
  }

  /// Sobra de movimento já paga (milésimos de casa) no mapa sem grid.
  int _credit(MapToken t) {
    final c = _characterOf(t);
    if (c != null && !_isCreature(t)) return c.actionsUsed['moveCredit'] ?? 0;
    return ((_creatureUsed(t)['moveCredit'] as num?)?.toInt() ?? 0);
  }

  void _setCredit(MapToken t, int v) {
    final c = _characterOf(t);
    if (c != null && !_isCreature(t)) {
      c.actionsUsed['moveCredit'] = v;
    } else if (t.creature != null) {
      _creatureUsed(t)['moveCredit'] = v;
    }
  }

  /// Comprimento do cone/linha em casas, medido a partir do centro de quem
  /// age (a área começa na borda do espaço dele).
  double _aimedLength(TargetRequest req, MapToken a) => req.areaRadius + (a.footprint - 1) / 2;

  /// Casas da área (as que ficam iluminadas na mira): raio em volta do
  /// centro (ou de quem age, na emanação), quadrado de lado [areaRadius], ou
  /// cone/linha apontado para [center] a partir de quem age.
  Set<Point<int>> _areaCells(TargetRequest req, MapToken a, Point<int> center) {
    final out = <Point<int>>{};
    final r = req.areaRadius;
    bool onActor(int x, int y) => a.x <= x && x < a.x + a.footprint && a.y <= y && y < a.y + a.footprint;
    void scan(int x0, int y0, int x1, int y1, bool Function(int x, int y) inside) {
      for (var y = max(0, y0); y <= min(map.height - 1, y1); y++) {
        for (var x = max(0, x0); x <= min(map.width - 1, x1); x++) {
          if (inside(x, y)) out.add(Point(x, y));
        }
      }
    }

    if (req.aimed) {
      final origin = _tokenCenter(a), aim = map.center(center.x, center.y);
      final length = _aimedLength(req, a);
      final reach = length.ceil() + a.footprint;
      scan(a.x - reach, a.y - reach, a.x + reach, a.y + reach, (x, y) =>
          !onActor(x, y) &&
          inAimedArea(req.areaShape, origin, aim, map.center(x, y),
              length: length, cell: cellSize, width: req.areaWidth.toDouble()));
    } else if (req.areaFromSelf) {
      // Emanação: a partir da borda de quem age (tokens grandes também).
      final f = a.footprint;
      scan(a.x - r, a.y - r, a.x + f - 1 + r, a.y + f - 1 + r, (x, y) {
        if (onActor(x, y)) return false;
        final nx = x.clamp(a.x, a.x + f - 1), ny = y.clamp(a.y, a.y + f - 1);
        return map.distance(nx, ny, x, y) <= r;
      });
    } else if (req.areaShape == 'square') {
      scan(center.x - (r - 1) ~/ 2, center.y - (r - 1) ~/ 2, center.x + r ~/ 2, center.y + r ~/ 2, (_, _) => true);
    } else {
      scan(center.x - r, center.y - r, center.x + r, center.y + r,
          (x, y) => map.distance(center.x, center.y, x, y) <= r);
    }
    return out;
  }

  /// Tokens dentro da área: basta uma casa do token numa casa iluminada.
  /// Quem age fica de fora da emanação, do cone e da linha.
  List<MapToken> _areaTargets(TargetRequest req, MapToken a, Point<int> center, [Set<Point<int>>? known]) {
    final cells = known ?? _areaCells(req, a, center);
    bool hit(MapToken t) {
      for (var y = t.y; y < t.y + t.footH; y++) {
        for (var x = t.x; x < t.x + t.footW; x++) {
          if (cells.contains(Point(x, y))) return true;
        }
      }
      return false;
    }

    return map.tokens.where((t) => !((req.areaFromSelf || req.aimed) && t.id == a.id) && hit(t)).toList();
  }

  /// X vermelho sobre um token que não pode ser alvo da ação em mira.
  Widget _invalidMark(MapToken t) {
    final c = _tokenCenter(t);
    final size = cellSize * max(t.footW, t.footH) * 0.9;
    return Positioned(
      key: ValueKey('target-invalid-${t.id}'),
      left: c.dx - size / 2,
      top: c.dy - size / 2,
      width: size,
      height: size,
      child: IgnorePointer(
        child: Icon(Icons.close_rounded, size: size, color: const Color(0xFFFF3B30), shadows: const [Shadow(color: Colors.black, blurRadius: 6)]),
      ),
    );
  }

  /// Porcentagem de acerto acima do alvo escolhido: vermelho até 30%,
  /// branco até 70% e verde acima.
  Widget _chanceLabel(MapToken t, {int times = 1}) {
    final req = ctl.targeting!;
    final p = req.chance?.call(t);
    final c = map.center(t.x, t.y);
    final pct = p == null ? null : (p * 100).round();
    final why = req.invalidReason?.call(t) ?? req.blockReason?.call(t);
    final blocked = why != null || (req.needsSight && _sightBlocked(Point(t.x, t.y)));
    final mode = req.rollModeFor?.call(t) ?? req.rollMode;
    final color = blocked
        ? const Color(0xFFFF6B5E)
        : (pct == null ? Colors.white : (pct <= 30 ? const Color(0xFFFF6B5E) : (pct <= 70 ? Colors.white : const Color(0xFF6FE38A))));
    return Positioned(
      left: c.dx - 70,
      top: c.dy - cellSize * t.footH / 2 - 34,
      width: 140,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8), border: Border.all(color: color)),
            child: blocked || pct == null
                ? Text(
                    why ?? (blocked ? context.tr('target.noSight') : (ctl.targeting!.maxTargets > 1 ? '×$times' : context.tr('target.confirm'))),
                    style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12),
                  )
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    // Só a porcentagem; seta verde = vantagem, vermelha = desvantagem.
                    if (mode > 0) const Icon(Icons.arrow_upward, size: 16, color: Color(0xFF6FE38A)),
                    if (mode < 0) const Icon(Icons.arrow_downward, size: 16, color: Color(0xFFFF4B4B)),
                    Text('$pct%', style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 15)),
                    // Mesmo alvo escolhido de novo (fragmentos).
                    if (times > 1) Text('  ×$times', style: const TextStyle(color: HubColors.gold, fontWeight: FontWeight.w900, fontSize: 15)),
                  ]),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Layout

  @override
  Widget build(BuildContext context) {
    // Outra mira (ou nenhuma): os alvos marcados da anterior saem.
    if (!identical(_multiFor, ctl.targeting)) {
      _multiPicks.clear();
      _multiFor = ctl.targeting;
    }
    _rulerCache = null;
    final s = context.strings;
    final m = map;
    _douseInWater();
    _trueSightReveal();
    if (map.ambient == Ambient.bright) _syncTorches();
    final light = _lightNow();
    final visible = _visibleNow();
    final mono = visible == null ? null : _monoCache;
    final clear = visible == null ? null : _clearCache;
    final screen = _vp.scene(margin: 160);
    _shownSig = _onScreenSig();
    final selected = m.tokens.where((t) => t.id == _selectedToken).firstOrNull;
    // Prévia da mira de área, calculada uma vez por quadro.
    final preview = _previewCenter;
    final areaCells = preview == null ? const <Point<int>>{} : _areaCells(ctl.targeting!, _actorToken!, preview);
    final jumps = _jumpLandings();
    final areaHits = preview == null ? const <MapToken>[] : _areaTargets(ctl.targeting!, _actorToken!, preview, areaCells);
    // A prévia não destaca quem o jogador não conhece (a área ainda acerta).
    final areaShown = _playerView ? areaHits.where((t) => !t.hidden && _stealthLook(t) == StealthLook.identified).toList() : areaHits;
    if (selected?.id != _notifiedToken) {
      _notifiedToken = selected?.id;
      final id = _notifiedToken;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSelectToken?.call(id);
      });
    }
    final order = ((_combat['order'] as List?) ?? const []).whereType<Map>().toList();
    final drawing = widget.isDm && ctl.tool == TableTool.draw;
    final painting = _toolActive && ctl.tool != TableTool.light && !drawing;
    if (widget.isDm && widget.mode != TableMode.exploration && order.isNotEmpty && !_fallenQueued) {
      _fallenQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _fallenQueued = false;
        if (mounted) _syncFallen();
      });
    }
    if (widget.isDm && !_hideQueued) {
      _hideQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _hideQueued = false;
        if (mounted) _syncHidden();
      });
    }
    if (widget.isDm && !_stealthQueued) {
      _stealthQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _stealthQueued = false;
        if (mounted) _syncStealth();
      });
    }
    if (widget.isDm && widget.engine.conditionDef('off_guard') != null && !_flankQueued) {
      _flankQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _flankQueued = false;
        if (mounted) _syncFlanking();
      });
    }

    return Column(
      children: [
        Align(alignment: Alignment.centerLeft, child: _toolbar(s)),
        const SizedBox(height: 6),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            _viewport = Size(box.maxWidth, box.maxHeight);
            if (_vp.size != _viewport) {
              _vp.size = _viewport;
              // Janela mudou de tamanho: confere os tokens à vista.
              WidgetsBinding.instance.addPostFrameCallback((_) => _onViewMoved());
            }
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
                  child: Listener(
                  // Celular: conta os dedos; com um só, a vista fica parada
                  // (o dedo é do token selecionado, da mira ou do toque).
                  onPointerDown: phoneLayout ? (e) => setState(() => _touches++) : null,
                  onPointerUp: phoneLayout ? (e) => setState(() => _touches = max(0, _touches - 1)) : null,
                  onPointerCancel: phoneLayout ? (e) => setState(() => _touches = max(0, _touches - 1)) : null,
                  child: InteractiveViewer(
                    transformationController: _transform,
                    constrained: false,
                    minScale: 0.25,
                    maxScale: 3,
                    boundaryMargin: const EdgeInsets.all(400),
                    panEnabled: !_toolActive && _dragToken == null && _dragDrop == null && !_rulerOn && _boxA == null && (!phoneLayout || _touches >= 2),
                    child: SizedBox(
                      key: _mapKey,
                      width: m.pixelSize.width,
                      height: m.pixelSize.height,
                      child: Listener(
                        onPointerDown: _boxDown,
                        onPointerMove: _boxMove,
                        onPointerUp: (_) {
                          if (_rightDown != null && !_rightDragged && ctl.targeting != null) _cancelTargeting();
                          _rightDown = null;
                          _boxUp();
                        },
                        onPointerCancel: (_) => setState(() => _boxA = _boxB = null),
                        child: MouseRegion(
                        cursor: _canInteract ? SystemMouseCursors.click : MouseCursor.defer,
                        onExit: (_) {
                          _interactPos.value = null;
                          if (_canInteract) setState(() => _canInteract = false);
                        },
                        onHover: (e) {
                          _hover = e.localPosition;
                          // Mira de área: a prévia segue o cursor até o 1º clique.
                          if (((ctl.targeting?.areaRadius ?? 0) > 0 || ctl.targeting?.jump != null) && _areaCenter == null) {
                            final cell = _cellAt(e.localPosition);
                            if (cell != _areaHover) setState(() => _areaHover = cell);
                          }
                          _hoverInteract(e.localPosition);
                          _syncAlt();
                          if (drawing) _draw.hoverAt(e.localPosition);
                        },
                        child: DragTarget<Object>(
                          onWillAcceptWithDetails: (d) =>
                              widget.isDm &&
                              (d.data is CreatureDrag || d.data is CharacterDrag || d.data is DiceValueDrag || d.data is ItemDrag || d.data is BlankTokenDrag),
                          onAcceptWithDetails: (d) {
                            final data = d.data;
                            if (data is CreatureDrag) _dropCreature(data.creature, d.offset);
                            if (data is CharacterDrag) _dropCharacter(data.characterId, d.offset);
                            if (data is DiceValueDrag) _dropDiceValue(data.value, d.offset);
                            if (data is ItemDrag) _dropCompendiumItem(data, d.offset);
                            if (data is BlankTokenDrag) _dropBlank(d.offset);
                          },
                          builder: (context, cand, _) => Stack(
                            clipBehavior: Clip.none,
                            children: [
                              // Tile "Vazio": o espaço com estrelas aparece pelos buracos do chão.
                              if (m.hasSpace) Positioned.fill(child: SpaceBackdrop(viewport: _vp, map: m)),
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapUp: (d) => _applyTool(d.localPosition),
                                  onPanStart: painting ? (d) => _applyTool(d.localPosition) : null,
                                  onPanUpdate: painting ? (d) => _applyTool(d.localPosition) : null,
                                  onPanEnd: painting ? (_) => ctl.save() : null,
                                  // Camada própria: arrastar tokens não redesenha o mapa.
                                  // Com líquidos: chão embaixo, líquidos animados no meio
                                  // (camada própria) e relevo/muros/névoa por cima.
                                  child: Stack(fit: StackFit.expand, children: [
                                    for (final part in m.liquids.isEmpty
                                        ? const [TablePart.all]
                                        : const [TablePart.base, null, TablePart.top])
                                      if (part == null)
                                        LiquidLayer(map: m, version: ctl.version, viewport: _vp)
                                      else
                                        RepaintBoundary(
                                          child: CustomPaint(
                                            painter: TablePainter(
                                              version: ctl.version,
                                              map: m,
                                              visible: part == TablePart.base ? null : visible,
                                              playerView: _playerView,
                                              showLights: !_playerView,
                                              light: part == TablePart.base ? null : light,
                                              sightPolys: visible == null || part == TablePart.base ? null : _visPolys,
                                              dm: widget.isDm && !_playerView,
                                              part: part,
                                              viewLevel: part == TablePart.base ? null : _viewLevel(m),
                                              mono: part == TablePart.base ? null : mono,
                                              clear: part == TablePart.base ? null : clear,
                                            ),
                                          ),
                                        ),
                                  ]),
                                ),
                              ),
                              // Escuridão mágica e névoa (fumaça animada).
                              if (m.hasFx)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: MagicFxLayer(map: m, version: ctl.version, visible: visible, dm: widget.isDm && !_playerView),
                                  ),
                                ),
                              if (widget.isDm && !ctl.playerView && selected != null && selected.path.isNotEmpty)
                                Positioned.fill(
                                  child: IgnorePointer(child: CustomPaint(painter: _PathPainter(map: m, token: selected))),
                                ),
                              if (ctl.targeting?.jump != null && _actorToken != null)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _JumpPainter(
                                        map: m,
                                        actor: _actorToken!,
                                        landings: jumps,
                                        pick: _jumpPreview(jumps),
                                        label: (l) => [
                                          s.t('jump.arc', {'n': l.peak > 0 ? '+${l.peak}' : '${l.peak}'}),
                                          if (l.damage > 0) s.t('jump.damage', {'n': '${l.damage}'}),
                                        ].join(' · '),
                                      ),
                                    ),
                                  ),
                                ),
                              if (ctl.targeting != null && ctl.targeting!.jump == null && _actorToken != null)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _TargetPainter(
                                        map: m,
                                        actor: _actorToken!,
                                        // Alcance só quando a área é posicionada (ou alvo único).
                                        range: ctl.targeting!.aimed || (ctl.targeting!.areaRadius > 0 && ctl.targeting!.areaFromSelf)
                                            ? 0
                                            : ctl.targeting!.rangeSquares,
                                        areaCenter: preview,
                                        cells: areaCells.toList(),
                                        areaRadius: ctl.targeting!.areaRadius,
                                        shape: ctl.targeting!.areaShape,
                                        lineWidth: ctl.targeting!.areaWidth,
                                        origin: _tokenCenter(_actorToken!),
                                        aimedLength: _aimedLength(ctl.targeting!, _actorToken!),
                                        marks: [for (final t in areaShown) _tokenCenter(t)],
                                        sightTo: _sightTarget,
                                        sightBlocked: _sightTarget != null && _sightBlocked(_sightTarget!),
                                      ),
                                    ),
                                  ),
                                ),
                              ..._furniture(m, visible),
                              ..._treeTrunks(m, visible),
                              ..._chests(m, visible),
                              for (final t in m.tokens)
                                if (_tokenOnScreen(t, screen))
                                  if (_tokenShown(t, visible))
                                    ?_tokenOrVeil(t)
                                  else if (!t.hidden && _sensed(t) == SenseUse.imprecise)
                                    _sensedMarker(t),
                              ..._canopies(m, visible),
                              // Alvo que não serve para a ação: X vermelho por cima do token.
                              if (ctl.targeting?.invalidReason case final invalid?)
                                for (final t in m.tokens)
                                  if (t.id != ctl.targeting!.actorTokenId && _tokenOnScreen(t, screen) && _tokenShown(t, visible) && invalid(t) != null)
                                    _invalidMark(t),
                              if (ctl.targeting != null && _targetPick != null)
                                for (final t in m.tokens.where((t) => t.id == _targetPick)) _chanceLabel(t),
                              if (ctl.targeting != null && _multiPicks.isNotEmpty)
                                for (final t in m.tokens.where((t) => _multiPicks.contains(t.id))) _chanceLabel(t, times: _multiPicks.where((id) => id == t.id).length),
                              // Prévia da área: chance de cada alvo dentro dela.
                              for (final t in areaShown) _chanceLabel(t),
                              ..._floats(m),
                              if (selected != null && _ringShown(selected)) _ringLayer(selected),
                              if (widget.isDm && ctl.gridPick != null) GridPickOverlay(ctl: ctl, transform: _transform),
                              if (_dragToken != null && _dragStart != null)
                                ValueListenableBuilder<Offset?>(valueListenable: _dragPosN, builder: (_, p, _) => p == null ? const SizedBox.shrink() : _ruler(m)),
                              if (_burrowDrag(m) case final size?)
                                ValueListenableBuilder<Offset?>(
                                  valueListenable: _dragPosN,
                                  builder: (_, p, _) => p == null
                                      ? const SizedBox.shrink()
                                      : Positioned(
                                          left: p.dx - size / 2,
                                          top: p.dy - size / 2,
                                          width: size,
                                          height: size,
                                          child: IgnorePointer(child: CustomPaint(painter: BurrowHolePainter(1, mound: true))),
                                        ),
                                ),
                              ..._pingMarkers(m),
                              if (_rulerFrom != null && _rulerTo != null && _rulerOn) _measure(m),
                              if (_boxA != null && _boxB != null)
                                Positioned.fromRect(
                                  rect: Rect.fromPoints(_boxA!, _boxB!),
                                  child: IgnorePointer(
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: HubColors.gold.withValues(alpha: 0.08),
                                        border: Border.all(color: HubColors.gold, width: 1.5),
                                      ),
                                    ),
                                  ),
                                ),
                              // Régua (eventos crus do ponteiro, fora da disputa de gestos
                              // com a mesa). Mouse: apertar e arrastar mede, um clique faz
                              // ping. Toque: um toque em A e outro em B mede; dois toques no
                              // mesmo ponto fazem ping.
                              if (_rulerOn && !drawing)
                                Positioned.fill(
                                  child: Listener(
                                    behavior: HitTestBehavior.opaque,
                                    onPointerDown: _rulerPointerDown,
                                    onPointerMove: _rulerPointerMove,
                                    onPointerUp: _rulerPointerUp,
                                    onPointerCancel: (_) => setState(() {
                                      _rulerDown = null;
                                      _rulerDragging = false;
                                      if (!_rulerTouchMode) _rulerFrom = _rulerTo = null;
                                    }),
                                  ),
                                ),
                              // Editor por camadas: por cima de tudo (tokens não pegam o toque).
                              if (drawing)
                                Positioned.fill(
                                  // Botão direito encerra (muro reto, polígono...) já ao apertar,
                                  // sem disputar o gesto com o arrasto da mesa.
                                  child: Listener(
                                    onPointerDown: (e) {
                                      if (e.kind == PointerDeviceKind.mouse &&
                                          (e.buttons & kSecondaryMouseButton) != 0 &&
                                          _draw.busy) {
                                        _draw.finish();
                                      }
                                    },
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTapUp: (d) => _draw.tap(d.localPosition),
                                      onPanStart: (d) => _draw.panStart(d.localPosition),
                                      onPanUpdate: (d) => _draw.panUpdate(d.localPosition),
                                      onPanEnd: (_) => _draw.panEnd(),
                                      child: CustomPaint(painter: MapDrawOverlay(_draw)),
                                    ),
                                  ),
                                ),
                              if (cand.isNotEmpty)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: Container(
                                      decoration: BoxDecoration(border: Border.all(color: HubColors.ember, width: 3)),
                                    ),
                                  ),
                                ),
                              if (_canInteract)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: ValueListenableBuilder<Offset?>(
                                      valueListenable: _interactPos,
                                      builder: (context, at, _) {
                                        if (at == null) return const SizedBox.shrink();
                                        // Mesmo tamanho na tela com qualquer zoom.
                                        final k = 1 / _transform.value.getMaxScaleOnAxis();
                                        return Stack(children: [
                                          Positioned(
                                            left: at.dx + 14 * k,
                                            top: at.dy + 10 * k,
                                            child: Image.asset('assets/icons/cost/interact.png', width: 26 * k, height: 26 * k),
                                          ),
                                        ]);
                                      },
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
                  ),
                ),
                if (_activePings(m).isNotEmpty)
                  Positioned.fill(
                    child: PingArrows(
                      pings: _activePings(m),
                      map: m,
                      transform: _transform,
                      // O mestre enxerga o mapa todo: seta só para fora da tela.
                      hidden: (c) => _playerView && visible != null && !visible.contains(m.key(c.x, c.y)),
                    ),
                  ),
                if (widget.mode != TableMode.exploration && order.isNotEmpty)
                  Positioned(left: 8, top: 8, child: _initiativePanel(s, order)),
                // Relógio de turnos sempre à vista: o mestre em todos os modos;
                // o jogador em turnos/combate (na exploração ele está na hotbar).
                // Mestre: de que altura olha o mapa (pontes acima viram sombra).
                if (widget.isDm && !ctl.editMode && map.bridges.isNotEmpty && ctl.viewMode == 'manual')
                  Positioned(right: 8, top: 88, child: _altitudeControl(s)),
                // Desenhando: o tempo está parado, então o relógio dá lugar à
                // ferramenta ativa.
                if (widget.isDm && ctl.editMode)
                  Positioned(right: 8, top: 8, child: ActiveToolBadge(ctl: ctl))
                else if (widget.isDm || widget.mode != TableMode.exploration)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: IgnorePointer(
                      child: TurnClock(
                        mode: widget.mode,
                        combat: _combat,
                        size: 72,
                        characterName: widget.isDm
                            ? null
                            : widget.characters.where((c) => c.owner == widget.playerName).firstOrNull?.name,
                      ),
                    ),
                  ),
                if (widget.isDm && ctl.editMode)
                  Positioned(left: 8, right: 64, bottom: 8, child: Center(child: DrawHotbar(ctl: ctl, draw: _draw))),
                Positioned.fill(child: _turnBanner(s)),
                if (ctl.placing != null)
                  Positioned(
                    top: 8,
                    left: 56,
                    right: 56,
                    child: Center(
                      child: Material(
                        key: const ValueKey('placing-banner'),
                        color: HubColors.panel.withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const PawnIcon(size: 18),
                            const SizedBox(width: 8),
                            Flexible(child: Text(s.t('place.tap'))),
                            TextButton(onPressed: () => ctl.setPlacing(null), child: Text(s.t('common.cancel'))),
                          ]),
                        ),
                      ),
                    ),
                  ),
                if (ctl.targeting != null)
                  Positioned(
                    top: 8,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Material(
                        color: HubColors.panel.withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.gps_fixed, color: HubColors.gold, size: 18),
                            const SizedBox(width: 8),
                            Text('${ctl.targeting!.label} · ${s.t(ctl.targeting!.jump != null ? 'jump.pick' : ctl.targeting!.areaRadius > 0 ? 'target.pickArea' : 'target.pick')}'),
                            // Vários alvos (José, 31/12): contador e confirmar.
                            if (ctl.targeting!.maxTargets > 1 && ctl.targeting!.areaRadius == 0) ...[
                              const SizedBox(width: 12),
                              Text(s.t('target.multi', {'n': '${_multiPicks.length}', 'max': '${ctl.targeting!.maxTargets}'}),
                                  key: const ValueKey('target-multi-count'),
                                  style: const TextStyle(color: HubColors.gold, fontWeight: FontWeight.w800)),
                              if (_multiPicks.isNotEmpty) ...[
                                IconButton(
                                  tooltip: s.t('target.multiClear'),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.backspace_outlined, size: 18),
                                  onPressed: () => setState(_multiPicks.removeLast),
                                ),
                                FilledButton(key: const ValueKey('target-multi-confirm'), onPressed: _multiConfirm, child: Text(s.t('common.confirm'))),
                              ],
                            ],
                            const SizedBox(width: 8),
                            TextButton(onPressed: _cancelTargeting, child: Text(s.t('common.cancel'))),
                          ]),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  right: 8,
                  bottom: phoneLayout ? null : 8,
                  top: phoneLayout ? 8 : null,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    // Celular: aproximar e afastar sem pinça.
                    if (phoneLayout) ...[
                      IconButton.filledTonal(
                        key: const ValueKey('table-zoom-in'),
                        visualDensity: VisualDensity.compact,
                        tooltip: s.t('table.zoomIn'),
                        icon: const Icon(Icons.zoom_in, size: 20),
                        onPressed: () => _zoomBy(1.25),
                      ),
                      IconButton.filledTonal(
                        key: const ValueKey('table-zoom-out'),
                        visualDensity: VisualDensity.compact,
                        tooltip: s.t('table.zoomOut'),
                        icon: const Icon(Icons.zoom_out, size: 20),
                        onPressed: () => _zoomBy(0.8),
                      ),
                    ],
                    IconButton.filledTonal(
                      visualDensity: phoneLayout ? VisualDensity.compact : null,
                      tooltip: s.t('table.center'),
                      icon: Icon(Icons.center_focus_strong, size: phoneLayout ? 20 : null),
                      onPressed: () => setState(_centerView),
                    ),
                  ]),
                ),
              ],
            ),
          );
          }),
        ),
      ],
    );
  }

  /// "Turno de X" a cada troca de turno (combate e modo por turnos).
  Widget _turnBanner(AppStrings s) {
    var key = '';
    var text = '';
    final order = (_combat['order'] as List?) ?? const [];
    if (widget.mode != TableMode.exploration && order.isNotEmpty) {
      final cur = ((_combat['current'] as int?) ?? 0).clamp(0, order.length - 1);
      final entry = order[cur] as Map;
      final name = entry['world'] == true ? s.t('turn.world') : '${entry['name'] ?? ''}';
      key = '${_combat['round']}|$cur|${entry['tokenId'] ?? 'world'}';
      text = s.t('turn.banner', {'name': name});
    }
    return TurnBanner(turnKey: key, text: text);
  }

  bool _tokenShown(MapToken t, Set<int>? visible) {
    if (!_playerView) return true;
    if (t.hidden) return false;
    // No escuro (luz 0) só aparecem aliados e tokens de jogadores.
    final ally = _isPlayerToken(t) || t.attitude == 'friendly';
    if (!ally && map.ambient != Ambient.bright && _lightAt(t.x, t.y) == 0) return _sensed(t) == SenseUse.precise;
    // Embaixo das copas num mapa escuro: oculto (só quem está ao lado vê).
    if (!ally && map.canopyCover(t) == 2 && !_viewers.any((v) => map.within(v.x, v.y, t.x, t.y, 1))) {
      return _sensed(t) == SenseUse.precise;
    }
    if (visible == null) return true;
    return visible.contains(map.key(t.x, t.y)) || _viewers.contains(t) || _sensed(t) == SenseUse.precise;
  }

  bool _blindViewer(MapToken v) => _tableSenses[v.id]?.any((m) => m.trait!.use == SenseUse.blind) ?? false;

  /// Como os sentidos (não visuais) de quem olha percebem [t]: preciso
  /// (aparece), impreciso (só o contorno) ou null.
  SenseUse? _sensed(MapToken t) {
    if (_tableSenses.isEmpty) return null;
    SenseUse? best;
    for (final v in _viewers) {
      if (v.id == t.id) continue;
      for (final m in _tableSenses[v.id] ?? const <TraitMention>[]) {
        final tr = m.trait!;
        final r = m.squares;
        if (tr.use == SenseUse.blind || r == null || best == tr.use) continue;
        if (!map.within(v.x, v.y, t.x, t.y, r) || !_senseReaches(tr.target, t)) continue;
        if (tr.use == SenseUse.precise) return SenseUse.precise;
        best = SenseUse.imprecise;
      }
    }
    return best;
  }

  bool _senseReaches(SenseTarget target, MapToken t) {
    final c = _characterOf(t);
    final cr = t.creature;
    String traits() => (c != null ? widget.engine.creatureTraitsOf(c).join(' ') : '${cr?['traits'] ?? ''}').toLowerCase();
    switch (target) {
      case SenseTarget.any:
        return true;
      case SenseTarget.ground:
        return !_flies(t) && (t.elev == null || t.elev! <= map.elevAt(t.x, t.y));
      case SenseTarget.living:
        return !RegExp('construct').hasMatch(traits());
      case SenseTarget.mind:
        return !RegExp('mindless|sem mente').hasMatch(traits());
      case SenseTarget.water:
        return map.waterAt(t.x, t.y);
      case SenseTarget.wounded:
        if (c != null) return c.hp < widget.engine.maxHp(c);
        final max = (cr?['hp'] as num?) ?? 0;
        return ((cr?['hpNow'] as num?) ?? max) < max;
    }
  }

  Widget _sensedMarker(MapToken t) {
    final c = _tokenCenter(t);
    final box = cellSize * t.footprint;
    return Positioned(
      key: ValueKey('sensed-${t.id}'),
      left: c.dx - box / 2,
      top: c.dy - box / 2,
      width: box,
      height: box,
      child: const IgnorePointer(child: SensedMarker()),
    );
  }

  Widget _toolbar(AppStrings s) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (widget.isDm && widget.mode == TableMode.exploration)
            IconButton(
              tooltip: s.t('undo.action'),
              onPressed: ctl.undoAction,
              icon: const Icon(Icons.undo),
            ),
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
    final selected = t.id == _selectedToken || _multi.contains(t.id);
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
    // Celular: o token só arrasta depois de selecionado (toque seleciona).
    final movable = _canMove(t) && !_editing && (!phoneLayout || _selectedToken == t.id);
    // Imagem do token: a do token, a imagem de token da ficha ligada ou,
    // numa criatura, a do bestiário (asset do app).
    // Disfarce/transformação (José, 30/12): a imagem da forma (asset).
    final form = c?.form;
    // Forma com imagem escolhida pelo jogador (arquivo) ou arte do app (asset).
    final formImg = form?['image'] is String ? '${form!['image']}' : null;
    final formArt = formImg != null && formImg.startsWith('assets/') ? formImg : null;
    final formFile = formArt == null && formImg != null && _hasImage(formImg) ? formImg : null;
    final tokenImg = formArt ?? formFile ?? t.image ?? c?.tokenImage;
    final ImageProvider? face = formArt != null
        ? AssetImage(formArt)
        : tokenImg != null && _hasImage(tokenImg)
        ? FileImage(File(tokenImg))
        : (cr == null ? null : switch (creatureArtFor(widget.engine.system.id, cr)) { final a? => AssetImage(a), _ => null });

    final f = t.footprint;
    final box = t.sizeCategory == 'tiny' ? cellSize * 0.6 : cellSize * f;
    // Token em branco pode ser retangular (2×3, 1×4...).
    final boxW = t.isBlank ? cellSize * t.footW : box, boxH = t.isBlank ? cellSize * t.footH : box;
    // PV como contorno: verde (cheio) → vermelho → preto (caído, com caveira).
    final down = hp != null && hp <= 0;
    final ring = hp == null
        ? (c == null ? dispositionColor(t.attitude) : Colors.black54)
        : (down ? Colors.black : Color.lerp(const Color(0xFFE5332A), const Color(0xFF4CD964), hp)!);
    final band = _bandOf(t);
    final Widget avatar = t.isBlank ? _blankAvatar(t, boxW, boxH, selected || isTurn) : Container(
      width: hp == null ? box - 6 : box - 13,
      height: hp == null ? box - 6 : box - 13,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Color(t.color),
        border: hp == null ? Border.all(color: ring, width: selected || isTurn ? 3 : 2) : null,
        boxShadow: [
          // Seleção (dourado) e turno (branco) viram brilho por fora do contorno de PV.
          if (ctl.targeting != null && (t.id == _targetPick || _multiPicks.contains(t.id))) const BoxShadow(color: Color(0xFFFF6B3D), blurRadius: 16, spreadRadius: 4),
          if (ctl.targeting != null && t.id != _targetPick && !_multiPicks.contains(t.id) && t.id != ctl.targeting!.actorTokenId && _inRange(t) &&
              ctl.targeting!.invalidReason?.call(t) == null)
            const BoxShadow(color: Color(0xFFFFD36B), blurRadius: 8, spreadRadius: 1),
          if (isTurn) const BoxShadow(color: Colors.white, blurRadius: 12, spreadRadius: 2),
          if (selected && !isTurn) const BoxShadow(color: HubColors.gold, blurRadius: 10, spreadRadius: 2),
          BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 4),
        ],
        image: face == null ? null : DecorationImage(image: face, fit: BoxFit.cover),
      ),
      alignment: Alignment.center,
      child: tokenImg == null && face == null
          ? Text(
              initials,
              style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
            )
          : null,
    );

    // Centro do token: no meio das casas que ele ocupa.
    final home = _tokenCenter(t);
    // Modo de movimento animado (token_animations.dart): voo balança;
    // escavação cava e some (no combate, embaixo da terra até o fim do turno;
    // na exploração, a cada movimento).
    final moveMode = _flies(t) ? 'fly' : _moveMode(t);
    final underground = _underground(t);
    final burrowTrip = moveMode == 'burrow' && !underground;
    // Salto novo: o token anda no tempo do arco (TokenMotion faz o pulo).
    final leaping = (_jumpSeen[t.id] ??= t.jumps) != t.jumps;
    if (leaping) _jumpSeen[t.id] = t.jumps;
    Widget at(Offset center, Widget child) {
      final pos = center - Offset(boxW / 2, boxH / 2);
      return AnimatedPositioned(
        duration: dragging
            ? Duration.zero
            : leaping
            ? TokenAnimConfig.jumpArc
            : (burrowTrip ? TokenAnimConfig.burrowTrip : const Duration(milliseconds: 420)),
        curve: leaping ? Curves.linear : (burrowTrip ? burrowTripCurve : Curves.easeInOutCubic),
        left: pos.dx,
        top: pos.dy,
        width: boxW,
        height: boxH,
        child: child,
      );
    }

    // Movimento fluido (patrulha, clique ou arrasto confirmado); durante o
    // arrasto o token segue o dedo/mouse sem atraso.
    //
    // Camada própria por token: arrastar um token (ou mudar outro) não
    // redesenha os outros, que reaproveitam a imagem já pronta.
    final body = RepaintBoundary(
        child: IgnorePointer(
        ignoring: ctl.editMode,
        child: Opacity(
        opacity: t.hidden || _translucent(t) ? 0.5 : (!_playerView && _stealthOf(t) != null ? 0.7 : 1),
        child: Tooltip(
          message: t.name,
          waitDuration: const Duration(milliseconds: 600),
          child: GestureDetector(
            onTap: () => _placeAt(_tokenCenter(t)) ? null : (ctl.targeting != null ? _targetTap(t) : _selectToken(t)),
            onDoubleTap: widget.isDm ? () => _tokenMenu(t) : null,
            // O arrasto conta desde o toque (o token não fica para trás do
            // ponteiro; sem grid, ele para exatamente onde foi solto).
            dragStartBehavior: DragStartBehavior.down,
            onPanStart: movable
                ? (d) {
                    _selectToken(t);
                    setState(() {
                      _dragToken = t.id;
                      _dragStart = Point(t.x, t.y);
                      _dragFrom = home;
                      _dragPos = home;
                    });
                  }
                : null,
            onPanUpdate: movable ? (d) => _dragPos = (_dragPos ?? Offset.zero) + d.delta : null,
            onPanEnd: movable
                ? (_) {
                    // Casa de referência (canto superior esquerdo) para tokens grandes.
                    final from = Point(t.x, t.y);
                    final ok = _free && _dragPos != null ? _freeMove(t, _dragPos!) : _tryMove(t, _dragCell(t));
                    if (ok && _multi.contains(t.id)) _moveGroup(t, t.x - from.x, t.y - from.y);
                    setState(() {
                      _dragToken = null;
                      _dragStart = null;
                      _dragFrom = null;
                      _dragPos = null;
                    });
                    if (ok) ctl.save();
                  }
                : null,
            child: TokenMotion(
              size: box,
              mode: moveMode,
              underground: underground,
              jumps: t.jumps,
              cell: Point(t.x, t.y),
              seeThrough: !_playerView || _canMove(t),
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
                // Tag "Jogador": selo com bonequinho, na cor que o dono escolheu
                // no perfil do multiplayer (José, 31/12); sem dono/cor, azul.
                if (_isPlayerToken(t))
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: _ownerColor(t) ?? dispositionColor('player'),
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
                // Surpreso: estrelinha amarela no topo.
                if (t.creature?['surprised'] == true)
                  const Positioned(
                    top: -8,
                    child: Icon(Icons.flare, size: 16, color: Color(0xFFFFE45C), shadows: [Shadow(blurRadius: 3)]),
                  ),
                // Escondendo: olho riscado no canto inferior esquerdo.
                if (_hiding(t))
                  const Positioned(
                    bottom: 0,
                    left: 0,
                    child: Icon(Icons.visibility_off, size: 15, color: Color(0xFFB9C8FF), shadows: [Shadow(blurRadius: 3)]),
                  ),
                // Desprevenido: "!" no canto superior esquerdo.
                if (_offGuard(t))
                  Positioned(
                    top: -6,
                    left: -6,
                    child: IgnorePointer(
                      child: Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFC233),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black, width: 1.2),
                          boxShadow: const [BoxShadow(color: Color(0xAAFFC233), blurRadius: 6)],
                        ),
                        child: const Text('!', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 13, height: 1)),
                      ),
                    ),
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
                // Forma: máscara (disfarce) ou pata (transformação); invocação: brilho.
                if (form != null || t.creature?['summoner'] != null)
                  Positioned(
                    top: -7,
                    right: box * 0.18,
                    child: IgnorePointer(
                      child: Container(
                        key: ValueKey('form-badge-${t.id}'),
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(10), border: Border.all(color: HubColors.gold, width: 1)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(
                            switch (form?['kind']) {
                              null => Icons.auto_awesome,
                              'disguise' => Icons.theater_comedy,
                              'shape' => Icons.change_circle_outlined,
                              _ => Icons.pets,
                            },
                            size: 12,
                            color: HubColors.gold,
                          ),
                          // Rodadas que restam da invocação ou da forma (José,
                          // 30/12; como a contagem do movimento).
                          if (((t.creature?['summonRounds'] ?? form?['rounds']) as num?)?.toInt() case final n?)
                            Padding(
                              padding: const EdgeInsets.only(left: 2, right: 2),
                              child: Text('$n', key: ValueKey('summon-rounds-${t.id}'), style: const TextStyle(color: HubColors.gold, fontSize: 10, fontWeight: FontWeight.w800, height: 1)),
                            ),
                        ]),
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
      );
    // Arrasto: só a posição deste token acompanha o ponteiro (sem reconstruir
    // a mesa). A mesma estrutura para todos, para o gesto não se perder.
    // Chave por token (José, 31/12): quando o zoom tira ou põe tokens na
    // lista, cada um mantém a própria animação. Sem ela, um token herdava a
    // posição antiga de outro e "andava" sem ter saído do lugar.
    return ValueListenableBuilder<Offset?>(
      key: ValueKey('token-${t.id}'),
      valueListenable: dragging ? _dragPosN : _noDrag,
      child: body,
      // Escavando fora do combate, o token fica onde está enquanto é
      // arrastado (um monte de terra segue o dedo) e, ao soltar, cava, anda
      // por baixo e sai no destino.
      builder: (_, p, child) => at(dragging && !burrowTrip ? (p ?? home) : home, child!),
    );
  }

  // Régua do arrasto: o caminho (custo, bloqueio) só é recalculado quando
  // o ponteiro muda de casa, não a cada movimento.
  (Point<int>, Widget)? _rulerCache;

  Widget _ruler(TableMap m) {
    final t = m.tokens.where((t) => t.id == _dragToken).firstOrNull;
    if (t == null) return const SizedBox.shrink();
    if (_free) return _freeRuler(t);
    final cell = _dragCell(t);
    final cached = _rulerCache;
    if (cached != null && cached.$1 == cell) return cached.$2;
    final w = _rulerAt(m, cell);
    _rulerCache = (cell, w);
    return w;
  }

  Widget _rulerAt(TableMap m, Point<int> cell) {
    final start = _dragStart!;
    final t = m.tokens.firstWhere((t) => t.id == _dragToken);
    final ghost = _translucent(t);
    final cheat = widget.isDm && ctl.cheats;
    final blocked = _occupied(t, cell.x, cell.y, ignoreGroup: _multi.contains(t.id)) ||
        !cheat &&
        (!_fits(t, cell.x, cell.y) ||
            m.walkLevel(start.x, start.y, cell.x, cell.y,
                    translucent: ghost, size: t.sizeCategory, level: m.tokenLevel(t), fly: _flies(t), climb: _climbs(t), burrow: _moveMode(t) == 'burrow') ==
                null);
    // Terreno difícil conta em dobro (rótulo mostra o custo real).
    final squares = cheat ? _squares(start, cell) : _moveCost(t, cell);
    final limit = widget.mode == TableMode.exploration || cheat ? null : _speedSquares(t);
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
            color: Color(AppSettingsScope.of(context).pingColor),
            from: _centerAt(t, start.x, start.y),
            to: _centerAt(t, cell.x, cell.y),
            label: label,
            overLimit: over,
            // Perto do topo visível, o rótulo vai para baixo do token.
            below: _centerAt(t, cell.x, cell.y).dy - 60 < _transform.toScene(Offset.zero).dy,
          ),
        ),
      ),
    );
  }

  /// Régua sem grid: linha reta do centro de partida até o ponteiro, com a
  /// distância exata (e o que sobra do turno).
  Widget _freeRuler(MapToken t) {
    final from = _dragFrom ?? _tokenCenter(t);
    final (cell, off) = _freeCell(t, _dragPos!);
    final to = _centerAt(t, cell.x, cell.y) + off;
    final squares = (to - from).distance / cellSize;
    final cheat = widget.isDm && ctl.cheats;
    final limit = widget.mode == TableMode.exploration || cheat ? null : _speedSquares(t);
    final blocked = _freeBlocked(t, to) || !cheat && !_fits(t, cell.x, cell.y);
    final over = blocked || (limit != null && squares > _moveLeft(t) + _credit(t) / 1000 + 0.001);
    final label = blocked
        ? '✕ ${_freeLabel(squares)}'
        : limit == null
            ? _freeLabel(squares)
            : '${_freeLabel(squares)} / ${_distanceLabel(limit)}';
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: RulerPainter(
            color: Color(AppSettingsScope.of(context).pingColor),
            from: from,
            to: to,
            label: label,
            overLimit: over,
            below: to.dy - 60 < _transform.toScene(Offset.zero).dy,
          ),
        ),
      ),
    );
  }

  /// Distância com fração (sem grid): "4,2 m" ou "14 ft".
  String _freeLabel(double squares) {
    final mv = widget.engine.system.mapOf('movement');
    if (_unit == 'ft') return '${(squares * ((mv['gridSquareFeet'] as num?) ?? 5)).round()} ft';
    final m = squares * ((mv['gridSquare'] as num?) ?? 1.5);
    return '${m.toStringAsFixed(1).replaceAll('.', ',')} m';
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
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: s.t('undo.action'),
                onPressed: ctl.undoAction,
                icon: const Icon(Icons.undo, size: 18),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: s.t('undo.turn'),
                onPressed: ctl.undoTurn,
                icon: const Icon(Icons.history, size: 18),
              ),
            ]),
          ],
        ],
      ),
    );
  }

  /// Configurações do token (mestre; duplo clique ou engrenagem do anel):
  /// disposição, forçar no combate, caminho programado e ajustes do token.
  Future<void> _tokenMenu(MapToken t) async {
    if (t.isBlank) return _editBlank(t);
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
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
              const Divider(),
              ..._tokenSettings(s, t, changed),
            ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
        );
      }),
    );
    _menuToken = null;
    ctl.save();
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- Anel do token

  /// O anel aparece no token selecionado do mestre (fora da prévia de
  /// jogador) e no token do próprio jogador; some ao arrastar, mirar ou editar.
  bool _ringShown(MapToken t) {
    if (_dragToken != null || ctl.targeting != null || _editing || ctl.editMode || _multi.length > 1) return false;
    if (widget.isDm) return !ctl.playerView;
    return _characterOf(t)?.owner == widget.playerName;
  }

  Widget _ringLayer(MapToken t) => Positioned.fill(
        child: AnimatedBuilder(
          animation: _transform,
          builder: (context, _) {
            final scale = _transform.value.getMaxScaleOnAxis();
            final radius = (t.sizeCategory == 'tiny' ? cellSize * 0.6 : cellSize * t.footprint) / 2;
            return Stack(clipBehavior: Clip.none, children: [
              if (_wheelToken == t.id)
                ConditionWheel(
                  key: ValueKey('wheel-${t.id}'),
                  center: _tokenCenter(t),
                  tokenRadius: radius,
                  scale: scale,
                  conditions: widget.engine.system.conditions,
                  active: _conditionsOf(t),
                  onSet: (id, v) => _setCondition(t, id, v),
                  onClose: () => setState(() => _wheelToken = null),
                )
              else
                TokenRing(
                  center: _tokenCenter(t),
                  tokenRadius: radius,
                  scale: scale,
                  actions: _ringActions(t),
                  open: _ringOpenFor == t.id,
                  onToggle: () => setState(() => _ringOpenFor = _ringOpenFor == t.id ? null : t.id),
                ),
            ]);
          },
        ),
      );

  /// Seletor de altitude do mestre (abaixo do relógio de turnos).
  Widget _altitudeControl(AppStrings s) {
    final lv = ctl.viewLevel;
    void set(int? v) => setState(() => ctl.viewLevel = v?.clamp(TableMap.minLevel, TableMap.maxLevel));
    return Material(
      key: const ValueKey('altitude-view'),
      color: HubColors.panel.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(12),
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: s.t('altitude.down'),
            icon: const Icon(Icons.keyboard_arrow_down, size: 18),
            onPressed: () => set((lv ?? 0) - 1),
          ),
          Tooltip(
            message: s.t('altitude.hint'),
            child: InkWell(
              key: const ValueKey('altitude-all'),
              onTap: () => set(lv == null ? 0 : null),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.layers_outlined, size: 16, color: HubColors.gold),
                  const SizedBox(width: 4),
                  Text(lv == null ? s.t('altitude.all') : s.t('altitude.level', {'n': '$lv'}),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: s.t('altitude.up'),
            icon: const Icon(Icons.keyboard_arrow_up, size: 18),
            onPressed: () => set((lv ?? 0) + 1),
          ),
        ]),
      ),
    );
  }

  /// Botões do anel, em sentido horário a partir do topo.
  List<RingAction> _ringActions(MapToken t) {
    final s = context.strings;
    final ch = _characterOf(t);
    final dm = widget.isDm;
    // Jogador não abre a ficha de criatura (José, 24/12): só a do personagem.
    final sheet = ch != null || (t.creature != null && dm);
    final conds = _conditionsOf(t).length;
    final move = widget.mode == TableMode.exploration || !sheet ? null : _moveLeft(t);
    return [
      if (dm && sheet) RingAction(id: 'hp', icon: Icons.favorite, color: HubColors.ember, label: s.t('ring.hp'), onTap: (_) => _hpDialog(t)),
      if (sheet) RingAction(id: 'sheet', icon: Icons.description_outlined, label: s.t('ring.sheet'), onTap: (_) => _openSheetOf(t)),
      if (dm && !t.isPlayer && !t.isBlank)
        RingAction(id: 'attitude', icon: Icons.mood, color: dispositionColor(t.attitude), label: s.t('ring.attitude'), onTap: (ctx) => _attitudeMenu(ctx, t)),
      if (sheet) RingAction(id: 'roll', icon: Icons.casino_outlined, label: s.t('ring.roll'), onTap: (ctx) => _rollMenu(ctx, t)),
      if (dm && sheet) RingAction(id: 'bonus', icon: Icons.exposure, label: s.t('ring.bonus'), onTap: (_) => _bonusDialog(t)),
      if (dm && sheet)
        RingAction(
          id: 'conditions',
          icon: Icons.blur_circular,
          label: s.t('ring.conditions'),
          badge: conds > 0 ? '$conds' : null,
          onTap: (_) => setState(() => _wheelToken = t.id),
        ),
      if (dm)
        RingAction(
          id: 'hide',
          icon: t.hidden ? Icons.visibility_off : Icons.visibility,
          active: t.hidden,
          label: s.t(t.hidden ? 'ring.show' : 'ring.hide'),
          onTap: (_) => setState(() {
            t.hidden = !t.hidden;
            ctl.save();
          }),
        ),
      if (dm && !t.isPlayer && t.characterId == null && isHumanoid(t.creature))
        RingAction(
          id: 'torch',
          icon: Icons.local_fire_department,
          color: const Color(0xFFFFA040),
          active: t.torch,
          label: s.t(t.torch ? 'ring.torchOff' : 'ring.torchOn'),
          onTap: (_) => setState(() {
            t.torch = !t.torch;
            ctl.save();
          }),
        ),
      if (move != null)
        RingAction(id: 'move', icon: Icons.directions_walk, badge: '$move', label: s.t('ring.move', {'n': '$move'}), onTap: (_) => _moveDialog(t)),
      if (dm)
        RingAction(id: 'image', icon: Icons.image_outlined, active: t.image != null, label: s.t('ring.image'), onTap: (ctx) => _imageMenu(ctx, t)),
      if (dm) RingAction(id: 'settings', icon: Icons.settings, label: s.t('ring.settings'), onTap: (_) => _tokenMenu(t)),
    ];
  }

  /// Menu junto do botão que o abriu.
  Future<T?> _menuAt<T>(BuildContext ctx, List<PopupMenuEntry<T>> items) {
    final box = ctx.findRenderObject() as RenderBox;
    final overlay = Overlay.of(ctx).context.findRenderObject() as RenderBox;
    final rect = Rect.fromPoints(box.localToGlobal(Offset.zero, ancestor: overlay), box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay));
    return showMenu<T>(context: ctx, position: RelativeRect.fromRect(rect, Offset.zero & overlay.size), items: items);
  }

  /// Condições ativas do token: id → valor.
  Map<String, int> _conditionsOf(MapToken t) {
    final ch = _characterOf(t);
    if (ch != null) return {for (final c in ch.conditions) c.id: c.value};
    return {
      for (final e in ((t.creature?['conditions'] as Map?) ?? const {}).entries)
        if (((e.value as num?) ?? 0) > 0) '${e.key}': (e.value as num).toInt(),
    };
  }

  /// Muda o valor de uma condição (0 ou menos tira; nunca fica negativa).
  void _setCondition(MapToken t, String id, int value) {
    final ch = _characterOf(t);
    if (ch != null) {
      widget.engine.setConditionValue(ch, id, value);
      ctl.touchByDm(ch.id);
    } else if (t.creature != null) {
      final c = Map<String, dynamic>.from((t.creature!['conditions'] as Map?) ?? const {});
      if (value > 0 && creatureImmune(t.creature!, id)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('cond.immune', {'name': t.name})), duration: const Duration(seconds: 2)),
        );
        return;
      }
      if (value <= 0) {
        c.remove(id);
      } else {
        c[id] = min(value, widget.engine.maxValue(widget.engine.conditionDef(id) ?? const {}));
      }
      t.creature!['conditions'] = c;
    }
    ctl.save();
    setState(() {});
  }

  /// Fim do turno da criatura: condições com `endOfTurnDecrease` caem.
  void _creatureEndTurn(Map<String, dynamic> cr) {
    final c = Map<String, dynamic>.from((cr['conditions'] as Map?) ?? const {});
    for (final id in [...c.keys]) {
      final d = widget.engine.conditionDef(id)?['endOfTurnDecrease'];
      if (d is! num) continue;
      final v = ((c[id] as num?) ?? 0).toInt() - d.toInt();
      if (v <= 0) {
        c.remove(id);
      } else {
        c[id] = v;
      }
    }
    cr['conditions'] = c;
  }

  int _moveLeft(MapToken t) {
    final ch = _characterOf(t);
    if (ch != null && !_isCreature(t)) return ch.actionsUsed['moveLeft'] ?? 0;
    return t.creature == null ? 0 : ((_creatureUsed(t)['moveLeft'] as num?)?.toInt() ?? 0);
  }

  void _setMoveLeft(MapToken t, int v) {
    final ch = _characterOf(t);
    if (ch != null && !_isCreature(t)) {
      ch.actionsUsed['moveLeft'] = max(0, v);
      ctl.touchByDm(ch.id);
    } else if (t.creature != null) {
      _creatureUsed(t)['moveLeft'] = max(0, v);
    }
    ctl.save();
    setState(() {});
  }

  void _openSheetOf(MapToken t) {
    final ch = _characterOf(t);
    if (ch != null) {
      widget.onOpenSheet?.call(ch);
    } else if (t.creature != null && widget.isDm) {
      // Ficha de criatura só para o mestre (sem metagaming).
      showCreatureSheet(context, t.creature!, onRoll: (label, expr) {
        final r = _roller.roll(expr);
        widget.onLog({'label': label, 'expr': expr, 'total': r.total, 'detail': r.breakdown});
      });
    }
  }

  Future<void> _attitudeMenu(BuildContext ctx, MapToken t) async {
    final s = context.strings;
    final v = await _menuAt<String>(ctx, [
      for (final d in const ['friendly', 'neutral', 'hostile'])
        CheckedPopupMenuItem(value: d, checked: t.attitude == d, child: Text(s.t('token.$d'), style: TextStyle(color: dispositionColor(d)))),
    ]);
    if (v == null || !mounted) return;
    setState(() {
      t.disposition = v;
      if (v != 'neutral') t.forceCombat = false;
    });
    ctl.save();
  }

  /// Rolagem com atributos: da ficha (o mesmo menu do atributo) ou da
  /// criatura (Percepção, salvaguardas e perícias do bestiário).
  Future<void> _rollMenu(BuildContext ctx, MapToken t) async {
    final s = context.strings;
    final e = widget.engine;
    final ch = _characterOf(t);
    if (ch != null) {
      final id = await _menuAt<String>(ctx, [
        for (final a in e.system.attributes) PopupMenuItem(value: '${a['id']}', child: Text(s.pick(a['name']))),
      ]);
      if (id == null || !mounted) return;
      await showAttributeMenu(
        context,
        engine: e,
        character: ch,
        attributeId: id,
        onRoll: (label, line) => widget.onRollLine?.call(ch, label, line),
        onChanged: ctl.save,
      );
      return;
    }
    final cr = t.creature;
    if (cr == null) return;
    final saves = (cr['saves'] as Map?) ?? const {};
    final skills = (cr['skills'] as Map?) ?? const {};
    String skillName(String id) {
      final def = e.system.skills.where((x) => x['id'] == id).firstOrNull;
      return def == null ? id : s.pick(def['name']);
    }

    final options = <(String, num)>[
      if (cr['perception'] is num) (s.t('ring.perception'), cr['perception'] as num),
      for (final x in saves.entries)
        if (x.value is num) (s.t('ring.save.${x.key}') == 'ring.save.${x.key}' ? '${x.key}' : s.t('ring.save.${x.key}'), x.value as num),
      for (final x in skills.entries)
        if (x.value is num) (skillName('${x.key}'), x.value as num),
    ];
    final pick = await _menuAt<int>(ctx, [
      for (var i = 0; i < options.length; i++) PopupMenuItem(value: i, child: Text('${options[i].$1}  ${options[i].$2 >= 0 ? '+' : ''}${options[i].$2}')),
    ]);
    if (pick == null || !mounted) return;
    final bonus = options[pick].$2.toInt() + creatureGmBonus(cr, 'roll', consume: true);
    final expr = '1d20${bonus >= 0 ? '+' : ''}$bonus';
    final r = _roller.roll(expr);
    widget.onLog({'label': '${t.name} · ${options[pick].$1}', 'expr': expr, 'total': r.total, 'detail': r.breakdown});
    ctl.save();
  }

  Future<void> _hpDialog(MapToken t) async {
    final s = context.strings;
    final field = TextEditingController();
    final r = await showDialog<(int, int)>(
      context: context,
      builder: (ctx) {
        int n() => int.tryParse(field.text.trim())?.abs() ?? 0;
        return AlertDialog(
          title: Text('${t.name} · ${s.t('ring.hp')}'),
          content: TextField(
            key: const ValueKey('ring-hp-field'),
            controller: field,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: s.t('ring.hpAmount')),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
            OutlinedButton.icon(
              key: const ValueKey('ring-heal'),
              icon: const Icon(Icons.add, color: Color(0xFF6FE38A)),
              label: Text(s.t('dice.heal')),
              onPressed: () => Navigator.pop(ctx, (0, n())),
            ),
            FilledButton.icon(
              key: const ValueKey('ring-damage'),
              icon: const Icon(Icons.remove),
              label: Text(s.t('dice.damage')),
              onPressed: () => Navigator.pop(ctx, (n(), 0)),
            ),
          ],
        );
      },
    );
    if (r == null || (r.$1 == 0 && r.$2 == 0) || !mounted) return;
    final hpOf = _characterOf(t);
    if (hpOf != null && widget.isDm) ctl.touchByDm(hpOf.id);
    if (widget.onApplyValue != null) {
      widget.onApplyValue!(t, r.$1, r.$2);
    } else if (t.creature != null) {
      _changeHp(t, r.$2 - r.$1);
    }
    setState(() {});
  }

  /// Bônus condicional do mestre: no próximo teste ou na CA. Dura uma
  /// rodada; dado na exploração, espera o modo turnos/combate começar e
  /// então conta a rodada.
  Future<void> _bonusDialog(MapToken t) async {
    final s = context.strings;
    var target = 'roll';
    var amount = 2;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(scrollable: true,
          title: Text('${t.name} · ${s.t('ring.bonus')}'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'roll', label: Text(s.t('ring.bonusRoll'))),
                ButtonSegment(value: 'ac', label: Text(s.t('ring.bonusAc'))),
              ],
              selected: {target},
              onSelectionChanged: (v) => setLocal(() => target = v.first),
            ),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(icon: const Icon(Icons.remove), onPressed: amount > -10 ? () => setLocal(() => amount = amount - 1 == 0 ? -1 : amount - 1) : null),
              Text(amount > 0 ? '+$amount' : '$amount', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              IconButton(icon: const Icon(Icons.add), onPressed: amount < 10 ? () => setLocal(() => amount = amount + 1 == 0 ? 1 : amount + 1) : null),
            ]),
            Text(s.t(widget.mode == TableMode.exploration ? 'ring.bonusHintExploration' : 'ring.bonusHint'),
                style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
            FilledButton(key: const ValueKey('ring-bonus-apply'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.confirm'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    _addGmBonus(t, target, amount);
  }

  void _addGmBonus(MapToken t, String target, int amount) {
    final s = context.strings;
    final round = (_combat['round'] as num?)?.toInt() ?? 1;
    final fx = <String, dynamic>{
      'id': 'gm-${DateTime.now().microsecondsSinceEpoch}',
      'name': s.t('ring.bonusName'),
      'gm': true,
      'target': target,
      'amount': amount,
      'effects': {
        'modifiers': [
          {'to': target == 'ac' ? ['ac'] : ['checks', 'saves', 'attacks', 'initiative'], 'amount': amount},
        ],
      },
      if (target == 'roll') 'until': 'nextRoll',
      'gmExpire': widget.mode == TableMode.exploration ? 'combat' : {'round': round, 'index': (_combat['current'] as num?)?.toInt() ?? 0},
    };
    final ch = _characterOf(t);
    if (ch != null) {
      ch.activeEffects.add(fx);
      ctl.touchByDm(ch.id);
    } else if (t.creature != null) {
      ((t.creature!['gmBonus'] as List?) ?? (t.creature!['gmBonus'] = <dynamic>[])).add(fx);
    }
    final sign = amount > 0 ? '+$amount' : '$amount';
    widget.onLog({'label': t.name, 'expr': s.t(target == 'ac' ? 'ring.bonusAc' : 'ring.bonusRoll'), 'total': sign, 'detail': s.t('ring.bonusName')});
    ctl.save();
    setState(() {});
  }

  /// Bônus do mestre que já duraram uma rodada saem; os dados na exploração
  /// ([start]) começam a contar quando o modo turnos/combate começa.
  void _tickGmBonuses({bool start = false}) {
    final round = (_combat['round'] as num?)?.toInt() ?? 1;
    final cur = (_combat['current'] as num?)?.toInt() ?? 0;
    bool gone(Object? fx) {
      if (fx is! Map || fx['gm'] != true) return false;
      final m = fx['gmExpire'];
      if (m == 'combat') {
        if (start) fx['gmExpire'] = {'round': round, 'index': cur};
        return false;
      }
      if (m is! Map) return false;
      final r = (m['round'] as num?)?.toInt() ?? 0, i = (m['index'] as num?)?.toInt() ?? 0;
      // Duração em rodadas (padrão 1): acaba na vez de quem a pôs.
      final n = max(1, (m['rounds'] as num?)?.toInt() ?? 1);
      return round > r + n || (round >= r + n && cur >= i);
    }

    for (final t in map.tokens) {
      _characterOf(t)?.activeEffects.removeWhere(gone);
      (t.creature?['gmBonus'] as List?)?.removeWhere(gone);
    }
  }

  /// Movimento restante no turno; o mestre ajusta.
  Future<void> _moveDialog(MapToken t) async {
    final s = context.strings;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final left = _moveLeft(t);
          return AlertDialog(scrollable: true,
            title: Text('${t.name} · ${s.t('ring.moveTitle')}'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(s.t('ring.move', {'n': '$left'}), style: const TextStyle(fontSize: 16)),
              if (widget.isDm)
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(
                    icon: const Icon(Icons.remove),
                    onPressed: left > 0
                        ? () {
                            _setMoveLeft(t, left - 1);
                            setLocal(() {});
                          }
                        : null,
                  ),
                  Text('$left', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  IconButton(
                    icon: const Icon(Icons.add),
                    onPressed: () {
                      _setMoveLeft(t, left + 1);
                      setLocal(() {});
                    },
                  ),
                ]),
            ]),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
          );
        },
      ),
    );
  }

  /// Painel de ocultação do token (mestre): perfil, alcance, CD, método,
  /// visão exigida, ruptura ao atacar e prévia do que cada jogador vê.
  List<Widget> _stealthSettings(AppStrings s, MapToken t, VoidCallback changed) {
    final cfg = _stealthOf(t);
    void set(StealthConfig? c) {
      t.stealth = c?.toJson();
      changed();
    }

    Widget stepper(String label, int value, int minV, ValueChanged<int> on) => Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove, size: 16), onPressed: value > minV ? () => on(value - 1) : null),
          Text(value == 0 ? s.t('stealth.dcSheet') : '$value'),
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add, size: 16), onPressed: () => on(value + 1)),
        ]);
    final seen = _stealthSeen;
    String lookName(MapToken v) {
      if (cfg == null) return s.t('stealth.look.identified');
      final rec = seen[stealthKey(t.id, v.id)] as Map?;
      final look = _trueSees(v, t)
          ? StealthLook.identified
          : stealthLookFor(cfg, eligible: _stealthEligible(v, t, cfg), detected: rec?['ok'] == true && rec?['lost'] == null);
      return s.t('stealth.look.${look.name}');
    }

    final observers = _stealthObservers(t).toList();
    return [
      const Divider(height: 16),
      Text(s.t('stealth.title'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: HubColors.gold)),
      const SizedBox(height: 4),
      Wrap(spacing: 4, runSpacing: 4, children: [
        ChoiceChip(
          key: const ValueKey('stealth-off'),
          label: Text(s.t('stealth.off'), style: const TextStyle(fontSize: 11)),
          selected: t.stealth == null,
          onSelected: (_) => set(null),
        ),
        for (final p in stealthProfiles)
          ChoiceChip(
            key: ValueKey('stealth-$p'),
            label: Text(s.t('stealth.profile.$p'), style: const TextStyle(fontSize: 11)),
            tooltip: s.t('stealth.profileHint.$p'),
            selected: t.stealth != null && cfg?.profile == p,
            onSelected: (_) => set((cfg ?? const StealthConfig()).copyWith(profile: p)),
          ),
      ]),
      if (t.stealth == null && cfg != null)
        Text(s.t('stealth.fromCondition'), style: const TextStyle(fontSize: 10, color: Colors.white60)),
      if (t.stealth != null && cfg != null) ...[
        stepper(s.t('stealth.radius'), cfg.radius, 1, (v) => set(cfg.copyWith(radius: v))),
        stepper(s.t('stealth.dc'), cfg.dc, 0, (v) => set(cfg.copyWith(dc: v))),
        Wrap(spacing: 4, children: [
          for (final m in stealthMethods)
            ChoiceChip(
              label: Text(s.t('stealth.method.$m'), style: const TextStyle(fontSize: 11)),
              selected: cfg.method == m,
              onSelected: (_) => set(cfg.copyWith(method: m)),
            ),
        ]),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.t('stealth.requireSight'), style: const TextStyle(fontSize: 12)),
          value: cfg.requireSight,
          onChanged: (v) => set(cfg.copyWith(requireSight: v)),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.t('stealth.breakOnAttack'), style: const TextStyle(fontSize: 12)),
          value: cfg.breakOnAttack,
          onChanged: (v) => set(cfg.copyWith(breakOnAttack: v)),
        ),
      ],
      if (cfg != null) ...[
        Text('${s.t('stealth.preview')} · ${s.t('combat.dc')} ${_stealthDc(t, cfg)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        if (observers.isEmpty)
          Text(s.t('stealth.noObservers'), style: const TextStyle(fontSize: 11, color: Colors.white60))
        else
          for (final v in observers) Text('${v.name}: ${lookName(v)}', style: const TextStyle(fontSize: 11)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('stealth-reset'),
            icon: const Icon(Icons.restart_alt, size: 16),
            label: Text(s.t('stealth.reset'), style: const TextStyle(fontSize: 12)),
            onPressed: () {
              widget.campaign['stealthSeen'] = Map<String, dynamic>.from(_stealthSeen)..removeWhere((k, _) => k.startsWith('${t.id}|'));
              changed();
            },
          ),
        ),
      ],
    ];
  }

  void _changeHp(MapToken t, int delta) {
    final cr = t.creature!;
    final max = ((cr['hp'] as num?) ?? 1).toInt();
    cr['hpNow'] = (((cr['hpNow'] as num?) ?? max).toInt() + delta).clamp(0, max);
    ctl.save();
  }

  /// Ajustes do token no diálogo de configurações (mestre): nome, cor,
  /// luz, visão no escuro, translúcido, voo, imagem e remover.
  List<Widget> _tokenSettings(AppStrings s, MapToken t, VoidCallback changed) {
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
    return [
      // O nome grava ao fechar o diálogo (sem refazer o campo a cada letra).
      TextField(
        key: ValueKey('tok-${t.id}'),
        controller: name,
        decoration: InputDecoration(isDense: true, labelText: s.t('sheet.name')),
        onChanged: (v) {
          if (v.trim().isNotEmpty) t.name = v.trim();
        },
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 4,
        children: [
          for (final col in [0xFFB0812F, 0xFF7B4DFF, 0xFF2E86AB, 0xFFC0392B, 0xFF27AE60, 0xFF8B1E1E, 0xFF555555])
            InkWell(
              onTap: () {
                t.color = col;
                changed();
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
        changed();
      }),
      stepper(s.t('table.darkvision'), t.darkvision, (v) {
        t.darkvision = v;
        changed();
      }),
      stepper(s.t('table.devilSight'), t.devilSight, (v) {
        t.devilSight = v;
        changed();
      }),
      stepper(s.t('table.trueSight'), t.trueSight, (v) {
        t.trueSight = v;
        changed();
      }),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(s.t('table.hidden'), style: const TextStyle(fontSize: 12)),
        value: t.hidden,
        onChanged: (v) {
          t.hidden = v;
          changed();
        },
      ),
      ..._stealthSettings(s, t, changed),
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
          changed();
        },
      ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(s.t('table.fly'), style: const TextStyle(fontSize: 12)),
        subtitle: Text(s.t('table.flyHint'), style: const TextStyle(fontSize: 10)),
        value: t.fly,
        onChanged: (v) {
          t.fly = v;
          // Ao pousar: no nível de cima da casa; sobre o abismo, cai.
          if (!v) {
            t.elev = null;
            _fallCheck(t);
          }
          changed();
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
          changed();
          Navigator.pop(context);
        },
        icon: const Icon(Icons.delete_outline, color: HubColors.ember),
        label: Text(s.t('table.removeToken'), style: const TextStyle(color: HubColors.ember)),
      ),
    ];
  }
}


/// Arrasto de uma ficha da barra lateral para o mapa (cria o token do personagem).
/// Brilho dos itens largados: estrela de quatro pontas branca girando
/// devagar (parece um "X" brilhante). Cadeado pequeno se o mestre bloqueou.
class DropSparkle extends StatefulWidget {
  const DropSparkle({super.key, required this.size, this.locked = false, this.selected = false});
  final double size;
  final bool locked;
  final bool selected;

  @override
  State<DropSparkle> createState() => _DropSparkleState();
}

class _DropSparkleState extends State<DropSparkle> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 5))..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: Stack(alignment: Alignment.center, children: [
          AnimatedBuilder(
            animation: _spin,
            builder: (_, _) => CustomPaint(
              size: Size.square(widget.size),
              painter: _SparklePainter(_spin.value, widget.selected),
            ),
          ),
          if (widget.locked)
            Positioned(
              right: widget.size * 0.12,
              bottom: widget.size * 0.12,
              child: Icon(Icons.lock, size: widget.size * 0.26, color: const Color(0xFFFFB0A0)),
            ),
        ]),
      );
}

class _SparklePainter extends CustomPainter {
  _SparklePainter(this.t, this.selected);
  final double t;
  final bool selected;

  Path _star(Offset c, double r, double inner) {
    final p = Path();
    for (var i = 0; i < 8; i++) {
      final a = pi / 4 * i - pi / 4;
      final rr = i.isEven ? r : inner;
      final pt = c + Offset(cos(a) * rr, sin(a) * rr);
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final pulse = 0.85 + 0.15 * sin(t * 2 * pi * 2);
    final r = size.width * 0.36 * pulse;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(t * 2 * pi);
    canvas.translate(-c.dx, -c.dy);
    // Brilho por baixo, a estrela por cima e um miolo mais forte.
    canvas.drawCircle(c, size.width * 0.22, Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawPath(_star(c, r, r * 0.22), Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawPath(_star(c, r * 0.9, r * 0.18), Paint()..color = Colors.white);
    canvas.restore();
    if (selected) {
      canvas.drawCircle(c, size.width * 0.44, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = HubColors.gold);
    }
  }

  @override
  bool shouldRepaint(_SparklePainter old) => old.t != t || old.selected != selected;
}

/// Peão da barra lateral arrastado para o mapa (token em branco).
class BlankTokenDrag {
  const BlankTokenDrag();
}

Path _blankPath(String shape, Size size) {
  final w = size.width, h = size.height;
  switch (shape) {
    case 'square':
      return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.08)));
    case 'hex':
      final p = Path();
      for (var i = 0; i < 6; i++) {
        final a = pi / 3 * i - pi / 2;
        final pt = Offset(w / 2 + cos(a) * w / 2, h / 2 + sin(a) * h / 2);
        i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
      }
      return p..close();
    default:
      return Path()..addOval(Offset.zero & size);
  }
}

class BlankShapeClipper extends CustomClipper<Path> {
  const BlankShapeClipper(this.shape);
  final String shape;
  @override
  Path getClip(Size size) => _blankPath(shape, size);
  @override
  bool shouldReclip(BlankShapeClipper old) => old.shape != shape;
}

class BlankShapePainter extends CustomPainter {
  const BlankShapePainter(this.shape, this.color, {this.stroke = false});
  final String shape;
  final Color color;
  final bool stroke;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
      _blankPath(shape, size),
      Paint()
        ..color = color
        ..style = stroke ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = 2.5);
  @override
  bool shouldRepaint(BlankShapePainter old) => old.shape != shape || old.color != color || old.stroke != stroke;
}

/// Peão de xadrez (ícone da barra lateral dos tokens em branco).
class PawnIcon extends StatelessWidget {
  const PawnIcon({super.key, this.size = 24, this.color = HubColors.gold});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _PawnPainter(color));
}

class _PawnPainter extends CustomPainter {
  const _PawnPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()..color = color;
    canvas.drawCircle(Offset(w / 2, h * 0.22), w * 0.17, paint);
    final body = Path()
      ..moveTo(w * 0.38, h * 0.38)
      ..lineTo(w * 0.62, h * 0.38)
      ..quadraticBezierTo(w * 0.6, h * 0.62, w * 0.72, h * 0.78)
      ..lineTo(w * 0.28, h * 0.78)
      ..quadraticBezierTo(w * 0.4, h * 0.62, w * 0.38, h * 0.38)
      ..close();
    canvas.drawPath(body, paint);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.18, h * 0.8, w * 0.64, h * 0.12), Radius.circular(w * 0.04)), paint);
  }

  @override
  bool shouldRepaint(_PawnPainter old) => old.color != color;
}

class CharacterDrag {
  const CharacterDrag(this.characterId);
  final String characterId;
}

/// Valor de um dado rolado, arrastado da barra lateral (só o mestre).
class DiceValueDrag {
  const DiceValueDrag(this.value);
  final int value;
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


/// Salto: casas de chegada (verde sem dano, vermelho com dano de queda) e,
/// na escolhida, o arco do pulo com a altura e o dano.
class _JumpPainter extends CustomPainter {
  _JumpPainter({required this.map, required this.actor, required this.landings, required this.pick, required this.label});
  final TableMap map;
  final MapToken actor;
  final List<JumpLanding> landings;
  final JumpLanding? pick;
  final String Function(JumpLanding l) label;

  @override
  void paint(Canvas canvas, Size size) {
    for (final l in landings) {
      final path = Path()..addPolygon(map.polygon(l.x, l.y), true);
      final hurt = l.damage > 0;
      canvas.drawPath(path, Paint()..color = hurt ? const Color(0x44FF4B4B) : const Color(0x4434C759));
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = hurt ? const Color(0xAAFF6B6B) : const Color(0xAA7CF29C));
    }
    final p = pick;
    if (p == null) return;
    final a = map.center(actor.x, actor.y), b = map.center(p.x, p.y);
    // O arco sobe na tela conforme a altura do pulo.
    final lift = (p.peak - min(p.from, p.level)).clamp(1, 12) * cellSize * 0.18 + cellSize * 0.25;
    final ctrl = Offset((a.dx + b.dx) / 2, min(a.dy, b.dy) - lift);
    final arc = Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(ctrl.dx, ctrl.dy, b.dx, b.dy);
    canvas.drawPath(
        arc,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = p.damage > 0 ? const Color(0xFFFF6B6B) : const Color(0xFFFFE9B0));
    canvas.drawCircle(b, cellSize * 0.42, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.white);
    final tp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: label(p),
        style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: p.damage > 0 ? const Color(0xFFFF8A8A) : Colors.white,
            shadows: const [Shadow(blurRadius: 4)]),
      ),
    )..layout();
    tp.paint(canvas, Offset(b.dx - tp.width / 2, b.dy - cellSize * 0.5 - tp.height - 2));
  }

  @override
  bool shouldRepaint(covariant _JumpPainter old) =>
      old.actor.x != actor.x || old.actor.y != actor.y || old.landings.length != landings.length || old.pick?.x != pick?.x || old.pick?.y != pick?.y;
}

/// Alcance em volta de quem age (e a área, quando houver).
class _TargetPainter extends CustomPainter {
  _TargetPainter({
    required this.map,
    required this.actor,
    required this.range,
    this.areaCenter,
    this.areaRadius = 0,
    this.sightTo,
    this.sightBlocked = false,
    this.shape = 'burst',
    this.lineWidth = 1,
    this.origin = Offset.zero,
    this.aimedLength = 0,
    this.marks = const [],
    this.cells = const [],
  });

  /// Casas da área, iluminadas na grade.
  final List<Point<int>> cells;

  /// 'burst', 'cone' ou 'line'.
  final String shape;
  final int lineWidth;

  /// Centro de quem age (de onde saem cone e linha) e comprimento em casas.
  final Offset origin;
  final double aimedLength;

  /// Centros dos alvos dentro da área (prévia).
  final List<Offset> marks;
  final Point<int>? sightTo;
  final bool sightBlocked;
  final TableMap map;
  final MapToken actor;
  final int range;
  final Point<int>? areaCenter;
  final int areaRadius;

  @override
  void paint(Canvas canvas, Size size) {
    // Alcance medido da borda do espaço de quem age (tokens grandes).
    final c = origin;
    if (range > 0) {
      final r = (range + max(actor.footW, actor.footH) / 2) * cellSize;
      canvas.drawCircle(c, r, Paint()..color = const Color(0x22FFD36B));
      canvas.drawCircle(c, r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xCCFFD36B));
    }
    final a = areaCenter;
    // Casas atingidas acesas na grade (quadrada ou hexagonal).
    final lit = Paint()..color = const Color(0x55FFB347);
    final litEdge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xAAFFD36B);
    for (final p in cells) {
      final poly = map.polygon(p.x, p.y);
      final path = Path()..addPolygon(poly, true);
      canvas.drawPath(path, lit);
      canvas.drawPath(path, litEdge);
    }
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = const Color(0xEEFF6B3D);
    if (a != null && areaRadius > 0 && (shape == 'cone' || shape == 'line')) {
      final aim = map.center(a.x, a.y);
      final d = aim - origin;
      if (d.distance > 0) {
        final u = d / d.distance;
        final n = Offset(-u.dy, u.dx);
        final len = aimedLength * cellSize;
        final end = origin + u * len;
        final half = shape == 'cone' ? len / 2 : lineWidth * cellSize / 2;
        final path = Path();
        if (shape == 'cone') {
          path
            ..moveTo(origin.dx, origin.dy)
            ..lineTo(end.dx + n.dx * half, end.dy + n.dy * half)
            ..lineTo(end.dx - n.dx * half, end.dy - n.dy * half)
            ..close();
        } else {
          final p0 = origin + n * half, p1 = origin - n * half;
          path
            ..moveTo(p0.dx, p0.dy)
            ..lineTo(p0.dx + u.dx * len, p0.dy + u.dy * len)
            ..lineTo(p1.dx + u.dx * len, p1.dy + u.dy * len)
            ..lineTo(p1.dx, p1.dy)
            ..close();
        }
        canvas.drawPath(path, edge);
      }
    }
    // Alvos dentro da área (prévia): anel em volta de cada um.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0xFFFFD54F);
    for (final m in marks) {
      canvas.drawCircle(m, cellSize * 0.45, ring);
    }
    // Linha de visão pontilhada: branca livre, vermelha obstruída.
    final to = sightTo;
    if (to != null) {
      final b = map.center(to.x, to.y);
      final d = b - c;
      final len = d.distance;
      if (len > 1) {
        final dir = d / len;
        final paint = Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = sightBlocked ? const Color(0xFFFF4B4B) : Colors.white;
        for (var x = 0.0; x < len; x += 14) {
          canvas.drawLine(c + dir * x, c + dir * (x + 7 > len ? len : x + 7), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TargetPainter old) =>
      old.actor.x != actor.x ||
      old.actor.y != actor.y ||
      old.range != range ||
      old.areaCenter != areaCenter ||
      old.areaRadius != areaRadius ||
      old.shape != shape ||
      old.origin != origin ||
      old.marks.length != marks.length ||
      old.cells.length != cells.length ||
      old.sightTo != sightTo ||
      old.sightBlocked != sightBlocked;
}


/// Texto de dano/cura que sobe devagar a partir do centro do token e some.
/// [crit] aparece por cima, em vermelho forte com brilho.
class FloatingCombatText extends StatefulWidget {
  const FloatingCombatText({super.key, required this.text, required this.color, this.crit});
  final String text;
  final Color color;
  final String? crit;

  static const duration = Duration(milliseconds: 2600);

  @override
  State<FloatingCombatText> createState() => _FloatingCombatTextState();
}

class _FloatingCombatTextState extends State<FloatingCombatText> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: FloatingCombatText.duration)..forward();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      builder: (context, _) {
        final v = Curves.easeOut.transform(_a.value);
        if (_a.isCompleted) return const SizedBox.shrink();
        return Transform.translate(
          offset: Offset(0, -60 * v),
          child: Opacity(
            opacity: (1 - _a.value).clamp(0.0, 1.0),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (widget.crit != null)
                Text(
                  widget.crit!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFFF1E1E),
                    shadows: [
                      Shadow(color: Color(0xFFFF5A5A), blurRadius: 12),
                      Shadow(color: Color(0xFFFF0000), blurRadius: 22),
                      Shadow(color: Colors.black, blurRadius: 2),
                    ],
                  ),
                ),
              if (widget.text.isNotEmpty)
                Text(
                  widget.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: widget.color,
                    shadows: const [Shadow(color: Colors.black, blurRadius: 4), Shadow(color: Colors.black, blurRadius: 1)],
                  ),
                ),
            ]),
          ),
        );
      },
    );
  }
}
