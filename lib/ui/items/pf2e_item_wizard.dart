import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';
import 'item_wizard.dart';

/// Assistente de itens: o que é do Pathfinder 2e (runas de potência e de
/// golpe, traços de arma medievais, armas de arremesso e arcos).
class Pf2eItemWizard extends ItemWizardSystem {
  Pf2eItemWizard(super.engine);

  @override
  String defaultDamageType(bool ranged) => ranged ? 'piercing' : 'slashing';

  @override
  double get defaultRange => 18; // 60 pés (arco curto)

  @override
  String get guideKey => 'iw.guidePf2e';

  @override
  List<String> suggestedTraits({required bool ranged}) => ranged
      ? const ['volley', 'propulsive', 'deadly', 'fatal', 'concussive']
      : const ['agile', 'finesse', 'reach', 'versatile', 'deadly', 'fatal', 'forceful', 'sweep', 'trip', 'disarm', 'shove', 'parry', 'backstabber', 'nonlethal', 'two_hand'];

  @override
  Widget magicStep(BuildContext context, Map<String, dynamic> item, VoidCallback changed) {
    final s = context.strings;
    final magic = engine.magicCfg;
    final kind = item['kind'];
    Widget chips(String key, int max, {List<Object?>? names}) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i <= max; i++)
            ChoiceChip(
              label: Text(names != null && i < names.length ? s.pick(names[i]) : (i == 0 ? '—' : '+$i')),
              selected: ((item[key] as num?)?.toInt() ?? 0) == i,
              onSelected: (_) {
                i == 0 ? item.remove(key) : item[key] = i;
                changed();
              },
            ),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('iw.magicPf2e'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 8),
      levelAndRarity(context, engine, item, changed),
      if (kind == 'weapon' || kind == 'armor' || kind == 'shield') ...[
        const SizedBox(height: 10),
        Text(s.t('item.potency')),
        chips('potency', (magic['maxPotency'] as num?)?.toInt() ?? 3),
      ],
      if (kind == 'weapon') ...[
        const SizedBox(height: 10),
        Text(s.t('item.striking')),
        chips('striking', (magic['maxStriking'] as num?)?.toInt() ?? 3, names: magic['strikingNames'] as List?),
      ],
      const SizedBox(height: 8),
      Text(s.pick(magic['rules']), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
    ]);
  }
}
