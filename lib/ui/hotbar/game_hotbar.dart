import 'dart:async';
import 'dart:io';
import 'dart:math' show max;

import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../../combat/ability_actions.dart';
import '../../combat/strike_actions.dart';
import '../../combat/ability_logic.dart' show isUsableLogic, logicAction;
import '../../combat/npc_spells.dart' show npcSpellAbilities;
import '../../combat/action_template.dart' show ActionCheck;
import '../../combat/capability.dart';
import '../../combat/spell_info.dart';
import '../../combat/feature_effects.dart';
import '../../combat/movement_modes.dart';
import '../../core/dice.dart';
import '../../core/l10n.dart';
import '../../core/platform.dart' show phoneLayout;
import '../../core/settings.dart' show AppSettingsScope;
import '../../games/creature_terms.dart';
import '../../games/bestiary.dart';
import '../../rules/spell_heightening.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/character.dart';
import '../../rules/creature_art.dart';
import '../../games/translations.dart' show originalText, translatedText;
import '../../rules/ammo.dart';
import '../../rules/rules_engine.dart';
import '../../rules/vitality_network.dart' show vitalityLeft;
import '../../table/jump.dart' show leapReach, leapHeight;
import '../../table/table_map.dart';
import '../bestiary_panel.dart' show creatureAbilityText, showCreatureSheet;
import '../items/item_aura.dart';
import '../items/item_editor.dart' show costLabel, itemIcon;
import '../sheet/character_sheet.dart' show RollRequest, signed;
import '../sheet/inventory_grid.dart' show applyItemUse, takeOneItem;
import '../theme.dart';
import '../widgets/action_icon.dart';
import '../widgets/damage_icons.dart';
import '../widgets/spell_details.dart';
import '../widgets/turn_clock.dart';
import 'action_tooltip.dart';
import 'ammo_check.dart';
import 'hotbar_skin.dart';
import 'move_mode_bar.dart';
import 'hotbar_systems.dart';

/// Hotbar do jogo (revamp estilo BG3) para o token selecionado: personagem
/// ([character]) ou criatura do bestiário ([token] com `creature`).
///
/// Retrato à esquerda, recursos em cima (clicar filtra), regiões com
/// divisórias vermelhas (comuns, aba da classe, itens, especiais,
/// passivas/reações), navegação embaixo (categorias, personalizar, trava) e
/// o relógio do turno à direita (no PF2e/SF2e, passar o mouse em turnos/
/// combate mostra o atalho de Caminhar).
///
/// A aparência e o que cada modo de jogo mostra vêm da hotbar do sistema
/// ([skin]; padrão: `hotbarSkinFor`): pergaminho no PF2e, console de aço
/// com tela antiga no SF2e.
class GameHotbar extends StatefulWidget {
  const GameHotbar({
    super.key,
    required this.engine,
    required this.mode,
    required this.onChanged,
    required this.onLog,
    this.character,
    this.token,
    this.isDm = false,
    this.combat,
    this.collapsible = false,
    this.onFullScreen,
    this.onRest,
    this.myTurn = true,
    this.currentEntry = false,
    this.speedSquares = 6,
    this.onRoll,
    this.onRollExpr,
    this.onAttack,
    this.onStrike,
    this.onCastSpell,
    this.onAbilityArea,
    this.onThrow,
    this.onFloat,
    this.onEndTurn,
    this.onOpenSheet,
    this.onBeforeAction,
    this.canTakeCover,
    this.canChangeMove,
    this.onCancelSelection,
    this.onJump,
    this.onEndForm,
    this.onCompanion,
    this.onChangeShape,
    this.onVitality,
    this.master,
    this.skin,
  });

  /// Aparência e regras de modo (padrão: a do sistema do [engine]).
  final HotbarSkin? skin;

  final RulesEngine engine;
  final TableMode mode;
  final VoidCallback onChanged;
  final void Function(Map<String, dynamic> entry) onLog;
  final Character? character;
  final MapToken? token;
  final bool isDm;
  final Map<String, dynamic>? combat;
  final bool collapsible;

  /// Celular: a barra pode cobrir a tela toda (true) ou voltar ao rodapé.
  /// Quem a mostra dá o espaço todo a ela enquanto estiver em tela cheia.
  final ValueChanged<bool>? onFullScreen;

  /// Fogueira ao lado do relógio: pedir/fazer descanso curto ou longo.
  final VoidCallback? onRest;
  final bool myTurn;

  /// A vez atual da iniciativa é deste personagem (zera as ações dele).
  final bool currentEntry;

  /// Criatura: deslocamento em casas.
  final int speedSquares;
  final RollRequest? onRoll;
  final void Function(String label, String expr)? onRollExpr;
  final void Function(Attack attack, String label, VoidCallback refund, [VoidCallback? then])? onAttack;
  final void Function(Map strike, int bonus, String label, VoidCallback refund)? onStrike;
  final bool Function(Map<String, dynamic> spell, int? slotLevel, VoidCallback refund)? onCastSpell;
  final bool Function(GrantedAction action, VoidCallback refund)? onAbilityArea;
  final void Function(Attack attack, String label, VoidCallback consume)? onThrow;

  /// Texto flutuando sobre o token (todos veem), ex.: "Recarregando".
  final void Function(String text)? onFloat;
  final VoidCallback? onEndTurn;
  final VoidCallback? onOpenSheet;
  final VoidCallback? onBeforeAction;
  final bool Function()? canTakeCover;
  final bool Function(String? mode)? canChangeMove;

  /// Botão direito: cancela a ação selecionada na mesa (mira). True se havia.
  final bool Function()? onCancelSelection;

  /// Saltar na mesa: escolhe a casa de chegada (alcance em casas, altura
  /// do arco em níveis). False = sem token no mapa (vale o deslocamento).
  final bool Function(String label, int reach, int height, VoidCallback refund)? onJump;

  /// Fim da forma temporária (disfarce ou transformação).
  final VoidCallback? onEndForm;

  /// Ação especial "Invocar familiar/companheiro/drone".
  final void Function(Map<String, dynamic> companion)? onCompanion;

  /// Mudar de Forma da ancestralidade (kitsune...): escolher a forma.
  final void Function(VoidCallback refund)? onChangeShape;

  /// Transferir Vitalidade do Místico: escolher quem cura e quanto.
  final void Function(VoidCallback refund)? onVitality;

  /// Invocação ou companheiro: quem comanda. Cada ação da criatura gasta
  /// também uma ação dele (ações compartilhadas; José, 30/12).
  final Character? master;

  @override
  State<GameHotbar> createState() => _GameHotbarState();
}

class _GameHotbarState extends State<GameHotbar> {
  late bool _open = !widget.collapsible;

  /// Tela cheia (celular, José 27/12): as ações em grade rolando na
  /// vertical, sem esconder nada atrás de rolagem lateral.
  bool _full = false;

  /// Desenhando em tela cheia neste quadro (precisa de altura limitada).
  bool _fullLayout = false;
  static final _desktop = !(Platform.isAndroid || Platform.isIOS);

  void _setFull(bool v) {
    if (_full == v) return;
    setState(() => _full = v);
    widget.onFullScreen?.call(v);
  }


  /// Recurso clicado na barra de cima (filtro) e categoria da navegação.
  String? _filter;
  String _nav = 'all';

  /// Grupo aberto na aba da classe (habilidades, truques, rank:N, foco...).
  String _group = 'class';

  /// Sub-abas: capacidade em escolha, passo atual e o que já foi escolhido.
  Capability? _pending;
  int _step = 0;
  final Map<SubTabKind, CapOption> _choices = {};

  bool _clockHover = false;

  /// Botão direito que acabou de desselecionar algo: não abre o menu do atalho.
  bool _swallowSecondary = false;
  final _scroll = ScrollController();
  Timer? _cycle;
  String? _turnKey;
  final List<VoidCallback> _history = [];

  RulesEngine get e => widget.engine;
  HotbarSkin get _k => widget.skin ?? hotbarSkinFor(e.system.id);

  /// Cor das magias (círculos e foco) dentro da barra.
  Color get _magic => _k.id == 'hub' ? const Color(0xFFB9A6FF) : _k.accent;
  Character? get c => widget.character;
  Map<String, dynamic> get cr => widget.token!.creature!;
  bool get _creature => c == null;

  Map get _used => c?.actionsUsed ?? ((cr['actionsUsed'] as Map<String, dynamic>?) ?? (cr['actionsUsed'] = <String, dynamic>{}));
  Map<String, dynamic> get _state =>
      c?.hotbarState ?? ((cr['hotbarState'] as Map<String, dynamic>?) ?? (cr['hotbarState'] = <String, dynamic>{}));
  String get _name => c?.name ?? widget.token!.name;
  bool get _locked => _state['locked'] == true;

  /// Ajustes do mestre nesta ficha: ações tiradas ou postas na hotbar
  /// (ficam no estado da hotbar, que vai junto com a ficha na rede).
  Set<String> _dmSet(String k) => {...((_state[k] as List?) ?? const []).map((e) => '$e')};
  bool _shows(Capability x) {
    if (_dmSet('dmHide').contains(x.id)) return false;
    if (x.visible) return true;
    return x.presentation == CapPresentation.hidden && !x.states.contains(CapState.hidden) && _dmSet('dmShow').contains(x.id);
  }

  void _setShown(Capability x, bool on) {
    final hide = _dmSet('dmHide'), show = _dmSet('dmShow');
    hide.remove(x.id);
    show.remove(x.id);
    if (on && !x.visible) show.add(x.id);
    if (!on && x.visible) hide.add(x.id);
    hide.isEmpty ? _state.remove('dmHide') : _state['dmHide'] = hide.toList();
    show.isEmpty ? _state.remove('dmShow') : _state['dmShow'] = show.toList();
    widget.onChanged();
    setState(() {});
  }

  /// Mestre: lista de todas as ações desta ficha, com chave "na hotbar".
  Future<void> _dmActions() async {
    final s = context.strings;
    final caps = [
      for (final x in _capabilities())
        if (x.presentation != CapPresentation.indicator && !x.states.contains(CapState.hidden) && (x.visible || x.presentation == CapPresentation.hidden && x.kind == 'basic')) x,
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(s.t('bar.dmActions', {'name': _name})),
          content: SizedBox(
            width: 420,
            height: 480,
            child: ListView(children: [
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(s.t('bar.dmActionsHint'), style: const TextStyle(fontSize: 12))),
              for (final x in caps)
                SwitchListTile(
                  key: ValueKey('dm-act-${x.id}'),
                  dense: true,
                  secondary: SizedBox(width: 32, height: 32, child: _icon(x, 32)),
                  title: Text(_capName(s, x)),
                  subtitle: Text(_regionLabel(s, x.region), style: const TextStyle(fontSize: 11)),
                  value: _shows(x),
                  onChanged: (v) {
                    _setShown(x, v);
                    set(() {});
                  },
                ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _armCycle();
  }

  @override
  void dispose() {
    // Outra barra (outro token) começa no rodapé.
    if (_full) widget.onFullScreen?.call(false);
    _cycle?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant GameHotbar old) {
    super.didUpdateWidget(old);
    if (old.collapsible != widget.collapsible) _open = !widget.collapsible;
    if (old.character?.id != widget.character?.id || old.token?.id != widget.token?.id) {
      _pending = null;
      _filter = null;
      _group = 'class';
    }
    // Novo turno: o que foi feito antes não se desfaz mais por aqui; na
    // vez deste personagem, a ficha deste lado também zera as ações.
    final key = '${widget.combat?['round']}/${widget.combat?['current']}';
    if (key != _turnKey) {
      final first = _turnKey == null;
      _turnKey = key;
      _history.clear();
      final ch = c;
      if (!first && ch != null && widget.currentEntry && widget.mode != TableMode.exploration) {
        ch.actionsUsed
          ..clear()
          ..['moveLeft'] = 0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onChanged();
        });
      }
    }
  }

  /// Na exploração, as ações gastas voltam a cada 6 s (no compasso do
  /// relógio do sistema).
  void _armCycle() {
    _cycle?.cancel();
    final wait = 6000 - DateTime.now().millisecondsSinceEpoch % 6000;
    _cycle = Timer(Duration(milliseconds: wait), () {
      if (!mounted) return;
      final used = _used;
      if (widget.mode == TableMode.exploration &&
          !TurnClock.paused &&
          used.keys.any((k) => k != 'moveLeft' && ((used[k] as num?) ?? 0) > 0)) {
        used.removeWhere((k, _) => k != 'moveLeft');
        _history.clear();
        widget.onChanged();
      }
      _armCycle();
    });
  }

  // ------------------------------------------------------------ Contexto

  int get _walkSquares {
    if (_creature) return widget.speedSquares;
    final speed = e.derived(c!)['speed'] ?? 0;
    final grid = (e.system.mapOf('movement')['gridSquare'] as num?) ?? 1.5;
    return (speed / grid).floor();
  }

  Map<String, int> get _moveSquares {
    final walk = _walkSquares;
    final Map<String, int> out;
    if (!_creature) {
      out = {'walk': walk, ...characterMoveSquares(e, c!, walk)};
    } else {
      final text = '${cr['speed'] ?? ''}';
      final walks = parseSpeeds(text).containsKey('walk') || (cr['speedFt'] is num && (cr['speedFt'] as num) > 0) || text.isEmpty;
      out = {if (walks) 'walk': walk, ...creatureMoveSquares(cr, walk)};
    }
    // Escalada (José, 28/12): não é um modo para ativar. Quem tem
    // deslocamento de escalada sobe os desníveis andando (mesa).
    out.remove('climb');
    return out;
  }

  String get _moveMode {
    final m = _creature ? cr['moveMode'] as String? : characterMoveMode(c!);
    return m == null || !_moveSquares.containsKey(m) ? 'walk' : m;
  }

  void _setMoveMode(String mode) {
    if (_creature) {
      if (mode == 'walk') {
        cr.remove('moveMode');
      } else {
        cr['moveMode'] = mode;
      }
    } else {
      setCharacterMoveMode(c!, mode);
    }
  }

  Set<String> get _conditions => _creature
      ? {
          for (final x in ((cr['conditions'] as Map?) ?? const {}).entries)
            if (((x.value as num?) ?? 0) > 0) '${x.key}',
        }
      : {for (final x in c!.conditions) x.id};

  int get _freeHands =>
      _creature ? 2 : 2 - [c!.equipped['mainHand'], c!.equipped['offHand']].where((x) => x != null).toSet().length;

  HotbarContext get _ctx => HotbarContext(
        mode: widget.mode,
        myTurn: widget.myTurn,
        moveMode: _moveMode,
        moveSquares: _moveSquares,
        conditions: _conditions,
        freeHands: _freeHands,
        hasShield: !_creature && e.hasShield(c!),
        hiding: !_creature && c!.tags.contains('hiding'),
      );

  List<Capability> _capabilities() {
    final m = ActionManager(e);
    if (!_creature) return m.forCharacter(c!, _ctx);
    final s = context.strings;
    return m.forCreature(cr, _ctx,
        strikes: creatureStrikes(cr, unarmedName: s.t('bar.unarmed')),
        abilities: [...Bestiary.abilitiesWithActions(e.system.id, cr), ...npcSpellAbilities(cr, e.allSpells)]);
  }

  List<HotbarResource> _resources() {
    final m = ActionManager(e);
    return _creature ? m.turnResources(_used) : m.resourcesOf(c!);
  }

  // ------------------------------------------------------------ Gasto

  /// Ponto de volta: ações, espaços/foco e usos do item como estão agora.
  /// O movimento já andado não volta.
  VoidCallback _undoPoint([Map<String, dynamic>? item]) {
    widget.onBeforeAction?.call();
    final used = _used;
    final actions = Map.of(used);
    final slots = c == null ? null : Map.of(c!.slotsUsed);
    final spent = item?['usesSpent'];
    final copy = spent is Map ? Map<String, dynamic>.from(spent) : spent;
    return () {
      final move = used['moveLeft'];
      // Uma a uma: a ficha usa Map<String, int> e a criatura Map<String,
      // dynamic>; addAll de um Map sem tipo quebrava no personagem.
      used.clear();
      actions.forEach((k, v) => used[k] = v);
      if (move != null) used['moveLeft'] = move;
      if (slots != null) {
        c!.slotsUsed
          ..clear()
          ..addAll(slots);
      }
      if (item != null) {
        if (copy == null) {
          item.remove('usesSpent');
        } else {
          item['usesSpent'] = copy;
        }
      }
      widget.onChanged();
    };
  }

  void _say(String key, [Map<String, String> args = const {}]) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t(key, args))));

  /// Gasta o custo (reações e ações livres valem fora da vez). Criaturas não
  /// contam ações na exploração.
  bool _spend(Object? cost, {VoidCallback? undo}) {
    final point = undo ?? _undoPoint();
    if (!widget.myTurn && cost != 'reaction' && cost != 'free') {
      _say('turn.notYours');
      return false;
    }
    if (_creature && widget.mode == TableMode.exploration) {
      _history.add(point);
      return true;
    }
    if (!pay(e, _used, cost)) {
      _say(cost == 'reaction' ? 'cap.reason.noReaction' : 'bar.noActions');
      return false;
    }
    final m = widget.master;
    if (m != null && cost != 'free' && cost != 'reaction' && widget.mode != TableMode.exploration && !pay(e, m.actionsUsed, cost)) {
      point(); // a criatura não gasta se quem comanda não tem a ação
      _say('summon.noMasterActions');
      return false;
    }
    _history.add(point);
    return true;
  }

  void _log(String name, Object? cost, String detail) {
    widget.onLog({
      'label': '$_name · $name',
      'expr': costLabel(context.strings, e, cost),
      'total': '⚡',
      'detail': detail,
    });
  }

  StatLine? _rollFor(Map? roll) {
    if (roll == null || c == null) return null;
    final id = roll['skill'] ?? roll['save'];
    final skill = e.system.skills.where((x) => x['id'] == id).firstOrNull;
    if (skill != null) return e.skill(c!, skill);
    final sv = [...e.saves, ...e.otherChecks].where((x) => x['id'] == id).firstOrNull;
    return sv == null ? null : e.save(c!, sv);
  }

  /// Criatura: bônus de perícia/percepção da ficha do bestiário.
  int? _creatureRoll(Map? roll) {
    if (roll == null) return null;
    final id = '${roll['skill'] ?? roll['save']}';
    if (id == 'perception') return (cr['perception'] as num?)?.toInt();
    final v = ((cr['skills'] as Map?) ?? const {})[id] ?? ((cr['saves'] as Map?) ?? const {})[id];
    if (v is num) return v.toInt();
    // Sem a perícia: atributo dela.
    final def = e.system.skills.where((x) => x['id'] == id).firstOrNull;
    return ((((cr['attrs'] as Map?) ?? const {})[def?['attribute']]) as num?)?.toInt() ?? 0;
  }

  // ------------------------------------------------------------ Execução

  /// Toca numa capacidade: abre as sub-abas (se houver) ou usa.
  void _tap(Capability cap) {
    if (cap.kind == 'toggle') return _toggle(cap);
    if (cap.blocked && !cap.isActive) {
      _say(cap.reason ?? 'cap.reason.unavailable', cap.reasonArgs);
      return;
    }
    if (cap.steps.isNotEmpty) {
      setState(() {
        _pending = cap;
        _step = 0;
        _choices.clear();
      });
      return;
    }
    _run(cap);
  }

  void _choose(CapOption o) {
    final cap = _pending;
    if (cap == null) return;
    _choices[cap.steps[_step].kind] = o;
    if (_step + 1 < cap.steps.length) {
      setState(() => _step++);
      return;
    }
    setState(() => _pending = null);
    _run(cap, Map.of(_choices));
  }

  void _run(Capability cap, [Map<SubTabKind, CapOption> choices = const {}]) {
    switch (cap.kind) {
      case 'basic':
        _basic(cap);
      case 'attack':
        _attack(cap);
      case 'reload':
        _reload(cap);
      case 'ammoCheck':
        unawaited(_ammoCheck(cap));
      case 'ammoShot':
        _magicShot(cap);
      case 'strike':
        _strike(cap);
      case 'spell':
        _spell(cap, choices);
      case 'ability':
        _ability(cap.data['granted'] as GrantedAction);
      case 'creatureAbility':
        _creatureAbility(cap.data['granted'] as GrantedAction);
      case 'grant':
        _grant(cap);
      case 'item':
        _item(cap, choices[SubTabKind.form]?.id ?? 'consume');
      case 'reaction':
        _useReaction(cap);
      case 'formEnd':
        if (!_spend(cap.cost)) return;
        widget.onEndForm?.call();
        widget.onChanged();
      case 'companion':
        widget.onCompanion?.call(Map<String, dynamic>.from(cap.data['companion'] as Map));
      case 'shape':
        final refund = _undoPoint();
        if (!_spend(cap.cost, undo: refund)) return;
        widget.onChangeShape?.call(refund);
        widget.onChanged();
      case 'vitality':
        if (vitalityLeft(c!) <= 0) return;
        final refund = _undoPoint();
        if (!_spend(cap.cost, undo: refund)) return;
        widget.onVitality?.call(refund);
        widget.onChanged();
    }
    setState(() {});
  }

  String _capName(AppStrings s, Capability cap) => switch (cap.id) {
        'basic:reveal' => s.t('hide.reveal'),
        'toggle:nonlethal' => s.t('cap.toggle.nonlethal'),
        _ when cap.kind == 'strike' && cap.name is String => CreatureTerms.strike(cap.name as String, pt: s.language == AppLanguage.pt),
        _ when cap.kind == 'creatureAbility' && cap.name is String => CreatureTerms.ability(cap.name as String, pt: s.language == AppLanguage.pt),
        _ => cap.name == null ? cap.id : s.pick(cap.name),
      };

  bool get _nonlethal => toggleOn(_state, 'toggle:nonlethal');

  void _toggle(Capability cap) {
    final s = context.strings;
    final on = !toggleOn(_state, cap.id);
    setToggle(_state, cap.id, on);
    _log(_capName(s, cap), null, s.t(on ? 'cap.on' : 'cap.off'));
    widget.onChanged();
    setState(() {});
  }

  void _addMove(int squares) => _addMoveIn(_moveMode, squares);

  /// Soma movimento a um modo (o atual em 'moveLeft', os outros guardados)
  /// e conta o ganho no turno (o relógio do botão do modo).
  void _addMoveIn(String mode, int squares) {
    final used = _used;
    final key = mode == _moveMode ? 'moveLeft' : movePoolKey(mode);
    used[key] = ((used[key] as num?) ?? 0).toInt() + squares;
    used[moveGotKey(mode)] = ((used[moveGotKey(mode)] as num?) ?? 0).toInt() + squares;
    used.remove('disengaged');
  }

  /// Caminhar (José, 28/12): dá o deslocamento de cada modo da criatura de
  /// uma vez; o modo atual continua o mesmo.
  void _strideAll() {
    final modes = _moveSquares;
    if (modes.isEmpty) return _addMove(_walkSquares);
    // Quem não anda (só voa, nada...) fica no primeiro modo que tem.
    if (!modes.containsKey(_moveMode)) _setMoveMode(modes.keys.first);
    for (final e in modes.entries) {
      _addMoveIn(e.key, e.value);
    }
  }

  /// Troca o modo de movimento (guarda o que restava do anterior). Em
  /// turnos, subir para o voo gasta 1 casa do voo e descer gasta 1 casa
  /// antes de pousar; do voo, só se vai para o chão (andar) antes de cavar,
  /// nadar ou escalar.
  bool _switchMode(String target) {
    final now = _moveMode;
    if (target == now) return true;
    final modes = _moveSquares;
    if (now == 'fly' && target != 'walk' && modes.containsKey('walk')) {
      _say('move.landFirst');
      return false;
    }
    if (!(widget.canChangeMove?.call(target == 'walk' ? null : target) ?? true)) {
      _say('move.cantLand');
      return false;
    }
    final turn = widget.mode != TableMode.exploration;
    final used = _used;
    if (turn) {
      final cost = flightSwitchCost(now, target);
      if (cost.down > 0 && moveLeftIn(used, mode: now, current: now) < cost.down) {
        _say('move.noLand');
        return false;
      }
      if (cost.up > 0 && moveLeftIn(used, mode: target, current: now) < cost.up) {
        _say('move.noLift');
        return false;
      }
      if (cost.down > 0) used['moveLeft'] = ((used['moveLeft'] as num?) ?? 0).toInt() - cost.down;
      switchMovePool(used, from: now, to: target);
      if (cost.up > 0) used['moveLeft'] = ((used['moveLeft'] as num?) ?? 0).toInt() - cost.up;
    }
    _setMoveMode(target);
    return true;
  }

  /// Roda dos modos de movimento (celular): botões redondos no centro.
  Future<void> _modeWheel(AppStrings s, bool turn) async {
    final modes = [for (final m in const ['walk', ...moveModes]) if (_moveSquares.containsKey(m)) m];
    final picked = await showMoveModeWheel(
      context,
      modes: modes,
      current: _moveMode,
      spent: (m) {
        if (!turn) return 0;
        final got = ((_used[moveGotKey(m)] as num?) ?? 0).toInt();
        final left = moveLeftIn(_used, mode: m, current: _moveMode);
        return got <= 0 ? (left > 0 ? 0 : 1) : (1 - left / got).clamp(0.0, 1.0);
      },
      tip: (m) => s.t('nw.move.$m'),
    );
    if (picked != null && mounted) _pickMode(picked);
  }

  /// Botão do modo na hotbar: troca na hora (ação livre).
  void _pickMode(String mode) {
    if (!_switchMode(mode)) {
      setState(() {});
      return;
    }
    widget.onChanged();
    setState(() {});
  }

  void _basic(Capability cap) {
    final s = context.strings;
    final a = cap.data['action'] as Map;
    final name = s.pick(a['name']);
    if (cap.data['reveal'] == true) {
      c?.tags.remove('hiding');
      _log(s.t('hide.reveal'), null, s.t('hide.revealTip'));
      widget.onChanged();
      return;
    }
    final id = '${a['id']}';
    if (id == 'take_cover' && !(widget.canTakeCover?.call() ?? true)) {
      _say('cover.none');
      return;
    }
    // Com uma luz acesa na mão não dá para se esconder (nem atacar furtivo).
    if (id == 'hide' && (c?.heldLight ?? 0) > 0) {
      _say('hide.lit');
      return;
    }
    // Andar num modo: Caminhar volta a andar; Voar/Escavar/Nadar/Escalar
    // passam para o modo (ação livre de troca) antes de gastar.
    final mode = id == 'stride' ? null : a['moveMode'] as String?;
    final refund = _undoPoint();
    if (!_spend(a['cost'], undo: refund)) return;
    if (id == 'stride') _strideAll();
    if (mode != null) {
      // Voar/Escavar/Nadar/Escalar (da ficha): ganha o movimento do modo e
      // passa para ele.
      _addMoveIn(mode, _moveSquares[mode] ?? _walkSquares);
      if (!_switchMode(mode)) {
        refund();
        return;
      }
    }
    final used = _used;
    if (id == 'step') {
      used['moveLeft'] = 1;
      used['disengaged'] = 1;
    }
    if (id == 'crawl') used['moveLeft'] = 1;
    // Esgueirar-se: metade do Deslocamento (mínimo 1 casa), sem sair do modo escondido.
    if (id == 'sneak') _addMove(max(1, _walkSquares ~/ 2));
    // Saltar: arco pela FOR e distância pelo Deslocamento, escolhido na mesa.
    if (id == 'leap') {
      final str = _creature ? ((((cr['attrs'] as Map?) ?? const {})['str'] as num?)?.toInt() ?? 0) : e.modifier(c!, 'str');
      if (widget.onJump?.call('$_name · $name', leapReach(_walkSquares * 5), leapHeight(str), refund) ?? false) {
        widget.onChanged();
        return;
      }
    }
    if (a['moveSquares'] is num) _addMove((a['moveSquares'] as num).toInt());
    if (id == 'hide') c?.tags.add('hiding');
    // Buscar: pedido com id para a mesa rolar Percepção contra quem está
    // oculto ao alcance (vale uma vez, mesmo se a ficha for reenviada).
    if (id == 'seek') c?.tags.add('seek:${DateTime.now().microsecondsSinceEpoch}');
    if (id == 'take_cover') c?.tags.add('taking_cover');
    final add = a['addsCondition'] as String?, remove = a['removesCondition'] as String?;
    if (add != null) _setCondition(add, 1);
    if (remove != null) _setCondition(remove, 0);
    // Manobras com o traço Ataque contam para a penalidade de ataques múltiplos.
    final traits = ((a['traits'] as List?) ?? const []).map((t) => '$t'.toLowerCase());
    final made = ((used['strikes'] as num?) ?? 0).toInt();
    if (traits.contains('attack')) used['strikes'] = made + 1;
    final map = traits.contains('attack') ? made.clamp(0, 2) * 5 : 0;
    final roll = a['roll'] as Map?;
    if (_creature) {
      final bonus = _creatureRoll(roll);
      if (bonus != null) {
        final b = bonus - map;
        widget.onRollExpr?.call('$_name · $name', '1d20${b >= 0 ? '+$b' : '$b'}');
      } else {
        _log(name, a['cost'], s.pick(a['description']));
      }
    } else {
      final line = _rollFor(roll);
      if (line != null) {
        widget.onRoll?.call(map > 0 ? '$name (−$map)' : name, line);
      } else {
        _log(name, a['cost'], s.pick(a['description']));
      }
    }
    widget.onChanged();
  }

  void _setCondition(String id, int value) {
    if (_creature) {
      final conds = Map<String, dynamic>.from((cr['conditions'] as Map?) ?? const {});
      if (value <= 0) {
        conds.remove(id);
      } else {
        conds[id] = value;
      }
      cr['conditions'] = conds;
    } else {
      e.setConditionValue(c!, id, value);
    }
  }

  /// A arma de verdade (no inventário) para gastar e recarregar; a cópia
  /// da capacidade serve só para o nome e o cálculo.
  Map<String, dynamic> _realWeapon(Map w) => c?.item(w['id'] as String?) ?? Map<String, dynamic>.from(w);

  void _attack(Capability cap) {
    final s = context.strings;
    final real = _realWeapon(cap.data['weapon'] as Map);
    final ch = c!;
    // Munição: vazia com reserva, o clique recarrega (ou oferece a ação de
    // recarregar e atacar); sem reserva, nada começa.
    final ready = e.readyShots(ch, real);
    if (ready != null && ready <= 0) {
      unawaited(_emptyWeapon(real));
      return;
    }
    final w = Map<String, dynamic>.from(real);
    final name = s.pick(w['name']);
    w['name'] = name;
    final refund = _undoPoint();
    final used = _used;
    final made = ((used['strikes'] as num?) ?? 0).toInt();
    if (!_spend(1, undo: refund)) return;
    used['strikes'] = made + 1;
    ch.tags.remove('taking_cover');
    final label = _nonlethal ? '$name (${s.t('cap.nonlethalTag')})' : name;
    // A munição sai ao confirmar o ataque (uma vez, mesmo errando ou em área);
    // cancelar a mira não gasta nada.
    widget.onAttack?.call(e.attack(ch, w, strike: made.clamp(0, 2)), label, refund, ready == null ? null : () {
      e.spendShot(ch, real);
      widget.onChanged();
    });
    widget.onChanged();
  }

  /// Munição mágica (consumível): um disparo da arma à distância equipada
  /// com o efeito da munição. Não usa nem gasta a munição carregada; a
  /// mágica sai ao confirmar o ataque.
  void _magicShot(Capability cap) {
    final s = context.strings;
    final ch = c!;
    final ammo = ch.item((cap.data['item'] as Map)['id'] as String?);
    final weapon = cap.data['weapon'];
    if (ammo == null || weapon is! Map<String, dynamic>) return;
    final w = e.withAmmoEffect(Map<String, dynamic>.from(_realWeapon(weapon)), ammo);
    final name = '${s.pick(w['name'])} · ${s.pick(ammo['name'])}';
    w['name'] = name;
    final refund = _undoPoint();
    final used = _used;
    final made = ((used['strikes'] as num?) ?? 0).toInt();
    if (!_spend(1, undo: refund)) return;
    used['strikes'] = made + 1;
    ch.tags.remove('taking_cover');
    widget.onAttack?.call(e.attack(ch, w, strike: made.clamp(0, 2)), name, refund, () {
      e.spendMagicAmmo(ch, ammo);
      widget.onChanged();
    });
    widget.onChanged();
  }

  /// Arma vazia: sem reserva avisa; com uma ação de recarregar e atacar
  /// (ex.: Golpe Recarregado), pergunta se usa; senão recarrega gastando as
  /// ações da recarga e mostra "Recarregando" para a mesa toda.
  Future<void> _emptyWeapon(Map<String, dynamic> w) async {
    final ch = c!;
    if (!e.canReload(ch, w)) {
      _say('ammo.emptyNoSpare');
      return;
    }
    final combo = _reloadStrikeAction();
    if (combo != null) {
      final s = context.strings;
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('ammo-combo'),
          icon: const Icon(Icons.bolt, color: HubColors.gold),
          title: Text(s.t('ammo.comboTitle', {'name': s.pick(combo.$1.name)})),
          content: Text(s.t('ammo.comboBody')),
          actions: [
            TextButton(key: const Key('ammo-combo-no'), onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('ammo.comboNo'))),
            FilledButton(key: const Key('ammo-combo-yes'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('ammo.comboYes'))),
          ],
        ),
      );
      if (!mounted || yes == null) return;
      if (yes) return _strikeAction(combo.$1, combo.$2);
    }
    _reloadNow(w);
  }

  /// Ação de recarregar e golpear disponível (nome com "reload"/"recarreg"
  /// e um Golpe a distância), com usos e ações sobrando.
  (GrantedAction, StrikeAction)? _reloadStrikeAction() {
    final ch = c;
    if (ch == null || widget.onAttack == null) return null;
    for (final ga in e.actionsOf(ch)) {
      final n = '${originalText(ga.ability['name'])} ${originalText(ga.action['name'])} ${translatedText(ga.ability['name']) ?? ''}'.toLowerCase();
      if (!RegExp(r'reload|recarreg').hasMatch(n)) continue;
      final sa = strikeActionOf(ga.ability, ga.action, ch.level);
      if (sa == null || sa.ranged == false) continue;
      if (e.frequencyLeft(ch, ga.action, ga.key) <= 0) continue;
      return (ga, sa);
    }
    return null;
  }

  /// Recarrega a arma gastando as ações da recarga (mínimo 1).
  void _reloadNow(Map<String, dynamic> w, {String? label}) {
    final s = context.strings;
    final ch = c!;
    final cost = max(1, e.reloadOf(w));
    if (!_spend(cost)) return;
    final got = e.reloadWeapon(ch, w);
    final hud = e.ammoHud(ch, w);
    _log(label ?? s.t('ammo.reloadOf', {'w': s.pick(w['name'])}), cost,
        s.t('ammo.reloadedHud', {'n': '$got', 'c': '${hud?.loaded ?? 0}', 'max': '${hud?.max ?? 0}', 'r': '${hud?.reserve ?? 0}'}));
    widget.onFloat?.call(s.t('ammo.reloading'));
    widget.onChanged();
  }

  /// Recarregar pela hotbar.
  void _reload(Capability cap) {
    final w = _realWeapon(cap.data['weapon'] as Map);
    if (!e.canReload(c!, w)) {
      _say('ammo.emptyNoSpare');
      return;
    }
    _reloadNow(w, label: _capName(context.strings, cap));
  }

  /// Verificar munição: estado da arma e escolha da munição (comum ou mágica).
  Future<void> _ammoCheck(Capability cap) async {
    final ch = c!;
    final w = _realWeapon(cap.data['weapon'] as Map);
    await showAmmoCheck(context, engine: e, character: ch, weapon: w);
    if (mounted) widget.onChanged();
  }

  void _strike(Capability cap) {
    final s = context.strings;
    final st = cap.data['strike'] as Map;
    final bonus = (st['bonus'] as num?)?.toInt() ?? 0;
    final agile = '${st['traits'] ?? ''}'.toLowerCase().contains('agile');
    final used = _used;
    final made = ((used['strikes'] as num?) ?? 0).toInt();
    // "Próximo ataque sem penalidade" (habilidade): ignora a de ataques múltiplos.
    final holder = c == null ? widget.token?.creature : null;
    final free = holder?['noMap'] == true;
    final n = free ? 0 : made.clamp(0, 2);
    final refund = _undoPoint();
    if (!_spend(1, undo: refund)) return;
    used['strikes'] = made + 1;
    if (free) holder?.remove('noMap');
    final atk = bonus - (agile ? 4 : 5) * n;
    final label = '$_name · ${st['name']}${n > 0 ? ' (${s.t('atk.strike', {'n': '${n + 1}'})})' : ''}'
        '${_nonlethal ? ' (${s.t('cap.nonlethalTag')})' : ''}';
    if (widget.onStrike != null) {
      widget.onStrike!(st, atk, label, refund);
    } else {
      widget.onRollExpr?.call(label, '1d20${atk >= 0 ? '+$atk' : '$atk'}');
      final dm = RegExp(r'\d+d\d+(?:\s*[+-]\s*\d+)?').firstMatch('${st['damage']}');
      if (dm != null) widget.onRollExpr?.call('$label (${s.t('bestiary.damage')})', dm[0]!.replaceAll(' ', ''));
    }
    widget.onChanged();
  }

  int _usesLeft(Map<String, dynamic> item, Map<String, dynamic> g) =>
      ((g['uses'] as num?) ?? 0).toInt() - ((item['usesSpent'] as Map?)?['${g['name'] ?? g['spellId']}'] as num? ?? 0).toInt();

  void _consumeUse(Map<String, dynamic> item, Map<String, dynamic> g) {
    if (g['uses'] == null) return;
    final spent = Map<String, dynamic>.from((item['usesSpent'] as Map?) ?? const {});
    final k = '${g['name'] ?? g['spellId']}';
    spent[k] = ((spent[k] as num?) ?? 0) + 1;
    item['usesSpent'] = spent;
  }

  void _spell(Capability cap, Map<SubTabKind, CapOption> choices) {
    final s = context.strings;
    final ch = c!;
    final sp = cap.data['spell'] as Map<String, dynamic>;
    final level = cap.data['level'] as int;
    final fromItem = cap.data['item'] as Map<String, dynamic>?;
    final grant = cap.data['grant'] as Map<String, dynamic>?;
    final innate = sp['innate'] == true;
    final focus = sp['focus'] == true;
    final cost = choices[SubTabKind.variableCost]?.cost ?? choices[SubTabKind.variant]?.cost ?? cap.cost;
    final refund = _undoPoint(fromItem);
    int? used;
    if (innate) {
      used = level;
    } else if (focus) {
      ch.slotsUsed['focus'] = (ch.slotsUsed['focus'] ?? 0) + 1;
      // Habilidade de foco: grau = metade do nível, arredondado para cima.
      used = max(level, (ch.level + 1) ~/ 2);
    } else if (fromItem == null && level > 0) {
      used = e.useSlot(ch, choices[SubTabKind.rank]?.value ?? level);
      if (used == null) {
        _say('spell.noSlots');
        return;
      }
    }
    if (!_spend(cost, undo: refund)) {
      refund(); // sem ações: o espaço de magia volta
      return;
    }
    if (grant != null) _consumeUse(fromItem!, grant);
    if (innate && sp['atWill'] != true && sp['uses'] != null) {
      final k = '${sp['innateKey']}';
      ch.slotsUsed[k] = (ch.slotsUsed[k] ?? 0) + 1;
    }
    // Grau maior (José, 30/12): dano/cura do grau em que foi conjurada.
    final ranked = used != null && used > level ? SpellHeightening.apply(e.system.id, sp, used) : sp;
    final cast = choices[SubTabKind.variableCost] == null ? ranked : {...ranked, 'castActions': cost};
    if (widget.onCastSpell?.call(cast, used, refund) == true) {
      widget.onChanged();
      return;
    }
    widget.onLog({
      'label': '$_name · ${s.pick(sp['name'])}',
      'expr': level == 0
          ? s.t('spell.cantrips')
          : s.t(e.spellCfg['model'] == 'ranks' ? 'spell.castRank' : 'spell.castLevel', {'n': '${used ?? level}'}),
      'total': '✦',
      'detail': [
        s.pick(sp['description']),
        if (!identical(ranked, sp) && (ranked['damage'] as Map?)?['dice'] != null) '(${(ranked['damage'] as Map)['dice']})',
        if (choices[SubTabKind.variableCost] != null) s.t('cap.actions', {'n': '$cost'}),
        if (fromItem != null) '(${fromItem['name']})',
      ].join(' '),
    });
    widget.onChanged();
  }

  String _abilityText(AppStrings s, GrantedAction ga) =>
      s.pick(ga.ability['description'] ?? ga.ability['text'] ?? ga.ability['summary']);

  /// Ação de habilidade da ficha. Com mira: gasta e a mesa mira (cancelar
  /// devolve). Sem mira: aplica o efeito. Tocar de novo numa ação com efeito
  /// ativo encerra o efeito (ativador persistente).
  void _ability(GrantedAction ga) {
    final s = context.strings;
    final ch = c!;
    final a = ga.action;
    final name = s.pick(ga.name);
    final active = ch.activeEffects.where((x) => x['abilityId'] == ga.key).firstOrNull;
    if (active != null) {
      ch.activeEffects.remove(active);
      if (active['condition'] is String) e.setConditionValue(ch, active['condition'] as String, 0);
      _log(name, null, s.t('feat.ended'));
      widget.onChanged();
      return;
    }
    // Ação que é um Golpe com extra (Mirar, Golpe Brutal...): ataque comum
    // com a arma equipada e o dano extra da ação.
    final sa = widget.onAttack == null ? null : strikeActionOf(ga.ability, a, ch.level);
    if (sa != null) return _strikeAction(ga, sa);

    if (ga.targeted) {
      final refund = _undoPoint();
      if (!_spend(ga.cost, undo: refund)) return;
      if (widget.onAbilityArea?.call(ga, refund) == true) {
        widget.onChanged();
        return;
      }
      _log(name, ga.cost, _abilityText(s, ga));
      widget.onChanged();
      return;
    }
    if (!_spend(ga.cost)) return;
    e.useFrequency(ch, a, ga.key);
    final detail = <String>[];
    _abilityDetails(s, ga, detail);
    final heal = a['selfHeal'];
    if (heal is String) {
      final r = DiceRoller().roll(heal.replaceAll('{level}', '${ch.level}'));
      final before = ch.hp;
      e.heal(ch, r.total);
      detail.add(s.t('feat.healed', {'n': '${ch.hp - before}', 'roll': r.breakdown}));
    }
    final gain = a['gainActions'];
    if (gain is Map) {
      for (final MapEntry(:key, :value) in gain.entries) {
        final used = ch.actionsUsed['$key'] ?? 0;
        ch.actionsUsed['$key'] = used - (value as num).toInt();
      }
      detail.add(s.t('feat.gainedActions'));
    }
    final effects = a['effects'];
    if (effects is Map) {
      ch.activeEffects.add({
        'id': '${DateTime.now().microsecondsSinceEpoch}',
        'name': name,
        'abilityId': ga.key,
        'effects': Map<String, dynamic>.from(effects),
        'until': ?a['until'],
        'pending': !widget.isDm,
      });
      detail.addAll(describeEffects(Map<String, dynamic>.from(effects), pt: s.language.name == 'pt'));
      if (a['until'] != null) detail.add(s.t('feat.until.${a['until']}'));
      if (!widget.isDm) _say('feat.askedDm');
    }
    final line = _rollFor(a['roll'] as Map?);
    if (line != null) {
      widget.onRoll?.call(name, line);
    } else {
      _log(name, ga.cost, detail.isEmpty ? _abilityText(s, ga) : detail.join(' · '));
    }
    widget.onChanged();
  }

  /// Golpe da ação [ga] com a arma equipada que serve ([sa].ranged: a
  /// distância, corpo a corpo ou qualquer); sem arma corpo a corpo, o punho.
  void _strikeAction(GrantedAction ga, StrikeAction sa) {
    final s = context.strings;
    final ch = c!;
    Map<String, dynamic>? fits(String slot) {
      final i = ch.item(ch.equipped[slot]);
      final base = i == null || i['kind'] != 'weapon' ? null : e.weaponBase(i['baseId']);
      if (base == null) return null;
      if (sa.ranged != null && (base['ranged'] == true) != sa.ranged) return null;
      return Map<String, dynamic>.from(i!);
    }

    var w = fits('mainHand') ?? fits('offHand');
    if (w == null && sa.ranged != true) {
      final fist = e.fistBase;
      w = {'kind': 'weapon', 'baseId': fist['id'], 'name': fist['name']};
    }
    if (w == null) {
      _say('strikeAct.noRanged');
      return;
    }
    final real = _realWeapon(w);
    // Ação que recarrega e golpeia: a recarga vem junto (sem ação extra).
    final reloads = RegExp(r'reload|recarreg').hasMatch('${originalText(ga.ability['name'])} ${translatedText(ga.ability['name']) ?? ''}'.toLowerCase());
    var reloadedNow = 0;
    if (reloads && e.canReload(ch, real)) reloadedNow = e.reloadWeapon(ch, real);
    final shots = e.readyShots(ch, real);
    if (shots != null && shots <= 0) {
      _say(e.canReload(ch, real) ? 'ammo.emptyReload' : 'ammo.emptyNoSpare');
      return;
    }
    if (reloadedNow > 0) widget.onFloat?.call(s.t('ammo.reloading'));
    final weapon = Map<String, dynamic>.from(real)..['name'] = s.pick(w['name']);
    final refund = _undoPoint();
    final used = _used;
    final made = ((used['strikes'] as num?) ?? 0).toInt();
    if (!_spend(ga.cost, undo: refund)) return;
    e.useFrequency(ch, ga.action, ga.key);
    used['strikes'] = made + 1;
    ch.tags.remove('taking_cover');
    final atk = e.attack(ch, weapon, strike: made.clamp(0, 2));
    final extra = sa.extraFor(atk.damage);
    final boosted = extra == null
        ? atk
        : Attack(
            item: atk.item,
            base: atk.base,
            line: atk.line,
            damage: '${atk.damage}+$extra',
            damageType: atk.damageType,
            extraDamage: atk.extraDamage,
            onHit: atk.onHit,
            traits: atk.traits,
          );
    final typeName = sa.extraType == null ? '' : ' ${damageLabel(s, e.system.raw['damageTypes'] as Map?, sa.extraType)}';
    final label = '${s.pick(ga.name)} · ${weapon['name']}${extra == null ? '' : ' (+$extra$typeName)'}';
    widget.onAttack?.call(boosted, label, refund, shots == null ? null : () {
      e.spendShot(ch, real);
      widget.onChanged();
    });
    widget.onChanged();
  }

  /// Partes das ações vindas dos dados (movimento, teste simples, condição
  /// em si mesmo, valores informativos e notas).
  void _abilityDetails(AppStrings s, GrantedAction ga, List<String> detail) {
    final ch = c!;
    final a = ga.action;
    final grid = (e.system.mapOf('movement')['gridSquare'] as num?) ?? 1.5;
    final move = a['move'];
    if (move is Map) {
      final mode = move['mode'] as String?;
      if (mode != null) setCharacterMoveMode(ch, mode == 'land' ? null : mode);
      final own = _moveSquares[characterMoveMode(ch) ?? 'walk'];
      var squares = own ?? _walkSquares;
      if (move['speed'] is num) {
        final fixed = ((move['speed'] as num) / grid).floor();
        squares = move['useOwnSpeed'] == true && own != null && mode != null && own > fixed ? own : fixed;
      }
      final bonus = (_freeHands >= 2 ? move['bonusTwoHands'] : null) ?? move['bonus'];
      if (bonus is num) squares += (bonus / grid).floor();
      _addMove(squares * ((move['strides'] as num?) ?? 1).toInt());
      detail.add(s.t('move.squares', {'n': '${ch.actionsUsed['moveLeft']}'}));
      if (move['fallAtEnd'] == true) detail.add(s.t('anc.fallAtEnd'));
    }
    final flat = a['flatCheck'];
    if (flat is num) {
      final r = DiceRoller().roll('1d20');
      final ok = r.total >= flat;
      detail.add(s.t('anc.flatCheck', {'n': '$flat', 'r': '${r.total} (${s.t(ok ? 'anc.success' : 'anc.failure')})'}));
      if (ok && a['onSuccess'] != null) detail.add(s.pick(a['onSuccess']));
    }
    final cond = a['applyCondition'];
    if (cond is String) {
      e.addCondition(ch, cond);
      ch.activeEffects.add({
        'id': '${DateTime.now().microsecondsSinceEpoch}',
        'name': s.pick(ga.name),
        'abilityId': ga.key,
        'effects': const <String, dynamic>{},
        'condition': cond,
        'until': ?a['until'],
      });
      detail.add(s.pick(e.conditionDef(cond)?['name'] ?? cond));
    }
    final info = a['info'];
    if (info is Map) {
      final dcSkill = (info['dc'] as Map?)?['skill'];
      final sk = e.system.skills.where((x) => x['id'] == dcSkill).firstOrNull;
      if (sk != null) detail.add('${s.t('anc.dc')} ${10 + e.skill(ch, sk).total}${info['save'] != null ? ' (${info['save']})' : ''}');
      if (info['damage'] is String) {
        final dmg = (info['damage'] as String)
            .replaceAll('{level}', '${ch.level}')
            .replaceAll('{str}', '${e.modifier(ch, 'str')}');
        detail.add('$dmg ${info['damageType'] ?? ''}'.trim());
      }
      final byRank = info['byRank'];
      if (byRank is Map) {
        final v = e.valueByRank(ch, byRank);
        if (v != null) detail.add('${s.pick(byRank['label'])} +$v');
      }
    }
    if (a['explorationOnly'] == true) detail.add(s.t('anc.explorationOnly'));
    if (a['duration'] != null) detail.add(s.pick(a['duration']));
    if (a['note'] != null) detail.add(s.pick(a['note']));
  }

  void _creatureAbility(GrantedAction ga) {
    final s = context.strings;
    final label = s.pick(ga.name);
    final refund = _undoPoint();
    if (!_spend(ga.cost, undo: refund)) return;
    if (widget.onAbilityArea?.call(ga, refund) == true) {
      widget.onChanged();
      return;
    }
    widget.onLog({
      'label': '$_name · $label',
      'expr': s.t('bestiary.abilities'),
      'total': '⚡',
      'detail': creatureAbilityText(ga.ability, s),
    });
    widget.onChanged();
  }

  void _grant(Capability cap) {
    final item = cap.data['item'] as Map<String, dynamic>;
    final g = cap.data['grant'] as Map<String, dynamic>;
    if (g['uses'] != null && _usesLeft(item, g) <= 0) return;
    // Ação do item com regras (editor de habilidade): a mesa mira e resolve.
    final logic = g['logic'];
    if (logic is Map && isUsableLogic(logic) && widget.onAbilityArea != null) {
      final refund = _undoPoint(item);
      if (!_spend(g['cost'], undo: refund)) return;
      final ga = GrantedAction({'name': g['name'], 'id': 'item-${item['id']}-${g['name']}'},
          logicAction({'name': g['name'], 'id': 'item-${item['id']}-${g['name']}'}, logic, level: c?.level ?? 1),
          source: 'item');
      if (widget.onAbilityArea!(ga, refund)) {
        _consumeUse(item, g);
      } else {
        refund();
      }
      widget.onChanged();
      return;
    }
    if (!_spend(g['cost'], undo: _undoPoint(item))) return;
    _consumeUse(item, g);
    _log('${g['name']}', g['cost'], '${g['description'] ?? ''} (${item['name']})');
    widget.onChanged();
  }

  /// Consumível: usar/beber (gasta uma ação e uma unidade) ou arremessar
  /// (a mesa mira; a unidade sai acertando ou não). A última unidade some
  /// do inventário e o atalho junto.
  void _item(Capability cap, String how) {
    final s = context.strings;
    final ch = c!;
    final item = cap.data['item'] as Map<String, dynamic>;
    // Failsafe: granada/bomba nunca é "bebida"; vira arremesso ou golpe.
    if (how == 'consume' && !e.canConsume(item) && (e.isThrownItem(item) || e.isAttackItem(item))) how = e.isAttackItem(item) ? 'strike' : 'throw';
    if (how == 'throw' || how == 'strike') {
      final hook = widget.onThrow;
      if (hook == null) return;
      final strike = how == 'strike';
      hook(strike ? e.itemAttack(ch, item) : e.throwAttack(ch, item),
          s.t(strike ? 'inv.struck' : 'inv.thrown', {'item': '${item['name']}'}), () {
        takeOneItem(e, ch, item);
        widget.onChanged();
      });
      return;
    }
    if (!_spend(1)) return;
    final summary = applyItemUse(s, e, ch, item);
    _log('${item['name']}', 1, summary);
    widget.onChanged();
  }

  /// Usar a reação agora (fora dos pedidos automáticos da mesa).
  void _useReaction(Capability cap) {
    final s = context.strings;
    if (!_spend('reaction')) return;
    final a = cap.data['ability'] as Map;
    _log(_capName(s, cap), 'reaction', s.pick(a['description'] ?? a['text'] ?? a['summary']));
    widget.onChanged();
  }

  void _stride() {
    final cap = _capabilities().where((x) => x.id == 'basic:stride').firstOrNull;
    if (cap != null) _tap(cap);
  }

  // ------------------------------------------------------------ Personalizar

  List<String> get _custom => [...((_state['custom'] as List?) ?? const []).map((e) => '$e')];

  void _setCustom(List<String> list) {
    if (list.isEmpty) {
      _state.remove('custom');
    } else {
      _state['custom'] = list;
    }
    widget.onChanged();
    setState(() {});
  }

  Set<String> get _collapsed => {...((_state['collapsed'] as List?) ?? const []).map((e) => '$e')};

  void _toggleCollapsed(HotbarRegion r) {
    if (_locked) return;
    final set = _collapsed;
    if (!set.remove(r.name)) set.add(r.name);
    if (set.isEmpty) {
      _state.remove('collapsed');
    } else {
      _state['collapsed'] = set.toList();
    }
    widget.onChanged();
    setState(() {});
  }

  /// Menu do atalho (clique direito / segurar): detalhes, personalizar e a
  /// configuração da reação.
  Future<void> _slotMenu(BuildContext ctx, Capability cap) async {
    if (_swallowSecondary) {
      _swallowSecondary = false;
      return;
    }
    final s = context.strings;
    final box = ctx.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(ctx).context.findRenderObject() as RenderBox;
    final origin = box?.localToGlobal(Offset.zero, ancestor: overlay) ?? Offset.zero;
    final inCustom = _custom.contains(cap.id);
    final mode = cap.data['mode'] as String?;
    final chosen = await showMenu<String>(
      context: ctx,
      position: RelativeRect.fromRect(origin & (box?.size ?? Size.zero), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(enabled: false, height: 30, child: Text(_capName(s, cap), style: const TextStyle(fontWeight: FontWeight.w800, color: HubColors.gold))),
        PopupMenuItem(value: 'details', child: Text(s.t('cap.details'))),
        if (cap.kind == 'reaction') ...[
          const PopupMenuDivider(),
          for (final m in const ['ask', 'auto', 'off'])
            CheckedPopupMenuItem(value: 'react:$m', checked: mode == m, child: Text(s.t('cap.react.$m'))),
        ],
        if (!_locked) ...[
          const PopupMenuDivider(),
          PopupMenuItem(value: 'custom', child: Text(s.t(inCustom ? 'cap.removeCustom' : 'cap.addCustom'))),
        ],
        if (widget.isDm) ...[
          const PopupMenuDivider(),
          PopupMenuItem(key: const ValueKey('dm-hide-action'), value: 'dmHide', child: Text(s.t('bar.dmHide'))),
          PopupMenuItem(value: 'dmList', child: Text(s.t('bar.dmActionsMenu'))),
        ],
      ],
    );
    if (chosen == null || !mounted) return;
    if (chosen == 'details') return _details(cap);
    if (chosen == 'dmHide') return _setShown(cap, false);
    if (chosen == 'dmList') return _dmActions();
    if (chosen == 'custom') {
      final list = _custom;
      inCustom ? list.remove(cap.id) : list.add(cap.id);
      return _setCustom(list);
    }
    if (chosen.startsWith('react:')) {
      setReactionMode(_state, cap.id, chosen.substring(6));
      widget.onChanged();
      setState(() {});
    }
  }

  Future<void> _details(Capability cap) async {
    final s = context.strings;
    final sp = cap.data['spell'];
    if (sp is Map<String, dynamic>) return showSpellDetails(context, e, sp);
    if (_creature && cap.kind == 'strike') {
      return showCreatureSheet(context, cr, onRoll: widget.onRollExpr ?? (_, _) {});
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true,
        title: Row(children: [
          _icon(cap, 40),
          const SizedBox(width: 8),
          Expanded(child: Text(_capName(s, cap))),
        ]),
        content: SizedBox(width: 380, child: Text(_tooltip(s, cap))),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
      ),
    );
  }

  // ------------------------------------------------------------ Desenho

  ActionKind _kindOf(Capability cap) {
    if (cap.blocked && !cap.isActive) return ActionKind.unavailable;
    return switch (cap.kind) {
      'spell' => ActionKind.spell,
      'attack' || 'strike' || 'ammoShot' => ActionKind.attack,
      'ability' || 'creatureAbility' =>
        (cap.data['granted'] as GrantedAction).targeted ? ActionKind.attack : ActionKind.classAction,
      'item' || 'grant' => ActionKind.item,
      'reaction' || 'toggle' => ActionKind.classAction,
      _ => ActionKind.basic,
    };
  }

  /// Sistema de ficção científica (SF2e): ícones sci-fi de disparo e munição.
  bool get _sciFi => e.gradeModel;

  /// Ataque à distância com o ícone do sistema (medieval ou sci-fi).
  ActionIconSpec _systemRanged(ActionIconSpec x) =>
      _sciFi && x.main == 'actions/atacar_a_distancia' ? x.copyWith(main: 'actions/atacar_a_distancia_sci_fi') : x;

  ActionIconSpec _spec(Capability cap) {
    final kind = _kindOf(cap);
    switch (cap.kind) {
      case 'attack':
        final w = cap.data['weapon'] as Map<String, dynamic>;
        return _systemRanged(iconFor({...?e.weaponBase(w['baseId']), ...w}, kind: ActionKind.attack, ranged: cap.data['ranged'] == true));
      case 'strike':
        return _systemRanged(iconFor(Map<String, dynamic>.from(cap.data['strike'] as Map), kind: ActionKind.attack, ranged: cap.data['ranged'] == true));
      case 'spell':
        return iconFor(cap.data['spell'] as Map<String, dynamic>, kind: ActionKind.spell);
      case 'ability' || 'creatureAbility':
        return iconFor(Map<String, dynamic>.from((cap.data['granted'] as GrantedAction).ability), kind: kind);
      case 'item':
        return iconFor(cap.data['item'] as Map<String, dynamic>, kind: ActionKind.item);
      case 'ammoShot':
        return _systemRanged(const ActionIconSpec('actions/atacar_a_distancia'));
      case 'grant':
        return iconFor(Map<String, dynamic>.from(cap.data['grant'] as Map), kind: ActionKind.item);
      case 'reload':
        return const ActionIconSpec('actions/recuperar_recursos');
      case 'ammoCheck':
        return ActionIconSpec(_sciFi ? 'actions/verificar_municao_sci_fi' : 'actions/verificar_municao_medieval');
      case 'reaction':
        return const ActionIconSpec('actions/realizar_ataque_de_oportunidade_ou_reacao');
      case 'toggle':
        return const ActionIconSpec('actions/encerrar_postura_ou_modo_ou_transformacao');
      // Invocar companheiro, Dispensar forma e Mudar de Forma não têm ação
      // nos dados (José, 30/12: o ícone quebrava a hotbar toda ao invocar).
      case 'companion':
        return const ActionIconSpec('actions/invocar_criatura');
      case 'formEnd':
        return const ActionIconSpec('actions/encerrar_postura_ou_modo_ou_transformacao');
      case 'shape':
        return const ActionIconSpec('spells/alterar_forma_e_aparencia');
      case 'vitality':
        return const ActionIconSpec('spells/curar_ferimentos_e_doencas');
    }
    if (cap.id == 'basic:reveal') return const ActionIconSpec('actions/perceber_ou_observar', aux: 'actions/ocultar_se_ou_esconder_se');
    final action = cap.data['action'];
    if (action is! Map) return const ActionIconSpec('actions/entrar_em_postura_ou_modo_ou_transformacao');
    return iconFor(Map<String, dynamic>.from(action), kind: ActionKind.basic);
  }

  Widget _icon(Capability cap, double size) {
    // Ações que vêm de um item (consumível, arma do inventário, poder dado
    // por item): o ícone da própria arma/item, com a aura do tier.
    final weapon = cap.data['weapon'];
    final item = switch (cap.kind) {
      'attack' || 'reload' when weapon is Map<String, dynamic> && weapon['id'] != null => weapon,
      'item' || 'grant' || 'ammoShot' => cap.data['item'],
      _ => null,
    };
    if (item is Map<String, dynamic>) {
      final own = customItemIcon(item, size * 0.7);
      return SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          ActionIcon(spec: _spec(cap), kind: _kindOf(cap), size: size),
          ItemAura(item: item, size: size - 4),
          ?own,
        ]),
      );
    }
    return ActionIcon(spec: _spec(cap), kind: _kindOf(cap), size: size);
  }

  /// Valor no canto: bônus de ataque, círculo da magia.
  String? _value(Capability cap) {
    switch (cap.kind) {
      case 'attack':
        final w = Map<String, dynamic>.from(cap.data['weapon'] as Map);
        return signed(e.attack(c!, w, strike: ((_used['strikes'] as num?) ?? 0).toInt().clamp(0, 2)).line.total);
      case 'strike':
        return signed(((cap.data['strike'] as Map)['bonus'] as num?)?.toInt() ?? 0);
      case 'spell':
        final l = cap.data['level'] as int;
        return l == 0 ? null : '$l';
    }
    return null;
  }

  String _tooltip(AppStrings s, Capability cap) {
    final lines = <String>[
      '${_capName(s, cap)}${cap.cost == null ? '' : ' · ${costLabel(s, e, cap.cost)}'}',
      if (cap.kind == 'attack') ...[
        s.t(cap.data['hand'] as String),
        () {
          final atk = e.attack(c!, Map<String, dynamic>.from(cap.data['weapon'] as Map));
          return '${signed(atk.line.total)} · ${atk.damage} ${damageLabel(s, e.system.raw['damageTypes'] as Map?, atk.damageType)}';
        }(),
        // Munição: "3/5 · reserva 20".
        if (cap.data['ammo'] case ({int loaded, int max, int reserve}) a)
          s.t('ammo.hud', {'c': '${a.loaded}', 'max': '${a.max}', 'r': '${a.reserve}'}),
      ],
      if (cap.kind == 'strike') '${(cap.data['strike'] as Map)['damage'] ?? ''}',
      if (cap.reason != null && cap.blocked) '⛔ ${s.t(cap.reason!, cap.reasonArgs)}',
      if (cap.isActive) s.t('cap.activeHint'),
      if (cap.kind == 'reaction') s.t('cap.react.now', {'mode': s.t('cap.react.${cap.data['mode']}')}),
      if (cap.id == 'toggle:nonlethal') s.t('cap.toggle.nonlethalTip'),
      if (cap.kind == 'creatureAbility') creatureAbilityText((cap.data['granted'] as GrantedAction).ability, s),
      if (cap.kind != 'creatureAbility' && cap.description != null) s.pick(cap.description),
      if (cap.quantity != null) s.t('bar.usesLeft', {'n': '${cap.quantity}'}),
      if (cap.kind == 'grant') '(${(cap.data['item'] as Map)['name']})',
    ];
    return lines.where((l) => l.trim().isNotEmpty).join('\n');
  }

  /// Distância em pés no formato do app (m ou pés).
  String _dist(int feet) {
    final unit = AppSettingsScope.of(context).distanceUnit;
    if (unit == 'ft') return '$feet ${context.strings.t('tip.ft')}';
    final m = feet * 0.3;
    return '${m == m.roundToDouble() ? m.round() : m.toStringAsFixed(1).replaceAll('.', ',')} m';
  }

  /// Pop-up da ação (computador): nome, categoria, dano (mínimo~máximo e
  /// dados com o tipo), texto, alcance/teste/recarga e o custo.
  ActionTip _tip(AppStrings s, Capability cap) {
    String? dmg, type, check;
    var heal = false;
    int? rangeFeet;
    final facts = <(IconData, String)>[];
    String? saveName(String? id) {
      if (id == null || id.isEmpty) return null;
      final k = 'tip.sv.${id.toLowerCase()}';
      return s.has(k) ? s.t(k) : id.toUpperCase();
    }
    switch (cap.kind) {
      case 'attack':
        final atk = e.attack(c!, Map<String, dynamic>.from(cap.data['weapon'] as Map));
        dmg = atk.damage;
        type = atk.damageType;
        check = s.t('tip.attack', {'n': signed(atk.line.total)});
        if (cap.data['ranged'] == true) {
          final grid = (e.system.mapOf('movement')['gridSquare'] as num?)?.toDouble() ?? 1.5;
          final meters = (atk.base['range'] as num?)?.toDouble();
          if (meters != null) rangeFeet = (meters / grid * 5).round();
        } else {
          rangeFeet = atk.traits.any((t) => t.toLowerCase().startsWith('reach')) ? 10 : 5;
        }
      case 'strike':
        final st = cap.data['strike'] as Map;
        final m = RegExp(r'^([\dd+\-\s]+)\s*([a-zA-Z]+)?').firstMatch('${st['damage'] ?? ''}');
        dmg = m?[1]?.trim();
        type = m?[2]?.toLowerCase();
        check = s.t('tip.attack', {'n': signed(((st['bonus'] as num?) ?? 0).toInt())});
        if (st['kind'] == 'ranged' && st['range'] is num) rangeFeet = ((st['range'] as num) / 1.5 * 5).round();
      case 'spell':
        final info = SpellInfo(Map<String, dynamic>.from(cap.data['spell'] as Map));
        heal = info.damageDice == null && info.healDice != null;
        dmg = info.damageDice ?? info.healDice;
        type = heal ? null : info.damageType;
        rangeFeet = info.rangeFeet;
        if (info.isAttack) check = s.t('tip.spellAttack');
        check ??= saveName(info.saveId) == null ? null : s.t('tip.save', {'s': saveName(info.saveId)!});
        if (info.hasArea) facts.add((Icons.blur_circular, _dist(info.areaFeet)));
      default:
        final ga = cap.data['granted'];
        if (ga is GrantedAction) {
          final tpl = ga.template;
          if (tpl.damage.isNotEmpty) {
            dmg = tpl.damage.first.dice;
            type = tpl.damage.first.type.isEmpty ? null : tpl.damage.first.type;
            heal = tpl.damage.first.heal;
          }
          if (tpl.range > 0) rangeFeet = tpl.range * 5;
          if (tpl.check == ActionCheck.save && tpl.saveAttribute != null) check = s.t('tip.save', {'s': saveName(tpl.saveAttribute)!});
          if (tpl.check == ActionCheck.attack) check = s.t('tip.spellAttack');
        }
    }
    if (dmg != null && !RegExp(r'\d').hasMatch(dmg)) dmg = null;
    if (rangeFeet != null && rangeFeet > 0) facts.insert(0, (Icons.straighten, _dist(rangeFeet)));
    if (check != null) facts.add((Icons.shield_outlined, check));
    final rec = switch (cap.recovery) {
      CapRecovery.shortRest || CapRecovery.longRest || CapRecovery.dailyPreparation => 'rest',
      CapRecovery.refocus => 'refocus',
      CapRecovery.encounterEnd => 'encounter',
      CapRecovery.reload => 'reload',
      _ => null,
    };
    if (rec != null) facts.add((Icons.autorenew, s.t('tip.rec.$rec')));
    if (cap.quantity != null) facts.add((Icons.inventory_2_outlined, s.t('bar.usesLeft', {'n': '${cap.quantity}'})));
    final group = cap.kind == 'spell' && cap.group != null ? _groupLabel(s, cap.group!) : null;
    final lines = _tooltip(s, cap).split('\n').skip(1).where((l) => !l.startsWith('⛔')).toList();
    // A linha "+7 · 1d8+4 cortante" do ataque já está no cartão.
    if (cap.kind == 'attack' && lines.length > 1) lines.removeAt(1);
    if (cap.kind == 'strike' && lines.isNotEmpty) lines.removeAt(0);
    final costKind = TurnResourceIcon.kindFor(cap.cost);
    return ActionTip(
      title: _capName(s, cap),
      subtitle: [_regionLabel(s, cap.region), ?group].join(' · '),
      damage: dmg,
      damageType: type,
      heal: heal,
      lines: lines,
      facts: facts,
      cost: cap.cost == null ? null : costLabel(s, e, cap.cost),
      costColor: switch (costKind) {
        null => null,
        _ when cap.cost == 'reaction' => const Color(0xFFFF9F43),
        _ when cap.cost == 'free' => const Color(0xFF6EC1FF),
        _ => const Color(0xFF4CD964),
      },
      blocked: cap.blocked && cap.reason != null ? s.t(cap.reason!, cap.reasonArgs) : null,
      icon: _icon(cap, 56),
    );
  }

  Widget _slot(Capability cap, {double size = 52}) {
    final s = context.strings;
    final costKind = TurnResourceIcon.kindFor(cap.cost);
    final value = _value(cap);
    final dim = cap.blocked && !cap.isActive;
    final active = cap.isActive;
    return Builder(builder: (ctx) {
      // Computador: cartão detalhado ao passar o mouse (como no BG3).
      final tipCard = _desktop
          ? WidgetSpan(
              child: ActionTooltipCard(
                _tip(s, cap),
                damageWord: s.t('tip.damage'),
                healWord: s.t('tip.heal'),
                damageLabel: null,
              ),
            )
          : null;
      return Padding(
        padding: const EdgeInsets.all(2),
        child: Tooltip(
          richMessage: tipCard ?? damageSpan(_tooltip(s, cap), style: const TextStyle(color: Colors.white, fontSize: 12)),
          decoration: tipCard == null ? null : const BoxDecoration(color: Colors.transparent),
          padding: tipCard == null ? null : EdgeInsets.zero,
          preferBelow: false,
          // O cartão não segura o mouse: some ao sair do atalho e não
          // bloqueia os atalhos de baixo.
          ignorePointer: true,
          exitDuration: Duration.zero,
          waitDuration: const Duration(milliseconds: 350),
          child: InkWell(
            key: ValueKey('cap-${cap.id}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => _tap(cap),
            onLongPress: () => _slotMenu(ctx, cap),
            onSecondaryTap: () => _slotMenu(ctx, cap),
            child: Container(
              decoration: active
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: [BoxShadow(color: _k.accent.withValues(alpha: 0.7), blurRadius: 10)],
                      border: Border.all(color: _k.accent, width: 1.6),
                    )
                  : null,
              child: Opacity(
                opacity: dim ? 0.4 : 1,
                child: Stack(children: [
                  _icon(cap, size),
                  if (value != null)
                    Positioned(
                      left: 3,
                      bottom: 2,
                      child: Text(value,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white, shadows: [Shadow(blurRadius: 3)])),
                    ),
                  if (costKind != null)
                    Positioned(right: 2, top: 2, child: TurnResourceIcon(kind: costKind, available: !dim, size: 14)),
                  if (cap.quantity != null)
                    Positioned(
                      right: 2,
                      bottom: 1,
                      child: Text('×${cap.quantity}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white, shadows: [Shadow(blurRadius: 3)])),
                    ),
                  if (cap.kind == 'grant' && cap.data['item'] is Map<String, dynamic>)
                    Positioned(left: 3, top: 3, child: Icon(itemIcon(cap.data['item'] as Map<String, dynamic>), size: 12, color: Colors.white70)),
                  if (cap.kind == 'reaction')
                    Positioned(
                      left: 3,
                      top: 3,
                      child: Icon(
                        switch (cap.data['mode']) { 'auto' => Icons.flash_auto, 'off' => Icons.block, _ => Icons.help_outline },
                        size: 13,
                        color: Colors.white70,
                      ),
                    ),
                  if (cap.kind == 'toggle')
                    Positioned(
                      left: 3,
                      bottom: 2,
                      child: Icon(active ? Icons.toggle_on : Icons.toggle_off, size: 16, color: active ? _k.accent : Colors.white54),
                    ),
                  // Indisponível: além de apagado, um símbolo (sem depender só da cor).
                  if (dim)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 1,
                      child: Icon(
                        cap.states.contains(CapState.exhausted)
                            ? Icons.hourglass_empty
                            : cap.states.contains(CapState.cooldown)
                                ? Icons.timelapse
                                : cap.states.contains(CapState.disabled)
                                    ? Icons.schedule
                                    : Icons.block,
                        size: 13,
                        color: const Color(0xFFFF6B5B),
                        shadows: const [Shadow(blurRadius: 3)],
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }

  /// Duas fileiras (coluna por coluna), como a hotbar do BG3.
  Widget _rows(List<Capability> caps) {
    final slots = [for (final x in caps) _slot(x)];
    // Tela cheia: os atalhos quebram linha na largura da tela.
    if (_fullLayout) return Wrap(children: slots);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < slots.length; i += 2)
        Column(mainAxisSize: MainAxisSize.min, children: [
          slots[i],
          if (i + 1 < slots.length) slots[i + 1] else const SizedBox(width: 56, height: 56),
        ]),
    ]);
  }

  String _regionLabel(AppStrings s, HotbarRegion r) {
    if (r != HotbarRegion.classTab) return s.t('cap.region.${r.name}');
    if (_creature) return s.t('bestiary.abilities');
    final cls = e.classById(c!.classId);
    return cls == null ? s.t('cap.region.classTab') : s.pick(cls['name']);
  }

  IconData _regionIcon(HotbarRegion r) => switch (r) {
        HotbarRegion.common => Icons.sports_martial_arts,
        HotbarRegion.classTab => Icons.auto_awesome,
        HotbarRegion.items => Icons.backpack_outlined,
        HotbarRegion.special => Icons.star_outline,
        HotbarRegion.passives => Icons.shield_moon_outlined,
      };

  /// Grupos da aba da classe: habilidades, truques, círculos, foco, inatas,
  /// na ordem.
  List<String> _groupsOf(List<Capability> caps) {
    final set = {for (final x in caps) x.kind == 'spell' ? x.group! : 'class'};
    int order(String g) => switch (g) {
          'class' => 0,
          'cantrip' => 1,
          'focus' => 98,
          'innate' => 99,
          _ => 1 + (int.tryParse(g.split(':').last) ?? 50),
        };
    return set.toList()..sort((a, b) => order(a).compareTo(order(b)));
  }

  String _groupLabel(AppStrings s, String g) {
    if (g == 'class') return s.t('cap.group.abilities');
    if (g == 'cantrip') return s.t('spell.cantrips');
    if (g == 'innate') return s.t('anc.innateSpells');
    if (g == 'focus') {
      final label = e.focusCfg(c?.classId)?['label'];
      return label == null ? s.t('spell.focus') : s.pick(label);
    }
    final n = g.split(':').last;
    return s.t(e.spellCfg['model'] == 'ranks' ? 'spell.rankN' : 'spell.levelN', {'n': n});
  }

  Widget _region(AppStrings s, HotbarRegion r, List<Capability> caps) {
    final collapsed = _collapsed.contains(r.name) && _nav == 'all';
    Widget body;
    if (collapsed) {
      body = const SizedBox(width: 4, height: 112);
    } else if (r == HotbarRegion.classTab) {
      final groups = _groupsOf(caps);
      final g = groups.contains(_group) ? _group : groups.first;
      body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (groups.length > 1)
          Wrap(spacing: 4, children: [
            for (final x in groups)
              InkWell(
                key: ValueKey('group-$x'),
                onTap: () => setState(() => _group = x),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: x == g ? _k.accent.withValues(alpha: 0.25) : null,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _k.accent.withValues(alpha: x == g ? 0.9 : 0.3)),
                  ),
                  child: Text(_groupLabel(s, x), style: _k.text(10)),
                ),
              ),
          ]),
        _rows([for (final x in caps) if ((x.kind == 'spell' ? x.group : 'class') == g) x]),
      ]);
    } else {
      body = _rows(caps);
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
        onTap: _nav == 'all' && !_locked ? () => _toggleCollapsed(r) : null,
        child: Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(_regionIcon(r), size: 12, color: _k.muted),
            if (!collapsed) ...[
              const SizedBox(width: 3),
              Text(_regionLabel(s, r), style: _k.text(10, color: _k.muted, weight: FontWeight.w700)),
            ],
            if (_nav == 'all' && !_locked)
              Icon(collapsed ? Icons.chevron_right : Icons.chevron_left, size: 12, color: _k.muted),
          ]),
        ),
      ),
      body,
    ]);
  }

  /// Seção própria das magias (José, 30/12): truques, magias por grau, foco
  /// e inatas juntos, sem trocar de grupo. Na exploração é como as magias
  /// aparecem (o modo esconde o resto das ações de turno).
  Widget _spellSection(AppStrings s, List<Capability> caps) {
    int order(Capability x) => switch (x.group) {
          'cantrip' => 0,
          'focus' => 20,
          'innate' => 30,
          'item' => 40,
          final g? when g.startsWith('rank:') => int.tryParse(g.substring(5)) ?? 10,
          _ => 50,
        };
    final sorted = [...caps]..sort((a, b) => order(a).compareTo(order(b)));
    return Column(key: const ValueKey('spell-section'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.auto_fix_high, size: 12, color: _k.muted),
          const SizedBox(width: 3),
          Text(s.t('cap.nav.spells'), style: _k.text(10, color: _k.muted, weight: FontWeight.w700)),
        ]),
      ),
      _rows(sorted),
    ]);
  }

  Widget _resourceBar(AppStrings s, List<HotbarResource> res) {
    Widget chip(String id, Widget child, String tip) {
      final on = _filter == id;
      return Tooltip(
        message: '$tip\n${s.t(on ? 'cap.filterClear' : 'cap.filterHint')}',
        child: InkWell(
          key: ValueKey('res-$id'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _filter = on ? null : id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: on ? _k.chipOn : _k.chip,
            child: child,
          ),
        ),
      );
    }

    // Penalidade de ataques múltiplos (só aparece depois do 1º ataque).
    final strikes = ((_used['strikes'] as num?) ?? 0).toInt().clamp(0, 2);
    return Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final r in res)
        switch (r.id) {
          'action' || 'reaction' => chip(
              r.id,
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < r.total; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: TurnResourceIcon(kind: r.id, available: i < r.left, size: 18),
                  ),
              ]),
              s.t('cap.res.${r.id}', {'n': '${r.left}', 'total': '${r.total}'})),
          'focus' => chip(
              r.id,
              Text('${_groupLabel(s, 'focus')} ${r.left}/${r.total}', style: _k.text(11, color: _magic)),
              s.t('spell.focus')),
          _ => chip(
              r.id,
              Text('${r.rank}º ${r.left}/${r.total}',
                  style: _k.text(11, color: r.left > 0 ? _magic : _k.muted)),
              _groupLabel(s, 'rank:${r.rank}')),
        },
      if (strikes > 0)
        Tooltip(
          key: const ValueKey('res-map'),
          message: s.t('cap.mapTip', {'n': '${-5 * strikes}', 'agile': '${-4 * strikes}'}),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: _k.chip,
            child: Text('${s.t('cap.map')} ${-5 * strikes}', style: _k.text(11, weight: FontWeight.w700, color: const Color(0xFFE0574A))),
          ),
        ),
    ]);
  }

  /// Navegação embaixo: categorias (regiões com algo), personalizada e trava.
  Widget _nav2(AppStrings s, Set<HotbarRegion> regions, {bool spells = false, int hidden = 0}) {
    Widget tab(String id, String label) {
      final on = _nav == id;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          key: ValueKey('nav-$id'),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
          onTap: () => setState(() => _nav = id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: on ? _k.tabOn : _k.tab,
            child: Text(label,
                style: TextStyle(
                    fontSize: 11, fontFamily: _k.font, fontWeight: on ? FontWeight.w800 : null, color: on ? (_k.tabInkOn ?? _k.accent) : _k.tabInk)),
          ),
        ),
      );
    }

    final row = Row(mainAxisSize: MainAxisSize.min, children: [
      if (widget.isDm)
        IconButton(
          key: const ValueKey('hotbar-dm-actions'),
          visualDensity: VisualDensity.compact,
          tooltip: s.t('bar.dmActionsMenu'),
          icon: Icon(Icons.playlist_add_check, size: 16, color: _k.tabInk ?? _k.muted),
          onPressed: _dmActions,
        ),
      tab('all', s.t('cap.nav.all')),
      for (final r in HotbarRegion.values)
        if (regions.contains(r)) tab(r.name, _regionLabel(s, r)),
      if (spells) tab('spells', s.t('cap.nav.spells')),
      tab('custom', s.t('cap.nav.custom')),
      // Filtro do modo de jogo: mostrar também o que este modo esconde.
      if (hidden > 0 || _state['modeAll'] == true)
        IconButton(
          key: const ValueKey('hotbar-mode-all'),
          visualDensity: VisualDensity.compact,
          tooltip: _state['modeAll'] == true
              ? s.t('cap.modeFilterOn', {'mode': s.t('mode.${widget.mode.name}')})
              : s.t('cap.modeShowAll', {'n': '$hidden', 'mode': s.t('mode.${widget.mode.name}')}),
          icon: Icon(_state['modeAll'] == true ? Icons.visibility : Icons.filter_alt_outlined, size: 16, color: _k.tabInk ?? _k.muted),
          onPressed: () {
            if (_state['modeAll'] == true) {
              _state.remove('modeAll');
            } else {
              _state['modeAll'] = true;
            }
            widget.onChanged();
            setState(() {});
          },
        ),
      IconButton(
        key: const ValueKey('hotbar-lock'),
        visualDensity: VisualDensity.compact,
        tooltip: s.t(_locked ? 'cap.unlock' : 'cap.lock'),
        icon: Icon(_locked ? Icons.lock : Icons.lock_open, size: 16, color: _locked ? (_k.tabInkOn ?? _k.accent) : (_k.tabInk ?? _k.muted)),
        onPressed: () {
          if (_locked) {
            _state.remove('locked');
          } else {
            _state['locked'] = true;
          }
          widget.onChanged();
          setState(() {});
        },
      ),
    ]);
    // Tela estreita (celular): as abas rolam de lado em vez de estourar.
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: row);
  }

  /// Volta um passo da sub-aba (no primeiro, cancela sem gastar nada).
  void _back() => setState(() {
        if (_step > 0) {
          _step--;
        } else {
          _pending = null;
        }
      });

  /// Sub-aba: troca a hotbar pela escolha do passo atual. Esc volta um passo.
  Widget _subTab(AppStrings s) {
    final cap = _pending!;
    final step = cap.steps[_step];
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _back},
      child: Focus(autofocus: true, child: _subTabRow(s, cap, step)),
    );
  }

  Widget _subTabRow(AppStrings s, Capability cap, CapStep step) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        key: const ValueKey('subtab-back'),
        tooltip: s.t('cap.backStep'),
        icon: Icon(Icons.arrow_back, color: _k.accent),
        onPressed: _back,
      ),
      _icon(cap, 44),
      const SizedBox(width: 8),
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_capName(s, cap), style: _k.text(14, weight: FontWeight.w800, color: _k.accent)),
        Text('${s.t('cap.step.${step.kind.name}')} (${_step + 1}/${cap.steps.length})', style: _k.text(11, color: _k.muted)),
      ]),
      Container(width: 2, height: 64, margin: const EdgeInsets.symmetric(horizontal: 10), color: _k.divider),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final o in step.options)
          FilledButton.tonal(
            key: ValueKey('opt-${o.id}'),
            onPressed: o.enabled ? () => _choose(o) : null,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(o.key != null ? s.t(o.key!, o.args) : s.pick(o.name)),
              if (TurnResourceIcon.kindFor(o.cost) case final k?) ...[
                const SizedBox(width: 6),
                TurnResourceIcon(kind: k, available: true, size: 16),
              ],
            ]),
          ),
      ]),
    ]);
  }

  Widget _portrait() {
    final s = context.strings;
    final double ratio;
    final String tip;
    File? file;
    String? fallback, art;
    if (_creature) {
      final hp = (cr['hpNow'] as num?) ?? (cr['hp'] as num?) ?? 1;
      final max = (cr['hp'] as num?) ?? 1;
      ratio = (hp / max).clamp(0.0, 1.0).toDouble();
      tip = '$_name\n$hp/$max';
      final img = widget.token!.image;
      file = img != null && File(img).existsSync() ? File(img) : null;
      // Sem imagem própria: a arte do bestiário, a mesma do token (José, 31/12).
      if (file == null) art = creatureArtFor(e.system.id, cr);
      fallback = Bestiary.levelLabel(cr);
    } else {
      final ch = c!;
      final max = e.maxHp(ch);
      ratio = max <= 0 ? 0.0 : (ch.hp / max).clamp(0.0, 1.0);
      tip = '${ch.name}\n${ch.hp}/$max';
      // Close do retrato da ficha; sem ele, a imagem do token.
      for (final p in [ch.portraitImage, ch.tokenImage]) {
        if (p != null && File(p).existsSync()) {
          file = File(p);
          break;
        }
      }
      fallback = ch.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase();
    }
    return Tooltip(
      message: '$tip\n${s.t('cap.portraitHint')}',
      child: GestureDetector(
        onDoubleTap: widget.onOpenSheet ?? (_creature ? () => showCreatureSheet(context, cr, onRoll: widget.onRollExpr ?? (_, _) {}) : null),
        child: SizedBox(
          width: 84,
          height: 84,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: ratio,
                strokeWidth: 5,
                color: Color.lerp(HubColors.ember, const Color(0xFF4CAF50), ratio),
                backgroundColor: Colors.black54,
              ),
            ),
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _creature ? Color(widget.token!.color) : HubColors.goldDeep,
                border: Border.all(color: HubColors.gold.withValues(alpha: 0.6)),
                image: file != null
                    ? DecorationImage(image: FileImage(file), fit: BoxFit.cover, alignment: Alignment.topCenter)
                    : art != null
                    ? DecorationImage(image: AssetImage(art), fit: BoxFit.cover, alignment: Alignment.topCenter)
                    : null,
              ),
              alignment: Alignment.center,
              child: file == null && art == null
                  ? Text(fallback, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 20))
                  : null,
            ),
          ]),
        ),
      ),
    );
  }

  /// Relógio do turno à direita. Em turnos/combate (PF2e/SF2e), passar o
  /// mouse acende o relógio por dentro e mostra o ícone de movimento:
  /// clicar faz Caminhar. Embaixo, o movimento que resta e Encerrar turno.
  Widget _clock(AppStrings s) {
    final turn = widget.mode != TableMode.exploration;
    final strideOk = turn; // só PF2e/SF2e no hub: Caminhar é uma ação
    final hot = strideOk && (_clockHover || !_desktop);
    final left = ((_used['moveLeft'] as num?) ?? 0).toInt();
    final clock = Column(mainAxisSize: MainAxisSize.min, children: [
      MouseRegion(
        onEnter: (_) => setState(() => _clockHover = true),
        onExit: (_) => setState(() => _clockHover = false),
        cursor: strideOk ? SystemMouseCursors.click : MouseCursor.defer,
        child: Tooltip(
          message: strideOk ? s.t('cap.clockStride') : '',
          child: GestureDetector(
            key: const ValueKey('hotbar-clock'),
            onTap: strideOk ? _stride : null,
            // Celular: segurar abre os modos de movimento no meio da tela.
            onLongPress: phoneLayout && _moveSquares.length > 1 ? () => _modeWheel(s, turn) : null,
            child: Stack(alignment: Alignment.center, children: [
              TurnClock(mode: widget.mode, combat: widget.combat, characterName: _name, size: 84),
              if (hot && _clockHover)
                IgnorePointer(
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [
                        const Color(0xFF6FE38A).withValues(alpha: 0.55),
                        const Color(0xFF6FE38A).withValues(alpha: 0.05),
                      ]),
                    ),
                    child: const Icon(Icons.directions_walk, size: 34, color: Colors.white),
                  ),
                ),
            ]),
          ),
        ),
      ),
      // Celular: só o modo atual; tocar ou segurar abre a roda de modos.
      if (_moveSquares.length > 1 && phoneLayout)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: MoveModeButton(
            key: ValueKey('hotbar-mode-$_moveMode'),
            mode: _moveMode,
            selected: true,
            spent: 0,
            size: 34,
            tip: s.t('nw.move.$_moveMode'),
            onTap: () => _modeWheel(s, turn),
            onLongPress: () => _modeWheel(s, turn),
          ),
        )
      else if (_moveSquares.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: SizedBox(
            width: 120,
            child: MoveModeBar(
              modes: [for (final m in const ['walk', ...moveModes]) if (_moveSquares.containsKey(m)) m],
              current: _moveMode,
              left: (m) => moveLeftIn(_used, mode: m, current: _moveMode),
              got: (m) => ((_used[moveGotKey(m)] as num?) ?? 0).toInt(),
              showSpent: turn,
              tip: (m) => turn
                  ? '${s.t('nw.move.$m')}: ${s.t('move.left', {'n': '${moveLeftIn(_used, mode: m, current: _moveMode)}', 'max': '${_moveSquares[m]}'})}'
                  : '${s.t('nw.move.$m')}: ${s.t('move.speedSq', {'n': '${_moveSquares[m]}'})}',
              onPick: _pickMode,
            ),
          ),
        ),
      if (turn)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.directions_walk, size: 13, color: left > 0 ? const Color(0xFF6FE38A) : _k.muted),
            const SizedBox(width: 2),
            Text(s.t('move.squares', {'n': '$left'}), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ]),
        ),
      if (turn && widget.myTurn && widget.onEndTurn != null)
        TextButton.icon(
          key: const ValueKey('hotbar-endturn'),
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          onPressed: widget.onEndTurn,
          icon: const Icon(Icons.skip_next, size: 16),
          label: Text(s.t('bar.endTurn'), style: const TextStyle(fontSize: 12)),
        ),
    ]);
    final ammo = _ammoCounter(s);
    if (widget.onRest == null && ammo == null) return clock;
    return Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.onRest != null)
      Padding(
        padding: const EdgeInsets.only(top: 4, right: 2),
        child: Tooltip(
          message: s.t('bar.rest'),
          child: InkResponse(
            key: const ValueKey('hotbar-rest'),
            radius: 20,
            onTap: widget.onRest,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF2A1A10),
                border: Border.all(color: const Color(0xFFFFA040).withValues(alpha: 0.8)),
                boxShadow: [BoxShadow(color: const Color(0xFFFF8A30).withValues(alpha: 0.45), blurRadius: 8)],
              ),
              child: const Icon(Icons.local_fire_department, size: 20, color: Color(0xFFFFA040)),
            ),
          ),
        ),
      ),
      clock,
      ?ammo,
    ]);
  }

  /// Contador de munição (estilo FPS) da arma à distância empunhada:
  /// carregado/máximo e a reserva. Some sem arma à distância.
  Widget? _ammoCounter(AppStrings s) {
    final ch = c;
    if (ch == null) return null;
    for (final slot in const ['mainHand', 'offHand']) {
      final w = ch.item(ch.equipped[slot]);
      if (w == null || w['kind'] != 'weapon' || e.weaponBase(w['baseId'])?['ranged'] != true) continue;
      final family = e.ammoFamilyOf(w);
      if (family == null) continue;
      return Padding(
        padding: const EdgeInsets.only(left: 6, top: 8),
        child: AmmoCounter(
          family: family,
          hud: e.ammoHud(ch, w),
          tip: s.pick(w['name']),
          onTap: () async {
            await showAmmoCheck(context, engine: e, character: ch, weapon: w);
            if (mounted) widget.onChanged();
          },
        ),
      );
    }
    return null;
  }

  /// Efeitos em uso (ampulheta = esperando o mestre), escondido, cobertura.
  Widget? _effects(AppStrings s) {
    final ch = c;
    if (ch == null) return null;
    final chips = <Widget>[
      if (ch.tags.contains('hiding')) _chip(Icons.visibility_off, s.t('hide.hiding'), s.t('hide.tip'), () => ch.tags.remove('hiding')),
      if (ch.tags.contains('taking_cover')) _chip(Icons.shield_moon, s.t('cover.taking'), s.t('cover.tip'), () => ch.tags.remove('taking_cover')),
      for (final fx in ch.activeEffects)
        _chip(
          fx['pending'] == true ? Icons.hourglass_top : Icons.bolt,
          '${fx['name']}',
          [
            if (fx['pending'] == true) s.t('feat.pending'),
            ...describeEffects(Map<String, dynamic>.from((fx['effects'] as Map?) ?? const {}), pt: s.language.name == 'pt'),
          ].join('\n'),
          () => ch.activeEffects.remove(fx),
        ),
    ];
    if (chips.isEmpty) return null;
    return ConstrainedBox(constraints: const BoxConstraints(maxWidth: 260), child: Wrap(spacing: 4, runSpacing: 2, children: chips));
  }

  Widget _chip(IconData icon, String label, String tip, VoidCallback remove) => Tooltip(
        message: tip,
        child: InputChip(
          visualDensity: VisualDensity.compact,
          avatar: Icon(icon, size: 14),
          label: Text(label, style: const TextStyle(fontSize: 11)),
          onDeleted: () {
            remove();
            widget.onChanged();
            setState(() {});
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    // Celular: ocultar/mostrar a barra e cobrir a tela toda.
    final toggle = widget.collapsible
        ? Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton.filledTonal(
              key: const ValueKey('bar-toggle'),
              tooltip: s.t(_open ? 'bar.hide' : 'bar.show'),
              icon: Icon(_open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up),
              onPressed: () {
                if (_open) _setFull(false);
                setState(() => _open = !_open);
              },
            ),
            if (_open)
              IconButton.filledTonal(
                key: const ValueKey('bar-full'),
                tooltip: s.t(_full ? 'bar.fullExit' : 'bar.full'),
                icon: Icon(_full ? Icons.fullscreen_exit : Icons.fullscreen),
                onPressed: () => _setFull(!_full),
              ),
          ])
        : null;
    // Computador: botão direito com uma ação selecionada (sub-aba aberta ou
    // mira na mesa) desseleciona em vez de abrir o menu do atalho.
    return Listener(
      onPointerDown: (ev) {
        _swallowSecondary = false;
        if (ev.kind != PointerDeviceKind.mouse || (ev.buttons & kSecondaryMouseButton) == 0) return;
        if (_pending != null) {
          _swallowSecondary = true;
          setState(() => _pending = null);
        } else if (widget.onCancelSelection?.call() ?? false) {
          _swallowSecondary = true;
          setState(() {});
        }
      },
      // Tela cheia só quando quem mostra a barra já deu a altura toda (no
      // quadro em que ela pede, ainda vem sem limite).
      child: LayoutBuilder(builder: (context, box) {
        _fullLayout = _full && box.hasBoundedHeight;
        return Column(mainAxisSize: _fullLayout ? MainAxisSize.max : MainAxisSize.min, children: [
          ?toggle,
          if (_open) _fullLayout ? Expanded(child: _bar(context)) : _bar(context),
        ]);
      }),
    );
  }

  Widget _bar(BuildContext context) {
    final s = context.strings;
    final every = _capabilities().where(_shows).toList();
    // O modo de jogo decide o que aparece (exploração sem magias nem
    // consumíveis...); "Mostrar tudo" e os favoritos passam por cima.
    final modeAll = _state['modeAll'] == true;
    final filtered = _k.policy.filter(every, widget.mode, showAll: modeAll);
    // O que o mestre pôs na hotbar aparece em qualquer modo.
    final dmShow = _dmSet('dmShow');
    final all = [...filtered, for (final x in every) if (dmShow.contains(x.id) && !filtered.contains(x)) x];
    // Exploração: as magias (com os truques) que o modo esconde ganham uma
    // seção separada em vez de sumir (José, 30/12).
    final exploreSpells = widget.mode == TableMode.exploration && !modeAll
        ? [for (final x in every) if (x.kind == 'spell' && x.region == HotbarRegion.classTab && !all.contains(x)) x]
        : const <Capability>[];
    final hidden = modeAll ? 0 : every.length - all.length - exploreSpells.length;
    final anySpell = exploreSpells.isNotEmpty || all.any((x) => x.kind == 'spell');
    if (_nav == 'spells' && !anySpell) _nav = 'all';
    final shown = filterByResource(all, _filter);
    final byRegion = <HotbarRegion, List<Capability>>{};
    for (final x in shown) {
      byRegion.putIfAbsent(x.region, () => []).add(x);
    }
    final res = _resources();
    final List<Widget> sections;
    if (_nav == 'custom') {
      final custom = _custom;
      final pool = filterByResource(every, _filter);
      final list = [for (final id in custom) ?pool.where((x) => x.id == id).firstOrNull];
      sections = [
        list.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(s.t('cap.customEmpty'), style: _k.text(12, color: _k.muted)),
              )
            : _rows(list),
      ];
    } else if (_nav == 'spells') {
      final spells = [for (final x in shown) if (x.kind == 'spell') x, ...filterByResource(exploreSpells, _filter)];
      sections = [
        if (spells.isNotEmpty) _spellSection(s, spells) else Padding(
          padding: const EdgeInsets.all(16),
          child: Text(s.t('bar.noneHere'), style: _k.text(12, color: _k.muted)),
        ),
      ];
    } else {
      final exploreShown = filterByResource(exploreSpells, _filter);
      sections = [
        for (final r in HotbarRegion.values)
          if ((_nav == 'all' || _nav == r.name) && (byRegion[r]?.isNotEmpty ?? false)) _region(s, r, byRegion[r]!),
        if (_nav == 'all' && exploreShown.isNotEmpty) _spellSection(s, exploreShown),
      ];
      if (sections.isEmpty) {
        sections.add(Padding(
          padding: const EdgeInsets.all(16),
          child: Text(s.t('bar.noneHere'), style: _k.text(12, color: _k.muted)),
        ));
      }
    }

    final scrolled = _pending != null
        ? _subTab(s)
        : _fullLayout
            // Tela cheia: grupos um embaixo do outro, rolando na vertical.
            ? SingleChildScrollView(
                key: const ValueKey('bar-full-scroll'),
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(spacing: 8, runSpacing: 10, children: sections),
              )
            : RawScrollbar(
            controller: _scroll,
            thumbVisibility: _desktop,
            thumbColor: _k.scrollThumb ?? _k.muted.withValues(alpha: 0.6),
            radius: const Radius.circular(4),
            thickness: 6,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var k = 0; k < sections.length; k++) ...[
                  if (k > 0) Container(width: 2, height: 112, margin: const EdgeInsets.symmetric(horizontal: 6), color: _k.divider),
                  sections[k],
                ],
              ]),
            ),
          );
    final body = _k.screen?.call(scrolled) ?? scrolled;

    final screen = Container(
      constraints: const BoxConstraints(minWidth: 300),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
      decoration: _k.panelFor(creature: _creature),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: _k.ink, fontFamily: _k.font),
        child: IconTheme.merge(
          data: IconThemeData(color: _k.ink),
          child: Column(mainAxisSize: _fullLayout ? MainAxisSize.max : MainAxisSize.min, children: [
        _resourceBar(s, res),
        const SizedBox(height: 2),
        () {
          final w = widget.myTurn || _pending != null
              ? body
              : Stack(alignment: Alignment.center, children: [
                  IgnorePointer(child: Opacity(opacity: 0.35, child: body)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8)),
                    child: Text(s.t('turn.waitYourTurn'), style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                ]);
          return _fullLayout ? Expanded(child: w) : w;
        }(),
          ]),
        ),
      ),
    );
    final panel = _k.frame?.call(screen) ?? screen;

    final effects = _effects(s);
    if (_fullLayout) {
      // Tela cheia: retrato, efeitos e relógio em cima; ações no resto.
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            _portrait(),
            const SizedBox(width: 6),
            Expanded(child: effects ?? const SizedBox.shrink()),
            if (_history.isNotEmpty)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: s.t('undo.myAction'),
                onPressed: () {
                  _history.removeLast()();
                  setState(() {});
                },
                icon: const Icon(Icons.undo, size: 18),
              ),
            _clock(s),
          ]),
          const SizedBox(height: 4),
          Expanded(child: panel),
          _nav2(s, {for (final x in all) x.region}, spells: anySpell, hidden: hidden),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        _portrait(),
        const SizedBox(width: 6),
        Flexible(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ?effects,
            panel,
            _nav2(s, {for (final x in all) x.region}, spells: anySpell, hidden: hidden),
          ]),
        ),
        const SizedBox(width: 6),
        Column(mainAxisSize: MainAxisSize.min, children: [
          if (_history.isNotEmpty)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: s.t('undo.myAction'),
              onPressed: () {
                _history.removeLast()();
                setState(() {});
              },
              icon: const Icon(Icons.undo, size: 18),
            ),
          _clock(s),
        ]),
      ]),
    );
  }
}
