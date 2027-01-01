import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/bestiary.dart';
import '../../rules/forms_summons.dart';
import '../theme.dart';
import 'character_sheet.dart';

/// Forma temporária na ficha (José, 30/12): disfarce ou transformação, com
/// as rodadas que faltam e, na transformação, os números da forma (CA,
/// deslocamento, golpes). O botão volta à forma própria.
class FormBanner extends StatelessWidget {
  const FormBanner({super.key, required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final c = sheet.character;
    final f = c.form;
    if (f == null) return const SizedBox.shrink();
    final transform = f['kind'] == 'transform';
    final cr = Map<String, dynamic>.from((f['creature'] as Map?) ?? const {});
    final strikes = transform ? creatureStrikes(cr, unarmedName: s.t('bar.unarmed')) : const <Map<String, dynamic>>[];
    return Card(
      key: const ValueKey('sheet-form'),
      color: HubColors.arcane.withValues(alpha: 0.25),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(transform ? Icons.pets : Icons.theater_comedy, color: HubColors.gold),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                transform
                    ? s.t('form.turnedInto', {'name': Bestiary.nameOf(cr)})
                    : s.t('form.disguisedAs', {'name': s.pick(f['name'])}),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (f['rounds'] != null) Text(s.t('form.rounds', {'n': '${f['rounds']}'}), style: const TextStyle(fontSize: 12)),
          ]),
          if (transform) ...[
            const SizedBox(height: 4),
            Text(
              [
                'CA ${cr['ac']} · ${cr['speed'] ?? ''} · ${s.t('form.keepHp')}',
                for (final st in strikes.take(4)) '${st['name']} +${st['bonus']} (${st['damage']})',
              ].join('\n'),
              style: const TextStyle(fontSize: 12),
            ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('sheet-form-end'),
              onPressed: () {
                endForm(c);
                sheet.onChanged();
              },
              icon: const Icon(Icons.undo, size: 16),
              label: Text(s.t('form.endNow')),
            ),
          ),
        ]),
      ),
    );
  }
}
