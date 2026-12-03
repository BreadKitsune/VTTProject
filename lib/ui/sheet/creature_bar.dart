import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/bestiary.dart';
import '../../rules/rules_engine.dart';
import '../../table/table_map.dart';
import '../bestiary_panel.dart';
import '../theme.dart';
import '../widgets/action_icon.dart';
import 'action_bar.dart' show hotbarIcon;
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
  });

  /// Antes de gastar algo (ponto para o mestre desfazer a ação).
  final VoidCallback? onBeforeAction;

  /// É a vez desta criatura (no modo turnos: o turno do Mundo).
  final bool myTurn;

  /// Passa a vez para o próximo da iniciativa.
  final VoidCallback? onEndTurn;

  /// Ataque com alvo na mesa (bônus já com a penalidade de ataques múltiplos).
  final void Function(Map strike, int bonus, String label, VoidCallback refund)? onStrike;

  /// Deslocamento em casas (a Passada do PF2e/SF2e dá isso de movimento).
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
    final abilities = ((cr['abilities'] as List?) ?? const []).whereType<Map>().toList();
    final actions = ((engine.system.combat['actions'] as List?) ?? const [])
        .whereType<Map>()
        .where((a) => a['perTurn'] != null && a['id'] != 'map')
        .toList();

    Widget slot(IconData icon, String label, String tip, VoidCallback onTap, {String? value, Color color = HubColors.gold}) =>
        Padding(
          padding: const EdgeInsets.all(2),
          child: Tooltip(
            message: tip,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color.withValues(alpha: 0.45)),
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(icon, size: 20, color: color),
                    if (value != null)
                      Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ]),
                  Text(label.length > 9 ? '${label.substring(0, 8)}…' : label,
                      maxLines: 1, style: const TextStyle(fontSize: 9, color: HubColors.textMuted)),
                ]),
              ),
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
            st['kind'] == 'ranged' ? Icons.my_location : Icons.gavel,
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

    final abilitySlots = [
      for (final a in abilities)
        slot(Icons.auto_awesome, '${a['name']}', '${a['name']}\n${creatureAbilityText(a, s)}', () {
          onLog({
            'label': '$name · ${a['name']}',
            'expr': s.t('bestiary.abilities'),
            'total': '⚡',
            'detail': creatureAbilityText(a, s),
          });
        }, color: const Color(0xFF9B7BFF)),
    ];

    final basics = [
      for (final a in engine.basicActions.where((a) => a['needsShield'] != true && a['roll'] == null))
        slot(hotbarIcon('${a['icon']}'), s.pick(a['name']), s.pick(a['description']), () {
          if (!_spend(context, a['cost'])) return;
          if (paizo && a['id'] == 'stride') _used['moveLeft'] = ((_used['moveLeft'] as num?) ?? 0).toInt() + speedSquares;
          onLog({'label': '$name · ${s.pick(a['name'])}', 'expr': '', 'total': '⚡', 'detail': s.pick(a['description'])});
          onChanged();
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
