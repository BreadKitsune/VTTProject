import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/item_data.dart';
import '../../games/translations.dart';
import '../../rules/shared_stash.dart';
import '../../rules/treasure.dart';
import '../theme.dart';
import 'item_compendium.dart';
import 'stash_ui.dart';

/// Mestre: gera a recompensa do nível (prévia editável e descartável) e
/// confirma uma única vez. Com [dest] (ex.: um baú do mapa) o destino é fixo
/// e só entram até [maxLines] itens (os espaços livres do baú).
Future<bool?> showRewardDialog(BuildContext context, {required SharedInventory shared, StashPlace? dest, int? maxLines}) =>
    showDialog<bool>(context: context, builder: (_) => _RewardDialog(shared: shared, fixedDest: dest, maxLines: maxLines));

class _RewardDialog extends StatefulWidget {
  const _RewardDialog({required this.shared, this.fixedDest, this.maxLines});
  final SharedInventory shared;
  final StashPlace? fixedDest;
  final int? maxLines;

  @override
  State<_RewardDialog> createState() => _RewardDialogState();
}

class _RewardDialogState extends State<_RewardDialog> {
  SharedInventory get sh => widget.shared;
  String get system => sh.engine.system.id;

  ItemCatalog? _cat;
  Map<String, dynamic>? _rules;
  late int _level;
  late int _party;
  int _seed = Random().nextInt(1 << 31);
  final Set<String> _rarities = {'common'};
  RewardPreview? _preview;

  /// Linhas descartadas da prévia (as cotas ficam para depois).
  final Set<int> _removed = {};
  bool _includeMoney = true;
  late StashPlace _dest = widget.fixedDest ?? const StashPlace.stash();
  bool _busy = false;
  late final _seedCtrl = TextEditingController(text: '$_seed');

  @override
  void initState() {
    super.initState();
    final pcs = sh.characters().where((c) => c.owner != 'DM').toList();
    final group = pcs.isEmpty ? sh.characters() : pcs;
    _party = group.isEmpty ? 4 : group.length;
    _level = group.isEmpty ? 1 : (group.fold<int>(0, (a, c) => a + c.level) / group.length).round().clamp(1, 20);
    ItemCatalog.load(system).then((c) async {
      final r = await ItemData.rules();
      if (!mounted) return;
      setState(() {
        _cat = c;
        _rules = (r['rules'] as Map?)?.cast<String, dynamic>();
        _generate();
      });
    });
  }

  @override
  void dispose() {
    _seedCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _granted => ((sh.stash['treasure'] as Map?)?['$_level'] as Map?)?.cast<String, dynamic>();

  void _generate() {
    _removed.clear();
    _preview = _cat == null
        ? null
        : generateReward(
            rules: _rules,
            system: system,
            level: _level,
            partySize: _party,
            catalog: _cat!.items,
            seed: _seed,
            granted: _granted,
            rarities: _rarities,
          );
    // Baú do mapa: o que não cabe fica de fora (as cotas ficam para depois).
    final max = widget.maxLines;
    if (max != null) {
      for (var i = max; i < (_preview?.lines.length ?? 0); i++) {
        _removed.add(i);
      }
    }
  }

  List<RewardLine> get _lines => [
        for (var i = 0; i < (_preview?.lines.length ?? 0); i++)
          if (!_removed.contains(i)) _preview!.lines[i],
      ];

  Future<void> _confirm() async {
    final p = _preview;
    if (p == null) return;
    final s = context.strings;
    final e = sh.engine;
    final lines = _lines;
    final money = _includeMoney ? p.money : 0;
    final value = lines.fold<num>(0, (a, l) => a + l.value) + money;
    final quota = {'permanent': <String, int>{}, 'consumable': <String, int>{}};
    for (final l in lines) {
      final m = quota[l.consumable ? 'consumable' : 'permanent']!;
      m['${l.level}'] = (m['${l.level}'] ?? 0) + 1;
    }
    final rewardId = '${p.rewardId}-${_removed.length}';
    final op = {
      'opId': 'reward:$rewardId',
      'rewardId': rewardId,
      'kind': StashOpKind.reward,
      'by': sh.actor,
      'level': p.level,
      'value': value,
      'quota': quota,
      'grants': [
        for (final l in lines) {'to': _dest.toJson(), 'item': compendiumToInventory(e, s, l.item, qty: l.qty)..remove('id')},
      ],
      'money': [
        if (money > 0) {'to': _dest.toJson(), 'amount': money},
      ],
    };
    setState(() => _busy = true);
    final err = await sh.submit(op);
    if (!mounted) return;
    setState(() => _busy = false);
    showStashResult(context, err, s.t('reward.done'));
    if (err == null) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sh.engine;
    final p = _preview;
    final g = _granted;
    final pt = GameTranslations.language != null;
    String money(num v) => e.formatMoney(v.round(), s.pick);
    return AlertDialog(
      title: Text(s.t('reward.title')),
      content: SizedBox(
        width: 640,
        height: 560,
        child: _cat == null
            ? const Center(child: CircularProgressIndicator())
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(
                    width: 110,
                    child: DropdownButtonFormField<int>(
                      initialValue: _level,
                      decoration: InputDecoration(labelText: s.t('reward.level'), isDense: true),
                      items: [for (var l = 1; l <= 20; l++) DropdownMenuItem(value: l, child: Text('$l'))],
                      onChanged: (v) => setState(() {
                        _level = v!;
                        _generate();
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 110,
                    child: DropdownButtonFormField<int>(
                      initialValue: _party,
                      decoration: InputDecoration(labelText: s.t('reward.party'), isDense: true),
                      items: [for (var n = 1; n <= 10; n++) DropdownMenuItem(value: n, child: Text('$n'))],
                      onChanged: (v) => setState(() {
                        _party = v!;
                        _generate();
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: TextField(
                      controller: _seedCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(labelText: s.t('reward.seed'), isDense: true),
                      onSubmitted: (v) => setState(() {
                        _seed = int.tryParse(v) ?? _seed;
                        _generate();
                      }),
                    ),
                  ),
                  IconButton(
                    tooltip: s.t('reward.reroll'),
                    icon: const Icon(Icons.casino_outlined),
                    onPressed: () => setState(() {
                      _seed = Random().nextInt(1 << 31);
                      _seedCtrl.text = '$_seed';
                      _generate();
                    }),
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
                        _generate();
                      }),
                    ),
                ]),
                const SizedBox(height: 6),
                if (p == null)
                  Text(s.t('reward.noTable'))
                else ...[
                  Text(
                    s.t('reward.budget', {
                      'total': money(p.budget),
                      'money': money(p.money + ((g?['money'] as num?) ?? 0)),
                      'granted': money(p.alreadyGranted),
                    }),
                    style: const TextStyle(fontSize: 12, color: HubColors.textMuted),
                  ),
                  if (p.manualAdjust)
                    Text(s.t('reward.small'), style: const TextStyle(fontSize: 12, color: HubColors.ember)),
                  if (_party > 4) Text(s.t('reward.big'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                  for (final (perm, lvl, n) in p.openQuotas)
                    Text(s.t('reward.open', {'n': '$n', 'lvl': '$lvl', 'kind': s.t(perm ? 'reward.permanent' : 'reward.consumable')}),
                        style: const TextStyle(fontSize: 12, color: HubColors.ember)),
                  const Divider(),
                  Expanded(
                    child: ListView(children: [
                      for (var i = 0; i < p.lines.length; i++)
                        if (!_removed.contains(i))
                          ListTile(
                            dense: true,
                            leading: Icon(p.lines[i].consumable ? Icons.local_drink_outlined : Icons.shield_outlined, color: HubColors.gold),
                            title: Text('${p.lines[i].qty > 1 ? '${p.lines[i].qty}× ' : ''}${itemName(s, p.lines[i].item)}'),
                            subtitle: Text([
                              s.t(p.lines[i].consumable ? 'reward.consumable' : 'reward.permanent'),
                              s.t('item.levelN', {'n': '${p.lines[i].level}'}),
                              lotPrice(money(p.lines[i].value), (p.lines[i].item['per'] as num?)?.toInt(), pt: pt),
                            ].join(' · ')),
                            trailing: IconButton(
                              tooltip: s.t('reward.drop'),
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(() => _removed.add(i)),
                            ),
                          ),
                      CheckboxListTile(
                        dense: true,
                        value: _includeMoney,
                        onChanged: (v) => setState(() => _includeMoney = v ?? true),
                        title: Text(s.t('reward.money', {'money': money(p.money)})),
                      ),
                    ]),
                  ),
                  Builder(builder: (_) {
                    final v = _lines.fold<num>(0, (a, l) => a + l.value) + (_includeMoney ? p.money : 0);
                    return Text(s.t('reward.total', {'v': money(v), 'left': money(p.budget - p.alreadyGranted - v)}),
                        style: const TextStyle(fontWeight: FontWeight.w700));
                  }),
                  if (widget.maxLines != null && p.lines.length > widget.maxLines!)
                    Text(s.t('chest.rewardCut', {'n': '${widget.maxLines}'}), style: const TextStyle(fontSize: 12, color: HubColors.ember)),
                  if (widget.fixedDest == null)
                    DropdownButtonFormField<String?>(
                      initialValue: _dest.charId,
                      decoration: InputDecoration(labelText: s.t('reward.dest'), isDense: true),
                      items: [
                        DropdownMenuItem(value: null, child: Text(s.t('stash.name'))),
                        for (final c in sh.characters()) DropdownMenuItem(value: c.id, child: Text(c.name)),
                      ],
                      onChanged: (v) => setState(() => _dest = v == null ? const StashPlace.stash() : StashPlace.character(v)),
                    ),
                ],
              ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('reward.discard'))),
        FilledButton(
          onPressed: _busy || p == null || (_lines.isEmpty && (!_includeMoney || p.money == 0)) ? null : _confirm,
          child: Text(s.t('reward.confirm')),
        ),
      ],
    );
  }
}
