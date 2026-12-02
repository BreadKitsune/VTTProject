import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/dice.dart';
import '../../core/image_store.dart';
import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../items/item_compendium.dart';
import '../widgets/hub_widgets.dart';
import 'character_sheet.dart' show signed;

/// Criação de personagem: nome, classe, ancestralidade, jogador e,
/// se o sistema definir `abilityGeneration`, o método de atributos
/// (compra de pontos, 4d6, arranjo padrão ou manual) com bônus +2/+1.
class NewCharacterDialog extends StatefulWidget {
  const NewCharacterDialog({super.key, required this.engine, this.owner, this.lockOwner = false});
  final RulesEngine engine;

  /// Jogador já definido (ex.: jogador criando a própria ficha).
  final String? owner;
  final bool lockOwner;

  @override
  State<NewCharacterDialog> createState() => _NewCharacterDialogState();
}

class _NewCharacterDialogState extends State<NewCharacterDialog> {
  final _name = TextEditingController();
  late final _owner = TextEditingController(text: widget.owner ?? 'DM');
  final _roller = DiceRoller();
  String? _classId;
  String? _ancestryId;
  late String _method;

  /// Compra de pontos e manual: valor direto por atributo.
  late Map<String, int> _scores;

  /// Arranjo/4d6: valores disponíveis e qual índice foi para cada atributo.
  List<int> _pool = [];
  List<String> _rollDetails = [];
  Map<String, int?> _assign = {};

  /// Bônus +2/+1: atributo escolhido para cada bônus.
  List<String?> _bonusTargets = [];

  /// Aumentos (Paizo): livres da ancestralidade, antecedente, chave e livres.
  List<String?> _ancFree = [];
  final List<String?> _bgBoosts = [null, null];
  String? _classKey;
  final Set<String> _freeBoosts = {};

  /// Imagens escolhidas (token e retrato).
  String? _tokenImage;
  String? _portraitImage;

  /// Equipamento inicial: compras (PF/SF, com dinheiro inicial) ou kit (5e).
  ItemCatalog? _catalog;
  List<Map<String, dynamic>>? _bought;
  int _change = 0;
  String? _packId;

  bool get _usesShop => e.startingMoney != null;
  bool get _usesKits => e.system.raw['startingEquipment'] is Map;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_catalog == null && (_usesKits || _usesShop)) {
      ItemCatalog.load(e.system.id).then((c) {
        if (mounted) setState(() => _catalog = c);
      });
    }
  }

  /// Pacotes de equipamento da 5e (itens do compêndio com conteúdo).
  List<Map<String, dynamic>> get _packs =>
      (_catalog?.items ?? const []).where((i) => ((i['contents'] as List?) ?? const []).isNotEmpty).toList();

  /// Itens que entram no inventário na criação.
  List<Map<String, dynamic>> _startingItems(AppStrings s) {
    final cat = _catalog;
    if (_usesShop) return _bought ?? const [];
    if (!_usesKits || cat == null) return const [];
    final out = <Map<String, dynamic>>[];
    final start = (e.system.raw['startingEquipment'] as Map)[_classId] as Map?;
    for (final x in ((start?['fixed'] as List?) ?? const []).whereType<Map>()) {
      final it = cat.byId('${x['id']}');
      if (it != null) out.add(compendiumToInventory(e, s, it, qty: (x['qty'] as num?)?.toInt() ?? 1));
    }
    final pack = cat.byId(_packId ?? '');
    for (final x in ((pack?['contents'] as List?) ?? const []).whereType<Map>()) {
      final it = cat.byId('${x['id']}');
      if (it != null) out.add(compendiumToInventory(e, s, it, qty: (x['qty'] as num?)?.toInt() ?? 1));
    }
    return out;
  }

  RulesEngine get e => widget.engine;
  List<String> get _attrIds => [for (final a in e.system.attributes) a['id'] as String];

  @override
  void initState() {
    super.initState();
    _method = e.generationMethods.isEmpty ? 'manual' : e.generationMethods.first;
    _bonusTargets = List.filled(e.generationBonuses.length, null);
    _resetMethod();
  }

  void _resetMethod() {
    _rollDetails = [];
    switch (_method) {
      case 'pointBuy':
        final min = (e.pointBuyCfg['min'] as num?)?.toInt() ?? 8;
        _scores = {for (final id in _attrIds) id: min};
      case 'standardArray':
        _setPool(e.standardArray);
      case 'random':
        _rollAll();
      default:
        _scores = {for (final id in _attrIds) id: e.scoreDefault};
    }
  }

  void _setPool(List<int> values) {
    _pool = values;
    _assign = {
      for (var i = 0; i < _attrIds.length; i++) _attrIds[i]: i < values.length ? i : null,
    };
  }

  void _rollAll() {
    final results = List.generate(_attrIds.length, (_) => _roller.roll(e.randomRoll));
    _rollDetails = [for (final r in results) r.breakdown];
    _setPool([for (final r in results) r.total]);
  }

  bool get _usesPool => _method == 'standardArray' || _method == 'random';
  bool get _usesBonuses => _method != 'manual' && _method != 'boosts' && e.generationBonuses.isNotEmpty;

  Map<String, dynamic>? get _ancestry => e.ancestries.where((a) => a['id'] == _ancestryId).firstOrNull;
  List<String> get _ancFixed =>
      ((_ancestry?['boosts'] as List?) ?? const []).map((x) => '$x').where((x) => x != 'free').toList();
  List<String> get _ancFlaws => ((_ancestry?['flaws'] as List?) ?? const []).map((x) => '$x').toList();
  int get _ancFreeCount => ((_ancestry?['boosts'] as List?) ?? const []).where((x) => x == 'free').length;
  int get _freeCount => (((e.generationCfg['boosts'] as Map?)?['free']) as num?)?.toInt() ?? 4;

  /// Ao trocar ancestralidade/classe, ajusta as escolhas dependentes.
  void _syncBoostSlots() {
    _ancFree = List.generate(_ancFreeCount, (i) => i < _ancFree.length ? _ancFree[i] : null);
    for (var i = 0; i < _ancFree.length; i++) {
      if (_ancFixed.contains(_ancFree[i])) _ancFree[i] = null;
    }
    final keys = e.keyAttributes(_classId);
    if (!keys.contains(_classKey)) _classKey = keys.firstOrNull;
  }

  int get _budget => (e.pointBuyCfg['budget'] as num?)?.toInt() ?? 27;
  int get _spent => e.pointBuyCost(_scores) ?? 999;

  /// Valores finais (antes do bônus) de cada atributo.
  Map<String, int> get _baseScores {
    if (_method == 'boosts') {
      return e.boostedModifiers(
        ancestryId: _ancestryId,
        ancestryFree: _ancFree,
        background: _bgBoosts,
        classKey: _classKey,
        free: _freeBoosts,
      );
    }
    if (!_usesPool) return _scores;
    return {
      for (final id in _attrIds)
        id: _assign[id] == null ? e.scoreDefault : _pool[_assign[id]!],
    };
  }

  Map<String, int> get _finalScores {
    final base = Map.of(_baseScores);
    if (_usesBonuses) {
      for (var i = 0; i < _bonusTargets.length; i++) {
        final t = _bonusTargets[i];
        if (t != null) base[t] = (base[t]! + e.generationBonuses[i]).clamp(e.scoreMin, e.scoreMax);
      }
    }
    return base;
  }

  bool get _valid {
    if (_name.text.trim().isEmpty) return false;
    if (_method == 'pointBuy' && _spent > _budget) return false;
    if (_usesPool && _assign.values.any((v) => v == null)) return false;
    if (_method == 'boosts') {
      if (_ancFree.any((x) => x == null) || _bgBoosts.any((x) => x == null)) return false;
      if (_freeBoosts.length != _freeCount) return false;
      if (e.keyAttributes(_classId).isNotEmpty && _classKey == null) return false;
    }
    // PF/SF: passar pela loja do dinheiro inicial antes de concluir.
    if (_usesShop && _bought == null) return false;
    return true;
  }

  void _create() {
    if (!_valid) return;
    final c = e.createCharacter(
      name: _name.text.trim(),
      owner: _owner.text.trim().isEmpty ? 'DM' : _owner.text.trim(),
      classId: _classId,
      ancestryId: _ancestryId,
    );
    c.scores.addAll(_finalScores);
    c.tokenImage = _tokenImage;
    c.keyAttribute = _classKey ?? e.keyAttributes(_classId).firstOrNull;
    c.portraitImage = _portraitImage;
    c.inventory.addAll(_startingItems(context.strings));
    if (_usesShop) e.setMoneyTotal(c, _change);
    c.hp = e.maxHp(c);
    Navigator.pop<Character>(context, c);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    DropdownButtonFormField<String?> dropdown(String label, String? value,
            List<Map<String, dynamic>> items, ValueChanged<String?> on) =>
        DropdownButtonFormField<String?>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            const DropdownMenuItem(value: null, child: Text('—')),
            for (final i in items)
              DropdownMenuItem(value: i['id'] as String, child: Text(s.pick(i['name']))),
          ],
          onChanged: on,
        );

    return AlertDialog(
      title: Text(s.t('sheet.new')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                maxLength: 40,
                decoration: InputDecoration(labelText: s.t('sheet.name')),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _create(),
              ),
              if (e.classes.isNotEmpty) ...[
                dropdown(s.t('sheet.class'), _classId, e.classes, (v) => setState(() {
                      _classId = v;
                      _syncBoostSlots();
                    })),
                const SizedBox(height: 12),
              ],
              if (e.ancestries.isNotEmpty) ...[
                dropdown(s.t('sheet.ancestry'), _ancestryId, e.ancestries, (v) => setState(() {
                      _ancestryId = v;
                      _syncBoostSlots();
                    })),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _owner,
                enabled: !widget.lockOwner,
                maxLength: 24,
                decoration: InputDecoration(labelText: s.t('sheet.owner')),
              ),
              SectionTitle(s.t('gen.images')),
              Row(children: [
                Expanded(child: _imagePicker(s, s.t('gen.tokenImage'), _tokenImage, true, (v) => _tokenImage = v)),
                const SizedBox(width: 10),
                Expanded(child: _imagePicker(s, s.t('gen.portrait'), _portraitImage, false, (v) => _portraitImage = v)),
              ]),
              if (e.generationMethods.isNotEmpty) ..._generation(s),
              if (_usesShop || _usesKits) ..._equipment(s),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(onPressed: _valid ? _create : null, child: Text(s.t('common.confirm'))),
      ],
    );
  }

  List<Widget> _equipment(AppStrings s) {
    final items = _startingItems(s);
    return [
      SectionTitle(s.t('gen.equipment')),
      if (_usesShop) ...[
        Text(s.t('gen.shopHint', {'money': s.pick(e.currencyCfg['startingText'])}),
            style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        const SizedBox(height: 6),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.storefront),
          label: Text(_bought == null ? s.t('gen.openShop') : s.t('gen.reopenShop')),
          onPressed: () async {
            final r = await showStartingShop(context, engine: e, budget: e.startingMoney!);
            if (r != null) {
              setState(() {
                _bought = r.$1;
                _change = r.$2;
              });
            }
          },
        ),
        if (_bought != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(s.t('gen.change', {'money': e.formatMoney(_change, s.pick)}),
                style: const TextStyle(color: HubColors.gold)),
          ),
      ],
      if (_usesKits) ...[
        Text(s.t('gen.kitsHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        if (_catalog == null)
          const LinearProgressIndicator()
        else
          DropdownButtonFormField<String?>(
            initialValue: _packId,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.t('gen.pack')),
            items: [
              DropdownMenuItem(value: null, child: Text(s.t('gen.noPack'))),
              for (final p in _packs) DropdownMenuItem(value: '${p['id']}', child: Text(itemName(s, p))),
            ],
            onChanged: (v) => setState(() => _packId = v),
          ),
        for (final c in ((((e.system.raw['startingEquipment'] as Map)[_classId] as Map?)?['choices'] as List?) ?? const []))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('• $c', style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          ),
      ],
      if (items.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (final i in items)
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text('${(i['qty'] as num? ?? 1) > 1 ? '${i['qty']}× ' : ''}${i['name']}', style: const TextStyle(fontSize: 11)),
              ),
          ]),
        ),
    ];
  }

  Widget _imagePicker(AppStrings s, String label, String? path, bool round, ValueChanged<String?> set) {
    final file = path == null ? null : File(path);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final dest = await ImageStore.pickAndImport('characters');
        if (dest != null) setState(() => set(dest));
      },
      child: Container(
        height: round ? 96 : 120,
        decoration: BoxDecoration(
          color: HubColors.panelLight.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: HubColors.gold.withValues(alpha: 0.35)),
        ),
        child: Row(children: [
          const SizedBox(width: 10),
          Container(
            width: round ? 64 : 72,
            height: round ? 64 : 96,
            decoration: BoxDecoration(
              shape: round ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: round ? null : BorderRadius.circular(8),
              color: Colors.black26,
              image: file != null ? DecorationImage(image: FileImage(file), fit: BoxFit.cover) : null,
            ),
            child: file == null ? const Icon(Icons.add_photo_alternate_outlined, color: HubColors.textMuted) : null,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          if (file != null)
            IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() => set(null))),
        ]),
      ),
    );
  }

  List<Widget> _boostsSection(AppStrings s, String Function(String) attrName, Map<String, int> finals) {
    final keys = e.keyAttributes(_classId);
    Widget pick(String? value, Set<String> exclude, ValueChanged<String?> on, {String label = '+1'}) => SizedBox(
          width: 150,
          child: DropdownButtonFormField<String?>(
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(labelText: label, isDense: true),
            items: [
              const DropdownMenuItem(value: null, child: Text('—')),
              for (final id in _attrIds)
                if (id == value || !exclude.contains(id)) DropdownMenuItem(value: id, child: Text(attrName(id))),
            ],
            onChanged: (v) => setState(() => on(v)),
          ),
        );
    return [
      Text(s.t('gen.boosts.hint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      const SizedBox(height: 8),
      Text(s.t('gen.boosts.ancestry'), style: const TextStyle(color: HubColors.gold)),
      if (_ancestry == null)
        Text(s.t('gen.boosts.pickAncestry'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted))
      else
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final b in _ancFixed) Chip(label: Text('+1 ${attrName(b)}')),
          for (final f in _ancFlaws)
            Chip(label: Text('−1 ${attrName(f)}'), backgroundColor: HubColors.ember.withValues(alpha: 0.25)),
          for (var i = 0; i < _ancFree.length; i++)
            pick(_ancFree[i], {..._ancFixed, for (var j = 0; j < _ancFree.length; j++) if (j != i) ?_ancFree[j]},
                (v) => _ancFree[i] = v, label: s.t('gen.boosts.freeOne')),
        ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.background'), style: const TextStyle(color: HubColors.gold)),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < 2; i++)
          pick(_bgBoosts[i], {if (_bgBoosts[1 - i] != null) _bgBoosts[1 - i]!}, (v) => _bgBoosts[i] = v),
      ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.class'), style: const TextStyle(color: HubColors.gold)),
      if (keys.isEmpty)
        Text(s.t('gen.boosts.pickClass'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted))
      else
        Wrap(spacing: 8, children: [
          for (final k in keys)
            ChoiceChip(
              avatar: const Icon(Icons.star, size: 16, color: HubColors.gold),
              label: Text('+1 ${attrName(k)}'),
              selected: _classKey == k,
              onSelected: (_) => setState(() => _classKey = k),
            ),
        ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.free', {'n': '${_freeBoosts.length}', 'max': '$_freeCount'}),
          style: const TextStyle(color: HubColors.gold)),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final id in _attrIds)
          FilterChip(
            label: Text(attrName(id)),
            selected: _freeBoosts.contains(id),
            onSelected: (on) => setState(() {
              if (on && _freeBoosts.length < _freeCount) _freeBoosts.add(id);
              if (!on) _freeBoosts.remove(id);
            }),
          ),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final id in _attrIds) KeyAttributeBox(label: attrName(id), value: signed(finals[id]!), isKey: id == _classKey),
      ]),
    ];
  }

  List<Widget> _generation(AppStrings s) {
    String attrName(String id) =>
        s.pick(e.system.attributes.firstWhere((a) => a['id'] == id)['name']);
    final finals = _finalScores;

    Widget scoreRow(String id, Widget control) {
      final mod = e.modifier(Character(id: '', name: '', scores: {id: finals[id]!}), id);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 120, child: Text(attrName(id))),
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: control)),
          SizedBox(
            width: 70,
            child: Text('${finals[id]} (${signed(mod)})',
                textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );
    }

    return [
      SectionTitle(s.t('gen.title')),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final m in e.generationMethods)
          ChoiceChip(
            label: Text(s.t('gen.$m')),
            selected: _method == m,
            onSelected: (_) => setState(() {
              _method = m;
              _resetMethod();
            }),
          ),
      ]),
      const SizedBox(height: 6),
      Text(s.t('gen.$_method.hint'),
          style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      const SizedBox(height: 8),
      if (_method == 'boosts') ..._boostsSection(s, attrName, finals),
      if (_method == 'pointBuy') ...[
        Text(
          s.t('gen.points', {'left': '${_budget - _spent}', 'total': '$_budget'}),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: _spent > _budget ? HubColors.ember : HubColors.gold,
          ),
        ),
        for (final id in _attrIds)
          scoreRow(
            id,
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: _scores[id]! > ((e.pointBuyCfg['min'] as num?) ?? 8)
                    ? () => setState(() => _scores[id] = _scores[id]! - 1)
                    : null,
              ),
              Text('${_scores[id]}'),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline),
                onPressed: _scores[id]! < ((e.pointBuyCfg['max'] as num?) ?? 15) &&
                        (e.pointBuyCost({..._scores, id: _scores[id]! + 1}) ?? 999) <= _budget
                    ? () => setState(() => _scores[id] = _scores[id]! + 1)
                    : null,
              ),
            ]),
          ),
      ],
      if (_usesPool) ...[
        if (_method == 'random')
          Row(children: [
            Expanded(
              child: Text(_rollDetails.join('  '),
                  style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.casino),
              label: Text(s.t('gen.reroll')),
              onPressed: () => setState(_rollAll),
            ),
          ]),
        for (final id in _attrIds)
          scoreRow(
            id,
            DropdownButton<int?>(
              value: _assign[id],
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: null, child: Text('—')),
                for (var i = 0; i < _pool.length; i++)
                  if (_assign[id] == i || !_assign.values.contains(i))
                    DropdownMenuItem(value: i, child: Text('${_pool[i]}')),
              ],
              onChanged: (v) => setState(() => _assign[id] = v),
            ),
          ),
      ],
      if (_method == 'manual')
        for (final id in _attrIds)
          scoreRow(
            id,
            Row(children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => setState(
                    () => _scores[id] = (_scores[id]! - 1).clamp(e.scoreMin, e.scoreMax)),
              ),
              Text('${_scores[id]}'),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => setState(
                    () => _scores[id] = (_scores[id]! + 1).clamp(e.scoreMin, e.scoreMax)),
              ),
            ]),
          ),
      if (_usesBonuses) ...[
        const SizedBox(height: 8),
        Text(s.t('gen.bonuses'), style: const TextStyle(color: HubColors.textMuted)),
        Wrap(spacing: 12, children: [
          for (var i = 0; i < e.generationBonuses.length; i++)
            SizedBox(
              width: 160,
              child: DropdownButtonFormField<String?>(
                initialValue: _bonusTargets[i],
                isExpanded: true,
                decoration: InputDecoration(labelText: '+${e.generationBonuses[i]}', isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('—')),
                  for (final id in _attrIds)
                    if (_bonusTargets[i] == id || !_bonusTargets.contains(id))
                      DropdownMenuItem(value: id, child: Text(attrName(id))),
                ],
                onChanged: (v) => setState(() => _bonusTargets[i] = v),
              ),
            ),
        ]),
      ],
    ];
  }
}

/// Caixa de atributo; o atributo-chave da classe brilha e ganha uma estrela.
class KeyAttributeBox extends StatelessWidget {
  const KeyAttributeBox({super.key, required this.label, required this.value, required this.isKey});
  final String label;
  final String value;
  final bool isKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 104,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: HubColors.panelLight.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isKey ? HubColors.gold : HubColors.gold.withValues(alpha: 0.25), width: isKey ? 2 : 1),
        boxShadow: isKey ? [BoxShadow(color: HubColors.gold.withValues(alpha: 0.55), blurRadius: 14)] : null,
      ),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (isKey) const Icon(Icons.star, size: 14, color: HubColors.gold),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
        ]),
        Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}
