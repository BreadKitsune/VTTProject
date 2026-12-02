import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/bestiary.dart';
import '../../rules/rules_engine.dart';
import '../../table/table_map.dart';
import '../bestiary_panel.dart';
import '../theme.dart';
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
  });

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
            () async {
              var n = 0;
              if (paizo) {
                final box = context.findRenderObject() as RenderBox;
                final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
                final pos = box.localToGlobal(Offset.zero, ancestor: overlay);
                final pick = await showMenu<int>(
                  context: context,
                  position: RelativeRect.fromRect(pos & box.size, Offset.zero & overlay.size),
                  items: [
                    for (var i = 0; i < 3; i++)
                      PopupMenuItem(
                        value: i,
                        child: Text(
                            '${s.t('atk.strike', {'n': '${i + 1}'})}  ${signed(bonus - (agile ? 4 : 5) * i)}'),
                      ),
                  ],
                );
                if (pick == null) return;
                n = pick;
              }
              if (!context.mounted || !_spend(context, paizo ? 1 : 'action')) return;
              final atk = bonus - (agile ? 4 : 5) * n;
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
      if (strikeSlots.isNotEmpty) ...[divider(), twoRows(strikeSlots)],
      if (abilitySlots.isNotEmpty) ...[divider(), twoRows(abilitySlots)],
      if (basics.isNotEmpty) ...[divider(), twoRows(basics)],
      if (mode != TableMode.exploration && actions.isNotEmpty) ...[
        divider(),
        Column(mainAxisSize: MainAxisSize.min, children: [
          for (final a in actions)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(s.pick(a['name']), style: const TextStyle(fontSize: 10, color: HubColors.textMuted)),
                const SizedBox(width: 4),
                for (var i = 0; i < (a['perTurn'] as num).toInt(); i++)
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < ((_used[a['id']] as num?) ?? 0) ? Colors.transparent : HubColors.gold,
                      border: Border.all(color: HubColors.gold),
                    ),
                  ),
              ]),
            ),
          TextButton.icon(
            onPressed: () {
              _used.clear();
              onChanged();
            },
            icon: const Icon(Icons.skip_next),
            label: Text(s.t('bar.endTurn')),
          ),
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
