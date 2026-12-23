import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../widgets/rule_term.dart';
import 'character_sheet.dart';
import 'sheet_style.dart';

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
  bool locked = false,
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
                onChanged: locked
                    ? null
                    : (r) {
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
                  Text(label, style: TextStyle(color: hot ? context.palette.danger : context.palette.ink)),
                  Text(sheet.breakdown(s, line),
                      style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
                ]),
              ),
            ),
            Text(line.autoFail != null ? '✕' : signed(line.total),
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: hot ? context.palette.danger : context.palette.ink)),
            IconButton(
              tooltip: s.t('campaign.roll'),
              icon: Icon(Icons.casino, color: context.palette.accent),
              onPressed: () => onRoll(label, line),
            ),
          ]),
        );
      }

      return AlertDialog(
        title: Row(children: [
          Expanded(child: Text(s.pick(attr['name']))),
          Text(signed(e.modifier(c, attributeId)),
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: context.palette.accent)),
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
  final ValueChanged<int>? onChanged;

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
            onTap: onChanged == null ? null : () => onChanged!(i),
            child: Container(
              width: 24,
              height: 24,
              margin: const EdgeInsets.only(right: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i == rank ? context.palette.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: context.palette.accent.withValues(alpha: 0.6)),
              ),
              child: Text(
                s.pick(ranks[i].name).characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: i == rank ? Colors.black : context.palette.ink,
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

