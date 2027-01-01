import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dice.dart';
import '../../core/l10n.dart';
import '../../core/platform.dart';
import '../../rules/character.dart';
import '../../rules/item_rules.dart';
import '../../rules/item_tier.dart';
import '../../rules/rules_engine.dart';
import '../../rules/ammo.dart' show AmmoRules, isMagicAmmo;
import '../hotbar/ammo_check.dart' show showAmmoCheck;
import '../items/item_compendium.dart';
import '../items/item_editor.dart';
import '../items/item_slot.dart';
import '../items/stash_ui.dart';
import '../widgets/action_icon.dart';
import '../widgets/rule_term.dart';
import 'item_quick_editor.dart';
import 'proficiency_view.dart';
import '../widgets/safe_build.dart';
import '../../rules/rest_rules.dart';
import 'sheet_style.dart';

const _green = Color(0xFF4CD964);

/// Inventário em grade (estilo BG3/Minecraft): os itens aparecem como ícones
/// nos quadrados, com detalhes ao passar o mouse (ou ao tocar no celular).
/// Arrastando um item, os espaços de equipamento que o aceitam brilham verde.
class InventoryGrid extends StatefulWidget {
  const InventoryGrid({
    super.key,
    required this.engine,
    required this.character,
    required this.onChanged,
    this.isDm = true,
  });

  final RulesEngine engine;
  final Character character;
  final VoidCallback onChanged;
  final bool isDm;

  /// Em turnos/combate, trocar o que está equipado gasta uma ação. A mesa
  /// define esta função: devolve false se não dá (não é a vez, sem ações).
  static bool Function(Character c)? spendEquip;

  /// Arremessar um item: a mesa gasta a ação, mira e rola o ataque, e chama
  /// [consume] quando o item sai da mão (acertando ou não).
  static void Function(Character c, Attack attack, String label, VoidCallback consume)? throwItem;

  /// Descartar com o token no mapa: o item cai no chão da casa dele
  /// (a campanha liga; false = só some).
  static bool Function(Character c, Map<String, dynamic> item)? dropItem;

  @override
  State<InventoryGrid> createState() => _InventoryGridState();
}

class _InventoryGridState extends State<InventoryGrid> {
  Map<String, dynamic>? _dragging;
  String? _selectedId;

  RulesEngine get e => widget.engine;
  Character get c => widget.character;

  static const double cell = 54;

  String get _unit {
    final s = context.strings;
    return s.language == AppLanguage.en
        ? (e.inventoryCfg['weightUnitEn'] as String? ?? e.inventoryCfg['weightUnit'] as String? ?? '')
        : (e.inventoryCfg['weightUnit'] as String? ?? '');
  }

  bool _isEquipped(String id) => c.equipped.containsValue(id);

  /// Itens na mochila (não equipados), cada um na sua casa da grade.
  Map<int, Map<String, dynamic>> _gridItems(int cells) {
    final out = <int, Map<String, dynamic>>{};
    final loose = <Map<String, dynamic>>[];
    for (final i in c.inventory) {
      if (_isEquipped(i['id'] as String)) continue;
      // Carregador/bateria dentro da arma: está na arma, não na mochila.
      if (i['installedIn'] != null && c.item(i['installedIn'] as String?) != null) continue;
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
      i['cell'] = next;
    }
    return out;
  }

  void _equip(Map<String, dynamic> slot, Map<String, dynamic> item) {
    final id = item['id'] as String;
    if (c.equipped[slot['id']] == id) return;
    // Mãos: arma de duas mãos não deixa usar escudo (a não ser com mais braços).
    final problem = e.handsProblem(c, slot['id'] as String, item);
    if (problem != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t(problem))));
      return;
    }
    if (!(InventoryGrid.spendEquip?.call(c) ?? true)) return;
    if (slot['special'] == 'armor' && e.hasArmorRules) c.armorId = null;
    e.equip(c, slot['id'] as String, id);
    item.remove('cell');
    widget.onChanged();
    setState(() {});
  }

  /// Munição arrastada para a arma: carrega (em combate gasta 1 ação, como
  /// trocar o equipamento) e mostra quantos disparos entraram.
  bool _loadByDrag(Map<String, dynamic> ammo, Map<String, dynamic>? weapon) {
    if (weapon == null || !e.canLoadWith(c, weapon, ammo)) return false;
    if (!(InventoryGrid.spendEquip?.call(c) ?? true)) return true;
    final n = e.loadWith(c, weapon, ammo);
    final s = context.strings;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(s.t('ammo.loadedDrag', {'w': s.pick(weapon['name']), 'n': '$n'})), duration: const Duration(seconds: 2)));
    widget.onChanged();
    setState(() {});
    return true;
  }

  void _toCell(Map<String, dynamic> item, int cellIndex, Map<int, Map<String, dynamic>> grid) {
    if (_loadByDrag(item, grid[cellIndex])) return;
    final id = item['id'] as String;
    if (_isEquipped(id) && !(InventoryGrid.spendEquip?.call(c) ?? true)) return;
    c.equipped.removeWhere((_, v) => v == id);
    final other = grid[cellIndex];
    if (other != null && other['id'] != id) other['cell'] = item['cell'];
    item['cell'] = cellIndex;
    widget.onChanged();
    setState(() {});
  }

  /// Dinheiro: uma caixa por moeda (PF: cobre, prata, ouro, platina; SF: créditos).
  Widget _money(AppStrings s) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Icon(Icons.payments_outlined, size: 18, color: context.palette.accent),
          Text(s.t('inv.money'), style: TextStyle(color: context.palette.inkMuted)),
          for (final u in e.currencyUnits)
            SizedBox(
              width: 92,
              child: TextFormField(
                key: ValueKey('money-${c.id}-${u['id']}-${c.money[u['id']] ?? 0}'),
                initialValue: '${c.money['${u['id']}'] ?? 0}',
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  isDense: true,
                  labelText: s.pick(u['name']),
                  suffixText: s.pick(u['abbr']),
                ),
                onChanged: (v) {
                  final n = int.tryParse(v) ?? 0;
                  if (n == 0) {
                    c.money.remove('${u['id']}');
                  } else {
                    c.money['${u['id']}'] = n;
                  }
                  widget.onChanged();
                },
              ),
            ),
        ]),
      );

  String _details(AppStrings s, Map<String, dynamic> item) => itemDetailsFor(s, item, () => _fullDetails(s, item));

  String _fullDetails(AppStrings s, Map<String, dynamic> item) => [
        describeItem(s, e, item),
        if (item['weight'] != null) '${item['weight']} $_unit',
        if (item['invested'] == true) s.t('inv.invested'),
        if (fieldText(item['notes']).isNotEmpty) fieldText(item['notes']),
      ].join('\n');

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final grid = (e.inventoryCfg['grid'] as Map?) ?? const {};
    final cols = (grid['columns'] as num?)?.toInt() ?? 8;
    final minRows = (grid['rows'] as num?)?.toInt() ?? 5;
    // Equipáveis nunca empilham: separa pilhas antigas (uma casa por item).
    // Pesos antigos do compêndio (libras) passam para a unidade da ficha.
    if (e.splitEquippableStacks(c)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onChanged());
    }
    final rows = ((c.inventory.length + cols) / cols).ceil().clamp(minRows, 40);
    final items = _gridItems(cols * rows);
    final load = e.carriedLoad(c);
    final (encumbered, max) = e.capacity(c);
    final over = max != null && load > max;
    final heavy = encumbered != null && load > encumbered;
    final selected = c.item(_selectedId);

    final slots = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AcLine(engine: e, character: c),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final slot in e.equipmentSlots) _slot(context, slot)],
      ),
    ]);

    final bag = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.backpack_outlined, size: 18, color: over || heavy ? context.palette.danger : context.palette.accent),
        const SizedBox(width: 6),
        Expanded(
          child: RuleTooltip(
            title: s.t('inv.load'),
            explanation: s.pick(e.inventoryCfg['rules']),
            child: Text(
              '${s.t('inv.load')}: ${_fmt(load)}${max != null ? ' / ${_fmt(max)}' : ''} $_unit'
              '${encumbered != null ? ' · ${s.t('inv.encumberedAt', {'n': _fmt(encumbered)})}' : ''}'
              '${over ? ' · ${s.t('inv.over')}' : heavy ? ' · ${s.t('inv.encumbered')}' : ''}',
              style: TextStyle(color: over || heavy ? context.palette.danger : context.palette.inkMuted),
            ),
          ),
        ),
        if (e.maxInvested > 0)
          Text('${s.t('inv.investedCount', {'n': '${e.investedCount(c)}', 'max': '${e.maxInvested}'})} · ${s.t('inv.investsToday', {'n': '${e.investsToday(c)}'})}',
              style: TextStyle(color: context.palette.inkMuted)),
        // Só o mestre põe itens novos; jogadores recebem do mestre ou compram na criação.
        if (widget.isDm)
          IconButton(
            tooltip: s.t('inv.add'),
            icon: Icon(Icons.add_box_outlined, color: context.palette.accent),
            onPressed: _add,
          ),
      ]),
      if (e.currencyUnits.isNotEmpty) _money(s),
      const SizedBox(height: 6),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: cols * (cell + 4),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (var i = 0; i < cols * rows; i++) _gridCell(context, i, items),
          ]),
        ),
      ),
      if (selected != null) _detailCard(s, selected),
    ]);

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth > 760;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 290, child: slots),
                const SizedBox(width: 16),
                Expanded(child: bag),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [slots, const SizedBox(height: 16), bag]),
      );
    });
  }

  static String _fmt(num v) => v.isInfinite ? '∞' : (v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1));

  // ---------------------------------------------------------------- Espaços de equipamento

  Widget _slot(BuildContext context, Map<String, dynamic> slot) {
    final s = context.strings;
    final id = slot['id'] as String;
    final isArmor = slot['special'] == 'armor' && e.hasArmorRules;
    final item = c.item(c.equipped[id]);
    final baseArmor = isArmor && item == null ? e.armorOf(c) : null;
    final label = item != null
        ? shownItemName(s, item)
        : baseArmor != null
            ? s.pick(baseArmor['name'])
            : s.t('inv.empty');
    final glow = _dragging != null && e.canEquip(slot, _dragging!, c);

    return DragTarget<Map<String, dynamic>>(
      onWillAcceptWithDetails: (d) => e.canEquip(slot, d.data, c) || (item != null && e.canLoadWith(c, item, d.data)),
      onAcceptWithDetails: (d) {
        if (!_loadByDrag(d.data, item)) _equip(slot, d.data);
      },
      builder: (context, candidates, rejected) {
        final hovering = candidates.isNotEmpty;
        final tile = AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 138,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: (hovering ? _green : context.palette.surface).withValues(alpha: hovering ? 0.3 : (item != null ? 0.7 : 0.35)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: glow ? _green : (rejected.isNotEmpty ? context.palette.danger : context.palette.accent.withValues(alpha: item != null ? 0.7 : 0.25)),
              width: glow ? 2 : 1,
            ),
            boxShadow: glow ? [BoxShadow(color: _green.withValues(alpha: 0.55), blurRadius: 14)] : null,
          ),
          child: Row(children: [
            // Equipado continua com o próprio ícone; luz acesa ganha a lâmpada.
            if (item != null)
              LitBadge(lit: lightOf(item)?.lit ?? false, child: itemIconWidget(item, size: 22))
            else
              Icon(itemIcon({'tags': e.slotAccepts(slot)}), size: 22, color: baseArmor != null ? context.palette.accent : context.palette.inkMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.pick(slot['name']).split(' (').first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: context.palette.inkMuted)),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: item != null ? context.palette.ink : context.palette.inkMuted)),
              ]),
            ),
          ]),
        );
        final interactive = InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _slotMenu(context, slot),
          child: tile,
        );
        if (item == null) return interactive;
        // Item equipado também pode ser arrastado de volta para a mochila.
        return _draggable(item, interactive, s);
      },
    );
  }

  /// Opções da fonte de luz: apagar; ligar (cristal/lanterna); reacender a
  /// chama (gasta 1 óleo e precisa de isqueiro).
  List<PopupMenuEntry<String>> _lightEntries(AppStrings s, Map<String, dynamic>? item) {
    final l = item == null ? null : lightOf(item);
    if (l == null) return const [];
    final canRelight = c.inventory.any(isOilItem) && c.inventory.any(isLighterItem);
    PopupMenuItem<String> row(String v, IconData icon, String label, {bool enabled = true}) => PopupMenuItem<String>(
          value: v,
          enabled: enabled,
          height: 38,
          child: Row(children: [
            Icon(icon, size: 18, color: enabled ? const Color(0xFFFFD27A) : context.palette.inkMuted),
            const SizedBox(width: 10),
            Expanded(child: Text(label)),
          ]),
        );
    return [
      if (l.lit)
        row('light:off', Icons.lightbulb_outline, s.t('light.off'))
      else if (!l.flame)
        row('light:on', Icons.lightbulb, s.t('light.on'))
      else
        row('light:relight', Icons.local_fire_department, s.t(canRelight ? 'light.relight' : 'light.needOil'), enabled: canRelight),
      const PopupMenuDivider(),
    ];
  }

  bool _lightAction(AppStrings s, String chosen, Map<String, dynamic>? item) {
    if (!chosen.startsWith('light:') || item == null) return false;
    switch (chosen) {
      case 'light:off':
        setLit(item, false);
      case 'light:on':
        setLit(item, true);
      case 'light:relight':
        if (!relightWithOil(c, item)) return true;
    }
    // Acender revela quem estava escondido.
    if (lightOf(item)?.lit ?? false) c.tags.remove('hiding');
    widget.onChanged();
    setState(() {});
    return true;
  }

  Future<void> _slotMenu(BuildContext context, Map<String, dynamic> slot) async {
    final s = context.strings;
    final id = slot['id'] as String;
    final isArmor = slot['special'] == 'armor' && e.hasArmorRules;
    final box = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final origin = box?.localToGlobal(Offset.zero, ancestor: overlay) ?? Offset.zero;
    final candidates = c.inventory.where((i) => e.canEquip(slot, i, c)).toList();
    final chosen = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(origin & (box?.size ?? Size.zero), Offset.zero & overlay.size),
      items: [
        ..._lightEntries(s, c.item(c.equipped[id])),
        PopupMenuItem(value: '', child: Text(s.t('inv.unequip'))),
        for (final i in candidates)
          PopupMenuItem(value: 'item:${i['id']}', child: Text('${i['name']}', style: TextStyle(color: context.palette.accent))),
        if (isArmor)
          for (final a in e.armorItems) PopupMenuItem(value: 'base:${a['id']}', child: Text(s.pick(a['name']))),
      ],
    );
    if (chosen == null) return;
    if (_lightAction(s, chosen, c.item(c.equipped[id]))) return;
    if (chosen.startsWith('item:')) {
      final item = c.item(chosen.substring(5));
      if (item != null) _equip(slot, item);
      return;
    }
    if (c.equipped.containsKey(id) && !(InventoryGrid.spendEquip?.call(c) ?? true)) return;
    e.equip(c, id, null);
    if (isArmor) c.armorId = chosen.startsWith('base:') ? chosen.substring(5) : null;
    widget.onChanged();
    setState(() {});
  }

  // ---------------------------------------------------------------- Mochila

  Widget _gridCell(BuildContext context, int index, Map<int, Map<String, dynamic>> items) {
    final s = context.strings;
    final item = items[index];
    return DragTarget<Map<String, dynamic>>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (d) => _toCell(d.data, index, items),
      builder: (context, candidates, _) {
        final box = ItemSlot(
          engine: e,
          item: item,
          size: cell,
          selected: item != null && item['id'] == _selectedId,
          highlight: candidates.isNotEmpty,
        );
        if (item == null) return box;
        return _draggable(
            item,
            GestureDetector(
              onTap: () {
                setState(() => _selectedId = item['id'] as String);
                _cellMenu(context, item);
              },
              child: box,
            ),
            s);
      },
    );
  }

  /// Item arrastável com dica (passar o mouse no desktop, tocar no celular).
  Widget _draggable(Map<String, dynamic> item, Widget child, AppStrings s) {
    final tooltip = Tooltip(
      // No celular o toque abre o menu do item (a descrição está nele).
      triggerMode: isMobile ? TooltipTriggerMode.manual : null,
      waitDuration: const Duration(milliseconds: 350),
      richMessage: TextSpan(children: [
        TextSpan(text: '${shownItemName(s, item)}\n', style: TextStyle(fontWeight: FontWeight.w700, color: context.palette.accent)),
        TextSpan(text: _details(s, item)),
      ]),
      child: child,
    );
    final feedback = Material(
      color: Colors.transparent,
      child: Container(
        width: cell,
        height: cell,
        decoration: BoxDecoration(
          color: context.palette.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _green, width: 2),
          boxShadow: [BoxShadow(color: _green.withValues(alpha: 0.5), blurRadius: 12)],
        ),
        child: itemIconWidget(item, size: 28),
      ),
    );
    void start() => setState(() => _dragging = item);
    void end() => setState(() => _dragging = null);
    // Toque: segurar para arrastar (assim a rolagem continua funcionando).
    return isMobile
        ? LongPressDraggable<Map<String, dynamic>>(
            data: item,
            feedback: feedback,
            onDragStarted: start,
            onDragEnd: (_) => end(),
            childWhenDragging: Opacity(opacity: 0.3, child: child),
            child: tooltip,
          )
        : Draggable<Map<String, dynamic>>(
            data: item,
            feedback: feedback,
            onDragStarted: start,
            onDragEnd: (_) => end(),
            childWhenDragging: Opacity(opacity: 0.3, child: child),
            child: tooltip,
          );
  }

  /// Usa um item de cura: cura PV, dá PV temporários e/ou trata ferimentos
  /// (remove a condição Ferido). Consumíveis gastam uma unidade.
  void _useItem(AppStrings s, Map<String, dynamic> item) {
    final id = item['id'];
    final summary = applyItemUse(s, e, c, item);
    if (!c.inventory.any((x) => x['id'] == id) && _selectedId == id) _selectedId = null;
    widget.onChanged();
    setState(() {});
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text('${c.name} · ${item['name']}: $summary')));
  }

  /// Tira uma unidade do item (a última some do inventário).
  void _takeOne(Map<String, dynamic> item) {
    takeOneItem(e, c, item);
    if (!c.inventory.any((x) => x['id'] == item['id']) && _selectedId == item['id']) _selectedId = null;
  }

  Widget _detailCard(AppStrings s, Map<String, dynamic> item) {
    final qty = (item['qty'] as num?)?.toInt() ?? 1;
    // Equipáveis não empilham; só o mestre aumenta a pilha.
    final stackable = !e.isEquippable(item);
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          itemIconWidget(item, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(shownItemName(s, item), style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(_details(s, item), style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
              Wrap(spacing: 4, children: [
                for (final t in e.itemTags(item))
                  Chip(visualDensity: VisualDensity.compact, label: Text(s.t('tag.$t'), style: const TextStyle(fontSize: 10))),
              ]),
              if (e.canConsume(item))
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.healing, size: 18),
                    label: Text(s.t((item['use'] as Map?)?['treatWounds'] == true ? 'inv.treatWounds' : 'inv.consume')),
                    onPressed: () => _useItem(s, item),
                  ),
                ),
            ]),
          ),
          Column(children: [
            if (stackable)
              Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove, size: 16),
                  onPressed: () {
                    _takeOne(item);
                    widget.onChanged();
                    setState(() {});
                  },
                ),
                Text('$qty'),
                if (widget.isDm)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add, size: 16),
                    onPressed: () => _addToStack(item, 1),
                  ),
              ]),
            TextButton(onPressed: () => _edit(item), child: Text(s.t('inv.edit'))),
          ]),
        ]),
      ),
    );
  }

  /// Mestre: item do sistema, item customizado salvo ou um novo (que fica
  /// salvo na aba de itens customizados para reutilizar).
  Future<void> _add() async {
    if (!widget.isDm) return;
    final item = await pickItemToAdd(context, e);
    if (item == null || !mounted) return;
    c.inventory.add({...item, 'id': Character.newId(), 'gift': Character.newId()});
    widget.onChanged();
    setState(() {});
  }

  // ---------------------------------------------------------------- Menu do item

  /// Um clique no item: consumir, equipar, arremessar, descartar, descrição
  /// e voltar. O mestre também aumenta a pilha ou remove o item.
  Future<void> _cellMenu(BuildContext context, Map<String, dynamic> item) async {
    final s = context.strings;
    final tool = (item['use'] as Map?)?['treatWounds'] == true;
    // Arma com dano nunca é "consumida": a que se gasta (bomba) ataca.
    final strike = e.spentOnAttack(item);
    // Item chave: não pesa, não sai do inventário nem é gasto (só o mestre tira).
    final key = item['key'] == true;
    final consumable = !key && (tool || e.canConsume(item));
    final slot = _bestSlot(item);
    final shared = SharedInventory.current;
    final qty = (item['qty'] as num?)?.toInt() ?? 1;
    final sharedColor = shared != null && !shared.exploring ? context.palette.inkMuted : null;
    final box = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final origin = box?.localToGlobal(Offset.zero, ancestor: overlay) ?? Offset.zero;
    PopupMenuItem<String> entry(String value, IconData icon, String label, {Widget? trailing, Color? color}) =>
        PopupMenuItem<String>(
          value: value,
          height: 38,
          child: Row(children: [
            Icon(icon, size: 18, color: color ?? context.palette.accent),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: TextStyle(color: color))),
            ?trailing,
          ]),
        );
    final chosen = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(origin & (box?.size ?? Size.zero), Offset.zero & overlay.size),
      items: [
        PopupMenuItem<String>(
          enabled: false,
          height: 30,
          child: Text(shownItemName(s, item), style: TextStyle(fontWeight: FontWeight.w800, color: context.palette.accent)),
        ),
        ..._lightEntries(s, item),
        // Munição especial: um disparo da arma equipada (some ao confirmar).
        if (isMagicAmmo(item))
          entry('shoot', Icons.gps_fixed, s.t('inv.shoot'), trailing: const TurnResourceIcon(kind: 'action', available: true, size: 18)),
        // Item de leitura (anotação, carta, livro): "Ler" primeiro.
        if (item['kind'] == 'reading') entry('read', Icons.menu_book, s.t('inv.read')),
        if (consumable)
          entry('consume', tool ? Icons.healing : Icons.restaurant_menu, s.t(tool ? 'inv.treatWounds' : 'inv.consume')),
        if (key)
          PopupMenuItem<String>(
            enabled: false,
            height: 26,
            child: Row(children: [
              Icon(Icons.vpn_key, size: 14, color: context.palette.accent),
              const SizedBox(width: 6),
              Text(s.t('item.keyItem'), style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
            ]),
          ),
        if (strike && !key)
          entry('strike', Icons.gps_fixed, s.t('inv.strike'),
              trailing: const TurnResourceIcon(kind: 'action', available: true, size: 18)),
        if (slot != null)
          entry('equip', Icons.back_hand_outlined, s.t('inv.equipIn', {'slot': s.pick(slot['name']).split(' (').first})),
        // Arma à distância: verificar munição (estado e munição mágica).
        if (item['kind'] == 'weapon' && e.weaponBase(item['baseId'])?['ranged'] == true && e.ammoFamilyOf(item) != null)
          entry('ammo', Icons.my_location, s.t('ammo.check')),
        if (!key) ...[
          entry('throw', Icons.sports_handball, s.t('inv.throw'),
              trailing: const TurnResourceIcon(kind: 'action', available: true, size: 18)),
          entry('discard', Icons.delete_outline, s.t('inv.discard')),
        ],
        entry('describe', Icons.info_outline, s.t('inv.describe')),
        // Inventório compartilhado: só na exploração (o mestre revalida).
        if (shared != null && shared.controlsChar(c) && !key) ...[
          const PopupMenuDivider(),
          if (qty > 1) entry('split', Icons.call_split, s.t('stash.split'), color: sharedColor),
          entry('give', Icons.volunteer_activism_outlined, s.t('stash.give'), color: sharedColor),
          if (qty > 1) entry('distribute', Icons.groups_outlined, s.t('stash.distribute'), color: sharedColor),
          entry('stash', Icons.inventory_outlined, s.t('stash.toStash'), color: sharedColor),
        ],
        if (widget.isDm) ...[
          const PopupMenuDivider(),
          entry('tier', Icons.auto_awesome, s.t('item.tierPick', {'tier': s.t(tierKey(itemTier(item)))})),
          if (isUnidentified(item))
            entry('reveal', Icons.visibility_outlined, s.t('item.reveal'))
          else
            entry('hideId', Icons.help_outline, s.t('item.markUnidentified')),
          if (!e.isEquippable(item)) entry('stack', Icons.add_circle_outline, s.t('inv.addStack')),
          entry('remove', Icons.delete_forever, s.t('inv.removeItem'), color: context.palette.danger),
        ],
        const PopupMenuDivider(),
        entry('back', Icons.arrow_back, s.t('inv.back'), color: context.palette.inkMuted),
      ],
    );
    if (!mounted) return;
    if (chosen != null && _lightAction(s, chosen, item)) return;
    switch (chosen) {
      case 'shoot':
        _shootMagic(s, item);
      case 'read':
        // Anotações dadas antes da 1.13.2.0 perderam as páginas: recupera
        // do modelo da biblioteca da mesa.
        if (((item['pages'] as List?) ?? const []).isEmpty) {
          final model = CampaignItems.library.where((m) => m['id'] == item['compendiumId'] && m['pages'] is List).firstOrNull;
          if (model != null) {
            item['pages'] = List.of(model['pages'] as List);
            widget.onChanged();
          }
        }
        await showReadingItem(this.context, item);
      case 'consume':
        _useItem(s, item);
      case 'equip':
        _equip(slot!, item);
      case 'ammo':
        await showAmmoCheck(this.context, engine: e, character: c, weapon: item);
        widget.onChanged();
        if (mounted) setState(() {});
      case 'throw':
        _throw(s, item);
      case 'strike':
        _throw(s, item, strike: true);
      case 'discard':
        await _discard(s, item);
      case 'describe':
        await _itemMenu(item);
      case 'split' || 'give' || 'distribute' || 'stash':
        if (shared != null && context.mounted) await runItemTransfer(context, shared: shared, from: c, item: item, action: chosen!);
        if (mounted) setState(() {});
      case 'tier':
        final t = await pickItemTier(this.context, item);
        if (t != null && mounted) {
          setItemTier(item, t.$1);
          widget.onChanged();
          setState(() {});
        }
      case 'reveal' || 'hideId':
        setIdentified(item, chosen == 'reveal');
        widget.onChanged();
        setState(() {});
      case 'stack':
        await _askStack(s, item);
      case 'remove':
        e.removeItem(c, item['id'] as String);
        if (_selectedId == item['id']) _selectedId = null;
        widget.onChanged();
        setState(() {});
    }
  }

  /// Espaço para "Equipar": o primeiro livre que aceita o item (senão o
  /// primeiro que aceita). Duas mãos: sempre a mão principal.
  Map<String, dynamic>? _bestSlot(Map<String, dynamic> item) {
    final ok = e.equipmentSlots.where((sl) => e.canEquip(sl, item, c)).toList();
    if (ok.isEmpty) return null;
    if (e.itemHands(item) >= 2) {
      final main = ok.where((sl) => sl['id'] == RulesEngine.handSlots.first).firstOrNull;
      if (main != null) return main;
    }
    return ok.where((sl) => c.equipped[sl['id']] == null).firstOrNull ?? ok.first;
  }

  /// Arremessa uma unidade: fecha a ficha para mirar no mapa; o item some
  /// depois do ataque, acertando ou não.
  /// [strike]: ataque com o item (bomba, granada), pelo Golpe da arma.
  void _throw(AppStrings s, Map<String, dynamic> item, {bool strike = false}) {
    final hook = InventoryGrid.throwItem;
    if (hook == null) return;
    final atk = strike ? e.itemAttack(c, item) : e.throwAttack(c, item);
    final label = s.t(strike ? 'inv.struck' : 'inv.thrown', {'item': '${item['name']}'});
    if (ModalRoute.of(context) is RawDialogRoute) Navigator.of(context).pop();
    hook(c, atk, label, () {
      // Arma que volta ao inventário depois de arremessada.
      if ((item['custom'] as Map?)?['returning'] == true && !strike) return;
      _takeOne(item);
      if (mounted) setState(() {});
    });
  }

  /// Munição especial: ataque da arma à distância equipada com o efeito
  /// dela; a unidade sai ao confirmar a mira (acertando ou não).
  void _shootMagic(AppStrings s, Map<String, dynamic> item) {
    final hook = InventoryGrid.throwItem;
    final w = e.magicShotWeapon(c, item);
    if (hook == null) return;
    if (w == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('ammo.needWeapon'))));
      return;
    }
    final atk = e.attack(c, e.withAmmoEffect(Map<String, dynamic>.from(w), item));
    final label = '${s.pick(w['name'])} · ${s.pick(item['name'])}';
    if (ModalRoute.of(context) is RawDialogRoute) Navigator.of(context).pop();
    hook(c, atk, label, () {
      e.spendMagicAmmo(c, item);
      widget.onChanged();
      if (mounted) setState(() {});
    });
  }

  Future<void> _discard(AppStrings s, Map<String, dynamic> item) async {
    final qty = (item['qty'] as num?)?.toInt() ?? 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('inv.discard')),
        content: Text(s.t('inv.discardConfirm', {'item': qty > 1 ? '${item['name']} ×$qty' : '${item['name']}'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('inv.discard'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    InventoryGrid.dropItem?.call(c, item);
    e.removeItem(c, item['id'] as String);
    if (_selectedId == item['id']) _selectedId = null;
    widget.onChanged();
    setState(() {});
  }

  void _addToStack(Map<String, dynamic> item, int n) {
    item['qty'] = ((item['qty'] as num?)?.toInt() ?? 1) + n;
    widget.onChanged();
    setState(() {});
  }

  /// Mestre: quantas unidades somar à pilha.
  Future<void> _askStack(AppStrings s, Map<String, dynamic> item) async {
    final ctrl = TextEditingController(text: '1');
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('inv.addStack')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: s.t('inv.amount')),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)), child: Text(s.t('common.confirm'))),
        ],
      ),
    );
    ctrl.dispose();
    if (n != null && n > 0 && mounted) _addToStack(item, n);
  }

  /// "Descrição": detalhes do item e, se for consumível, "Consumir".
  Future<void> _itemMenu(Map<String, dynamic> item) async {
    final s = context.strings;
    final consumable = e.canConsume(item);
    final tool = item['use'] is Map && (item['use'] as Map)['treatWounds'] == true;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true,
        title: Row(children: [
          itemIconWidget(item),
          const SizedBox(width: 8),
          Expanded(child: Text(shownItemName(s, item))),
        ]),
        content: SizedBox(width: 420, child: Text(_details(s, item))),
        actions: [
          if (item['compendiumId'] != null && !hiddenFor(item, isDm: widget.isDm))
            TextButton.icon(
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: Text(s.t('inv.compendiumSheet')),
              onPressed: () async {
                final cat = await ItemCatalog.load(e.system.id);
                final entry = cat.byId('${item['compendiumId']}');
                if (entry == null || !ctx.mounted) return;
                await showCompendiumItem(ctx, engine: e, item: entry);
              },
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
          if (tool)
            FilledButton.icon(
              icon: const Icon(Icons.healing),
              label: Text(s.t('inv.treatWounds')),
              onPressed: () {
                Navigator.pop(ctx);
                _useItem(s, item);
              },
            )
          else if (consumable)
            FilledButton.icon(
              icon: const Icon(Icons.restaurant_menu),
              label: Text(s.t('inv.consume')),
              onPressed: () {
                Navigator.pop(ctx);
                _useItem(s, item);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _edit(Map<String, dynamic> item) async {
    final result = widget.isDm
        ? await showDialog<Map<String, dynamic>>(
            context: context, builder: (_) => ItemEditorDialog(engine: e, initial: item))
        : await editItem(context, engine: e, unit: _unit, initial: item);
    if (result == null) return;
    if (result['_delete'] == true) {
      e.removeItem(c, item['id'] as String);
      e.releaseOrphanSources(c);
      _selectedId = null;
    } else {
      final cellIndex = item['cell'];
      // Investimento pelo limite diário: tirar não devolve o uso do dia.
      final wantInvest = result.remove('invested') == true;
      for (final k in const ['weight', 'acBonus', 'notes']) {
        item.remove(k);
      }
      item.addAll(result);
      if (cellIndex != null) item['cell'] = cellIndex;
      if (!e.setInvested(c, item, wantInvest) && mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(context.strings.t('inv.investLimit', {'n': '${e.investsToday(c)}', 'max': '${e.maxInvested}'}))));
      }
    }
    widget.onChanged();
    setState(() {});
  }
}

/// Usa um consumível: cura, PV temporários, condições removidas (ou
/// tratar ferimentos, que não gasta o kit). Tira uma unidade e devolve o
/// resumo. Usado pela ficha e pela hotbar.
String applyItemUse(AppStrings s, RulesEngine e, Character c, Map<String, dynamic> item) {
  final use = Map<String, dynamic>.from((item['use'] as Map?) ?? const {});
  final roller = DiceRoller();
  final parts = <String>[];
  if (use['heal'] != null) {
    final r = roller.roll('${use['heal']}');
    final before = c.hp;
    e.heal(c, r.total);
    parts.add(s.t('inv.healed', {'n': '${c.hp - before}', 'roll': '${r.total}'}));
  }
  if (use['tempHp'] != null) {
    final r = roller.roll('${use['tempHp']}');
    if (r.total > c.tempHp) c.tempHp = r.total;
    parts.add(s.t('inv.tempHp', {'n': '${r.total}'}));
  }
  for (final id in ((use['removeConditions'] as List?) ?? const []).map((e) => '$e')) {
    if (c.conditions.any((x) => x.id == id)) {
      c.conditions.removeWhere((x) => x.id == id);
      parts.add(s.t('inv.conditionRemoved', {'cond': s.pick(e.conditionDef(id)?['name'] ?? id)}));
    }
  }
  // Item do mestre que recupera recursos (o único jeito fora do descanso).
  switch (use['restore']) {
    case 'rest':
      final hp = applyRest(e, c);
      parts.add(s.t('inv.restoredRest', {'n': '$hp'}));
    case 'supreme':
      applyRest(e, c, supreme: true);
      parts.add(s.t('inv.restoredSupreme'));
    case 'spells':
      e.rest(c, long: true);
      parts.add(s.t('inv.restoredSpells'));
  }
  if (parts.isEmpty && use['treatWounds'] != true) parts.add(s.t('inv.consumed'));
  if (use['treatWounds'] == true) {
    final had = c.conditions.any((x) => x.id == 'wounded');
    c.conditions.removeWhere((x) => x.id == 'wounded');
    if (had) parts.add(s.t('inv.woundsTreated'));
  } else {
    takeOneItem(e, c, item);
  }
  return parts.join(' · ');
}

/// Tira uma unidade do item (a última some do inventário).
void takeOneItem(RulesEngine e, Character c, Map<String, dynamic> item) {
  final qty = (item['qty'] as num?)?.toInt() ?? 1;
  if (qty <= 1) {
    e.removeItem(c, item['id'] as String);
  } else {
    item['qty'] = qty - 1;
  }
}
