import '../../core/identity.dart';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../core/platform.dart';
import '../../games/item_data.dart';
import '../../games/translations.dart';
import '../../rules/character.dart';
import '../../rules/chest_loot.dart';
import '../../rules/rules_engine.dart';
import '../../rules/shared_stash.dart';
import '../../rules/treasure.dart';
import '../../table/table_map.dart';
import '../table/table_controller.dart';
import '../theme.dart';
import 'item_compendium.dart';
import 'item_slot.dart';
import 'reward_dialog.dart';
import 'stash_ui.dart';

/// O que está sendo arrastado na janela do baú.
class _Drag {
  const _Drag(this.from, this.item, {this.charId});

  /// `chest` (espaço do baú), `char` (mochila do jogador) ou `compendium`.
  final String from;
  final Map<String, dynamic> item;
  final String? charId;
}

/// Janela de um baú do mapa: inventário de até 16 espaços e moeda.
///
/// Mestre: arrasta itens do compêndio (ao lado) para os espaços, escolhe à
/// mão (sistema, salvos ou novo), reorganiza, remove e gera o conteúdo
/// (recompensa por nível, valor médio, compra aleatória ou aleatório).
/// Jogador (em alcance corpo a corpo): arrasta entre o baú e a própria
/// mochila, ou usa o menu do item. As mudanças dos jogadores são operações
/// que o mestre confere (como no baú do viajante).
Future<void> showChestDialog(BuildContext context,
        {required SharedInventory shared, required TableController table, required String mapId, required String chestId}) =>
    showDialog<void>(
      context: context,
      builder: (_) => ChestDialog(shared: shared, table: table, mapId: mapId, chestId: chestId),
    );

class ChestDialog extends StatefulWidget {
  const ChestDialog({super.key, required this.shared, required this.table, required this.mapId, required this.chestId});

  final SharedInventory shared;
  final TableController table;
  final String mapId;
  final String chestId;

  @override
  State<ChestDialog> createState() => _ChestDialogState();
}

class _ChestDialogState extends State<ChestDialog> {
  static const double _cell = 60;

  String? _selectedId;
  String? _charId;
  String _q = '';
  ItemCatalog? _cat;

  SharedInventory get sh => widget.shared;
  RulesEngine get e => sh.engine;
  StashPlace get _place => StashPlace.chest(widget.mapId, widget.chestId);

  ChestObj? get _chest =>
      widget.table.maps.where((m) => m.id == widget.mapId).firstOrNull?.chests.where((c) => c.id == widget.chestId).firstOrNull;

  bool get _reach => sh.isDm || (sh.reach?.call(sh.actor, widget.mapId, widget.chestId) ?? false);

  List<Character> get _own => [for (final c in sh.characters()) if (sh.controlsChar(c)) c];

  @override
  void initState() {
    super.initState();
    if (sh.isDm) {
      ItemCatalog.load(e.system.id).then((c) {
        if (mounted) setState(() => _cat = c);
      });
    }
  }

  void _snack(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  // ---------------------------------------------------------------- Operações

  /// Pegar do baú para uma ficha (jogador: as próprias; mestre: qualquer uma).
  Future<void> _take(ChestObj chest, Map<String, dynamic> item, {Character? to}) async {
    final s = context.strings;
    if (!_reach) return _snack(s.t('chest.tooFar'));
    if (!sh.isDm && chest.locked) return _snack(s.t('chest.err.locked'));
    final pool = sh.isDm ? sh.characters() : _own;
    if (pool.isEmpty) return _snack(s.t('stash.err.target'));
    final revs = currentRevs(sh.context(), _place);
    final mode = sh.mode().name;
    List<(StashPlace, int)>? moves;
    if (to != null && qtyOf(item) == 1) {
      moves = [(StashPlace.character(to.id), 1)];
    } else {
      final targets = [
        for (final c in to == null ? pool : [to]) (StashPlace.character(c.id), c.owner == 'DM' ? c.name : '${c.name} (${PlayerNames.of(c.owner)})'),
      ];
      moves = await showTransferDialog(context,
          title: s.t('chest.take'), sourceLabel: chest.label(_pt(s)), item: item, available: qtyOf(item), targets: targets, single: true, even: true);
    }
    if (moves == null || moves.isEmpty || !mounted) return;
    final err = await sh.submit(buildOp(
        opId: newOpId(), kind: StashOpKind.give, by: sh.actor, from: _place, itemId: '${item['id']}', moves: moves, revs: revs, mode: mode));
    if (mounted) showStashResult(context, err, s.t('stash.done'));
  }

  /// Guardar um item da própria ficha no baú.
  Future<void> _deposit(ChestObj chest, Character from, Map<String, dynamic> item) async {
    final s = context.strings;
    if (!_reach) return _snack(s.t('chest.tooFar'));
    final src = StashPlace.character(from.id);
    final revs = currentRevs(sh.context(), src);
    final mode = sh.mode().name;
    final moves = qtyOf(item) == 1
        ? [(_place, 1)]
        : await showTransferDialog(context,
            title: s.t('chest.store'), sourceLabel: from.name, item: item, available: qtyOf(item), targets: [(_place, chest.label(_pt(s)))], single: true, even: true);
    if (moves == null || moves.isEmpty || !mounted) return;
    final err = await sh.submit(
        buildOp(opId: newOpId(), kind: StashOpKind.give, by: sh.actor, from: src, itemId: '${item['id']}', moves: moves, revs: revs, mode: mode));
    if (mounted) showStashResult(context, err, s.t('stash.done'));
  }

  /// Mestre: itens novos entram como uma operação só (confere os espaços).
  Future<void> _dmAdd(List<(Map<String, dynamic>, int?)> items, {int money = 0}) async {
    if (items.isEmpty && money == 0) return;
    final err = await sh.submit({
      'opId': newOpId(),
      'kind': StashOpKind.reward,
      'by': sh.actor,
      'grants': [
        for (final (it, cell) in items) {'to': _place.toJson(), 'item': Map<String, dynamic>.from(it)..remove('id'), 'cell': ?cell},
      ],
      'money': [
        if (money > 0) {'to': _place.toJson(), 'amount': money},
      ],
    });
    if (err != null && mounted) showStashResult(context, err, '');
  }

  void _dmRemove(ChestObj chest, Map<String, dynamic> item) {
    final ids = {item['id'], for (final i in containedIn(chest.items, '${item['id']}')) i['id']};
    chest.items.removeWhere((i) => ids.contains(i['id']));
    chest.rev++;
    if (_selectedId == item['id']) _selectedId = null;
    widget.table.save();
  }

  /// Mestre: trocar o item de espaço (o que estava lá vai para o lugar dele).
  void _dmMove(ChestObj chest, Map<String, dynamic> item, int cell, Map<int, Map<String, dynamic>> layout) {
    final old = layout.entries.where((x) => identical(x.value, item)).firstOrNull?.key;
    final other = layout[cell];
    if (other != null && !identical(other, item)) {
      if (old == null) {
        other.remove('cell');
      } else {
        other['cell'] = old;
      }
    }
    item['cell'] = cell;
    widget.table.save();
  }

  Future<void> _dmMoney(ChestObj chest) async {
    final s = context.strings;
    final ctrl = TextEditingController(text: '${chest.money}');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('chest.money')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: s.t('inv.amount'), helperText: s.t('stash.smallestUnit')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)), child: Text(s.t('common.confirm'))),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null || v < 0 || !mounted) return;
    chest
      ..money = v
      ..rev += 1;
    widget.table.save();
  }

  Future<void> _rename(ChestObj chest) async {
    final s = context.strings;
    final ctrl = TextEditingController(text: chest.name);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('chest.rename')),
        content: TextField(controller: ctrl, autofocus: true, maxLength: 40, decoration: InputDecoration(hintText: objectDef(chest.tile)?.name(_pt(s)))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(s.t('common.confirm'))),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null || !mounted) return;
    chest.name = v;
    widget.table.save();
  }

  /// Mestre: bloquear/liberar a retirada dos itens no chão.
  void _toggleLock(ChestObj chest) {
    setState(() => chest.locked = !chest.locked);
    widget.table.save();
  }

  Future<void> _manualAdd(ChestObj chest, {int? cell}) async {
    final item = await pickItemToAdd(context, e);
    if (item == null || !mounted) return;
    await _dmAdd([(item, cell)]);
  }

  Future<void> _generate(ChestObj chest) async {
    final free = chest.slots - usedSlots(chest);
    if (free <= 0) return _snack(context.strings.t('chest.err.full'));
    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final s = ctx.strings;
        return SimpleDialog(
          title: Text(s.t('chest.generate')),
          children: [
            for (final (m, icon) in const [
              ('level', Icons.military_tech_outlined),
              ('average', Icons.balance_outlined),
              ('budget', Icons.shopping_cart_outlined),
              ('random', Icons.casino_outlined),
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, m),
                child: ListTile(
                  leading: Icon(icon, color: HubColors.gold),
                  title: Text(s.t('chest.gen.$m')),
                  subtitle: Text(s.t('chest.gen.$m.hint'), style: const TextStyle(fontSize: 12)),
                ),
              ),
          ],
        );
      },
    );
    if (mode == null || !mounted) return;
    if (mode == 'level') {
      await showRewardDialog(context, shared: sh, dest: _place, maxLines: free);
      return;
    }
    final picks = await showDialog<List<LootPick>>(context: context, builder: (_) => _LootDialog(engine: e, mode: mode, freeSlots: free));
    if (picks == null || picks.isEmpty || !mounted) return;
    final s = context.strings;
    await _dmAdd([for (final p in picks) (compendiumToInventory(e, s, p.item, qty: p.qty), null)]);
  }

  // ---------------------------------------------------------------- Menus

  Future<void> _chestMenu(BuildContext cellContext, ChestObj chest, Map<String, dynamic> item) async {
    final s = context.strings;
    setState(() => _selectedId = '${item['id']}');
    final pick = await _menu(cellContext, item, [
      ('take', Icons.download_outlined, s.t(sh.isDm ? 'chest.give' : 'chest.take')),
      ('info', Icons.info_outline, s.t('inv.describe')),
      if (sh.isDm) ('remove', Icons.delete_outline, s.t('chest.remove')),
    ]);
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'take':
        await _take(chest, item);
      case 'info':
        await showItemInfo(context, e, item);
      case 'remove':
        _dmRemove(chest, item);
    }
  }

  Future<void> _ownMenu(BuildContext cellContext, ChestObj chest, Character c, Map<String, dynamic> item) async {
    final s = context.strings;
    final pick = await _menu(cellContext, item, [
      ('store', Icons.upload_outlined, s.t('chest.store')),
      ('info', Icons.info_outline, s.t('inv.describe')),
    ]);
    if (!mounted || pick == null) return;
    if (pick == 'store') await _deposit(chest, c, item);
    if (pick == 'info' && mounted) await showItemInfo(context, e, item);
  }

  Future<String?> _menu(BuildContext cellContext, Map<String, dynamic> item, List<(String, IconData, String)> entries) {
    final box = cellContext.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final origin = box?.localToGlobal(Offset.zero, ancestor: overlay) ?? Offset.zero;
    return showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(origin & (box?.size ?? Size.zero), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(enabled: false, child: Text(shownItemName(context.strings, item), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold))),
        for (final (v, icon, label) in entries) PopupMenuItem(value: v, child: ListTile(dense: true, leading: Icon(icon), title: Text(label))),
      ],
    );
  }

  // ---------------------------------------------------------------- Interface

  bool _pt(AppStrings s) => s.language == AppLanguage.pt;

  Widget _draggable(_Drag data, Widget child) {
    final feedback = Material(
      color: Colors.transparent,
      child: ItemSlot(engine: e, item: data.from == 'compendium' ? {'name': data.item['name'], 'kind': data.item['kind']} : data.item, size: _cell, highlight: true),
    );
    return isMobile
        ? LongPressDraggable<_Drag>(data: data, feedback: feedback, childWhenDragging: Opacity(opacity: 0.3, child: child), child: child)
        : Draggable<_Drag>(data: data, feedback: feedback, childWhenDragging: Opacity(opacity: 0.3, child: child), child: child);
  }

  Widget _chestGrid(AppStrings s, ChestObj chest) {
    final top = chest.items.where((i) => i['containerId'] == null).toList();
    final layout = slotLayout(top, chest.slots);
    const cols = 4;
    return SizedBox(
      width: cols * (_cell + 6),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < chest.slots; i++)
          DragTarget<_Drag>(
            onWillAcceptWithDetails: (d) => switch (d.data.from) {
              'chest' => sh.isDm,
              'compendium' => sh.isDm,
              _ => _reach,
            },
            onAcceptWithDetails: (d) {
              final data = d.data;
              switch (data.from) {
                case 'chest':
                  _dmMove(chest, data.item, i, layout);
                case 'compendium':
                  _dmAdd([(compendiumToInventory(e, s, data.item), layout[i] == null ? i : null)]);
                default:
                  final c = sh.characters().where((x) => x.id == data.charId).firstOrNull;
                  if (c != null) _deposit(chest, c, data.item);
              }
            },
            builder: (context, cand, _) {
              final it = layout[i];
              final slot = ItemSlot(engine: e, item: it, size: _cell, selected: it != null && it['id'] == _selectedId, highlight: cand.isNotEmpty);
              if (it == null) {
                return sh.isDm ? GestureDetector(onTap: () => _manualAdd(chest, cell: i), child: slot) : slot;
              }
              return Builder(
                builder: (cellContext) => _draggable(
                  _Drag('chest', it),
                  itemTooltip(s, e, it, GestureDetector(onTap: () => _chestMenu(cellContext, chest, it), child: slot)),
                ),
              );
            },
          ),
      ]),
    );
  }

  /// Jogador: a mochila da ficha escolhida (arrastar daqui guarda no baú;
  /// soltar aqui um item do baú pega).
  Widget _ownSide(AppStrings s, ChestObj chest) {
    final own = _own;
    if (own.isEmpty) return Text(s.t('stash.err.target'));
    final c = own.where((x) => x.id == _charId).firstOrNull ?? own.first;
    final loose = [for (final i in c.inventory) if (!c.equipped.containsValue(i['id']) && i['containerId'] == null) i];
    const cols = 5;
    final rows = ((loose.length + cols) / cols).ceil().clamp(3, 40);
    final layout = slotLayout(loose, cols * rows);
    return DragTarget<_Drag>(
      onWillAcceptWithDetails: (d) => d.data.from == 'chest' && _reach,
      onAcceptWithDetails: (d) => _take(chest, d.data.item, to: c),
      builder: (context, cand, _) => Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: cand.isNotEmpty ? HubColors.gold : HubColors.gold.withValues(alpha: 0.15)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (own.length > 1)
            DropdownButton<String>(
              value: c.id,
              isExpanded: true,
              items: [for (final x in own) DropdownMenuItem(value: x.id, child: Text(x.name))],
              onChanged: (v) => setState(() => _charId = v),
            )
          else
            Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
          const SizedBox(height: 6),
          Expanded(
            child: SingleChildScrollView(
              child: Wrap(spacing: 4, runSpacing: 4, children: [
                for (var i = 0; i < cols * rows; i++)
                  if (layout[i] case final it?)
                    Builder(
                      builder: (cellContext) => _draggable(
                        _Drag('char', it, charId: c.id),
                        itemTooltip(s, e, it,
                            GestureDetector(onTap: () => _ownMenu(cellContext, chest, c, it), child: ItemSlot(engine: e, item: it, size: 50))),
                      ),
                    )
                  else
                    ItemSlot(engine: e, size: 50),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  /// Mestre: compêndio ao lado (arrastar para um espaço ou tocar em +).
  Widget _compendiumSide(AppStrings s, ChestObj chest) {
    final cat = _cat;
    if (cat == null) return const Center(child: CircularProgressIndicator());
    final list = filterItems(s, cat.items.where((i) => i['starship'] != true).toList(), _q, null, index: cat.searchIndex);
    final pt = GameTranslations.language != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('itemc.search'), isDense: true),
        onChanged: (v) => setState(() => _q = v),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(s.t('chest.dragHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: list.length,
          itemBuilder: (context, i) {
            final it = list[i];
            final price = it['price'] is num ? lotPrice(e.formatMoney((it['price'] as num).round(), s.pick), (it['per'] as num?)?.toInt(), pt: pt) : '—';
            return _draggable(
              _Drag('compendium', it),
              ListTile(
                dense: true,
                leading: Icon(Icons.drag_indicator, color: HubColors.gold.withValues(alpha: 0.7)),
                title: Text(shownItemName(s, it), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${s.t('item.levelN', {'n': '${it['level'] ?? 0}'})} · $price', style: const TextStyle(fontSize: 11)),
                trailing: IconButton(
                  tooltip: s.t('chest.add'),
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () => _dmAdd([(compendiumToInventory(e, s, it), null)]),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return ListenableBuilder(
      listenable: widget.table,
      builder: (context, _) {
        final chest = _chest;
        if (chest == null) {
          return AlertDialog(
            content: Text(s.t('chest.gone')),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.close')))],
          );
        }
        final reach = _reach;
        final screen = MediaQuery.sizeOf(context);
        final wide = screen.width > 820;
        // Celular deitado/janela baixa: o diálogo encolhe e a lista rola.
        final height = (wide ? 440.0 : 640.0).clamp(280.0, (screen.height - 200).clamp(280.0, 640.0));
        final grid = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(s.t('chest.slots', {'n': '${usedSlots(chest)}', 'max': '${chest.slots}'}), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          const SizedBox(height: 6),
          _chestGrid(s, chest),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Icon(Icons.payments_outlined, size: 18, color: HubColors.gold),
            Text(e.formatMoney(chest.money, s.pick)),
            if (sh.isDm) IconButton(tooltip: s.t('chest.money'), icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => _dmMoney(chest)),
            if (!sh.isDm) ...[
              TextButton(
                onPressed: reach && chest.money > 0
                    ? () => runMoneyTransfer(context, shared: sh, box: _place, boxLabel: chest.label(_pt(s)), deposit: false)
                    : null,
                child: Text(s.t('stash.withdrawMoney')),
              ),
              TextButton(
                onPressed: reach ? () => runMoneyTransfer(context, shared: sh, box: _place, boxLabel: chest.label(_pt(s)), deposit: true) : null,
                child: Text(s.t('stash.depositMoney')),
              ),
            ],
          ]),
          if (!reach) Text(s.t('chest.tooFar'), style: const TextStyle(color: HubColors.ember, fontSize: 12)),
        ]);
        final side = sh.isDm ? _compendiumSide(s, chest) : _ownSide(s, chest);
        return AlertDialog(
          title: Row(children: [
            Icon(chest.isDrop ? Icons.auto_awesome : Icons.inventory_2_outlined, color: HubColors.gold),
            const SizedBox(width: 8),
            Expanded(child: Text(chest.label(_pt(s)))),
            if (chest.isDrop && (sh.isDm || chest.locked))
              IconButton(
                key: const ValueKey('drop-lock'),
                tooltip: s.t(chest.locked ? 'drop.locked' : 'drop.lock'),
                icon: Icon(chest.locked ? Icons.lock : Icons.lock_open, color: chest.locked ? HubColors.ember : null),
                onPressed: sh.isDm ? () => _toggleLock(chest) : null,
              ),
            if (sh.isDm) ...[
              IconButton(tooltip: s.t('chest.rename'), icon: const Icon(Icons.drive_file_rename_outline), onPressed: () => _rename(chest)),
              IconButton(tooltip: s.t('chest.addManual'), icon: const Icon(Icons.add_box_outlined), onPressed: () => _manualAdd(chest)),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.auto_awesome, size: 16),
                label: Text(s.t('chest.generate')),
                onPressed: () => _generate(chest),
              ),
            ],
          ]),
          content: SizedBox(
            width: wide ? 820 : 420,
            height: height,
            child: wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SingleChildScrollView(child: grid),
                    const SizedBox(width: 16),
                    Expanded(child: side),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Flexible(flex: 3, child: SingleChildScrollView(child: grid)),
                    const Divider(),
                    Expanded(flex: 2, child: side),
                  ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.close')))],
        );
      },
    );
  }
}

/// Moeda principal para digitar valores (po no PF2e, créditos no SF2e):
/// (valor na menor unidade, abreviação).
(int, String) mainCurrency(RulesEngine e, AppStrings s) {
  final units = e.currencyUnits.where((u) => u['id'] != 'ep' && u['id'] != 'pp').toList();
  if (units.isEmpty) return (1, '');
  units.sort((a, b) => ((b['value'] as num?) ?? 1).compareTo((a['value'] as num?) ?? 1));
  return (((units.first['value'] as num?) ?? 1).toInt(), s.pick(units.first['abbr']));
}

/// Geradores do baú (fora a recompensa por nível): parâmetros, prévia com
/// itens descartáveis e confirmação.
class _LootDialog extends StatefulWidget {
  const _LootDialog({required this.engine, required this.mode, required this.freeSlots});
  final RulesEngine engine;
  final String mode;
  final int freeSlots;

  @override
  State<_LootDialog> createState() => _LootDialogState();
}

class _LootDialogState extends State<_LootDialog> {
  RulesEngine get e => widget.engine;
  ItemCatalog? _cat;
  int _seed = Random().nextInt(1 << 31);
  late final Set<String> _rarities = widget.mode == 'random' ? {'common', 'uncommon', 'rare'} : {'common'};
  final _value = TextEditingController();
  late int _count = min(4, widget.freeSlots);
  List<LootPick> _picks = [];

  @override
  void initState() {
    super.initState();
    _value.text = widget.mode == 'average' ? '25' : '100';
    ItemCatalog.load(e.system.id).then((c) {
      if (!mounted) return;
      setState(() {
        _cat = c;
        _roll();
      });
    });
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _roll() {
    final cat = _cat;
    if (cat == null) return;
    final s = context.strings;
    final (unit, _) = mainCurrency(e, s);
    final pool = lootPool(cat.items, _rarities);
    final value = (num.tryParse(_value.text.replaceAll(',', '.')) ?? 0) * unit;
    final rnd = SeededRandom(_seed);
    _picks = switch (widget.mode) {
      'average' => lootByAverage(pool, value, _count, rnd),
      'budget' => lootByBudget(pool, value, widget.freeSlots, rnd),
      _ => lootRandom(pool, widget.freeSlots, rnd),
    };
    if (_picks.length > widget.freeSlots) _picks = _picks.take(widget.freeSlots).toList();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final (_, abbr) = mainCurrency(e, s);
    final pt = GameTranslations.language != null;
    String money(num v) => e.formatMoney(v.round(), s.pick);
    final total = _picks.fold<num>(0, (a, p) => a + p.value);
    return AlertDialog(
      title: Text(s.t('chest.gen.${widget.mode}')),
      content: SizedBox(
        width: 560,
        height: 480,
        child: _cat == null
            ? const Center(child: CircularProgressIndicator())
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(s.t('chest.gen.${widget.mode}.hint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                const SizedBox(height: 6),
                Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (widget.mode != 'random')
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _value,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                            isDense: true, suffixText: abbr, labelText: s.t(widget.mode == 'average' ? 'chest.gen.avgValue' : 'chest.gen.budgetValue')),
                        onSubmitted: (_) => setState(_roll),
                      ),
                    ),
                  if (widget.mode == 'average')
                    SizedBox(
                      width: 110,
                      child: DropdownButtonFormField<int>(
                        initialValue: _count,
                        decoration: InputDecoration(isDense: true, labelText: s.t('chest.gen.count')),
                        items: [for (var n = 1; n <= widget.freeSlots; n++) DropdownMenuItem(value: n, child: Text('$n'))],
                        onChanged: (v) => setState(() {
                          _count = v!;
                          _roll();
                        }),
                      ),
                    ),
                  for (final r in const ['common', 'uncommon', 'rare'])
                    FilterChip(
                      label: Text(s.t('reward.rarity.$r')),
                      selected: _rarities.contains(r),
                      onSelected: (v) => setState(() {
                        if (v) {
                          _rarities.add(r);
                        } else if (_rarities.length > 1) {
                          _rarities.remove(r);
                        }
                        _roll();
                      }),
                    ),
                  IconButton(
                    tooltip: s.t('reward.reroll'),
                    icon: const Icon(Icons.casino_outlined),
                    onPressed: () => setState(() {
                      _seed = Random().nextInt(1 << 31);
                      _roll();
                    }),
                  ),
                ]),
                const Divider(),
                Expanded(
                  child: _picks.isEmpty
                      ? Center(child: Text(s.t('chest.gen.none'), textAlign: TextAlign.center))
                      : ListView(children: [
                          for (final p in _picks)
                            ListTile(
                              dense: true,
                              leading: Icon(isConsumableEntry(p.item) ? Icons.local_drink_outlined : Icons.shield_outlined, color: HubColors.gold),
                              title: Text('${p.qty > 1 ? '${p.qty}× ' : ''}${shownItemName(s, p.item)}'),
                              subtitle: Text([
                                s.t('item.levelN', {'n': '${p.item['level'] ?? 0}'}),
                                lotPrice(money(p.item['price'] as num), p.per > 1 ? p.per : null, pt: pt),
                              ].join(' · ')),
                              trailing: IconButton(
                                tooltip: s.t('reward.drop'),
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(() => _picks.remove(p)),
                              ),
                            ),
                        ]),
                ),
                Text(s.t('chest.gen.total', {'v': money(total), 'n': '${_picks.length}', 'max': '${widget.freeSlots}'}),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('reward.discard'))),
        FilledButton(onPressed: _picks.isEmpty ? null : () => Navigator.pop(context, _picks), child: Text(s.t('chest.gen.confirm'))),
      ],
    );
  }
}
