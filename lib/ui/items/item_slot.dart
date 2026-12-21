import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../core/platform.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../../rules/character.dart';
import 'item_compendium.dart' show pickCatalogItem;
import '../../rules/item_tier.dart';
import 'item_aura.dart';
import 'item_editor.dart' show itemIcon, describeItem, itemKinds, CampaignItems, ItemEditorDialog;

export 'item_aura.dart';

/// Quadrado de inventário (mochila, baú do viajante, baús do mapa): ícone do
/// item, quantidade e marca de item mágico/raro. Vazio = espaço livre.
class ItemSlot extends StatelessWidget {
  const ItemSlot({
    super.key,
    required this.engine,
    this.item,
    this.size = 54,
    this.selected = false,
    this.highlight = false,
  });

  final RulesEngine engine;
  final Map<String, dynamic>? item;
  final double size;
  final bool selected;

  /// Algo arrastado está por cima (pode soltar aqui).
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final it = item;
    final qty = (it?['qty'] as num?)?.toInt() ?? 1;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: highlight
            ? HubColors.gold.withValues(alpha: 0.2)
            : (it != null && selected ? HubColors.gold.withValues(alpha: 0.18) : Colors.black26),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: HubColors.gold.withValues(alpha: it != null ? 0.45 : 0.12)),
      ),
      child: it == null
          ? null
          : Stack(alignment: Alignment.center, children: [
              ItemAura(item: it, size: size - 2),
              customItemIcon(it, size * 0.62) ?? Icon(itemIcon(it), color: HubColors.gold, size: size * 0.48),
              if (qty > 1)
                Positioned(
                  right: 3,
                  bottom: 1,
                  child: Text('$qty', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: HubColors.text)),
                ),
              // Mestre: marca dos itens que os jogadores ainda não identificaram.
              if (ItemView.isDm && isUnidentified(it))
                const Positioned(top: 1, left: 3, child: Icon(Icons.help_outline, size: 11, color: HubColors.textMuted)),
            ]),
    );
  }
}

/// Dica do item ao passar o mouse (no celular o toque abre o menu).
Widget itemTooltip(AppStrings s, RulesEngine e, Map<String, dynamic> item, Widget child) => Tooltip(
      triggerMode: isMobile ? TooltipTriggerMode.manual : null,
      waitDuration: const Duration(milliseconds: 350),
      richMessage: TextSpan(children: [
        TextSpan(text: '${shownItemName(s, item)}\n', style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
        TextSpan(text: itemDetailsFor(s, item, () => [describeItem(s, e, item), if ((item['notes'] as String?)?.isNotEmpty ?? false) '${item['notes']}'].join('\n'))),
      ]),
      child: child,
    );

/// Itens de um recipiente distribuídos nos [cells] espaços: cada um no seu
/// `cell` (se livre) e os outros no primeiro espaço vazio. Não grava nada.
Map<int, Map<String, dynamic>> slotLayout(Iterable<Map<String, dynamic>> items, int cells) {
  final out = <int, Map<String, dynamic>>{};
  final loose = <Map<String, dynamic>>[];
  for (final i in items) {
    final pos = (i['cell'] as num?)?.toInt();
    if (pos != null && pos >= 0 && pos < cells && !out.containsKey(pos)) {
      out[pos] = i;
    } else {
      loose.add(i);
    }
  }
  var next = 0;
  for (final i in loose) {
    while (out.containsKey(next)) {
      next++;
    }
    out[next] = i;
  }
  return out;
}

/// Mestre: escolher um item para pôr numa ficha ou baú: do sistema, dos
/// itens salvos da campanha ou criado agora (fica salvo na biblioteca).
Future<Map<String, dynamic>?> pickItemToAdd(BuildContext context, RulesEngine e) async {
  final s = context.strings;
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(s.t('inv.addTitle')),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'system'),
          child: ListTile(leading: const Icon(Icons.inventory_2_outlined), title: Text(s.t('inv.fromSystem'))),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'saved'),
          child: ListTile(
            leading: const Icon(Icons.bookmark_outline),
            title: Text(s.t('inv.fromSaved')),
            subtitle: Text(s.t('inv.savedCount', {'n': '${CampaignItems.library.length}'})),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'new'),
          child: ListTile(leading: const Icon(Icons.auto_fix_high), title: Text(s.t('inv.createNew'))),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;
  switch (choice) {
    case 'system':
      return pickCatalogItem(context, engine: e);
    case 'saved':
      return _pickSaved(context, e);
    default:
      final created = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ItemEditorDialog(engine: e));
      if (created != null) {
        CampaignItems.library.add({...created, 'id': Character.newId()});
        CampaignItems.onChanged();
      }
      return created;
  }
}

/// Itens customizados salvos, agrupados por classificação.
Future<Map<String, dynamic>?> _pickSaved(BuildContext context, RulesEngine e) {
  final s = context.strings;
  final lib = CampaignItems.library;
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('inv.fromSaved')),
      content: SizedBox(
        width: 460,
        height: 480,
        child: lib.isEmpty
            ? Center(child: Text(s.t('item.none'), textAlign: TextAlign.center))
            : ListView(children: [
                for (final kind in itemKinds.where((k) => lib.any((i) => (i['kind'] ?? 'gear') == k))) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
                    child: Text(s.t('item.kind.$kind'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
                  ),
                  for (final it in lib.where((i) => (i['kind'] ?? 'gear') == kind))
                    ListTile(
                      dense: true,
                      leading: itemIconWidget(it),
                      title: Text('${it['name']}'),
                      subtitle: Text(describeItem(s, e, it), maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => Navigator.pop(ctx, it),
                    ),
                ],
              ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel')))],
    ),
  );
}
