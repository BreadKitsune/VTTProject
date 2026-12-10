import 'dart:io';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../combat/ability_actions.dart';
import '../../combat/feature_effects.dart';
import '../../combat/movement_modes.dart';
import '../../core/dice.dart';
import '../../core/l10n.dart';
import '../../core/settings.dart';
import '../../games/translations.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../items/item_editor.dart' show costLabel, itemIcon;
import '../theme.dart';
import '../widgets/rule_term.dart';
import '../widgets/spell_details.dart';
import '../widgets/action_icon.dart';
import '../widgets/move_mode_menu.dart';
import '../widgets/turn_clock.dart';
import 'character_sheet.dart';

/// Hotbar inferior central (estilo BG3) do personagem selecionado: retrato,
/// testes (atributos, perícias, salvaguardas), ações básicas (Caminhar,
/// Esconder-se...), ataques com a mão principal e a secundária, magias e as
/// ações/magias que os itens equipados concedem. Fora da exploração, usar um
/// atalho gasta as ações do turno. No celular começa recolhida (seta).
class ActionBar extends StatefulWidget {
  const ActionBar({
    super.key,
    required this.engine,
    required this.character,
    required this.mode,
    required this.onRoll,
    required this.onChanged,
    required this.collapsible,
    required this.onAttack,
    this.onLog,
    this.onOpenSheet,
    this.combat,
    this.myTurn = true,
    this.onEndTurn,
    this.onCastSpell,
    this.isDm = false,
    this.onBeforeAction,
    this.currentEntry = false,
    this.canTakeCover,
    this.canChangeMove,
    this.onAbilityAction,
  });

  /// Ação de habilidade com mira (sopro, ataque especial), depois de gastar o
  /// custo. Devolve true quando a mesa abriu a mira; [refund] devolve o
  /// gasto se a mira for cancelada.
  final bool Function(GrantedAction action, VoidCallback refund)? onAbilityAction;

  /// Pode trocar para este modo de movimento agora? (ex.: não pousa sobre o
  /// abismo). Null = andar.
  final bool Function(String? mode)? canChangeMove;

  /// Pegar cobertura (PF2e/SF2e): há cobertura possível contra algum
  /// atirador? Se todos têm linha reta livre, a ação não pode ser usada.
  final bool Function()? canTakeCover;

  /// A vez atual na iniciativa é deste personagem (mesmo para o mestre).
  final bool currentEntry;

  /// O mestre usando a ficha: efeitos de habilidades valem na hora.
  final bool isDm;

  /// Mestre: antes de gastar algo (ponto para desfazer a ação).
  final VoidCallback? onBeforeAction;

  /// É a vez deste personagem (sempre verdadeiro na exploração).
  final bool myTurn;

  /// Encerra o turno (turnos/combate).
  final VoidCallback? onEndTurn;

  /// Magia lançada (depois de gastar espaço/ações): a mesa escolhe o alvo.
  /// Devolve true quando a mesa cuidou da magia (alvo/área); senão, só registra.
  final bool Function(Map<String, dynamic> spell, int? slotLevel, VoidCallback refund)? onCastSpell;

  /// Estado do combate da mesa (`order`, `current`, `round`) para o relógio.
  final Map<String, dynamic>? combat;

  final RulesEngine engine;
  final Character character;
  final TableMode mode;
  final RollRequest onRoll;
  final VoidCallback onChanged;
  final bool collapsible;

  /// Rola um ataque com arma (acerto + dano + efeitos).
  /// Ataque escolhido; [refund] devolve o gasto se o alvo for cancelado.
  final void Function(Attack attack, String label, VoidCallback refund, [VoidCallback? then]) onAttack;

  /// Registra no histórico da mesa (uso de ação, magia...).
  final void Function(Map<String, dynamic> entry)? onLog;

  /// Duplo clique no retrato: abre a ficha inteira.
  final VoidCallback? onOpenSheet;

  @override
  State<ActionBar> createState() => _ActionBarState();
}

class _ActionBarState extends State<ActionBar> {
  late bool _open = !widget.collapsible;

  /// Aba da hotbar: default, attacks, class, spells, custom.
  String _tab = 'default';

  /// Partes da ficha que podem ir para a aba Custom (chave → slot e nome).
  final _keyed = <String, (Widget, String)>{};

  static final _desktop = !(Platform.isAndroid || Platform.isIOS);

  /// Registra o slot com uma chave; no computador ele pode ser arrastado
  /// para a aba Custom.
  Widget _hk(String key, String label, Widget slot) {
    _keyed[key] = (slot, label);
    if (!_desktop) return slot;
    return Draggable<String>(
      data: key,
      feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.8, child: slot)),
      childWhenDragging: Opacity(opacity: 0.4, child: slot),
      child: slot,
    );
  }

  /// Atalhos antigos da aba Custom guardavam o nome traduzido da habilidade
  /// ("feat:Fúria"); passam para a chave por ID ("act:rage/rage").
  void _migrateFeatKeys(AppStrings s, List<GrantedAction> granted) {
    final hb = widget.character.hotbar;
    for (var i = 0; i < hb.length; i++) {
      if (!hb[i].startsWith('feat:')) continue;
      final name = hb[i].substring(5);
      final ga = granted
          .where((g) => s.pick(g.ability['name']) == name || originalText(g.ability['name']) == name)
          .firstOrNull;
      if (ga != null && !hb.contains(ga.key)) hb[i] = ga.key;
    }
  }

  void _addCustom(String key) {
    final hb = widget.character.hotbar;
    if (hb.contains(key)) return;
    setState(() => hb.add(key));
    widget.onChanged();
  }

  void _removeCustom(String key) {
    setState(() => widget.character.hotbar.remove(key));
    widget.onChanged();
  }

  /// Escolha das partes da ficha para a aba Custom (celular e computador).
  Future<void> _pickCustom(BuildContext context) async {
    final s = context.strings;
    final hb = widget.character.hotbar;
    final chosen = {...hb};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(s.t('bar.customPick')),
          content: SizedBox(
            width: 360,
            child: ListView(shrinkWrap: true, children: [
              for (final MapEntry(:key, :value) in _keyed.entries)
                CheckboxListTile(
                  dense: true,
                  value: chosen.contains(key),
                  title: Text(value.$2),
                  onChanged: (v) => set(() => v == true ? chosen.add(key) : chosen.remove(key)),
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
    setState(() {
      hb.removeWhere((k) => !chosen.contains(k));
      for (final k in _keyed.keys) {
        if (chosen.contains(k) && !hb.contains(k)) hb.add(k);
      }
    });
    widget.onChanged();
  }
  final _scroll = ScrollController();

  Timer? _cycle;

  /// Ponto de volta: ações, espaços/foco e usos do item como estão agora.
  /// O movimento que já foi andado não volta.
  VoidCallback _undoPoint([Map<String, dynamic>? item]) {
    widget.onBeforeAction?.call(); // mestre: ponto para desfazer a ação
    final c = widget.character;
    final actions = Map.of(c.actionsUsed), slots = Map.of(c.slotsUsed);
    final spent = item?['usesSpent'];
    final copy = spent is Map ? Map<String, dynamic>.from(spent) : spent;
    return () {
      final move = c.actionsUsed['moveLeft'];
      c.actionsUsed
        ..clear()
        ..addAll(actions);
      if (move != null) c.actionsUsed['moveLeft'] = move;
      c.slotsUsed
        ..clear()
        ..addAll(slots);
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

  @override
  void initState() {
    super.initState();
    _armCycle();
  }

  /// Na exploração, as ações gastas voltam a cada 6 s (no compasso do
  /// relógio e das patrulhas: múltiplos de 6 s do relógio do sistema).
  void _armCycle() {
    _cycle?.cancel();
    final wait = 6000 - DateTime.now().millisecondsSinceEpoch % 6000;
    _cycle = Timer(Duration(milliseconds: wait), () {
      if (!mounted) return;
      final used = widget.character.actionsUsed;
      if (widget.mode == TableMode.exploration && !TurnClock.paused && used.keys.any((k) => k != 'moveLeft' && (used[k] ?? 0) > 0)) {
        used.removeWhere((k, _) => k != 'moveLeft');
        _history.clear();
        widget.onChanged();
      }
      _armCycle();
    });
  }

  @override
  void dispose() {
    _cycle?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ActionBar old) {
    super.didUpdateWidget(old);
    if (old.collapsible != widget.collapsible) _open = !widget.collapsible;
    // Novo turno: o que foi feito antes não se desfaz mais por aqui.
    final key = '${widget.combat?['round']}/${widget.combat?['current']}';
    if (key != _turnKey) {
      final first = _turnKey == null;
      _turnKey = key;
      _history.clear();
      // Começou a minha vez: a ficha deste lado também zera as ações (assim
      // uma cópia atrasada não deixa o jogador sem ações no turno novo).
      if (!first && widget.currentEntry && widget.mode != TableMode.exploration) {
        final c = widget.character;
        c.actionsUsed
          ..clear()
          ..['moveLeft'] = widget.engine.runeModel ? 0 : _modeSquares;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onChanged();
        });
      }
    }
  }

  String? _turnKey;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final toggle = widget.collapsible
        ? IconButton.filledTonal(
            tooltip: s.t(_open ? 'bar.hide' : 'bar.show'),
            icon: Icon(_open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up),
            onPressed: () => setState(() => _open = !_open),
          )
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?toggle,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, anim) => SizeTransition(
            sizeFactor: anim,
            alignment: Alignment.bottomCenter,
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: _open ? _bar(context) : const SizedBox(key: ValueKey('closed'), height: 0),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Custos

  /// Custo de uma magia pelo tempo de conjuração.
  Object _spellCost(Map<String, dynamic> sp) {
    final t = '${sp['castingTime'] ?? ''}'.toLowerCase();
    if (widget.engine.runeModel) {
      if (t.contains('reaction')) return 'reaction';
      if (t.contains('free')) return 'free';
      if (t.contains('three')) return 3;
      if (t.contains('two') || t.contains('to ')) return 2;
      return 1;
    }
    if (t.contains('bonus')) return 'bonus';
    if (t.contains('reaction')) return 'reaction';
    return 'action';
  }

  /// Gasta o custo no turno (fora da exploração). Falso se não há ações.
  /// Ações feitas neste turno/ciclo, da mais antiga à mais nova, para o
  /// botão de desfazer do jogador.
  final List<VoidCallback> _history = [];

  bool _spend(Object? cost, {VoidCallback? undo}) {
    if (undo != null) _lastPoint = undo;
    final ok = _spendRaw(cost);
    if (ok) _history.add(_lastPoint ?? () {});
    _lastPoint = null;
    return ok;
  }

  VoidCallback? _lastPoint;

  /// Caminhar pelo contador de movimento (mesma ação da hotbar).
  void _strideFromCounter(BuildContext context) {
    final a = widget.engine.basicActions.where((a) => a['id'] == 'stride').firstOrNull;
    if (a == null || !_spend(a['cost'])) return;
    final c = widget.character;
    c.actionsUsed['moveLeft'] = (c.actionsUsed['moveLeft'] ?? 0) + _modeSquares;
    c.actionsUsed.remove('disengaged');
    final s = context.strings;
    _logUse(s.pick(a['name']), a['cost'], s.t('move.squares', {'n': '${c.actionsUsed['moveLeft']}'}));
    widget.onChanged();
  }

  bool _spendRaw(Object? cost) {
    _lastPoint ??= _undoPoint();
    // Reações e ações livres com gatilho podem ser usadas fora do turno.
    if (!widget.myTurn && cost != 'reaction' && cost != 'free') {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t('turn.notYours'))));
      return false;
    }
    if (cost == null || cost == 'free') return true;
    final c = widget.character;
    final defs = ((widget.engine.system.combat['actions'] as List?) ?? const []).whereType<Map>();
    final id = cost is num ? 'action' : '$cost';
    final n = cost is num ? cost.toInt() : 1;
    final def = defs.where((d) => d['id'] == id && d['perTurn'] != null).firstOrNull;
    if (def == null) return true;
    final used = c.actionsUsed[id] ?? 0;
    if (used + n > (def['perTurn'] as num)) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(context.strings.t('bar.noActions'))));
      return false;
    }
    c.actionsUsed[id] = used + n;
    return true;
  }

  void _logUse(String name, Object? cost, String detail) {
    final s = context.strings;
    widget.onLog?.call({
      'label': '${widget.character.name} · $name',
      'expr': costLabel(s, widget.engine, cost),
      'total': '⚡',
      'detail': detail,
    });
  }

  StatLine? _rollFor(Map? roll) {
    if (roll == null) return null;
    final e = widget.engine, c = widget.character;
    final id = roll['skill'] ?? roll['save'];
    final skill = e.system.skills.where((x) => x['id'] == id).firstOrNull;
    if (skill != null) return e.skill(c, skill);
    final sv = [...e.saves, ...e.otherChecks].where((x) => x['id'] == id).firstOrNull;
    return sv == null ? null : e.save(c, sv);
  }

  // ---------------------------------------------------------------- Barra

  Widget _bar(BuildContext context) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;

    // Testes: atributos, iniciativa e salvaguardas num menu.
    _keyed.clear();
    final checks = _hk('checks', s.t('bar.checks'), _Slot(
      spec: const ActionIconSpec('actions/fazer_um_teste_de_pericia'),
      kind: ActionKind.basic,
      label: s.t('bar.checks'),
      tooltip: s.t('bar.checksHint'),
      onTap: () => _showChecks(context),
    ));

    // Ações básicas do sistema.
    final hidingNow = c.tags.contains('hiding');
    final basics = [
      for (final a in e.basicActions)
        if (a['id'] == 'hide' && hidingNow)
          // Escondido: Esconder-se vira Revelar-se (sem custo).
          _Slot(
            spec: const ActionIconSpec('actions/perceber_ou_observar', aux: 'actions/ocultar_se_ou_esconder_se'),
            kind: ActionKind.basic,
            label: s.t('hide.reveal'),
            tooltip: s.t('hide.revealTip'),
            onTap: () {
              c.tags.remove('hiding');
              _logUse(s.t('hide.reveal'), null, s.t('hide.revealTip'));
              widget.onChanged();
            },
          )
        else if (a['needsShield'] != true || e.hasShield(c))
          _hk('basic:${a['id']}', s.pick(a['name']), _Slot(
            spec: iconFor(Map<String, dynamic>.from(a), kind: ActionKind.basic),
            kind: ActionKind.basic,
            label: s.pick(a['name']),
            tooltip: '${s.pick(a['name'])} · ${costLabel(s, e, a['cost'])}\n${s.pick(a['description'])}',
            cost: a['cost'],
            runeModel: e.runeModel,
            onTap: () {
              if (a['id'] == 'take_cover' && !(widget.canTakeCover?.call() ?? true)) {
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(s.t('cover.none')), duration: const Duration(seconds: 3)));
                return;
              }
              if (!_spend(a['cost'])) return;
              // Esconder-se: fica "escondendo" até ser visto ou sair.
              if (a['id'] == 'hide') c.tags.add('hiding');
              // Pegar cobertura: vale até se mover ou atacar.
              if (a['id'] == 'take_cover') c.tags.add('taking_cover');
              // Caminhar (andar é uma ação): dá o deslocamento para usar no turno.
              if (e.runeModel && a['id'] == 'stride') {
                c.actionsUsed['moveLeft'] = (c.actionsUsed['moveLeft'] ?? 0) + _modeSquares;
                c.actionsUsed.remove('disengaged');
              }
              // Desengajar (5e) / Passo (1 casa, PF2e/SF2e): sair do alcance
              // de um inimigo não provoca ataque de oportunidade.
              if (a['id'] == 'disengage') c.actionsUsed['disengaged'] = 1;
              if (e.runeModel && a['id'] == 'step') {
                c.actionsUsed['moveLeft'] = 1;
                c.actionsUsed['disengaged'] = 1;
              }
              final line = _rollFor(a['roll'] as Map?);
              if (line != null) {
                widget.onRoll(s.pick(a['name']), line);
              } else {
                _logUse(s.pick(a['name']), a['cost'], s.pick(a['description']));
              }
              widget.onChanged();
            },
          )),
    ];

    // Movimentação (andar, voar, nadar, escalar, cavar): um botão só, que
    // troca o modo como ação livre.
    final moveSlots = [
      if (_moveSquares.length > 1) _hk('move', s.t('move.modes'), _moveSlot(context)),
    ];

    // Ataques: mão principal e secundária (sem arma, ataque desarmado).
    Map<String, dynamic>? weaponIn(String slot) {
      final i = c.item(c.equipped[slot]);
      return i != null && i['kind'] == 'weapon' && e.weaponBase(i['baseId']) != null ? i : null;
    }

    // Ataques naturais da ancestralidade substituem o punho.
    final naturals = e.unarmedAttacks(c) ?? [?e.weaponBases.where((w) => w['category'] == 'unarmed').firstOrNull];
    final unarmed = naturals.firstOrNull;
    final main = weaponIn('mainHand') ??
        (unarmed == null ? null : {'kind': 'weapon', 'baseId': unarmed['id'], 'name': s.pick(unarmed['name'])});
    final off = weaponIn('offHand');
    final attackCost = e.runeModel ? 1 : 'action';
    final offMelee = off != null && off['id'] != main?['id'] && e.weaponBase(off['baseId'])?['ranged'] != true;
    final attacks = [
      if (main != null)
        _hk('attack:main', '${main['name']}', _attackSlot(context, main, s.t('bar.mainHand'), attackCost,
            // 5e: com arma corpo a corpo na outra mão, o 2º ataque vem junto
            // (gasta a ação bônus, se houver).
            offHandFollow: !e.runeModel && offMelee ? off : null)),
      // Arma na mão secundária sempre aparece (ex.: espada + arco). Na 5e,
      // a corpo a corpo usa a ação bônus; a distância, uma ação.
      if (off != null && off['id'] != main?['id'])
        _hk('attack:off', '${off['name']}', _attackSlot(context, off, s.t('bar.offHand'), e.runeModel ? 1 : (offMelee ? 'bonus' : 'action'), offHand: offMelee)),
    ];


    // Concedidas pelos itens equipados.
    final granted = [
      for (final (item, g) in e.itemGrants(c))
        if (g['kind'] == 'spell')
          if (e.spellById(g['spellId']) case final sp?)
            _hk('grant:${item['id']}:${g['spellId']}', s.pick(sp['name']), _spellSlot(context, sp, fromItem: item, grant: g))
          else
            const SizedBox.shrink()
        else
          _hk('grant:${item['id']}:${g['name']}', '${g['name']}', _Slot(
            spec: iconFor(Map<String, dynamic>.from(g), kind: ActionKind.item),
            kind: ActionKind.item,
            label: '${g['name']}',
            badge: itemIcon(item),
            tooltip: '${g['name']} · ${costLabel(s, e, g['cost'])}\n${g['description'] ?? ''}\n(${item['name']})'
                '${g['uses'] != null ? '\n${s.t('bar.usesLeft', {'n': '${_usesLeft(item, g)}'})}' : ''}',
            cost: g['cost'],
            runeModel: e.runeModel,
            dim: g['uses'] != null && _usesLeft(item, g) <= 0,
            onTap: () {
              if (g['uses'] != null && _usesLeft(item, g) <= 0) return;
              if (!_spend(g['cost'])) return;
              _consumeUse(item, g);
              _logUse('${g['name']}', g['cost'], '${g['description'] ?? ''} (${item['name']})');
              widget.onChanged();
            },
          )),
    ];

    // Desarmado sempre aparece nos ataques (mesmo com arma na mão).
    final unarmedSlots = [
      for (final (i, u) in naturals.indexed)
        if (main?['baseId'] != u['id'])
          _hk(i == 0 ? 'attack:unarmed' : 'attack:unarmed:${u['id']}', s.pick(u['name']),
              _attackSlot(context, {'kind': 'weapon', 'baseId': u['id'], 'name': s.pick(u['name'])}, s.t('bar.unarmed'), attackCost)),
    ];

    // Ações concedidas pelas habilidades da ficha (classe, talentos,
    // ancestralidade). Habilidade sem ação fica só na ficha, para consulta.
    // As com mira (sopro, ataque especial) vão para Ataques.
    final abilityActions = e.actionsOf(c);
    _migrateFeatKeys(s, abilityActions);
    final classFeats = <Widget>[];
    final aggressiveFeats = <Widget>[];
    for (final ga in abilityActions) {
      final slot = _hk(ga.key, s.pick(ga.name), _abilitySlot(context, ga));
      (ga.targeted ? aggressiveFeats : classFeats).add(slot);
    }

    // Magias por círculo (truques, 1º, 2º...) e magias de foco à parte.
    final byLevel = <int, List<Widget>>{};
    for (final k in c.spells) {
      final sp = k['custom'] == true ? k : e.spellById(k['id']);
      if (sp == null) continue;
      final key = sp['focus'] == true ? 99 : ((sp['level'] as num?) ?? 0).toInt();
      byLevel.putIfAbsent(key, () => []).add(_hk('spell:${sp['id']}', s.pick(sp['name']),
          _spellSlot(context, Map<String, dynamic>.from(sp), prepared: k['prepared'] == true)));
    }
    // Magias inatas da ancestralidade (usos próprios, sem espaço de magia).
    for (final sp in e.innateSpellsOf(c)) {
      byLevel.putIfAbsent(98, () => []).add(_hk('innate:${sp['id']}', s.pick(sp['name']), _spellSlot(context, sp)));
    }
    final slots = e.spellSlots(c);
    final pact = e.pactSlots(c);
    String levelTitle(int l) {
      if (l == 99) {
        final label = e.focusCfg(c.classId)?['label'];
        final max = ((e.spellCfg['focus'] as Map?)?['max'] as num?)?.toInt() ?? 1;
        final left = max - (c.slotsUsed['focus'] ?? 0);
        return '${label == null ? s.t('spell.focus') : s.pick(label)} · $left/$max';
      }
      if (l == 0) return s.t('spell.cantrips');
      if (l == 98) return s.t('anc.innateSpells');
      final total = l <= slots.length ? slots[l - 1] : 0;
      final left = total - (c.slotsUsed['$l'] ?? 0);
      final name = s.t(e.spellCfg['model'] == 'ranks' ? 'spell.rankN' : 'spell.levelN', {'n': '$l'});
      if (total == 0 && pact != null && pact.$2 >= l) return '$name · ${pact.$1 - (c.slotsUsed['pact'] ?? 0)}/${pact.$1}';
      return '$name · $left/$total';
    }

    Widget titled(String title, List<Widget> children) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 2),
              child: Text(title, style: const TextStyle(fontSize: 11, color: Color(0xFFB9A6FF), fontWeight: FontWeight.w700)),
            ),
            _TwoRows(children: children),
          ],
        );


    final groups = <Widget>[
      if (_tab == 'default') ...[
        _TwoRows(children: [checks, ...attacks]),
        _TwoRows(children: basics),
        if (moveSlots.isNotEmpty) titled(s.t('move.modes'), moveSlots),
        if (byLevel[0] != null) titled(s.t('spell.cantrips'), byLevel[0]!),
        if (granted.isNotEmpty) _TwoRows(children: granted),
      ],
      if (_tab == 'attacks') ...[
        _TwoRows(children: [...attacks, ...unarmedSlots]),
        if (aggressiveFeats.isNotEmpty) titled(s.t('bar.aggressive'), aggressiveFeats),
      ],
      if (_tab == 'class') ...[
        if (classFeats.isNotEmpty) titled(s.t('bar.classActions'), classFeats),
        if (granted.isNotEmpty) titled(s.t('bar.itemActions'), granted),
        if (classFeats.isEmpty && granted.isEmpty) _empty(s.t('bar.noneHere')),
      ],
      if (_tab == 'spells') ...[
        for (final l in byLevel.keys.toList()..sort()) titled(levelTitle(l), byLevel[l]!),
        if (byLevel.isEmpty) _empty(s.t('spell.none')),
      ],
      if (_tab == 'custom')
        DragTarget<String>(
          onAcceptWithDetails: (d) => _addCustom(d.data),
          builder: (context, cand, _) => Container(
            decoration: cand.isEmpty
                ? null
                : BoxDecoration(border: Border.all(color: HubColors.gold), borderRadius: BorderRadius.circular(8)),
            child: _TwoRows(children: [
              for (final k in c.hotbar)
                if (_keyed[k] case (final slot, _))
                  GestureDetector(
                    onSecondaryTap: () => _removeCustom(k),
                    onLongPress: _desktop ? null : () => _removeCustom(k),
                    child: slot,
                  ),
              Tooltip(
                message: s.t(_desktop ? 'bar.customHint' : 'bar.customHintMobile'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _pickCustom(context),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: HubColors.gold.withValues(alpha: 0.5)),
                    ),
                    child: const Icon(Icons.add, color: HubColors.gold),
                  ),
                ),
              ),
            ]),
          ),
        ),
    ];

    final tabs = Row(mainAxisSize: MainAxisSize.min, children: [
      for (final t in const ['default', 'attacks', 'class', 'spells', 'custom'])
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: DragTarget<String>(
            // Soltar um slot na aba Custom também o adiciona.
            onWillAcceptWithDetails: (_) => t == 'custom',
            onAcceptWithDetails: (d) => _addCustom(d.data),
            builder: (context, _, _) => InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            onTap: () => setState(() => _tab = t),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: _tab == t ? HubColors.panelLight : HubColors.panel.withValues(alpha: 0.9),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                border: Border.all(color: HubColors.gold.withValues(alpha: _tab == t ? 0.9 : 0.4), width: 1.2),
              ),
              child: Text(s.t('bar.tab.$t'),
                  style: TextStyle(fontSize: 12, fontWeight: _tab == t ? FontWeight.w800 : null, color: _tab == t ? HubColors.gold : null)),
            ),
          ),
          ),
        ),
    ]);

    final panel = Container(
      constraints: const BoxConstraints(minWidth: 280),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [HubColors.panelLight.withValues(alpha: 0.95), HubColors.panel.withValues(alpha: 0.98)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.5), width: 1.4),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 18)],
      ),
      // Barra de rolagem embaixo: com muitas magias (1º ao 9º círculo) a
      // hotbar passa da largura da tela.
      child: widget.myTurn
          ? _scrolling(groups)
          : Stack(alignment: Alignment.center, children: [
              IgnorePointer(child: Opacity(opacity: 0.35, child: _scrolling(groups))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8)),
                child: Text(s.t('turn.waitYourTurn'), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
    );
    return Padding(
      key: const ValueKey('open'),
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GestureDetector(
            onDoubleTap: widget.onOpenSheet,
            child: _Portrait(engine: e, character: c),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
              tabs,
              panel,
            ]),
          ),
          const SizedBox(width: 6),
          Column(mainAxisSize: MainAxisSize.min, children: [
            if (c.activeEffects.isNotEmpty || c.tags.contains('hiding') || c.tags.contains('taking_cover')) _effectsChips(context),
            Row(mainAxisSize: MainAxisSize.min, children: [
              _resources(context),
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
            ]),
            const SizedBox(height: 4),
            GestureDetector(
              onLongPress: () => _showMovementRules(context),
              // PF2e/SF2e: clicar no contador de movimento faz Caminhar.
              onTap: e.runeModel && widget.mode != TableMode.exploration ? () => _strideFromCounter(context) : null,
              child: widget.mode == TableMode.exploration
                  ? TurnClock(mode: widget.mode, combat: widget.combat, characterName: c.name)
                  : _MovementCounter(engine: e, character: c, grantByAction: e.runeModel),
            ),
            if (widget.mode != TableMode.exploration && widget.myTurn && widget.onEndTurn != null)
              TextButton.icon(
                onPressed: widget.onEndTurn,
                icon: const Icon(Icons.skip_next, size: 18),
                label: Text(s.t('bar.endTurn')),
              ),
          ]),
        ],
      ),
    );
  }


  Widget _scrolling(List<Widget> groups) => Scrollbar(
    controller: _scroll,
    thumbVisibility: true,
    child: SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var k = 0; k < groups.length; k++) ...[if (k > 0) const _Divider(), groups[k]],
        ],
      ),
    ),
  );

  int get _speedSquares {
    final speed = widget.engine.derived(widget.character)['speed'] ?? 0;
    final grid = (widget.engine.system.mapOf('movement')['gridSquare'] as num?) ?? 1.5;
    return (speed / grid).floor();
  }

  /// Ações do turno sempre à vista: ação (verde), ação bônus (amarela) e
  /// reação (laranja). Apagadas quando gastas.
  Widget _resources(BuildContext context) {
    final defs = ((widget.engine.system.combat['actions'] as List?) ?? const [])
        .whereType<Map>()
        .where((a) => a['perTurn'] != null && a['id'] != 'map')
        .toList();
    final c = widget.character;
    return Tooltip(
      message: defs.map((d) => '${context.strings.pick(d['name'])}: ${(d['perTurn'] as num).toInt() - (c.actionsUsed['${d['id']}'] ?? 0)}').join('\n'),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final d in defs)
          for (var i = 0; i < (d['perTurn'] as num).toInt(); i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: TurnResourceIcon(
                kind: d['id'] == 'reaction' ? 'reaction' : (d['id'] == 'bonus' ? 'bonus' : 'action'),
                available: i >= (c.actionsUsed['${d['id']}'] ?? 0),
                size: 20,
              ),
            ),
      ]),
    );
  }

  /// Segurar o relógio/contador: a página de regras de movimento do sistema.
  Future<void> _showMovementRules(BuildContext context) async {
    final s = context.strings;
    final refs = widget.engine.system.listOf('rulesReference');
    final entry = refs.where((r) => r['id'] == 'movement').firstOrNull ??
        refs.where((r) => r['id'] == 'basic').firstOrNull ??
        refs.where((r) => r['id'] == 'combat').firstOrNull;
    if (entry == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.pick(entry['name'])),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final it in ((entry['entries'] as List?) ?? const []).whereType<Map>()) ...[
                Text(s.pick(it['name']), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(s.pick(it['text']))),
              ],
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
      ),
    );
  }

  /// Usa a ação de uma habilidade. Com mira (sopro, ataque): gasta o custo
  /// e a mesa abre a mira; cancelar devolve o gasto. Sem mira: aplica o
  /// efeito (cura, ações extras, benefício até o próximo teste/turno). Tocar
  /// de novo numa ação com efeito ativo encerra o efeito.
  void _useAbility(BuildContext context, GrantedAction ga) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final a = ga.action;
    final name = s.pick(ga.name);
    final active = c.activeEffects.where((x) => x['abilityId'] == ga.key).firstOrNull;
    if (active != null) {
      c.activeEffects.remove(active);
      if (active['condition'] is String) e.setConditionValue(c, active['condition'] as String, 0);
      _logUse(name, null, s.t('feat.ended'));
      widget.onChanged();
      return;
    }
    if (ga.targeted) {
      final refund = _undoPoint();
      if (!_spend(ga.cost, undo: refund)) return;
      if (widget.onAbilityAction?.call(ga, refund) == true) {
        widget.onChanged();
        return;
      }
      _logUse(name, ga.cost, _abilityText(s, ga));
      widget.onChanged();
      return;
    }
    // Frequência (1/rodada, 1/dia...) e mãos livres exigidas.
    if (e.frequencyLeft(c, a, ga.key) <= 0) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('anc.usedUp'))));
      return;
    }
    final freeHands = 2 - [c.equipped['mainHand'], c.equipped['offHand']].where((x) => x != null).toSet().length;
    final needHands = (a['requiresFreeHands'] as num?)?.toInt() ?? 0;
    if (freeHands < needHands) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('anc.needHands', {'n': '$needHands'}))));
      return;
    }
    if (!_spend(ga.cost)) return;
    e.useFrequency(c, a, ga.key);
    final detail = <String>[];
    _ancestryActionDetails(s, ga, freeHands, detail);
    final heal = a['selfHeal'];
    if (heal is String) {
      final r = DiceRoller().roll(heal.replaceAll('{level}', '${c.level}'));
      final before = c.hp;
      e.heal(c, r.total);
      detail.add(s.t('feat.healed', {'n': '${c.hp - before}', 'roll': r.breakdown}));
    }
    final gain = a['gainActions'];
    if (gain is Map) {
      for (final MapEntry(:key, :value) in gain.entries) {
        final used = c.actionsUsed['$key'] ?? 0;
        c.actionsUsed['$key'] = used - (value as num).toInt();
      }
      detail.add(s.t('feat.gainedActions'));
    }
    final effects = a['effects'];
    if (effects is Map) {
      c.activeEffects.add({
        'id': '${DateTime.now().microsecondsSinceEpoch}',
        'name': name,
        'abilityId': ga.key,
        'effects': Map<String, dynamic>.from(effects),
        'until': ?a['until'],
        'pending': !widget.isDm,
      });
      detail.addAll(describeEffects(Map<String, dynamic>.from(effects), pt: s.language.name == 'pt'));
      if (a['until'] != null) detail.add(s.t('feat.until.${a['until']}'));
      if (!widget.isDm) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('feat.askedDm'))));
      }
    }
    final line = _rollFor(a['roll'] as Map?);
    if (line != null) {
      widget.onRoll(name, line);
    } else {
      _logUse(name, ga.cost, detail.isEmpty ? _abilityText(s, ga) : detail.join(' · '));
    }
    widget.onChanged();
  }

  /// Partes das ações vindas dos dados de ancestralidade: movimento
  /// (modo, deslocamento fixo, passadas, bônus), teste simples, condição em
  /// si mesmo, valores informativos (CD, dano, bônus por grau) e notas.
  void _ancestryActionDetails(AppStrings s, GrantedAction ga, int freeHands, List<String> detail) {
    final e = widget.engine;
    final c = widget.character;
    final a = ga.action;
    final grid = (e.system.mapOf('movement')['gridSquare'] as num?) ?? 1.5;
    final move = a['move'];
    if (move is Map) {
      final mode = move['mode'] as String?;
      if (mode != null) setCharacterMoveMode(c, mode == 'land' ? null : mode);
      final own = _moveSquares[characterMoveMode(c) ?? 'walk'];
      var squares = own ?? _speedSquares;
      if (move['speed'] is num) {
        final fixed = ((move['speed'] as num) / grid).floor();
        squares = move['useOwnSpeed'] == true && own != null && mode != null && own > fixed ? own : fixed;
      }
      final bonus = (freeHands >= 2 ? move['bonusTwoHands'] : null) ?? move['bonus'];
      if (bonus is num) squares += (bonus / grid).floor();
      final total = squares * ((move['strides'] as num?) ?? 1).toInt();
      c.actionsUsed['moveLeft'] = (c.actionsUsed['moveLeft'] ?? 0) + total;
      c.actionsUsed.remove('disengaged');
      detail.add(s.t('move.squares', {'n': '${c.actionsUsed['moveLeft']}'}));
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
      e.addCondition(c, cond);
      c.activeEffects.add({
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
      if (sk != null) detail.add('${s.t('anc.dc')} ${10 + e.skill(c, sk).total}${info['save'] != null ? ' (${info['save']})' : ''}');
      if (info['damage'] is String) {
        final dmg = (info['damage'] as String)
            .replaceAll('{level}', '${c.level}')
            .replaceAll('{str}', '${e.modifier(c, 'str')}');
        detail.add('$dmg ${info['damageType'] ?? ''}'.trim());
      }
      final byRank = info['byRank'];
      if (byRank is Map) {
        final v = e.valueByRank(c, byRank);
        if (v != null) detail.add('${s.pick(byRank['label'])} +$v');
      }
    }
    if (a['explorationOnly'] == true) detail.add(s.t('anc.explorationOnly'));
    if (a['duration'] != null) detail.add(s.pick(a['duration']));
    if (a['note'] != null) detail.add(s.pick(a['note']));
  }

  /// Texto da habilidade que concede a ação (descrição, texto ou resumo).
  String _abilityText(AppStrings s, GrantedAction ga) =>
      s.pick(ga.ability['description'] ?? ga.ability['text'] ?? ga.ability['summary']);

  /// Atalho da hotbar para uma ação de habilidade.
  Widget _abilitySlot(BuildContext context, GrantedAction ga) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final name = s.pick(ga.name);
    final kind = ga.targeted ? ActionKind.attack : ActionKind.classAction;
    return _Slot(
      spec: iconFor(Map<String, dynamic>.from(ga.ability), kind: kind),
      kind: kind,
      label: name,
      cost: ga.cost,
      runeModel: e.runeModel,
      hot: c.activeEffects.any((x) => x['abilityId'] == ga.key),
      dim: e.frequencyLeft(c, ga.action, ga.key) <= 0,
      tooltip: '$name · ${costLabel(s, e, ga.cost)}\n${_abilityText(s, ga)}',
      onTap: () => _useAbility(context, ga),
    );
  }

  /// Efeitos de habilidades em uso (ampulheta = esperando o mestre).
  Widget _effectsChips(BuildContext context) {
    final c = widget.character;
    final s = context.strings;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 180),
      child: Wrap(spacing: 4, runSpacing: 2, children: [
        if (c.tags.contains('hiding'))
          Tooltip(
            message: s.t('hide.tip'),
            child: InputChip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.visibility_off, size: 14),
              label: Text(s.t('hide.hiding'), style: const TextStyle(fontSize: 11)),
              onDeleted: () {
                c.tags.remove('hiding');
                widget.onChanged();
              },
            ),
          ),
        if (c.tags.contains('taking_cover'))
          Tooltip(
            message: s.t('cover.tip'),
            child: InputChip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.shield_moon, size: 14),
              label: Text(s.t('cover.taking'), style: const TextStyle(fontSize: 11)),
              onDeleted: () {
                c.tags.remove('taking_cover');
                widget.onChanged();
              },
            ),
          ),
        for (final fx in c.activeEffects)
          Tooltip(
            message: [
              if (fx['pending'] == true) s.t('feat.pending'),
              ...describeEffects(Map<String, dynamic>.from((fx['effects'] as Map?) ?? const {}), pt: s.language.name == 'pt'),
            ].join('\n'),
            child: InputChip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(fx['pending'] == true ? Icons.hourglass_top : Icons.bolt, size: 14),
              label: Text('${fx['name']}', style: const TextStyle(fontSize: 11)),
              onDeleted: () {
                c.activeEffects.remove(fx);
                widget.onChanged();
              },
            ),
          ),
      ]),
    );
  }

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text(text, style: const TextStyle(color: HubColors.textMuted, fontSize: 12)),
      );

  int _usesLeft(Map<String, dynamic> item, Map<String, dynamic> g) =>
      ((g['uses'] as num?) ?? 0).toInt() - ((item['usesSpent'] as Map?)?['${g['name'] ?? g['spellId']}'] as num? ?? 0).toInt();

  void _consumeUse(Map<String, dynamic> item, Map<String, dynamic> g) {
    if (g['uses'] == null) return;
    final spent = Map<String, dynamic>.from((item['usesSpent'] as Map?) ?? const {});
    final k = '${g['name'] ?? g['spellId']}';
    spent[k] = ((spent[k] as num?) ?? 0) + 1;
    item['usesSpent'] = spent;
  }

  /// Deslocamento de cada modo da ficha em casas (sempre com 'walk').
  Map<String, int> get _moveSquares =>
      {'walk': _speedSquares, ...characterMoveSquares(widget.engine, widget.character, _speedSquares)};

  /// Deslocamento do modo atual em casas.
  int get _modeSquares => _moveSquares[characterMoveMode(widget.character) ?? 'walk'] ?? _speedSquares;

  /// Botão "Movimentação": escolhe o modo (ação livre). Cada modo tem o
  /// próprio limite por turno (ver movement_modes.dart).
  Widget _moveSlot(BuildContext context) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final squares = _moveSquares;
    final now = characterMoveMode(c) ?? 'walk';
    final turn = widget.mode != TableMode.exploration;
    return Builder(builder: (context) {
      return _Slot(
        spec: ActionIconSpec(moveModeIcons[now]!),
        kind: ActionKind.basic,
        label: s.t('move.modes'),
        value: s.t('move.mode.$now'),
        cost: 'free',
        runeModel: e.runeModel,
        tooltip: '${s.t('move.modes')} · ${s.t('move.mode.$now')}\n${s.t('move.modeTip')}',
        onTap: () async {
          final target = await pickMoveMode(context, squares: squares, current: now, left: turn
              ? {
                  for (final m in squares.keys)
                    m: moveLeftIn(c.actionsUsed, mode: m, current: now, full: squares[m]!, paizo: e.runeModel),
                }
              : null);
          if (target == null || target == now || !context.mounted) return;
          final messenger = ScaffoldMessenger.maybeOf(context);
          if (!(widget.canChangeMove?.call(target == 'walk' ? null : target) ?? true)) {
            messenger?.showSnackBar(SnackBar(content: Text(s.t('move.cantLand'))));
            return;
          }
          if (turn) {
            if (!widget.myTurn) {
              messenger?.showSnackBar(SnackBar(content: Text(s.t('turn.notYours'))));
              return;
            }
            widget.onBeforeAction?.call();
            switchMovePool(c.actionsUsed, from: now, to: target, toFull: squares[target]!, paizo: e.runeModel);
          }
          setCharacterMoveMode(c, target);
          _logUse(s.t('move.mode.$target'), 'free', s.t('move.modeTip'));
          widget.onChanged();
        },
      );
    });
  }

  /// Atalho de ataque com arma. [offHandFollow]: 5e, arma da mão secundária
  /// que ataca logo depois (com a ação bônus). [offHand]: este é o ataque da
  /// mão secundária da 5e (sem atributo positivo no dano).
  Widget _attackSlot(BuildContext context, Map<String, dynamic> w, String hand, Object cost,
      {Map<String, dynamic>? offHandFollow, bool offHand = false}) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final first = e.attack(c, w, offHand: offHand);
    final name = '${w['name']}';
    final twoHanded = e.twoHandDamage(c, w) != null;
    return Builder(builder: (context) {
      return _Slot(
        spec: iconFor({...w, ...first.base, 'name': w['name']}, kind: ActionKind.attack, ranged: first.base['ranged'] == true),
        kind: ActionKind.attack,
        label: name,
        value: signed(first.line.total),
        hot: first.line.affectedByCondition,
        tooltip: [
          '$hand: $name${twoHanded ? ' (${s.t('hands.twoHanded')})' : ''}',
          '${signed(first.line.total)} · ${first.damage}',
          if (offHandFollow != null) s.t('bar.offHandFollow', {'name': '${offHandFollow['name']}'}),
        ].join('\n'),
        cost: cost,
        runeModel: e.runeModel,
        onTap: () async {
          final refund = _undoPoint();
          if (!e.runeModel) {
            if (!_spend(cost, undo: refund)) return;
            VoidCallback? then;
            if (offHandFollow != null) {
              then = () {
                if (!mounted) return;
                // Sem ação bônus sobrando, o 2º ataque não acontece.
                if (!_spend('bonus')) return;
                widget.onAttack(e.attack(c, offHandFollow, offHand: true), '${offHandFollow['name']} (${s.t('bar.offHand')})', () {});
                widget.onChanged();
              };
            }
            widget.onAttack(first, name, refund, then);
            widget.onChanged();
            return;
          }
          // Paizo: a penalidade de ataques múltiplos vem sozinha pelo nº de
          // ataques já feitos (no turno, ou no ciclo de 6 s na exploração).
          final made = c.actionsUsed['strikes'] ?? 0;
          if (!_spend(cost, undo: refund)) return;
          c.actionsUsed['strikes'] = made + 1;
          widget.onAttack(e.attack(c, w, strike: made.clamp(0, 2)), name, refund);
          widget.onChanged();
        },
      );
    });
  }

  Widget _spellSlot(BuildContext context, Map<String, dynamic> sp,
      {bool prepared = true, Map<String, dynamic>? fromItem, Map<String, dynamic>? grant}) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final innate = sp['innate'] == true;
    final level = innate && !e.isCantrip(sp)
        ? (sp['innateRank'] as num?)?.toInt() ?? 1
        : (sp['level'] as num?)?.toInt() ?? 0;
    final cost = _spellCost(sp);
    final prepares = e.casterClasses(c).any((x) => (x.$1['spellcasting'] as Map)['prepared'] == true);
    final dim = innate
        ? e.innateUsesLeft(c, sp) <= 0
        : fromItem == null && level > 0 && prepares && !prepared ||
            (grant != null && grant['uses'] != null && _usesLeft(fromItem!, grant) <= 0);
    return _Slot(
      spec: iconFor(sp, kind: ActionKind.spell),
      kind: dim ? ActionKind.unavailable : ActionKind.spell,
      onLongPress: () => showSpellDetails(context, e, sp),
      label: s.pick(sp['name']),
      value: level == 0 ? null : '$level',
      badge: fromItem == null ? null : itemIcon(fromItem),
      dim: dim,
      cost: cost,
      runeModel: e.runeModel,
      tooltip: [
        s.pick(sp['name']),
        '${level == 0 ? s.t('spell.cantrip') : s.t(e.spellCfg['model'] == 'ranks' ? 'spell.castRank' : 'spell.castLevel', {'n': '$level'})} · ${costLabel(s, e, cost)}',
        s.pick(sp['description']),
        if (fromItem != null) '(${fromItem['name']})',
        if (innate) '(${s.t('anc.innate')}${sp['uses'] != null && sp['atWill'] != true ? ' · ${e.innateUsesLeft(c, sp)}/${sp['uses']}' : ''})',
      ].where((t) => t.isNotEmpty).join('\n'),
      onTap: () {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (dim) {
          messenger?.showSnackBar(SnackBar(content: Text(s.t(fromItem != null || innate ? 'bar.noUses' : 'spell.notPrepared'))));
          return;
        }
        int? used;
        if (!widget.myTurn) {
          messenger?.showSnackBar(SnackBar(content: Text(s.t('turn.notYours'))));
          return;
        }
        final refund = _undoPoint(fromItem);
        if (innate) {
          used = level;
        } else if (fromItem == null && level > 0) {
          used = e.useSlot(c, level);
          if (used == null) {
            messenger?.showSnackBar(SnackBar(content: Text(s.t('spell.noSlots'))));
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
          c.slotsUsed[k] = (c.slotsUsed[k] ?? 0) + 1;
        }
        if (widget.onCastSpell?.call(sp, used, refund) == true) {
          widget.onChanged();
          return;
        }
        widget.onLog?.call({
          'label': '${c.name} · ${s.pick(sp['name'])}',
          'expr': level == 0
              ? s.t('spell.cantrips')
              : s.t(e.spellCfg['model'] == 'ranks' ? 'spell.castRank' : 'spell.castLevel', {'n': '${used ?? level}'}),
          'total': '✦',
          'detail': [s.pick(sp['description']), if (fromItem != null) '(${fromItem['name']})'].join(' '),
        });
        widget.onChanged();
      },
    );
  }

  Future<void> _showChecks(BuildContext context) async {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final derived = e.derived(c);
    final initiative = e.derivedDefs.where((d) => d['affectedAs'] == 'initiative').firstOrNull;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('bar.checks')),
        content: SizedBox(
          width: 420,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in e.system.attributes)
              _SlotButton(
                top: s.pick(a['abbr']),
                main: signed(e.modifier(c, a['id'] as String)),
                hot: e.attributeCheck(c, a['id'] as String).affectedByCondition,
                tooltip: s.pick(a['name']),
                onTap: () {
                  Navigator.pop(ctx);
                  showAttributeMenu(context,
                      engine: e,
                      character: c,
                      attributeId: a['id'] as String,
                      onRoll: widget.onRoll,
                      onChanged: widget.onChanged);
                },
              ),
            if (initiative != null)
              Builder(builder: (_) {
                final line = e.derivedLine(c, initiative, derived);
                return _SlotButton(
                  icon: Icons.bolt,
                  main: signed(line.total),
                  hot: line.affectedByCondition,
                  tooltip: s.pick(initiative['name']),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onRoll(s.pick(initiative['name']), line);
                  },
                );
              }),
            for (final sv in e.system.listOf('saves'))
              Builder(builder: (_) {
                final line = e.save(c, sv);
                return _SlotButton(
                  top: s.pick(sv['abbr']),
                  main: signed(line.total),
                  hot: line.affectedByCondition,
                  tooltip: s.pick(sv['name']),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onRoll(s.pick(sv['name']), line);
                  },
                );
              }),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
      ),
    );
  }
}

/// Coloca os atalhos em duas fileiras (coluna por coluna), como a hotbar do BG3.
class _TwoRows extends StatelessWidget {
  const _TwoRows({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cols = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      cols.add(Column(mainAxisSize: MainAxisSize.min, children: [
        children[i],
        if (i + 1 < children.length) children[i + 1] else const SizedBox(width: 56, height: 56),
      ]));
    }
    return Row(mainAxisSize: MainAxisSize.min, children: cols);
  }
}

/// Um quadrado da hotbar: ícone, nome curto, valor e o custo em ações.
class _Slot extends StatelessWidget {
  const _Slot({
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.value,
    this.cost,
    this.runeModel = true,
    this.hot = false,
    this.dim = false,
    this.badge,
    required this.spec,
    this.kind = ActionKind.basic,
    this.onLongPress,
  });

  final ActionIconSpec spec;
  final ActionKind kind;
  final VoidCallback? onLongPress;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final String? value;
  final Object? cost;
  final bool runeModel;
  final bool hot;
  final bool dim;
  final IconData? badge;

  @override
  Widget build(BuildContext context) {
    final costKind = TurnResourceIcon.kindFor(cost);
    return Padding(
      padding: const EdgeInsets.all(2),
      // Passar o mouse mostra só o nome; segurar mostra o resumo da ação.
      child: Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 300),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          onLongPress: onLongPress ??
              () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Row(children: [
                        ActionIcon(spec: spec, kind: kind, size: 40),
                        const SizedBox(width: 8),
                        Expanded(child: Text(label)),
                      ]),
                      content: SizedBox(width: 380, child: Text(tooltip)),
                      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.strings.t('common.close')))],
                    ),
                  ),
          child: Opacity(
            opacity: dim ? 0.4 : 1,
            child: Stack(children: [
                    ActionIcon(spec: spec, kind: dim ? ActionKind.unavailable : kind),
                    if (value != null)
                      Positioned(
                        left: 3,
                        bottom: 2,
                        child: Text(value!,
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: hot ? HubColors.ember : Colors.white,
                                shadows: const [Shadow(blurRadius: 3)])),
                      ),
                    if (badge != null) Positioned(left: 3, top: 3, child: Icon(badge, size: 12, color: Colors.white70)),
                    // Custo no canto: 1/2/3 ações, reação, livre (Paizo) ou ação
                    // bônus/reação (5e).
                    if (costKind != null && (runeModel || cost == 'bonus' || cost == 'reaction'))
                      Positioned(right: 2, top: 2, child: TurnResourceIcon(kind: costKind, available: true, size: 14)),
                  ]),
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 100,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: HubColors.gold.withValues(alpha: 0.3),
      );
}

class _Portrait extends StatelessWidget {
  const _Portrait({required this.engine, required this.character});
  final RulesEngine engine;
  final Character character;

  @override
  Widget build(BuildContext context) {
    final c = character;
    final max = engine.maxHp(c);
    final ratio = max <= 0 ? 0.0 : (c.hp / max).clamp(0.0, 1.0);
    final initials = c.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join();
    final path = c.tokenImage ?? c.portraitImage;
    final file = path != null && File(path).existsSync() ? File(path) : null;
    return Tooltip(
      message: '${c.name}\n${c.hp}/$max',
      child: SizedBox(
        width: 88,
        height: 88,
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
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: HubColors.goldDeep,
              border: Border.all(color: HubColors.gold.withValues(alpha: 0.6)),
              image: file != null ? DecorationImage(image: FileImage(file), fit: BoxFit.cover) : null,
            ),
            alignment: Alignment.center,
            child: file == null
                ? Text(initials.toUpperCase(),
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 22))
                : null,
          ),
        ]),
      ),
    );
  }
}

class _SlotButton extends StatelessWidget {
  const _SlotButton({
    this.top,
    this.icon,
    required this.main,
    required this.tooltip,
    required this.onTap,
    this.hot = false,
  });

  final String? top;
  final IconData? icon;
  final String main;
  final String tooltip;
  final VoidCallback onTap;
  final bool hot;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: hot ? HubColors.ember : HubColors.gold.withValues(alpha: 0.35),
              ),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (top != null)
                Text(top!,
                    style: const TextStyle(
                        fontSize: 10, letterSpacing: 1.2, color: HubColors.gold, fontWeight: FontWeight.w700)),
              if (icon != null) Icon(icon, size: 16, color: HubColors.gold),
              Text(main,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: hot ? HubColors.ember : HubColors.text)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Menu contextual de um atributo: rolar o atributo, as salvaguardas e
/// perícias ligadas a ele, ver o bônus de cada uma (com penalidades) e
/// trocar o grau de proficiência ali mesmo.
Future<void> showAttributeMenu(
  BuildContext context, {
  required RulesEngine engine,
  required Character character,
  required String attributeId,
  required RollRequest onRoll,
  required VoidCallback onChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
      final s = ctx.strings;
      final e = engine;
      final c = character;
      final attr = e.system.attributes.firstWhere((a) => a['id'] == attributeId);
      final saves = [...e.saves, ...e.otherChecks].where((d) => d['attribute'] == attributeId);
      final skills = e.system.skills.where((d) => d['attribute'] == attributeId).toList()
        ..sort((a, b) => s.pick(a['name']).compareTo(s.pick(b['name'])));
      final check = e.attributeCheck(c, attributeId);
      final sheet = CharacterSheet(
        engine: e,
        character: c,
        mode: TableMode.exploration,
        onChanged: () {},
        onRoll: onRoll,
        onLevelUp: () {},
        onDelete: () {},
      );

      void changed() {
        onChanged();
        setLocal(() {});
      }

      Widget row(String label, StatLine line, {Map<String, int>? ranks, String? id, String? help}) {
        final hot = line.affectedByCondition;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            if (ranks != null && id != null)
              _RankSelector(
                engine: e,
                rank: ranks[id] ?? 0,
                onChanged: (r) {
                  ranks[id] = r;
                  changed();
                },
              )
            else
              const SizedBox(width: 4),
            const SizedBox(width: 10),
            Expanded(
              child: RuleTooltip(
                title: label,
                explanation: help ?? '',
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TextStyle(color: hot ? HubColors.ember : HubColors.text)),
                  Text(sheet.breakdown(s, line),
                      style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                ]),
              ),
            ),
            Text(line.autoFail != null ? '✕' : signed(line.total),
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: hot ? HubColors.ember : HubColors.text)),
            IconButton(
              tooltip: s.t('campaign.roll'),
              icon: const Icon(Icons.casino, color: HubColors.gold),
              onPressed: () => onRoll(label, line),
            ),
          ]),
        );
      }

      return AlertDialog(
        title: Row(children: [
          Expanded(child: Text(s.pick(attr['name']))),
          Text(signed(e.modifier(c, attributeId)),
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: HubColors.gold)),
        ]),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              row(s.t('bar.attributeCheck', {'attr': s.pick(attr['abbr'])}), check, help: s.pick(attr['description'])),
              if (saves.isNotEmpty) ...[
                const Divider(),
                for (final sv in saves)
                  row(s.pick(sv['name']), e.save(c, sv),
                      ranks: c.saveRanks, id: sv['id'] as String, help: s.pick(sv['description'])),
              ],
              if (skills.isNotEmpty) ...[
                const Divider(),
                for (final sk in skills)
                  row(s.pick(sk['name']), e.skill(c, sk),
                      ranks: c.skillRanks, id: sk['id'] as String, help: s.pick(sk['description'])),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
        ],
      );
    }),
  );
}

/// Escolha do grau de proficiência com letras (ex.: D T E M L), com o nome
/// completo no tooltip.
class _RankSelector extends StatelessWidget {
  const _RankSelector({required this.engine, required this.rank, required this.onChanged});
  final RulesEngine engine;
  final int rank;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final ranks = engine.ranks;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < ranks.length; i++)
        Tooltip(
          message: s.pick(ranks[i].name),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => onChanged(i),
            child: Container(
              width: 24,
              height: 24,
              margin: const EdgeInsets.only(right: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i == rank ? HubColors.gold : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: HubColors.gold.withValues(alpha: 0.6)),
              ),
              child: Text(
                s.pick(ranks[i].name).characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: i == rank ? Colors.black : HubColors.text,
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}


/// Contador de movimento (turnos/combate), no lugar do relógio: casas e
/// metros que ainda dá para andar. No PF2e/SF2e, vem da ação Caminhar.
class _MovementCounter extends StatelessWidget {
  const _MovementCounter({required this.engine, required this.character, required this.grantByAction});
  final RulesEngine engine;
  final Character character;
  final bool grantByAction;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final left = character.actionsUsed['moveLeft'] ?? 0;
    final mv = engine.system.mapOf('movement');
    final ft = AppSettingsScope.of(context).distanceUnit == 'ft';
    final per = ft ? ((mv['gridSquareFeet'] as num?) ?? 5) : ((mv['gridSquare'] as num?) ?? 1.5);
    final dist = left * per;
    final distText = '${dist == dist.roundToDouble() ? dist.toInt() : dist.toStringAsFixed(1)} ${ft ? 'ft' : 'm'}';
    return Tooltip(
      message: s.t(grantByAction ? 'move.hintAction' : 'move.hint'),
      child: Container(
        width: 88,
        height: 88,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: HubColors.panel,
          border: Border.all(color: left > 0 ? const Color(0xFF6FE38A) : HubColors.ember, width: 3),
        ),
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.directions_walk, size: 20, color: left > 0 ? const Color(0xFF6FE38A) : HubColors.ember),
          Text(distText, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
          Text(s.t('move.squares', {'n': '$left'}), style: const TextStyle(fontSize: 10, color: HubColors.textMuted)),
        ]),
      ),
    );
  }
}
