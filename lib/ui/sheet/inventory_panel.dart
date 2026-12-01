import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../items/item_editor.dart';
import '../widgets/rule_term.dart';

/// Espaços de equipamento (cabeça, capa, armadura, mãos, pés...) e a lista
/// do inventário, com carga e itens investidos (PF2e/SF2e).
class InventoryPanel extends StatelessWidget {
  const InventoryPanel({
    super.key,
    required this.engine,
    required this.character,
    required this.onChanged,
  });

  final RulesEngine engine;
  final Character character;
  final VoidCallback onChanged;

  static const _icons = <String, IconData>{
    'head': Icons.face_retouching_natural,
    'neck': Icons.diamond_outlined,
    'cloak': Icons.dry_cleaning_outlined,
    'armor': Icons.shield_outlined,
    'hands': Icons.back_hand_outlined,
    'feet': Icons.hiking,
    'belt': Icons.horizontal_rule,
    'ring': Icons.radio_button_unchecked,
    'mainHand': Icons.gavel,
    'offHand': Icons.front_hand_outlined,
  };

  String get _unit => engine.inventoryCfg['weightUnit'] as String? ?? '';

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = engine;
    final c = character;
    final load = e.carriedLoad(c);
    final (encumbered, max) = e.capacity(c);
    final over = max != null && load > max;
    final heavy = encumbered != null && load > encumbered;
    final unit = s.language == AppLanguage.en
        ? (e.inventoryCfg['weightUnitEn'] as String? ?? _unit)
        : _unit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final slot in e.equipmentSlots)
              Builder(builder: (tileContext) => _slotTile(tileContext, slot)),
          ],
        ),
        const SizedBox(height: 12),
        RuleTooltip(
          title: s.t('inv.load'),
          explanation: s.pick(e.inventoryCfg['rules']),
          child: Row(children: [
            Icon(Icons.backpack_outlined,
                size: 18, color: over ? HubColors.ember : (heavy ? HubColors.gold : HubColors.textMuted)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${s.t('inv.load')}: ${_fmt(load)}${max != null ? ' / ${_fmt(max)}' : ''} $unit'
                '${over ? ' · ${s.t('inv.over')}' : heavy ? ' · ${s.t('inv.encumbered')}' : ''}',
                style: TextStyle(color: over || heavy ? HubColors.ember : HubColors.textMuted),
              ),
            ),
            if (e.maxInvested > 0)
              Text(s.t('inv.investedCount', {'n': '${e.investedCount(c)}', 'max': '${e.maxInvested}'}),
                  style: TextStyle(
                      color: e.investedCount(c) > e.maxInvested ? HubColors.ember : HubColors.textMuted)),
          ]),
        ),
        const SizedBox(height: 6),
        for (final item in c.inventory) _itemRow(context, item, unit),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              final item = await editItem(context, engine: e, unit: unit);
              if (item != null) {
                c.inventory.add(item);
                onChanged();
              }
            },
            icon: const Icon(Icons.add),
            label: Text(s.t('inv.add')),
          ),
        ),
      ],
    );
  }

  static String _fmt(num v) => v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);

  Widget _slotTile(BuildContext context, Map<String, dynamic> slot) {
    final s = context.strings;
    final e = engine;
    final c = character;
    final id = slot['id'] as String;
    final isArmor = slot['special'] == 'armor' && e.hasArmorRules;
    final item = c.item(c.equipped[id]);
    final armor = isArmor ? e.armorOf(c) : null;
    final armorItem = isArmor ? e.armorItemOf(c) : null;
    final label = isArmor
        ? (armorItem != null
            ? '${armorItem['name']}'
            : armor == null
                ? s.t('armor.none')
                : s.pick(armor['name']))
        : (item == null ? s.t('inv.empty') : '${item['name']}');
    final filled = isArmor ? armor != null : item != null;

    Future<void> pick() async {
      final box = context.findRenderObject() as RenderBox?;
      final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
      final origin = box?.localToGlobal(Offset.zero, ancestor: overlay) ?? Offset.zero;
      final position = RelativeRect.fromRect(
        origin & (box?.size ?? Size.zero),
        Offset.zero & overlay.size,
      );
      if (isArmor) {
        final chosen = await showMenu<String>(
          context: context,
          position: position,
          items: [
            PopupMenuItem(value: '', child: Text(s.t('armor.none'))),
            // Armaduras do inventário (inclusive mágicas) primeiro.
            for (final i in c.inventory.where((i) => i['kind'] == 'armor'))
              PopupMenuItem(
                value: 'item:${i['id']}',
                child: Text('${i['name']}', style: const TextStyle(color: HubColors.gold)),
              ),
            for (final a in e.armorItems)
              PopupMenuItem(value: 'base:${a['id']}', child: Text(s.pick(a['name']))),
          ],
        );
        if (chosen == null) return;
        if (chosen.startsWith('item:')) {
          e.equip(c, 'armor', chosen.substring(5));
          c.armorId = null;
        } else {
          c.equipped.remove('armor');
          c.armorId = chosen.isEmpty ? null : chosen.substring(5);
        }
      } else {
        final chosen = await showMenu<String>(
          context: context,
          position: position,
          items: [
            PopupMenuItem(value: '', child: Text(s.t('inv.unequip'))),
            for (final i in c.inventory)
              PopupMenuItem(value: i['id'] as String, child: Text('${i['name']}')),
          ],
        );
        if (chosen == null) return;
        e.equip(c, id, chosen.isEmpty ? null : chosen);
      }
      onChanged();
    }

    return Tooltip(
      message: s.pick(slot['name']),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: pick,
        child: Container(
          width: 128,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: HubColors.panelLight.withValues(alpha: filled ? 0.7 : 0.3),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: HubColors.gold.withValues(alpha: filled ? 0.7 : 0.25)),
          ),
          child: Row(children: [
            Icon(_icons[slot['icon']] ?? Icons.inventory_2_outlined,
                size: 20, color: filled ? HubColors.gold : HubColors.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.pick(slot['name']).split(' (').first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: HubColors.textMuted)),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: filled ? HubColors.text : HubColors.textMuted)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _itemRow(BuildContext context, Map<String, dynamic> item, String unit) {
    final s = context.strings;
    final e = engine;
    final c = character;
    final id = item['id'] as String;
    final qty = (item['qty'] as num?)?.toInt() ?? 1;
    final slotId = c.equipped.entries.where((x) => x.value == id).map((x) => x.key).firstOrNull;
    final slot = e.equipmentSlots.where((x) => x['id'] == slotId).firstOrNull;
    final details = [
      if (item['kind'] != null) describeItem(s, e, item),
      if (item['weight'] != null) '${_fmt(item['weight'] as num)} $unit',
      if ((item['acBonus'] as num? ?? 0) != 0) '+${item['acBonus']} CA',
      if (slot != null) s.pick(slot['name']).split(' (').first,
      if (item['invested'] == true) s.t('inv.invested'),
    ].join(' · ');

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final edited = await editItem(context, engine: e, unit: unit, initial: item);
        if (edited == null) return;
        if (edited['_delete'] == true) {
          e.removeItem(c, id);
        } else {
          // Mantém os dados do criador de itens (tipo, base, runas, efeitos).
          for (final k in const ['weight', 'acBonus', 'notes', 'invested']) {
            item.remove(k);
          }
          item.addAll(edited);
        }
        onChanged();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove, size: 16),
            onPressed: () {
              if (qty <= 1) {
                e.removeItem(c, id);
              } else {
                item['qty'] = qty - 1;
              }
              onChanged();
            },
          ),
          SizedBox(width: 24, child: Text('$qty', textAlign: TextAlign.center)),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add, size: 16),
            onPressed: () {
              item['qty'] = qty + 1;
              onChanged();
            },
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${item['name']}',
                  style: TextStyle(color: slot != null ? HubColors.gold : HubColors.text)),
              if (details.isNotEmpty)
                Text(details, style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
            ]),
          ),
        ]),
      ),
    );
  }
}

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
              child: Text(s.t('saves.delete'), style: const TextStyle(color: HubColors.ember)),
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
