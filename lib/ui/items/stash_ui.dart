import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../../rules/shared_stash.dart';
import '../theme.dart';
import 'item_editor.dart' show itemIcon, describeItem;
import 'reward_dialog.dart';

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
              leading: Icon(itemIcon(widget.item), color: HubColors.gold),
              title: Text('${widget.item['name']}'),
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
      if (c.id != from.id) (StashPlace.character(c.id), c.owner == 'DM' ? c.name : '${c.name} (${c.owner})'),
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

/// Baú comunitário ("Baú do viajante"): itens, moeda e histórico. Jogadores
/// retiram para uma ficha própria; o mestre também distribui ao grupo e gera
/// recompensas.
class StashPanel extends StatefulWidget {
  const StashPanel({super.key, required this.shared, required this.onChanged});
  final SharedInventory shared;
  final VoidCallback onChanged;

  @override
  State<StashPanel> createState() => _StashPanelState();
}

class _StashPanelState extends State<StashPanel> {
  bool _history = false;

  SharedInventory get sh => widget.shared;

  List<(StashPlace, String)> _ownTargets() => [
        for (final c in sh.characters())
          if (sh.controlsChar(c)) (StashPlace.character(c.id), c.owner == 'DM' ? c.name : '${c.name} (${c.owner})'),
      ];

  Future<void> _withdraw(Map<String, dynamic> item, {bool party = false}) async {
    final s = context.strings;
    if (!sh.exploring) return showModeBlocked(context);
    final revs = currentRevs(sh.context(), const StashPlace.stash());
    final mode = sh.mode().name;
    final targets = party
        ? [for (final c in sh.characters()) (StashPlace.character(c.id), c.owner == 'DM' ? c.name : '${c.name} (${c.owner})')]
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
  Future<void> _money(bool deposit) async {
    final s = context.strings;
    final e = sh.engine;
    if (!sh.exploring) return showModeBlocked(context);
    final own = sh.characters().where(sh.controlsChar).toList();
    if (own.isEmpty) return showStashResult(context, 'stash.err.target', '');
    final ctrl = TextEditingController();
    var who = own.first;
    final from = deposit ? null : const StashPlace.stash();
    final stashRev = currentRevs(sh.context(), const StashPlace.stash());
    final mode = sh.mode().name;
    final unit = e.currencyUnits.isEmpty ? '' : s.pick(e.currencyUnits.first['abbr']);
    final amount = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(s.t(deposit ? 'stash.depositMoney' : 'stash.withdrawMoney')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            DropdownButton<Character>(
              value: who,
              isExpanded: true,
              items: [for (final c in own) DropdownMenuItem(value: c, child: Text(c.name))],
              onChanged: (v) => set(() => who = v!),
            ),
            Text('${s.t('stash.available')}: ${e.formatMoney(deposit ? e.moneyTotal(who) : sh.stash['money'] as int, s.pick)}'),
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
    if (amount == null || amount <= 0 || !mounted) return;
    final src = from ?? StashPlace.character(who.id);
    final err = await sh.submit(buildOp(
        opId: newOpId(),
        kind: StashOpKind.money,
        by: sh.actor,
        from: src,
        moves: [(deposit ? const StashPlace.stash() : StashPlace.character(who.id), amount)],
        revs: deposit ? currentRevs(sh.context(), src) : stashRev,
        mode: mode));
    if (mounted) showStashResult(context, err, s.t('stash.done'));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sh.engine;
    final stash = sh.stash;
    final items = stash['items'] as List<Map<String, dynamic>>;
    final history = stash['history'] as List<Map<String, dynamic>>;
    final open = sh.exploring;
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
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Icon(Icons.payments_outlined, size: 18, color: HubColors.gold),
          Text(e.formatMoney(stash['money'] as int, s.pick)),
          TextButton(onPressed: open ? () => _money(true) : null, child: Text(s.t('stash.depositMoney'))),
          TextButton(onPressed: open ? () => _money(false) : null, child: Text(s.t('stash.withdrawMoney'))),
          if (sh.isDm)
            FilledButton.tonalIcon(
              icon: const Icon(Icons.auto_awesome, size: 16),
              label: Text(s.t('reward.title')),
              onPressed: () => showRewardDialog(context, shared: sh).then((_) {
                if (mounted) setState(() {});
              }),
            ),
        ]),
      ),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, label: Text(s.t('stash.items', {'n': '${items.length}'}))),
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
            : items.isEmpty
                ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(s.t('stash.empty'), textAlign: TextAlign.center)))
                : ListView(padding: const EdgeInsets.all(8), children: [
                    for (final it in items)
                      Card(
                        child: ListTile(
                          dense: true,
                          leading: Icon(itemIcon(it), color: HubColors.gold),
                          title: Text('${qtyOf(it) > 1 ? '${qtyOf(it)}× ' : ''}${it['name']}'),
                          subtitle: Text(describeItem(s, e, it), maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: s.t('stash.withdraw'),
                              icon: const Icon(Icons.download_outlined),
                              onPressed: open ? () => _withdraw(it) : null,
                            ),
                            if (sh.isDm)
                              IconButton(
                                tooltip: s.t('stash.distribute'),
                                icon: const Icon(Icons.groups_outlined),
                                onPressed: open ? () => _withdraw(it, party: true) : null,
                              ),
                          ]),
                        ),
                      ),
                  ]),
      ),
    ]);
  }

  String _historyLine(AppStrings s, RulesEngine e, Map<String, dynamic> h) {
    final to = ((h['to'] as List?) ?? const []).whereType<Map>().map((t) {
      final where = t['type'] == 'stash' ? s.t('stash.name') : '${t['name'] ?? '?'}';
      return '${t['qty']}→$where';
    }).join(', ');
    final from = (h['from'] as Map?)?['type'] == 'stash' ? s.t('stash.name') : '${h['fromName'] ?? h['by']}';
    if (h['kind'] == StashOpKind.reward) {
      return s.t('stash.histReward', {'n': '${h['qty']}', 'money': e.formatMoney((h['money'] as num? ?? 0).toInt(), s.pick)});
    }
    if (h['kind'] == StashOpKind.money) {
      return s.t('stash.histMoney', {'by': '${h['by']}', 'from': from, 'money': e.formatMoney((h['money'] as num? ?? 0).toInt(), s.pick), 'to': to});
    }
    return s.t('stash.histItem', {'by': '${h['by']}', 'from': from, 'item': '${h['item']}', 'to': to});
  }
}
