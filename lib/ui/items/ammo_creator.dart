import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/ammo.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../widgets/damage_icons.dart' show DamageTypeIcon;

/// Criar munição customizada: família, efeito elemental (opcional),
/// quantidade e nome. Devolve o item pronto para a biblioteca da mesa.
Future<Map<String, dynamic>?> showAmmoCreator(BuildContext context, RulesEngine engine) =>
    showDialog<Map<String, dynamic>>(context: context, builder: (_) => _AmmoCreator(engine: engine));

class _AmmoCreator extends StatefulWidget {
  const _AmmoCreator({required this.engine});
  final RulesEngine engine;

  @override
  State<_AmmoCreator> createState() => _AmmoCreatorState();
}

class _AmmoCreatorState extends State<_AmmoCreator> {
  String family = 'arrow';
  String? element;
  int qty = 10;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Map<String, dynamic> _build(AppStrings s) {
    final sf = widget.engine.system.id == 'sf2e';
    final it = buildAmmoItem(family, element: element, qty: qty, unit: sf ? 10 : 100);
    final auto = s.pick(it['name']);
    final name = _name.text.trim().isEmpty ? auto : _name.text.trim();
    return {
      ...it,
      'id': Character.newId(),
      'name': name,
      'nameEn': _name.text.trim().isEmpty ? (it['name'] as Map)['en'] : name,
      'namePt': _name.text.trim().isEmpty ? (it['name'] as Map)['pt'] : name,
      'qty': qty,
      'notes': s.pick(it['summary']),
      'tags': ['ammo'],
    }..remove('summary');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final preview = _build(s);
    return AlertDialog(
      key: const Key('ammo-creator'),
      title: Text(s.t('ci.ammoTitle')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('ci.ammoFamily'), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in ammoFamilies)
                ChoiceChip(
                  key: Key('ac-family-$f'),
                  avatar: Image.asset(ammoIcon(f), width: 18, height: 18),
                  label: Text(s.t('ammo.family.$f')),
                  selected: family == f,
                  onSelected: (_) => setState(() => family = f),
                ),
            ]),
            const SizedBox(height: 10),
            Text(s.t('ci.ammoElement'), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              ChoiceChip(
                key: const Key('ac-el-none'),
                label: Text(s.t('ammo.normal')),
                selected: element == null,
                onSelected: (_) => setState(() => element = null),
              ),
              for (final el in ammoElements.keys)
                ChoiceChip(
                  key: Key('ac-el-$el'),
                  avatar: DamageTypeIcon(ammoElements[el]!.type, size: 16),
                  label: Text(s.t('ammo.fx.$el')),
                  selected: element == el,
                  onSelected: (_) => setState(() => element = el),
                ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Text(s.t('inv.qty')),
              IconButton(icon: const Icon(Icons.remove), onPressed: qty > 1 ? () => setState(() => qty--) : null),
              Text('$qty', style: const TextStyle(fontWeight: FontWeight.w700)),
              IconButton(icon: const Icon(Icons.add), onPressed: qty < 999 ? () => setState(() => qty++) : null),
            ]),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: s.t('inv.name'), hintText: s.pick(buildAmmoItem(family, element: element)['name']), isDense: true),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: Image.asset('${preview['icon']}', width: 36, height: 36),
                title: Text('${preview['name']}'),
                subtitle: Text('${preview['notes']}', style: const TextStyle(fontSize: 12)),
              ),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(key: const Key('ac-save'), onPressed: () => Navigator.pop(context, _build(s)), child: Text(s.t('common.save'))),
      ],
    );
  }
}
