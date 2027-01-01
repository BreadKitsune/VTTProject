import '../../core/identity.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/item_tier.dart';
import '../../rules/rules_engine.dart';
import '../../rules/shared_stash.dart';
import '../theme.dart';
import 'item_editor.dart' show describeItem;
import 'item_slot.dart';

/// Ligação da mesa com o inventário compartilhado (a tela da campanha
/// preenche). Quem pede monta a operação; o mestre aplica (no próprio
/// computador ou ao receber do jogador) e devolve a chave do erro.
class SharedInventory {
  SharedInventory({
    required this.actor,
    required this.isDm,
    required this.mode,
    required this.characters,
    required this.campaign,
    required this.submit,
    required this.engine,
    this.chest,
    this.reach,
  });

  /// Nome de quem está usando ('DM' ou o jogador).
  final String actor;
  final bool isDm;
  final TableMode Function() mode;
  final List<Character> Function() characters;
  final Map<String, dynamic> Function() campaign;

  /// Envia a operação; responde null (confirmada) ou a chave do erro.
  final Future<String?> Function(Map<String, dynamic> op) submit;
  final RulesEngine engine;

  /// Baús do mapa (a mesa resolve pelo id) e o alcance corpo a corpo.
  final ItemContainer? Function(String mapId, String chestId)? chest;
  final bool Function(String by, String mapId, String chestId)? reach;

  static SharedInventory? current;

  bool get exploring => mode() == TableMode.exploration;
  Map<String, dynamic> get stash => stashOf(campaign());
  bool controlsChar(Character c) => controls(actor, c);
  StashContext context() => StashContext(
        characters: characters(),
        campaign: campaign(),
        mode: mode().name,
        isEquippable: engine.isEquippable,
        unequip: (c, id) {},
        chest: chest,
        reach: reach,
      );
}

String newOpId() => '${Character.newId()}${Character.newId()}';

/// Aviso quando a mesa não está em exploração.
void showModeBlocked(BuildContext context) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t('stash.err.mode'))));
}

/// Mostra o resultado de uma operação enviada.
void showStashResult(BuildContext context, String? error, String okText) {
  final s = context.strings;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(error == null ? okText : s.t(error))));
}

/// Seletor de quantidade e distribuição: origem, destinos, disponível e saldo
/// após a operação. Cancelar não muda nada (a operação só é montada no
/// confirmar). Devolve os movimentos (destino, quantidade).
Future<List<(StashPlace, int)>?> showTransferDialog(
  BuildContext context, {
  required String title,
  required String sourceLabel,
  required Map<String, dynamic> item,
  required int available,
  required List<(StashPlace, String)> targets,
  bool even = false,
  bool single = false,
}) {
  return showDialog<List<(StashPlace, int)>>(
    context: context,
    builder: (_) => _TransferDialog(
      title: title,
      sourceLabel: sourceLabel,
      item: item,
      available: available,
      targets: targets,
      even: even,
      single: single,
    ),
  );
}

class _TransferDialog extends StatefulWidget {
  const _TransferDialog({
    required this.title,
    required this.sourceLabel,
    required this.item,
    required this.available,
    required this.targets,
    required this.even,
    required this.single,
  });

  final String title;
  final String sourceLabel;
  final Map<String, dynamic> item;
  final int available;
  final List<(StashPlace, String)> targets;
  final bool even;
  final bool single;

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  late final List<bool> _on = [for (final _ in widget.targets) !widget.single || widget.targets.length == 1];
  late final List<TextEditingController> _qty = [for (final _ in widget.targets) TextEditingController()];
  late int _singleIndex = 0;

  @override
  void initState() {
    super.initState();
    _resplit();
  }

  @override
  void dispose() {
    for (final c in _qty) {
      c.dispose();
    }
    super.dispose();
  }

  /// Divisão igualitária inteira; o resto fica na origem (padrão).
  void _resplit() {
    if (widget.single) {
      for (var i = 0; i < _qty.length; i++) {
        _qty[i].text = i == _singleIndex ? '${widget.available > 1 && !widget.even ? 1 : widget.available}' : '0';
      }
      return;
    }
    final n = _on.where((x) => x).length;
    final (each, _) = evenSplit(widget.available, n);
    for (var i = 0; i < _qty.length; i++) {
      _qty[i].text = _on[i] ? '${widget.even ? each : 0}' : '0';
    }
  }

  int _val(int i) => int.tryParse(_qty[i].text) ?? 0;
  int get _sum => [for (var i = 0; i < _qty.length; i++) if (_on[i] || widget.single) _val(i)].fold(0, (a, b) => a + b);

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final left = widget.available - _sum;
    final valid = _sum > 0 && left >= 0 && [for (var i = 0; i < _qty.length; i++) _val(i)].every((v) => v >= 0);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: itemIconWidget(widget.item),
              title: Text(shownItemName(s, widget.item)),
              subtitle: Text('${s.t('stash.source')}: ${widget.sourceLabel} · ${s.t('stash.available')}: ${widget.available}'),
            ),
            const Divider(),
            for (var i = 0; i < widget.targets.length; i++)
              Row(children: [
                if (widget.single)
                  IconButton(
                    icon: Icon(i == _singleIndex ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: HubColors.gold),
                    onPressed: () => setState(() {
                      _singleIndex = i;
                      _resplit();
                    }),
                  )
                else
                  Checkbox(
                    value: _on[i],
                    onChanged: (v) => setState(() {
                      _on[i] = v ?? false;
                      _resplit();
                    }),
                  ),
                Expanded(child: Text(widget.targets[i].$2, overflow: TextOverflow.ellipsis)),
                SizedBox(
                  width: 90,
                  child: TextField(
                    key: ValueKey('qty-$i'),
                    controller: _qty[i],
                    enabled: widget.single ? i == _singleIndex : _on[i],
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(isDense: true, labelText: s.t('inv.amount')),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
            const SizedBox(height: 10),
            Text(s.t('stash.after', {'source': widget.sourceLabel, 'n': '$left'}),
                style: TextStyle(color: left < 0 ? HubColors.ember : HubColors.textMuted)),
            if (!widget.single && widget.even && left > 0)
              Text(s.t('stash.remainder', {'n': '$left'}), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(context, [
                    for (var i = 0; i < _qty.length; i++)
                      if ((widget.single ? i == _singleIndex : _on[i]) && _val(i) > 0) (widget.targets[i].$1, _val(i)),
                  ])
              : null,
          child: Text(s.t('common.confirm')),
        ),
      ],
    );
  }
}

/// Fluxo completo de uma ação do menu do item (ficha → outra ficha/baú, ou
/// separar pilha). Captura revisão e modo ao abrir; o mestre revalida.
Future<void> runItemTransfer(
  BuildContext context, {
  required SharedInventory shared,
  required Character from,
  required Map<String, dynamic> item,
  required String action, // split | give | distribute | stash
}) async {
  final s = context.strings;
  if (!shared.exploring) return showModeBlocked(context);
  final available = qtyOf(item);
  final source = StashPlace.character(from.id);
  final revs = currentRevs(shared.context(), source);
  final mode = shared.mode().name;
  final others = [
    for (final c in shared.characters())
      if (c.id != from.id) (StashPlace.character(c.id), c.owner == 'DM' ? c.name : '${c.name} (${PlayerNames.of(c.owner)})'),
  ];
  final (title, targets, even, single, kind) = switch (action) {
    'split' => (s.t('stash.split'), [(source, from.name)], false, true, StashOpKind.split),
    'give' => (s.t('stash.give'), others, false, true, StashOpKind.give),
    'distribute' => (s.t('stash.distribute'), others, true, false, StashOpKind.distribute),
    _ => (s.t('stash.toStash'), [(const StashPlace.stash(), s.t('stash.name'))], false, true, StashOpKind.give),
  };
  if (targets.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('stash.err.target'))));
    return;
  }
  final moves = await showTransferDialog(context,
      title: title,
      sourceLabel: from.name,
      item: item,
      available: action == 'split' ? available - 1 : available,
      targets: targets,
      even: even,
      single: single);
  if (moves == null || moves.isEmpty || !context.mounted) return;
  final op = buildOp(
      opId: newOpId(), kind: kind, by: shared.actor, from: source, itemId: '${item['id']}', moves: moves, revs: revs, mode: mode);
  final err = await shared.submit(op);
  if (context.mounted) showStashResult(context, err, s.t('stash.done'));
}

/// Baú comunitário ("Baú do viajante"): o inventário compartilhado do grupo,
/// em espaços como a mochila, com moeda e histórico. Jogadores retiram para
/// uma ficha própria; o mestre também distribui ao grupo. Itens novos entram
/// pelas fichas (o mestre não gera itens aqui).
class StashPanel extends StatefulWidget {
  const StashPanel({super.key, required this.shared, required this.onChanged});
  final SharedInventory shared;
  final VoidCallback onChanged;

  @override
  State<StashPanel> createState() => _StashPanelState();
}

class _StashPanelState extends State<StashPanel> {
  bool _history = false;
  String? _selectedId;
  int _page = 0;

  static const double _cell = 54;

  /// Fileiras por página do baú (as páginas crescem sem limite).
  static const int _rowsPerPage = 6;

  bool get _locked => isStashLocked(sh.stash);

  /// Mestre: tranca ou destranca (vale para todos na hora seguinte).
  void _toggleLock() {
    final stash = sh.stash;
    if (_locked) {
      stash.remove('locked');
    } else {
      stash['locked'] = true;
    }
    widget.onChanged();
    setState(() {});
  }

  SharedInventory get sh => widget.shared;

  List<(StashPlace, String)> _ownTargets() => [
        for (final c in sh.characters())
          if (sh.controlsChar(c)) (StashPlace.character(c.id), c.owner == 'DM' ? c.name : '${c.name} (${PlayerNames.of(c.owner)})'),
      ];

  Future<void> _withdraw(Map<String, dynamic> item, {bool party = false}) async {
    final s = context.strings;
    if (!sh.exploring) return showModeBlocked(context);
    if (_locked && !sh.isDm) return showStashResult(context, 'stash.err.locked', '');
    final revs = currentRevs(sh.context(), const StashPlace.stash());
    final mode = sh.mode().name;
    final targets = party
        ? [for (final c in sh.characters()) (StashPlace.character(c.id), c.owner == 'DM' ? c.name : '${c.name} (${PlayerNames.of(c.owner)})')]
        : _ownTargets();
    if (targets.isEmpty) return showStashResult(context, 'stash.err.target', '');
    final moves = await showTransferDialog(context,
        title: party ? s.t('stash.distribute') : s.t('stash.withdraw'),
        sourceLabel: s.t('stash.name'),
        item: item,
        available: qtyOf(item),
        targets: targets,
        even: party,
        single: !party);
    if (moves == null || moves.isEmpty || !mounted) return;
    final err = await sh.submit(buildOp(
        opId: newOpId(),
        kind: party ? StashOpKind.distribute : StashOpKind.give,
        by: sh.actor,
        from: const StashPlace.stash(),
        itemId: '${item['id']}',
        moves: moves,
        revs: revs,
        mode: mode));
    if (mounted) showStashResult(context, err, s.t('stash.done'));
  }

  /// Moeda: depositar de uma ficha própria ou retirar para ela.
  Future<void> _money(bool deposit) => runMoneyTransfer(context, shared: sh, box: const StashPlace.stash(), boxLabel: context.strings.t('stash.name'), deposit: deposit);

  /// Menu do item (um clique, como na mochila).
  Future<void> _menu(BuildContext cellContext, Map<String, dynamic> item) async {
    final s = context.strings;
    final open = sh.exploring && (sh.isDm || !_locked);
    final muted = open ? null : HubColors.textMuted;
    final box = cellContext.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final origin = box?.localToGlobal(Offset.zero, ancestor: overlay) ?? Offset.zero;
    final pick = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(origin & (box?.size ?? Size.zero), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(enabled: false, child: Text(shownItemName(s, item), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold))),
        PopupMenuItem(value: 'withdraw', child: ListTile(dense: true, leading: Icon(Icons.download_outlined, color: muted), title: Text(s.t('stash.withdraw'), style: TextStyle(color: muted)))),
        if (sh.isDm)
          PopupMenuItem(value: 'party', child: ListTile(dense: true, leading: Icon(Icons.groups_outlined, color: muted), title: Text(s.t('stash.distribute'), style: TextStyle(color: muted)))),
        PopupMenuItem(value: 'info', child: ListTile(dense: true, leading: const Icon(Icons.info_outline), title: Text(s.t('inv.describe')))),
      ],
    );
    if (!mounted) return;
    switch (pick) {
      case 'withdraw':
        await _withdraw(item);
      case 'party':
        await _withdraw(item, party: true);
      case 'info':
        await showItemInfo(context, sh.engine, item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sh.engine;
    final stash = sh.stash;
    final items = stash['items'] as List<Map<String, dynamic>>;
    final history = stash['history'] as List<Map<String, dynamic>>;
    final open = sh.exploring;
    final top = items.where((i) => i['containerId'] == null).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Text(s.t('stash.hint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      ),
      if (!open)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Text(s.t('stash.err.mode'), style: const TextStyle(color: HubColors.ember)),
        ),
      if (_locked || sh.isDm)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Row(children: [
            Icon(_locked ? Icons.lock : Icons.lock_open, size: 18, color: _locked ? HubColors.ember : HubColors.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(s.t(_locked ? 'stash.lockedHint' : 'stash.unlockedHint'),
                  style: TextStyle(fontSize: 12, color: _locked ? HubColors.ember : HubColors.textMuted)),
            ),
            if (sh.isDm)
              TextButton.icon(
                key: const ValueKey('stash-lock'),
                onPressed: _toggleLock,
                icon: Icon(_locked ? Icons.lock_open : Icons.lock, size: 16),
                label: Text(s.t(_locked ? 'stash.unlock' : 'stash.lock')),
              ),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Icon(Icons.payments_outlined, size: 18, color: HubColors.gold),
          Text(e.formatMoney(stash['money'] as int, s.pick)),
          TextButton(onPressed: open ? () => _money(true) : null, child: Text(s.t('stash.depositMoney'))),
          TextButton(onPressed: open && (sh.isDm || !_locked) ? () => _money(false) : null, child: Text(s.t('stash.withdrawMoney'))),
        ]),
      ),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, label: Text(s.t('stash.items', {'n': '${top.length}'}))),
          ButtonSegment(value: true, label: Text(s.t('stash.history'))),
        ],
        selected: {_history},
        onSelectionChanged: (v) => setState(() => _history = v.first),
      ),
      Expanded(
        child: _history
            ? ListView(padding: const EdgeInsets.all(8), children: [
                if (history.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(s.t('stash.noHistory')))),
                for (final h in history)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.swap_horiz, color: HubColors.gold),
                    title: Text(_historyLine(s, e, h)),
                    subtitle: Text('${h['at'] ?? ''}'.replaceFirst('T', ' ').split('.').first),
                  ),
              ])
            : LayoutBuilder(builder: (context, box) {
                // Espaços como os da mochila, em páginas: encheu, abre outra
                // (sempre sobra pelo menos um espaço livre na última).
                final cols = ((box.maxWidth - 16) / (_cell + 4)).floor().clamp(4, 12);
                final perPage = cols * _rowsPerPage;
                final pages = top.length ~/ perPage + 1;
                final page = _page.clamp(0, pages - 1);
                final all = slotLayout(top, pages * perPage);
                final layout = {
                  for (final e in all.entries)
                    if (e.key >= page * perPage && e.key < (page + 1) * perPage) e.key - page * perPage: e.value,
                };
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (top.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(s.t('stash.empty'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                      ),
                    if (pages > 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            key: const ValueKey('stash-prev'),
                            tooltip: s.t('cond.prev'),
                            onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Text(s.t('stash.page', {'n': '${page + 1}', 'total': '$pages'})),
                          IconButton(
                            key: const ValueKey('stash-next'),
                            tooltip: s.t('cond.next'),
                            onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ]),
                      ),
                    Wrap(spacing: 4, runSpacing: 4, children: [
                      for (var i = 0; i < perPage; i++)
                        Builder(builder: (cellContext) {
                          final it = layout[i];
                          final slot = ItemSlot(engine: e, item: it, size: _cell, selected: it != null && it['id'] == _selectedId);
                          if (it == null) return slot;
                          return itemTooltip(
                              s,
                              e,
                              it,
                              GestureDetector(
                                onTap: () {
                                  setState(() => _selectedId = '${it['id']}');
                                  _menu(cellContext, it);
                                },
                                child: slot,
                              ));
                        }),
                    ]),
                  ]),
                );
              }),
      ),
    ]);
  }

  String _historyLine(AppStrings s, RulesEngine e, Map<String, dynamic> h) => stashHistoryLine(s, e, h);
}

/// Texto de uma linha do histórico (baú do viajante e baús do mapa).
String stashHistoryLine(AppStrings s, RulesEngine e, Map<String, dynamic> h) {
  String place(Map t, String? name) => switch (t['type']) {
        'stash' => s.t('stash.name'),
        'chest' => name ?? s.t('chest.title'),
        _ => name ?? '?',
      };
  final to = ((h['to'] as List?) ?? const []).whereType<Map>().map((t) => '${t['qty']}→${place(t, t['name'] as String?)}').join(', ');
  final fromMap = (h['from'] as Map?) ?? const {};
  final from = fromMap['type'] == 'char' || fromMap.isEmpty ? '${h['fromName'] ?? h['by']}' : place(fromMap, h['fromName'] as String?);
  if (h['kind'] == StashOpKind.reward) {
    return s.t('stash.histReward', {'n': '${h['qty']}', 'money': e.formatMoney((h['money'] as num? ?? 0).toInt(), s.pick)});
  }
  if (h['kind'] == StashOpKind.money) {
    return s.t('stash.histMoney', {'by': '${h['by']}', 'from': from, 'money': e.formatMoney((h['money'] as num? ?? 0).toInt(), s.pick), 'to': to});
  }
  return s.t('stash.histItem', {'by': '${h['by']}', 'from': from, 'item': '${h['item']}', 'to': to});
}

/// Moeda entre uma ficha própria e um recipiente (baú do viajante ou do
/// mapa): depositar ou retirar, na menor unidade do sistema.
Future<void> runMoneyTransfer(BuildContext context,
    {required SharedInventory shared, required StashPlace box, required String boxLabel, required bool deposit}) async {
  final s = context.strings;
  final e = shared.engine;
  if (box.isStash && !shared.exploring) return showModeBlocked(context);
  final own = shared.characters().where(shared.controlsChar).toList();
  if (own.isEmpty) return showStashResult(context, 'stash.err.target', '');
  final ctrl = TextEditingController();
  var who = own.first;
  final boxRev = currentRevs(shared.context(), box);
  final mode = shared.mode().name;
  final unit = e.currencyUnits.isEmpty ? '' : s.pick(e.currencyUnits.first['abbr']);
  final have = shared.context().box(box)?.money ?? 0;
  final amount = await showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(scrollable: true,
        title: Text(s.t(deposit ? 'stash.depositMoney' : 'stash.withdrawMoney')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(boxLabel, style: const TextStyle(color: HubColors.textMuted, fontSize: 12)),
          DropdownButton<Character>(
            value: who,
            isExpanded: true,
            items: [for (final c in own) DropdownMenuItem(value: c, child: Text(c.name))],
            onChanged: (v) => set(() => who = v!),
          ),
          Text('${s.t('stash.available')}: ${e.formatMoney(deposit ? e.moneyTotal(who) : have, s.pick)}'),
          TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: s.t('inv.amount'), suffixText: unit, helperText: s.t('stash.smallestUnit')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)), child: Text(s.t('common.confirm'))),
        ],
      ),
    ),
  );
  ctrl.dispose();
  if (amount == null || amount <= 0 || !context.mounted) return;
  final src = deposit ? StashPlace.character(who.id) : box;
  final err = await shared.submit(buildOp(
      opId: newOpId(),
      kind: StashOpKind.money,
      by: shared.actor,
      from: src,
      moves: [(deposit ? box : StashPlace.character(who.id), amount)],
      revs: deposit ? currentRevs(shared.context(), src) : boxRev,
      mode: mode));
  if (context.mounted) showStashResult(context, err, s.t('stash.done'));
}

/// Descrição de um item de inventário (nome, tipo, peso e notas).
Future<void> showItemInfo(BuildContext context, RulesEngine e, Map<String, dynamic> item) {
  final s = context.strings;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        itemIconWidget(item),
        const SizedBox(width: 8),
        Expanded(child: Text('${qtyOf(item) > 1 ? '${qtyOf(item)}× ' : ''}${shownItemName(s, item)}')),
      ]),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(itemDetailsFor(s, item, () => describeItem(s, e, item)), style: const TextStyle(color: HubColors.textMuted)),
            if (item['weight'] != null) Text('${item['weight']} ${item['wUnit'] ?? ''}'),
            if (!hiddenFor(item, isDm: ItemView.isDm) && ((item['notes'] as String?)?.isNotEmpty ?? false)) ...[const SizedBox(height: 8), Text('${item['notes']}')],
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}
