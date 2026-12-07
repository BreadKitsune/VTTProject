import '../../games/translations.dart';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'item_editor.dart' show itemIcon;

/// Compêndio de itens de um sistema (`games/<id>/_items.json`).
class ItemCatalog {
  ItemCatalog(this.categories, this.items);
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> items;

  static final Map<String, ItemCatalog> _cache = {};

  static Future<ItemCatalog> load(String systemId) async {
    final key = '$systemId|${GameTranslations.language}';
    final c = _cache[key];
    if (c != null) return c;
    try {
      final j = await GameTranslations.localize(
          systemId, 'items', jsonDecode(await rootBundle.loadString('games/$systemId/_items.json')) as Map<String, dynamic>);
      List<Map<String, dynamic>> maps(Object? v) =>
          ((v as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      return _cache[key] = ItemCatalog(maps(j['categories']), maps(j['items']));
    } catch (_) {
      return ItemCatalog(const [], const []);
    }
  }

  Map<String, dynamic>? byId(String id) => items.where((i) => i['id'] == id).firstOrNull;
}

/// Nome do item no idioma (com o original em inglês quando traduzido).
String itemName(AppStrings s, Map<String, dynamic> i) {
  final tr = translatedText(i['name']);
  final en = originalText(i['name'], '?');
  if (tr != null && tr != en) return '$tr ($en)';
  return en;
}

/// Converte uma entrada do compêndio num item de inventário.
Map<String, dynamic> compendiumToInventory(RulesEngine e, AppStrings s, Map<String, dynamic> i, {int qty = 1}) {
  final kind = '${i['kind'] ?? 'gear'}';
  final baseId = i['baseId'];
  final hasBase = kind == 'weapon'
      ? e.weaponBase(baseId) != null
      : kind == 'armor' && e.armorItems.any((a) => a['id'] == baseId);
  // Peso do compêndio na unidade da ficha (5e: libras do SRD → kg).
  final raw = num.tryParse('${i['bulk'] ?? ''}'.replaceAll(',', '.')) ?? ('${i['bulk']}' == 'L' ? 0.1 : null);
  final weight = raw == null ? null : (raw * e.catalogWeightFactor * 100).round() / 100;
  final summary = s.pick(i['summary']);
  return {
    'id': Character.newId(),
    'name': translatedText(i['name']) ?? originalText(i['name'], '?'),
    'kind': kind == 'consumable' ? 'consumable' : kind,
    if (hasBase) 'baseId': baseId,
    if ((i['level'] as num? ?? 0) > 0) 'level': i['level'],
    'qty': qty,
    'weight': ?weight,
    if (summary.isNotEmpty) 'notes': summary,
    'compendiumId': i['id'],
    'wUnit': '${e.inventoryCfg['weightUnit'] ?? ''}',
    'use': ?_useWithConditions(e, i),
    if (i['starship'] == true) 'starship': true,
  };
}

/// Efeito de uso do item do compêndio, com as condições negativas que o
/// resumo diz remover (ex.: antitoxina tira envenenado).
Map<String, dynamic>? _useWithConditions(RulesEngine e, Map<String, dynamic> i) {
  final use = i['use'] is Map ? Map<String, dynamic>.from(i['use'] as Map) : <String, dynamic>{};
  final text = originalText(i['summary']).toLowerCase();
  if (RegExp(r'remov|reduc|end|counteract|cure|treat|recover|relie').hasMatch(text)) {
    final ids = [
      for (final c in e.system.conditions)
        if (text.contains(originalText(c['name'], '${c['id']}').toLowerCase())) '${c['id']}',
    ];
    if (ids.isNotEmpty) use['removeConditions'] = ids;
  }
  return use.isEmpty ? null : use;
}

/// Escolher um item do sistema (busca e tipo) para o inventário.
Future<Map<String, dynamic>?> pickCatalogItem(BuildContext context, {required RulesEngine engine}) {
  return showDialog<Map<String, dynamic>>(context: context, builder: (_) => _CatalogPicker(engine: engine));
}

class _CatalogPicker extends StatefulWidget {
  const _CatalogPicker({required this.engine});
  final RulesEngine engine;

  @override
  State<_CatalogPicker> createState() => _CatalogPickerState();
}

class _CatalogPickerState extends State<_CatalogPicker> {
  ItemCatalog? _cat;
  String _q = '';
  String? _category;

  @override
  void initState() {
    super.initState();
    ItemCatalog.load(widget.engine.system.id).then((c) {
      if (mounted) setState(() => _cat = c);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final cat = _cat;
    final list = cat == null ? const <Map<String, dynamic>>[] : filterItems(s, cat.items, _q, _category);
    return AlertDialog(
      title: Text(s.t('inv.fromSystem')),
      content: SizedBox(
        width: 560,
        height: 520,
        child: cat == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('itemc.search'), isDense: true),
                  onChanged: (v) => setState(() => _q = v),
                ),
                DropdownButtonFormField<String?>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('itemc.category'), isDense: true),
                  items: [
                    DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))),
                    for (final c in cat.categories) DropdownMenuItem(value: '${c['id']}', child: Text(s.pick(c['name']))),
                  ],
                  onChanged: (v) => setState(() => _category = v),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) => _ItemTile(
                      engine: widget.engine,
                      item: list[i],
                      onTap: () => Navigator.pop(context, compendiumToInventory(widget.engine, s, list[i])),
                    ),
                  ),
                ),
              ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel')))],
    );
  }
}

/// Compêndio de itens na barra lateral: todos pesquisam e veem detalhes e
/// graus; só o mestre entrega itens para as fichas.
class ItemCompendiumPanel extends StatefulWidget {
  const ItemCompendiumPanel({
    super.key,
    required this.engine,
    required this.isDm,
    required this.characters,
    required this.onChanged,
  });

  final RulesEngine engine;
  final bool isDm;
  final List<Character> characters;
  final VoidCallback onChanged;

  @override
  State<ItemCompendiumPanel> createState() => _ItemCompendiumPanelState();
}

class _ItemCompendiumPanelState extends State<ItemCompendiumPanel> {
  ItemCatalog? _cat;
  String _q = '';
  String? _category;

  /// Starfinder: seção separada para os itens de nave.
  bool _ship = false;

  @override
  void initState() {
    super.initState();
    ItemCatalog.load(widget.engine.system.id).then((c) {
      if (mounted) setState(() => _cat = c);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final cat = _cat;
    if (cat == null) return const Center(child: CircularProgressIndicator());
    final hasShip = cat.items.any((i) => i['starship'] == true);
    final pool = cat.items.where((i) => (i['starship'] == true) == (hasShip && _ship)).toList();
    final cats = cat.categories.where((c) => (c['starship'] == true) == (hasShip && _ship)).toList();
    final list = filterItems(s, pool, _q, _category);
    return Column(children: [
      if (hasShip)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(s.t('itemc.personal')), icon: const Icon(Icons.backpack_outlined, size: 16)),
              ButtonSegment(value: true, label: Text(s.t('itemc.starship')), icon: const Icon(Icons.rocket_launch, size: 16)),
            ],
            selected: {_ship},
            onSelectionChanged: (v) => setState(() {
              _ship = v.first;
              _category = null;
            }),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('itemc.search'), isDense: true),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: DropdownButtonFormField<String?>(
          initialValue: _category,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t('itemc.category'), isDense: true),
          items: [
            DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))),
            for (final c in cats) DropdownMenuItem(value: '${c['id']}', child: Text(s.pick(c['name']))),
          ],
          onChanged: (v) => setState(() => _category = v),
        ),
      ),
      if (_category != null)
        Builder(builder: (_) {
          final c = cat.categories.where((c) => c['id'] == _category).firstOrNull;
          return c?['description'] == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Text(s.pick(c!['description']), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                );
        }),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Text(s.t(widget.isDm ? 'itemc.dmHint' : 'itemc.playerHint', {'n': '${list.length}'}),
            style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      ),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: list.length,
          itemBuilder: (context, i) => _ItemTile(
            engine: widget.engine,
            item: list[i],
            onTap: () => showCompendiumItem(context,
                engine: widget.engine,
                item: list[i],
                characters: widget.isDm ? widget.characters : const [],
                onGive: (c, inv) {
                  c.inventory.add({...inv, 'gift': Character.newId()});
                  widget.onChanged();
                }),
          ),
        ),
      ),
    ]);
  }
}

/// Filtra por texto (nome, traços) e categoria.
List<Map<String, dynamic>> filterItems(AppStrings s, List<Map<String, dynamic>> items, String q, String? category) {
  final ql = q.toLowerCase();
  return items.where((i) {
    if (category != null && i['category'] != category) return false;
    if (ql.isEmpty) return true;
    return '${originalText(i['name'])} ${translatedText(i['name']) ?? ''}'.toLowerCase().contains(ql) ||
        ((i['traits'] as List?) ?? const []).any((t) => '$t'.toLowerCase().contains(ql));
  }).toList();
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.engine, required this.item, required this.onTap, this.trailing});
  final RulesEngine engine;
  final Map<String, dynamic> item;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final price = item['price'] as num?;
    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: ListTile(
        dense: true,
        leading: Icon(itemIcon({'kind': item['kind']}), color: HubColors.gold),
        title: Text(itemName(s, item), overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if ((item['level'] as num? ?? 0) > 0) s.t('item.levelN', {'n': '${item['level']}'}),
            if (price != null) engine.formatMoney(price.toInt(), s.pick) else if ('${item['priceText']}'.isNotEmpty) '${item['priceText']}',
            '${item['subcategory'] ?? ''}',
          ].where((t) => t.isNotEmpty).join(' · '),
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11),
        ),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }
}

/// Detalhes do item: preço, nível, traços, resumo e a tabela de graus (SF2e).
/// [characters] não vazio = o mestre pode entregar o item.
Future<void> showCompendiumItem(BuildContext context,
    {required RulesEngine engine,
    required Map<String, dynamic> item,
    List<Character> characters = const [],
    void Function(Character c, Map<String, dynamic> inv)? onGive}) {
  final s = context.strings;
  final e = engine;
  final kind = '${item['kind']}';
  final graded = e.gradeModel && (kind == 'weapon' || kind == 'armor' || kind == 'shield');
  Widget kv(String k, String v) => v.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$k  ', style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
            TextSpan(text: v),
          ])),
        );
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(itemName(s, item)),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            kv(s.t('itemc.category'), '${item['category']}${'${item['subcategory'] ?? ''}'.isEmpty ? '' : ' · ${item['subcategory']}'}'),
            kv(s.t('item.level'), (item['level'] as num? ?? 0) > 0 ? '${item['level']}' : ''),
            kv(s.t('itemc.price'),
                item['price'] != null ? e.formatMoney((item['price'] as num).toInt(), s.pick) : '${item['priceText'] ?? ''}'),
            kv(s.t('itemc.bulk'), '${item['bulk'] ?? ''}'),
            kv(s.t('item.traits'), ((item['traits'] as List?) ?? const []).join(', ')),
            if ('${item['damage'] ?? ''}'.isNotEmpty) kv(s.t('itemc.damage'), '${item['damage']}'),
            if (item['ac'] != null) kv(s.t('itemc.ac'), '${item['ac']}'),
            const SizedBox(height: 6),
            Text(s.pick(item['summary'])),
            if (graded) ...[
              SectionTitle(s.t('itemc.grades')),
              Table(
                columnWidths: const {0: FlexColumnWidth(2)},
                children: [
                  TableRow(children: [
                    Text(s.t('item.grade'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(s.t('item.level'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(kind == 'weapon' ? s.t('itemc.tracking') : s.t('itemc.acBonus'),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(kind == 'weapon' ? s.t('itemc.dice') : s.t('itemc.resilient'),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  for (final g in e.grades)
                    TableRow(children: [
                      Text(s.pick(g['name'])),
                      Text('${g[kind == 'weapon' ? 'weaponLevel' : 'armorLevel']}'),
                      Text('+${g[kind == 'weapon' ? 'tracking' : 'ac']}'),
                      Text('+${g[kind == 'weapon' ? 'dice' : 'resilient']}'),
                    ]),
                ],
              ),
            ],
          ]),
        ),
      ),
      actions: [
        if (characters.isNotEmpty && onGive != null)
          PopupMenuButton<Character>(
            tooltip: s.t('itemc.give'),
            onSelected: (c) {
              onGive(c, compendiumToInventory(e, s, item));
              Navigator.pop(ctx);
              ScaffoldMessenger.maybeOf(context)
                  ?.showSnackBar(SnackBar(content: Text(s.t('itemc.given', {'item': itemName(s, item), 'name': c.name}))));
            },
            itemBuilder: (_) => [
              for (final c in characters)
                PopupMenuItem(value: c, child: Text(c.owner == 'DM' ? c.name : '${c.name} (${c.owner})')),
            ],
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.card_giftcard, color: HubColors.gold),
                const SizedBox(width: 6),
                Text(s.t('itemc.give')),
              ]),
            ),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
      ],
    ),
  );
}

/// Loja da criação de personagem (PF2e/SF2e): gasta o dinheiro inicial em
/// itens comuns de nível 0 ou 1. Devolve (itens comprados, troco) ou null.
Future<(List<Map<String, dynamic>>, int)?> showStartingShop(BuildContext context,
    {required RulesEngine engine, required int budget, Map<String, dynamic>? cls, bool showAll = false}) {
  return showDialog<(List<Map<String, dynamic>>, int)>(
    context: context,
    builder: (_) => _Shop(engine: engine, budget: budget, cls: cls, showAll: showAll),
  );
}

class _Shop extends StatefulWidget {
  const _Shop({required this.engine, required this.budget, this.cls, this.showAll = false});
  final RulesEngine engine;
  final int budget;

  /// Classe escolhida: por padrão a loja mostra só o que ela sabe usar.
  final Map<String, dynamic>? cls;
  final bool showAll;

  @override
  State<_Shop> createState() => _ShopState();
}

class _ShopState extends State<_Shop> {
  ItemCatalog? _cat;
  String _q = '';
  String? _category;
  late bool _showAll = widget.showAll;

  /// Só itens que cabem no dinheiro inicial.
  bool _affordable = true;

  /// Só armaduras, armas, escudos e itens de cura.
  bool _essentials = false;

  static bool essential(Map i) {
    final kind = '${i['kind']}';
    if (kind == 'armor' || kind == 'weapon' || kind == 'shield') return true;
    final use = i['use'];
    return use is Map && (use['heal'] != null || use['tempHp'] != null || use['treatWounds'] == true);
  }
  final List<Map<String, dynamic>> _cart = [];

  int get _spent => _cart.fold(0, (a, i) => a + ((i['price'] as num?) ?? 0).toInt());

  @override
  void initState() {
    super.initState();
    ItemCatalog.load(widget.engine.system.id).then((c) {
      if (mounted) setState(() => _cat = c);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = widget.engine;
    final cat = _cat;
    final left = widget.budget - _spent;
    final list = cat == null
        ? const <Map<String, dynamic>>[]
        : (filterItems(s, cat.items, _q, _category)
            .where((i) =>
                i['price'] != null &&
                ((i['level'] as num?) ?? 0) <= 1 &&
                i['rarity'] == 'common' &&
                i['starship'] != true &&
                (!_affordable || ((i['price'] as num?) ?? 0) <= widget.budget) &&
                (!_essentials || essential(i)) &&
                (_showAll || e.classCanUse(widget.cls, i)))
            .toList()
          // Itens importantes primeiro: armaduras, armas e escudos, depois o resto.
          ..sort((a, b) {
            int rank(Map i) => switch ('${i['kind']}') { 'armor' => 0, 'weapon' => 1, 'shield' => 2, _ => 3 };
            final r = rank(a).compareTo(rank(b));
            return r != 0 ? r : itemName(s, a).compareTo(itemName(s, b));
          }));
    return AlertDialog(
      title: Text(s.t('shop.title', {'money': e.formatMoney(left, s.pick)})),
      content: SizedBox(
        width: 720,
        height: 560,
        child: cat == null
            ? const Center(child: CircularProgressIndicator())
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  flex: 3,
                  child: Column(children: [
                    TextField(
                      decoration:
                          InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('itemc.search'), isDense: true),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                    DropdownButtonFormField<String?>(
                      initialValue: _category,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: s.t('itemc.category'), isDense: true),
                      items: [
                        DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))),
                        for (final c in cat.categories.where((c) => c['starship'] != true))
                          DropdownMenuItem(value: '${c['id']}', child: Text(s.pick(c['name']))),
                      ],
                      onChanged: (v) => setState(() => _category = v),
                    ),
                    Wrap(spacing: 6, children: [
                      FilterChip(
                        label: Text(s.t('shop.affordable')),
                        tooltip: s.t('shop.affordableHint'),
                        selected: _affordable,
                        onSelected: (v) => setState(() => _affordable = v),
                      ),
                      FilterChip(
                        label: Text(s.t('shop.essentials')),
                        tooltip: s.t('shop.essentialsHint'),
                        selected: _essentials,
                        onSelected: (v) => setState(() => _essentials = v),
                      ),
                    ]),
                    if (widget.cls != null)
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _showAll,
                        title: Text(s.t('prof.showAll')),
                        onChanged: (v) => setState(() => _showAll = v),
                      ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (context, i) {
                          final it = list[i];
                          final price = ((it['price'] as num?) ?? 0).toInt();
                          return _ItemTile(
                            engine: e,
                            item: it,
                            onTap: () => showCompendiumItem(context, engine: e, item: it),
                            trailing: IconButton(
                              tooltip: s.t('shop.buy'),
                              icon: Icon(Icons.add_shopping_cart, color: price <= left ? HubColors.gold : HubColors.textMuted),
                              onPressed: price <= left ? () => setState(() => _cart.add(it)) : null,
                            ),
                          );
                        },
                      ),
                    ),
                  ]),
                ),
                const VerticalDivider(),
                Expanded(
                  flex: 2,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.t('shop.cart'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
                    Expanded(
                      child: ListView(children: [
                        for (final it in _cart)
                          ListTile(
                            dense: true,
                            title: Text(itemName(s, it), overflow: TextOverflow.ellipsis),
                            subtitle: Text(e.formatMoney(((it['price'] as num?) ?? 0).toInt(), s.pick)),
                            trailing: IconButton(
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () => setState(() => _cart.remove(it)),
                            ),
                          ),
                      ]),
                    ),
                    Text(s.t('shop.left', {'money': e.formatMoney(left, s.pick)})),
                  ]),
                ),
              ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(
          onPressed: () => Navigator.pop(context, ([for (final it in _cart) compendiumToInventory(e, s, it)], left)),
          child: Text(s.t('shop.confirm')),
        ),
      ],
    );
  }
}
