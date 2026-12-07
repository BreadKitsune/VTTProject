import 'package:material_ui/material_ui.dart';

import '../../combat/ability_actions.dart';
import '../../combat/movement_modes.dart';
import '../../core/l10n.dart';
import '../../games/bestiary.dart';
import '../../rules/rules_engine.dart';
import '../../table/table_map.dart';
import '../bestiary_panel.dart';
import '../theme.dart';
import '../widgets/action_icon.dart';
import '../widgets/move_mode_menu.dart';
import 'character_sheet.dart' show signed;

/// Hotbar do mestre para um token de criatura do compêndio: ataques (com a
/// penalidade de ataques múltiplos no Paizo), habilidades e ações básicas.
class CreatureBar extends StatelessWidget {
  const CreatureBar({
    super.key,
    required this.engine,
    required this.token,
    required this.mode,
    required this.onRoll,
    required this.onLog,
    required this.onChanged,
    required this.collapsible,
    this.myTurn = true,
    this.onEndTurn,
    this.onStrike,
    this.speedSquares = 6,
    this.onBeforeAction,
    this.canChangeMove,
    this.onAbility,
  });

  /// Ação de habilidade com mira (ex.: sopro de dragão), já com o custo
  /// gasto. Devolve true quando a mesa abriu a mira; [refund] devolve o
  /// custo se a mira for cancelada.
  final bool Function(GrantedAction action, VoidCallback refund)? onAbility;

  /// Pode trocar para este modo de movimento agora? (null = andar)
  final bool Function(String? mode)? canChangeMove;

  /// Antes de gastar algo (ponto para o mestre desfazer a ação).
  final VoidCallback? onBeforeAction;

  /// É a vez desta criatura (no modo turnos: o turno do Mundo).
  final bool myTurn;

  /// Passa a vez para o próximo da iniciativa.
  final VoidCallback? onEndTurn;

  /// Ataque com alvo na mesa (bônus já com a penalidade de ataques múltiplos).
  final void Function(Map strike, int bonus, String label, VoidCallback refund)? onStrike;

  /// Deslocamento em casas (o Caminhar do PF2e/SF2e dá isso de movimento).
  final int speedSquares;

  final RulesEngine engine;
  final MapToken token;
  final TableMode mode;

  /// Rola uma expressão (ataque/dano) no histórico.
  final void Function(String label, String expr) onRoll;
  final void Function(Map<String, dynamic> entry) onLog;
  final VoidCallback onChanged;
  final bool collapsible;

  Map<String, dynamic> get cr => token.creature!;
  bool get paizo => engine.runeModel;

  Map<String, dynamic> get _used =>
      (cr['actionsUsed'] as Map<String, dynamic>?) ?? (cr['actionsUsed'] = <String, dynamic>{});

  /// Gasta [n] ações (encontro). Falso se não houver.
  bool _spend(BuildContext context, Object? cost) {
    if (!myTurn) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t('turn.notYours'))));
      return false;
    }
    onBeforeAction?.call();
    if (mode == TableMode.exploration || cost == null || cost == 'free') return true;
    final id = cost is num ? 'action' : '$cost';
    final n = cost is num ? cost.toInt() : 1;
    final def = ((engine.system.combat['actions'] as List?) ?? const [])
        .whereType<Map>()
        .where((d) => d['id'] == id && d['perTurn'] != null)
        .firstOrNull;
    if (def == null) return true;
    final used = (_used[id] as num?)?.toInt() ?? 0;
    if (used + n > (def['perTurn'] as num)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t('bar.noActions'))));
      return false;
    }
    _used[id] = used + n;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final name = token.name;
    final hp = (cr['hpNow'] as num?) ?? (cr['hp'] as num?) ?? 1;
    final maxHp = (cr['hp'] as num?) ?? 1;
    final strikes = ((cr['strikes'] as List?) ?? const []).whereType<Map>().toList();
    // Ações concedidas pelas habilidades (o resto fica só na ficha da criatura).
    final abilityActions = withoutReplaced([
      for (final a in Bestiary.abilitiesWithActions(engine.system.id, cr))
        for (final act in grantedActionsOf(a)) GrantedAction(a, act, source: 'creature'),
    ]);
    final actions = ((engine.system.combat['actions'] as List?) ?? const [])
        .whereType<Map>()
        .where((a) => a['perTurn'] != null && a['id'] != 'map')
        .toList();
    // Deslocamento de cada modo (andar, voar...) em casas e o modo atual.
    final moveSquares = {'walk': speedSquares, ...creatureMoveSquares(cr, speedSquares)};
    final now = cr['moveMode'] is String && moveSquares.containsKey(cr['moveMode']) ? cr['moveMode'] as String : 'walk';

    Widget slot(ActionIconSpec spec, ActionKind kind, String label, String tip, VoidCallback onTap,
            {String? value, bool hot = false}) =>
        Padding(
          padding: const EdgeInsets.all(2),
          child: Tooltip(
            message: tip,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Stack(children: [
                ActionIcon(spec: spec, kind: kind),
                if (value != null)
                  Positioned(
                    left: 3,
                    bottom: 2,
                    child: Text(value,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: hot ? HubColors.gold : Colors.white,
                            shadows: const [Shadow(blurRadius: 3)])),
                  ),
              ]),
            ),
          ),
        );

    Widget twoRows(List<Widget> items) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < items.length; i += 2)
            Column(mainAxisSize: MainAxisSize.min, children: [
              items[i],
              if (i + 1 < items.length) items[i + 1] else const SizedBox(width: 56, height: 56),
            ]),
        ]);

    Widget divider() => Container(
        width: 1, height: 100, margin: const EdgeInsets.symmetric(horizontal: 8), color: HubColors.gold.withValues(alpha: 0.3));

    final strikeSlots = [
      for (final st in strikes)
        Builder(builder: (context) {
          final bonus = (st['bonus'] as num?)?.toInt() ?? 0;
          final agile = '${st['traits'] ?? ''}'.toLowerCase().contains('agile');
          return slot(
            iconFor(Map<String, dynamic>.from(st), kind: ActionKind.attack, ranged: st['kind'] == 'ranged'),
            ActionKind.attack,
            '${st['name']}',
            '${st['name']} ${signed(bonus)} · ${st['damage']}',
            () {
              // Paizo: a penalidade de ataques múltiplos vem do nº de ataques já feitos.
              final made = ((_used['strikes'] as num?) ?? 0).toInt();
              final n = paizo ? made.clamp(0, 2) : 0;
              final before = Map<String, dynamic>.from(_used);
              void refund() {
                final move = _used['moveLeft'];
                _used
                  ..clear()
                  ..addAll(before);
                if (move != null) _used['moveLeft'] = move;
                onChanged();
              }
              if (!_spend(context, paizo ? 1 : 'action')) return;
              _used['strikes'] = made + 1;
              final atk = bonus - (agile ? 4 : 5) * n;
              if (onStrike != null) {
                onStrike!(st, atk, '$name · ${st['name']}${n > 0 ? ' (${s.t('atk.strike', {'n': '${n + 1}'})})' : ''}', refund);
                onChanged();
                return;
              }
              onRoll('$name · ${st['name']}', '1d20${atk >= 0 ? '+$atk' : '$atk'}');
              final dm = RegExp(r'\d+d\d+(?:\s*[+-]\s*\d+)?').firstMatch('${st['damage']}');
              if (dm != null) onRoll('$name · ${st['name']} (${s.t('bestiary.damage')})', dm[0]!.replaceAll(' ', ''));
              onChanged();
            },
            value: signed(bonus),
          );
        }),
    ];

    final spent = (cr['spent'] as Map?) ?? const {};
    final abilitySlots = [
      for (final ga in abilityActions)
        Builder(builder: (context) {
          final label = s.pick(ga.name);
          final waiting = spent[ga.key] != null;
          final roll = (cr['rechargeRolls'] as Map?)?[ga.key];
          final recharge = ga.recharge.isEmpty ? '' : ' · ${s.t('ability.recharge', {'r': ga.recharge.join('–')})}';
          return slot(
            iconFor(Map<String, dynamic>.from(ga.ability), kind: ga.targeted ? ActionKind.attack : ActionKind.classAction),
            waiting ? ActionKind.unavailable : (ga.targeted ? ActionKind.attack : ActionKind.classAction),
            label,
            '$label$recharge${waiting ? '\n${s.t('ability.waiting')}${roll != null ? ' (d6: $roll)' : ''}' : ''}\n'
                '${creatureAbilityText(ga.ability, s)}',
            () {
              if (waiting) {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('ability.waiting'))));
                return;
              }
              final before = Map<String, dynamic>.from(_used);
              if (!_spend(context, ga.cost)) return;
              void refund() {
                _used
                  ..clear()
                  ..addAll(before);
                onChanged();
              }

              if (onAbility?.call(ga, refund) == true) {
                onChanged();
                return;
              }
              onLog({'label': '$name · $label', 'expr': s.t('bestiary.abilities'), 'total': '⚡', 'detail': creatureAbilityText(ga.ability, s)});
              onChanged();
            },
          );
        }),
    ];

    final basics = [
      for (final a in engine.basicActions.where((a) => a['needsShield'] != true && a['roll'] == null))
        slot(iconFor(Map<String, dynamic>.from(a), kind: ActionKind.basic), ActionKind.basic, s.pick(a['name']),
            s.pick(a['description']), () {
          if (!_spend(context, a['cost'])) return;
          if (paizo && a['id'] == 'stride') {
            _used['moveLeft'] = ((_used['moveLeft'] as num?) ?? 0).toInt() + (moveSquares[now] ?? speedSquares);
            _used.remove('disengaged');
          }
          // Desengajar (5e) / Passo (1 casa, PF2e/SF2e): sair do alcance não
          // provoca ataque de oportunidade.
          if (a['id'] == 'disengage') _used['disengaged'] = true;
          if (paizo && a['id'] == 'step') {
            _used['moveLeft'] = 1;
            _used['disengaged'] = true;
          }
          onLog({'label': '$name · ${s.pick(a['name'])}', 'expr': '', 'total': '⚡', 'detail': s.pick(a['description'])});
          onChanged();
        }),
    ];

    // Movimentação da criatura: um botão que troca o modo (ação livre).
    final moveSlots = [
      if (moveSquares.length > 1)
        Builder(builder: (context) {
          final label = s.t('move.modes');
          return slot(ActionIconSpec(moveModeIcons[now]!), ActionKind.basic, label,
              '$label · ${s.t('move.mode.$now')}\n${s.t('move.modeTip')}', () async {
            final turn = mode != TableMode.exploration;
            final target = await pickMoveMode(context, squares: moveSquares, current: now, left: turn
                ? {
                    for (final m in moveSquares.keys)
                      m: moveLeftIn(_used, mode: m, current: now, full: moveSquares[m]!, paizo: paizo),
                  }
                : null);
            if (target == null || target == now || !context.mounted) return;
            if (!(canChangeMove?.call(target == 'walk' ? null : target) ?? true)) {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('move.cantLand'))));
              return;
            }
            if (turn) {
              if (!myTurn) {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('turn.notYours'))));
                return;
              }
              onBeforeAction?.call();
              switchMovePool(_used, from: now, to: target, toFull: moveSquares[target]!, paizo: paizo);
            }
            if (target == 'walk') {
              cr.remove('moveMode');
            } else {
              cr['moveMode'] = target;
            }
            onLog({'label': '$name · ${s.t('move.mode.$target')}', 'expr': '', 'total': '⚡', 'detail': s.t('move.modeTip')});
            onChanged();
          }, value: s.t('move.mode.$now'), hot: now != 'walk');
        }),
    ];

    final ratio = (hp / maxHp).clamp(0.0, 1.0).toDouble();
    final items = <Widget>[
      Tooltip(
        message: '$name\n$hp/$maxHp',
        child: InkWell(
          onTap: () => showCreatureSheet(context, cr, paizo: paizo, onRoll: onRoll),
          child: SizedBox(
            width: 52,
            height: 52,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: ratio,
                  strokeWidth: 4,
                  color: Color.lerp(HubColors.ember, const Color(0xFF4CAF50), ratio),
                  backgroundColor: Colors.black26,
                ),
              ),
              CircleAvatar(
                radius: 20,
                backgroundColor: Color(token.color),
                child: Text(Bestiary.levelLabel(cr, paizo: paizo),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
      ),
      // Condições da criatura (desprevenido etc.): o mestre vê e muda.
      Builder(builder: (context) {
        final conds = Map<String, dynamic>.from((cr['conditions'] as Map?) ?? const {});
        final offGuard = ((conds['off_guard'] ?? 0) as num) > 0;
        return Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (engine.conditionDef('off_guard') != null)
              Tooltip(
                message: s.pick(engine.conditionDef('off_guard')!['name']),
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    final c = Map<String, dynamic>.from((cr['conditions'] as Map?) ?? const {});
                    if (offGuard) {
                      c.remove('off_guard');
                    } else {
                      c['off_guard'] = 1;
                    }
                    cr['conditions'] = c;
                    onChanged();
                  },
                  icon: Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: offGuard ? const Color(0xFFFFC233) : Colors.transparent,
                      border: Border.all(color: const Color(0xFFFFC233)),
                    ),
                    child: Text('!',
                        style: TextStyle(fontWeight: FontWeight.w900, color: offGuard ? Colors.black : const Color(0xFFFFC233))),
                  ),
                ),
              ),
            Tooltip(
              message: [
                s.t('sheet.conditions'),
                for (final e in conds.entries)
                  '${s.pick(engine.conditionDef(e.key)?['name'] ?? e.key)}${(e.value as num) > 1 ? ' ${e.value}' : ''}',
              ].join('\n'),
              child: IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _editConditions(context),
                icon: Badge(
                  isLabelVisible: conds.isNotEmpty,
                  label: Text('${conds.length}'),
                  child: const Icon(Icons.warning_amber, color: HubColors.ember),
                ),
              ),
            ),
          ]),
        );
      }),
      if (strikeSlots.isNotEmpty) ...[divider(), twoRows(strikeSlots)],
      if (abilitySlots.isNotEmpty) ...[divider(), twoRows(abilitySlots)],
      if (basics.isNotEmpty) ...[divider(), twoRows(basics)],
      if (moveSlots.isNotEmpty) ...[divider(), twoRows(moveSlots)],
      if (mode != TableMode.exploration && actions.isNotEmpty) ...[
        divider(),
        Column(mainAxisSize: MainAxisSize.min, children: [
          // Ações do turno sempre à vista e o movimento que resta.
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (final a in actions)
              for (var i = 0; i < (a['perTurn'] as num).toInt(); i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: TurnResourceIcon(
                    kind: a['id'] == 'reaction' ? 'reaction' : (a['id'] == 'bonus' ? 'bonus' : 'action'),
                    available: i >= ((_used[a['id']] as num?) ?? 0),
                    size: 20,
                  ),
                ),
          ]),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.directions_walk, size: 16, color: HubColors.textMuted),
            const SizedBox(width: 4),
            Text(s.t('move.squares', {'n': '${((_used['moveLeft'] as num?) ?? 0).toInt()}'}),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          if (myTurn)
            TextButton.icon(
              onPressed: onEndTurn ??
                  () {
                    _used.clear();
                    onChanged();
                  },
              icon: const Icon(Icons.skip_next),
              label: Text(s.t('bar.endTurn')),
            )
          else
            Text(s.t('turn.waitYourTurn'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ]),
      ],
    ];

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xFF3A1C1C).withValues(alpha: 0.95), HubColors.panel.withValues(alpha: 0.98)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: HubColors.ember.withValues(alpha: 0.6), width: 1.4),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 18)],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(mainAxisSize: MainAxisSize.min, children: items),
      ),
    );
  }
}

extension on CreatureBar {
  /// Lista de condições do sistema para ligar/desligar na criatura (as com
  /// valor, como amedrontado 2, sobem e descem).
  Future<void> _editConditions(BuildContext context) async {
    final s = context.strings;
    final defs = engine.system.conditions;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final conds = Map<String, dynamic>.from((cr['conditions'] as Map?) ?? const {});
        void set(String id, int v) {
          if (v <= 0) {
            conds.remove(id);
          } else {
            conds[id] = v;
          }
          cr['conditions'] = conds;
          onChanged();
          setD(() {});
        }

        return AlertDialog(
          title: Text('${token.name} · ${s.t('sheet.conditions')}'),
          content: SizedBox(
            width: 380,
            height: 420,
            child: ListView(children: [
              for (final d in defs)
                Builder(builder: (_) {
                  final id = '${d['id']}';
                  final v = ((conds[id] ?? 0) as num).toInt();
                  final valued = d['valued'] == true;
                  return ListTile(
                    dense: true,
                    title: Text(s.pick(d['name'])),
                    subtitle: Text(s.pick(d['description']), maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: valued
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(icon: const Icon(Icons.remove), onPressed: v > 0 ? () => set(id, v - 1) : null),
                            Text('$v'),
                            IconButton(icon: const Icon(Icons.add), onPressed: () => set(id, v + 1)),
                          ])
                        : Switch(value: v > 0, onChanged: (on) => set(id, on ? 1 : 0)),
                  );
                }),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
        );
      }),
    );
  }
}

/// Texto de uma habilidade de criatura: o da ficha, ou o resumo em português
/// do glossário (`creatureAbilityGlossary` no JSON do sistema).
String creatureAbilityText(Map a, AppStrings s, {Map<String, dynamic>? glossary}) {
  final own = '${a['text'] ?? ''}';
  if (own.isNotEmpty) return own;
  final g = glossary ?? creatureGlossary;
  final hit = g['${a['name']}'.toLowerCase()];
  return hit == null ? '' : s.pick(hit);
}

/// Glossário carregado com o sistema (preenchido pela tela da campanha).
Map<String, dynamic> creatureGlossary = const {};
