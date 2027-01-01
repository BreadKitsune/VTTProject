import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/creature_traits.dart';
import '../theme.dart';

IconData creatureTraitIcon(CreatureTrait? t) => switch (t?.id) {
      'fly' => Icons.flight,
      'swim' || 'water_walk' => Icons.pool,
      'climb' => Icons.terrain,
      'burrow' || 'earth_glide' => Icons.landslide_outlined,
      'unfettered_movement' || 'terrain_passage' => Icons.directions_run,
      'scent' || 'blood_scent' => Icons.air,
      'tremorsense' || 'wavesense' || 'motion_sense' => Icons.graphic_eq,
      'echolocation' || 'blindsight' => Icons.hearing,
      'no_vision' || 'light_blindness' => Icons.visibility_off_outlined,
      _ => t?.kind == 'move' ? Icons.directions_walk : Icons.visibility,
    };

/// Sentidos ou deslocamentos de uma criatura ("darkvision, scent 30 feet")
/// como chips; os que o VTT conhece abrem a descrição com um toque.
class CreatureTraitChips extends StatelessWidget {
  const CreatureTraitChips({super.key, required this.text, required this.kind});
  final String text;

  /// 'sense' ou 'move'.
  final String kind;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Wrap(spacing: 4, runSpacing: 4, children: [
      for (final m in creatureTraitsIn(text, kind: kind))
        if (m.trait == null)
          Chip(visualDensity: VisualDensity.compact, label: Text(m.raw, style: const TextStyle(fontSize: 11)))
        else
          Tooltip(
            message: s.t('trait.tapInfo'),
            child: ActionChip(
              key: ValueKey('trait-${m.trait!.id}'),
              visualDensity: VisualDensity.compact,
              avatar: Icon(creatureTraitIcon(m.trait), size: 14, color: HubColors.gold),
              label: Text(m.raw, style: const TextStyle(fontSize: 11)),
              onPressed: () => showCreatureTraitInfo(context, m.trait!, detail: m.raw),
            ),
          ),
    ]);
  }
}

/// O que é a característica e o que ela faz no VTT.
Future<void> showCreatureTraitInfo(BuildContext context, CreatureTrait t, {String? detail}) {
  final s = context.strings;
  final name = s.pick(t.name);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(scrollable: true,
      title: Row(children: [
        Icon(creatureTraitIcon(t), color: HubColors.gold),
        const SizedBox(width: 8),
        Expanded(child: Text(name)),
      ]),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (detail != null && detail.toLowerCase() != name.toLowerCase())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(detail, style: const TextStyle(color: HubColors.textMuted, fontStyle: FontStyle.italic)),
            ),
          Text(s.pick(t.description), style: const TextStyle(height: 1.35)),
          const SizedBox(height: 12),
          Text(s.t('trait.inVtt'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
          const SizedBox(height: 2),
          Text(s.pick(t.vtt), style: const TextStyle(height: 1.35)),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}
