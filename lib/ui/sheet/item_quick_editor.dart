import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import 'sheet_style.dart';

/// Diálogo para criar/editar um item. Devolve o item, `{'_delete': true}` ou null.
Future<Map<String, dynamic>?> editItem(
  BuildContext context, {
  required RulesEngine engine,
  required String unit,
  Map<String, dynamic>? initial,
}) {
  final name = TextEditingController(text: initial?['name'] as String? ?? '');
  final qty = TextEditingController(text: '${initial?['qty'] ?? 1}');
  final weight = TextEditingController(text: initial?['weight'] == null ? '' : '${initial!['weight']}');
  final ac = TextEditingController(text: initial?['acBonus'] == null ? '' : '${initial!['acBonus']}');
  final notes = TextEditingController(text: initial?['notes'] as String? ?? '');
  var invested = initial?['invested'] == true;
  final numeric = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,-]'))];

  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
      final s = ctx.strings;
      num? parse(TextEditingController t) => num.tryParse(t.text.replaceAll(',', '.'));
      return AlertDialog(
        title: Text(s.t(initial == null ? 'inv.add' : 'inv.edit')),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: name,
                autofocus: true,
                maxLength: 60,
                decoration: InputDecoration(labelText: s.t('inv.name')),
                onChanged: (_) => setLocal(() {}),
              ),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: qty,
                    inputFormatters: numeric,
                    decoration: InputDecoration(labelText: s.t('inv.qty')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: weight,
                    inputFormatters: numeric,
                    decoration: InputDecoration(labelText: '${s.t('inv.weight')} ($unit)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: ac,
                    inputFormatters: numeric,
                    decoration: InputDecoration(labelText: s.t('inv.acBonus')),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: notes,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(labelText: s.t('inv.notes')),
              ),
              if (engine.maxInvested > 0)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: invested,
                  title: Text(s.t('inv.invested')),
                  onChanged: (v) => setLocal(() => invested = v ?? false),
                ),
            ]),
          ),
        ),
        actions: [
          if (initial != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, {'_delete': true}),
              child: Text(s.t('saves.delete'), style: TextStyle(color: context.palette.danger)),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
          FilledButton(
            onPressed: name.text.trim().isEmpty
                ? null
                : () => Navigator.pop(ctx, {
                      'id': initial?['id'] ?? Character.newId(),
                      'name': name.text.trim(),
                      'qty': (parse(qty) ?? 1).toInt().clamp(1, 9999),
                      if (parse(weight) != null) 'weight': parse(weight),
                      if ((parse(ac) ?? 0) != 0) 'acBonus': parse(ac),
                      if (notes.text.trim().isNotEmpty) 'notes': notes.text.trim(),
                      if (invested) 'invested': true,
                    }),
            child: Text(s.t('common.save')),
          ),
        ],
      );
    }),
  );
}
