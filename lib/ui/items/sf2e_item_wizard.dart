import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';
import 'item_wizard.dart';

/// Assistente de itens: o que é do Starfinder 2e (graus de equipamento
/// em vez de runas, armas de fogo/energia à distância, traços tecnológicos).
class Sf2eItemWizard extends ItemWizardSystem {
  Sf2eItemWizard(super.engine);

  @override
  String defaultDamageType(bool ranged) => ranged ? 'piercing' : 'slashing';

  @override
  double get defaultRange => 30; // 100 pés (rifle comum)

  @override
  String get guideKey => 'iw.guideSf2e';

  @override
  List<String> suggestedTraits({required bool ranged}) => ranged
      ? const ['tech', 'analog', 'magical', 'tracking', 'critical', 'boost', 'area', 'unwieldy', 'concealable', 'modular']
      : const ['agile', 'finesse', 'reach', 'tech', 'analog', 'powered', 'sweep', 'trip', 'shove', 'backswing', 'forceful', 'deadly', 'versatile', 'grapple'];

  @override
  Widget magicStep(BuildContext context, Map<String, dynamic> item, VoidCallback changed) {
    final s = context.strings;
    final kind = item['kind'];
    final graded = kind == 'weapon' || kind == 'armor' || kind == 'shield';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('iw.magicSf2e'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 8),
      levelAndRarity(context, engine, item, changed),
      if (graded && engine.grades.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(s.t('item.grade')),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final g in engine.grades)
            ChoiceChip(
              label: Text(s.pick(g['name'])),
              selected: (item['grade'] ?? 'commercial') == g['id'],
              onSelected: (_) {
                if (g['id'] == 'commercial') {
                  item.remove('grade');
                } else {
                  item['grade'] = g['id'];
                }
                final lvl = g[kind == 'weapon' ? 'weaponLevel' : 'armorLevel'];
                if (lvl is num && lvl > ((item['level'] as num?) ?? 0)) item['level'] = lvl;
                changed();
              },
            ),
        ]),
      ],
    ]);
  }
}
