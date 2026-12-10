import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/item_data.dart';
import '../../rules/character.dart';
import '../../rules/crafting.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';

/// Mestre: "Fabricar unidade" de uma definição (ação Craft em tempo livre).
/// Mostra requisitos, CD, dias de preparo e materiais; o mestre decide o grau
/// do teste e o que foi gasto, e só então nasce o exemplar na ficha.
/// Devolve a linha do registro (para o log da mesa) ou null.
Future<String?> showCraftDialog(BuildContext context,
    {required RulesEngine engine, required Map<String, dynamic> definition, required List<Character> characters}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _CraftDialog(engine: engine, definition: definition, characters: characters),
  );
}

class _CraftDialog extends StatefulWidget {
  const _CraftDialog({required this.engine, required this.definition, required this.characters});
  final RulesEngine engine;
  final Map<String, dynamic> definition;
  final List<Character> characters;

  @override
  State<_CraftDialog> createState() => _CraftDialogState();
}

class _CraftDialogState extends State<_CraftDialog> {
  Map<String, dynamic>? _rules;
  Character? _who;
  bool _formula = true;
  bool _access = false;
  bool _override = false;
  CraftDegree _degree = CraftDegree.success;
  final _extra = TextEditingController(text: '0');

  RulesEngine get e => widget.engine;
  Map<String, dynamic> get def => widget.definition;

  @override
  void initState() {
    super.initState();
    _who = widget.characters.firstOrNull;
    ItemData.rules().then((r) {
      if (mounted) setState(() => _rules = (r['rules'] as Map?)?.cast<String, dynamic>());
    });
  }

  @override
  void dispose() {
    _extra.dispose();
    super.dispose();
  }

  int get _price => ((def['price'] as num?) ?? 0).toInt();

  int _rank(Character c) => c.skillRanks['crafting'] ?? 0;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final c = _who;
    final sys = e.system.id;
    final lvl = (def['level'] as num?)?.toInt() ?? 0;
    final rarity = '${def['rarity'] ?? 'common'}';
    final problems = c == null ? const <(String, Map<String, String>)>[] : craftProblems(system: sys, c: c, item: def, craftingRank: _rank(c), hasAccess: _access);
    final dc = craftDc(_rules, lvl, rarity);
    final outcome = resolveCraft(price: _price, degree: _degree, hasFormula: _formula, extraPaid: int.tryParse(_extra.text) ?? 0);
    final feats = requiredCraftFeats(sys, def);
    final have = c == null ? 0 : e.moneyTotal(c);
    final canPay = outcome.materialsSpent <= have;
    final blocked = c == null || (problems.isNotEmpty && !_override) || !canPay;
    String money(int v) => e.formatMoney(v, s.pick);
    return AlertDialog(
      title: Text(s.t('craft.title', {'item': '${def['name']}'})),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(s.t('craft.hint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            DropdownButton<Character>(
              value: c,
              isExpanded: true,
              items: [for (final x in widget.characters) DropdownMenuItem(value: x, child: Text('${x.name} · ${s.t('item.levelN', {'n': '${x.level}'})}'))],
              onChanged: (v) => setState(() => _who = v),
            ),
            Text(s.t('craft.facts', {
              'lvl': '$lvl',
              'dc': '$dc',
              'days': '${outcome.setupDays}',
              'half': money((_price + 1) ~/ 2),
              'price': money(_price),
            })),
            Text(feats.isEmpty ? s.t('craft.noFeat') : s.t('craft.feats', {'list': feats.join(', ')}),
                style: const TextStyle(fontSize: 12)),
            SwitchListTile(dense: true, value: _formula, onChanged: (v) => setState(() => _formula = v), title: Text(s.t('craft.formula'))),
            if (rarity != 'common')
              SwitchListTile(dense: true, value: _access, onChanged: (v) => setState(() => _access = v), title: Text(s.t('craft.access'))),
            for (final (k, args) in problems) Text('• ${s.t(k, args)}', style: const TextStyle(color: HubColors.ember)),
            if (problems.isNotEmpty)
              CheckboxListTile(
                dense: true,
                value: _override,
                onChanged: (v) => setState(() => _override = v ?? false),
                title: Text(s.t('craft.override')),
              ),
            const Divider(),
            Text(s.t('craft.degree'), style: const TextStyle(fontWeight: FontWeight.w700)),
            Wrap(spacing: 6, children: [
              for (final d in CraftDegree.values)
                ChoiceChip(label: Text(s.t('craft.deg.${d.name}')), selected: _degree == d, onSelected: (_) => setState(() => _degree = d)),
            ]),
            if (_degree == CraftDegree.success || _degree == CraftDegree.criticalSuccess)
              TextField(
                controller: _extra,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: s.t('craft.extra'), helperText: s.t('craft.extraHint'), isDense: true),
                onChanged: (_) => setState(() {}),
              ),
            const SizedBox(height: 8),
            Text(s.t('craft.spent', {'money': money(outcome.materialsSpent), 'have': money(have)}),
                style: TextStyle(color: canPay ? null : HubColors.ember)),
            Text(s.t(outcome.completed ? 'craft.makes' : 'craft.noItem'), style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(
          onPressed: blocked
              ? null
              : () {
                  e.setMoneyTotal(c, have - outcome.materialsSpent);
                  if (outcome.completed) {
                    c.inventory.add({
                      ...Map<String, dynamic>.from(def)..remove('idModelo'),
                      'id': Character.newId(),
                      'qty': (def['per'] as num?)?.toInt() ?? 1,
                      'crafted': {'by': c.name, 'degree': _degree.name, 'materials': outcome.materialsSpent},
                      'gift': Character.newId(),
                    });
                  }
                  c.invRev++;
                  Navigator.pop(
                      context,
                      s.t('craft.log', {
                        'name': c.name,
                        'item': '${def['name']}',
                        'deg': s.t('craft.deg.${_degree.name}'),
                        'money': money(outcome.materialsSpent),
                        if (_override) 'gm': s.t('craft.gmOverride') else 'gm': '',
                      }));
                },
          child: Text(s.t('craft.confirm')),
        ),
      ],
    );
  }
}
