import '../../core/identity.dart';
import '../../games/translations.dart';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/item_data.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'item_aura.dart' show customItemIcon;
import 'item_editor.dart' show itemIcon, ItemEditorDialog, CampaignItems, ItemCreationContext;

/// Compêndio de itens de um sistema (`games/<id>/_items.json`).
class ItemCatalog {
  ItemCatalog(this.categories, this.items);
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> items;

  static final Map<String, ItemCatalog> _cache = {};

  /// Versão (release do Foundry) do catálogo carregado por sistema.
  static final Map<String, String> release = {};

  static Future<ItemCatalog> load(String systemId) async {
    final key = '$systemId|${GameTranslations.language}';
    final c = _cache[key];
    if (c != null) return c;
    try {
      final j = await GameTranslations.localize(
          systemId, 'items', jsonDecode(await rootBundle.loadString('games/$systemId/_items.json')) as Map<String, dynamic>);
      List<Map<String, dynamic>> maps(Object? v) =>
          ((v as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      release[systemId] = '${(j['meta'] as Map?)?['release'] ?? ''}';
      return _cache[key] = ItemCatalog(maps(j['categories']), maps(j['items']));
    } catch (_) {
      return ItemCatalog(const [], const []);
    }
  }

  Map<String, dynamic>? byId(String id) => (_byId ??= {for (final i in items) '${i['id']}': i})[id];
  Map<String, Map<String, dynamic>>? _byId;

  /// Índice de busca (nome EN/PT e traços), montado uma vez por catálogo.
  late final Map<Object, String> searchIndex = {
    for (final i in items)
      i: '${originalText(i['name'])} ${translatedText(i['name']) ?? ''} ${((i['traits'] as List?) ?? const []).join(' ')} ${((i['traitIds'] as List?) ?? const []).join(' ')}'
          .toLowerCase(),
  };

  /// Traços presentes (slugs do Foundry), em ordem alfabética.
  late final List<String> traitIds = {
    for (final i in items) ...((i['traitIds'] as List?) ?? const []).map((t) => '$t'),
  }.toList()
    ..sort();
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
  // Volume do compêndio (L = 0,1).
  final weight = num.tryParse('${i['bulk'] ?? ''}'.replaceAll(',', '.')) ?? ('${i['bulk']}' == 'L' ? 0.1 : null);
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
    // Modelo do Foundry e versão do catálogo usada pela campanha.
    'uuid': ?i['uuid'],
    if (i['uuid'] != null) 'catalogRelease': ItemCatalog.release[e.system.id],
    if ((i['traitIds'] as List?)?.isNotEmpty ?? false) 'traitIds': List.of(i['traitIds'] as List),
    if (i['consumable'] == true) 'consumable': true,
    if (i['rarity'] != null && i['rarity'] != 'common') 'rarity': i['rarity'],
    if (i['grade'] != null) 'grade': i['grade'],
    if (i['effectsPending'] == true) 'effectsPending': true,
    'wUnit': '${e.inventoryCfg['weightUnit'] ?? ''}',
    // Arma com dano nunca ganha "usar" (o resumo de uma bengala-espada
    // citava "oculto" e virava consumível); o dano vai junto para bombas.
    if (!e.isAttackItem(i)) 'use': ?_useWithConditions(e, i),
    if (kind == 'weapon' && '${i['damage'] ?? ''}'.isNotEmpty) 'damage': RegExp(r'\d+d\d+').firstMatch('${i['damage']}')?[0],
    'damageType': ?i['damageType'],
    if (i['starship'] == true) 'starship': true,
    if (i['tags'] is List) 'tags': List.of(i['tags'] as List),
    // Fonte de luz (tocha, lamparina, lanterna): alcance, chama e acesa.
    if (i['light'] is Map) 'light': Map<String, dynamic>.from(i['light'] as Map),
    'capacityBonus': ?i['capacityBonus'],
    if (i['capacityInfinite'] == true) 'capacityInfinite': true,
  };
}

/// Armas do compêndio já nas fichas (de antes das bases novas): ganham a
/// base e o dano, viram arma e perdem o "usar" que as fazia consumíveis.
/// Devolve true se mudou algo.
bool repairWeaponItems(RulesEngine e, ItemCatalog cat, Iterable<Character> characters) {
  var changed = false;
  for (final c in characters) {
    for (final item in c.inventory) {
      final entry = item['compendiumId'] == null ? null : cat.byId('${item['compendiumId']}');
      if (entry == null || !e.isAttackItem(entry)) continue;
      void put(String k, Object? v) {
        if (v == null || item[k] == v) return;
        item[k] = v;
        changed = true;
      }

      put('kind', 'weapon');
      if (e.weaponBase(entry['baseId']) != null) put('baseId', entry['baseId']);
      put('damage', RegExp(r'\d+d\d+').firstMatch('${entry['damage'] ?? ''}')?.group(0));
      put('damageType', entry['damageType']);
      if (item.remove('use') != null) changed = true;
    }
  }
  return changed;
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
  String? _trait;
  ItemTexts? _texts;

  /// Starfinder: seção separada para os itens de nave.
  bool _ship = false;

  @override
  void initState() {
    super.initState();
    ItemCatalog.load(widget.engine.system.id).then((c) {
      if (mounted) setState(() => _cat = c);
    });
    ItemData.rules().then((r) {
      if (mounted) setState(() => _texts = ItemTexts(r, widget.engine.system.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final cat = _cat;
    if (cat == null) return const Center(child: CircularProgressIndicator());
    final pt = GameTranslations.language != null;
    final hasShip = cat.items.any((i) => i['starship'] == true);
    final pool = cat.items.where((i) => (i['starship'] == true) == (hasShip && _ship)).toList();
    final cats = cat.categories.where((c) => (c['starship'] == true) == (hasShip && _ship)).toList();
    final list = filterItems(s, pool, _q, _category, index: cat.searchIndex, trait: _trait);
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
      if (cat.traitIds.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: DropdownButtonFormField<String?>(
            key: ValueKey('trait-$pt'),
            initialValue: _trait,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.t('itemc.trait'), isDense: true),
            items: [
              DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))),
              for (final t in cat.traitIds)
                DropdownMenuItem(value: t, child: Text(_texts?.trait(t, pt: pt) ?? t, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _trait = v),
          ),
        ),
      if (widget.isDm)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: Text(s.t('create.blank')),
              onPressed: () => createItemDefinition(context, engine: widget.engine, onSaved: widget.onChanged),
            ),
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
            texts: _texts,
            onTap: () => showCompendiumItem(context,
                engine: widget.engine,
                item: list[i],
                texts: _texts,
                characters: widget.isDm ? widget.characters : const [],
                onCreate: widget.isDm ? () => createItemDefinition(context, engine: widget.engine, reference: list[i], onSaved: widget.onChanged) : null,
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
List<Map<String, dynamic>> filterItems(AppStrings s, List<Map<String, dynamic>> items, String q, String? category,
    {Map<Object, String>? index, String? trait}) {
  final ql = q.toLowerCase();
  return items.where((i) {
    if (category != null && i['category'] != category) return false;
    if (trait != null && !((i['traitIds'] as List?) ?? const []).contains(trait)) return false;
    if (ql.isEmpty) return true;
    final text = index?[i];
    if (text != null) return text.contains(ql);
    return '${originalText(i['name'])} ${translatedText(i['name']) ?? ''}'.toLowerCase().contains(ql) ||
        ((i['traits'] as List?) ?? const []).any((t) => '$t'.toLowerCase().contains(ql));
  }).toList();
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.engine, required this.item, required this.onTap, this.trailing, this.texts});
  final RulesEngine engine;
  final Map<String, dynamic> item;
  final VoidCallback onTap;
  final Widget? trailing;
  final ItemTexts? texts;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final price = item['price'] as num?;
    final pt = GameTranslations.language != null;
    final tx = texts;
    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: ListTile(
        dense: true,
        leading: customItemIcon(item, 32) ?? Icon(itemIcon({'kind': item['kind']}), color: HubColors.gold),
        title: Text(itemName(s, item), overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if (tx != null && item['tipo'] != null) tx.type('${item['tipo']}', pt: pt),
            if ((item['level'] as num? ?? 0) > 0) s.t('item.levelN', {'n': '${item['level']}'}),
            if (tx != null && item['rarity'] != null && item['rarity'] != 'common') tx.rarity('${item['rarity']}', pt: pt),
            if (price != null)
              lotPrice(engine.formatMoney(price.toInt(), s.pick), (item['per'] as num?)?.toInt(), pt: pt)
            else if ('${item['priceText'] ?? ''}'.isNotEmpty)
              '${item['priceText']}'
            else if (item['priceUnknown'] == true)
              s.t('itemc.priceUnknown'),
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

/// Detalhes do item: tipo, preço por lote, nível, traços, resumo PT, a
/// descrição completa (original em inglês e tradução quando houver) e a
/// tabela de graus (SF2e). [characters] não vazio = o mestre pode entregar.
Future<void> showCompendiumItem(BuildContext context,
    {required RulesEngine engine,
    required Map<String, dynamic> item,
    ItemTexts? texts,
    List<Character> characters = const [],
    VoidCallback? onCreate,
    void Function(Character c, Map<String, dynamic> inv)? onGive}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _CompendiumItemDialog(
        engine: engine, item: item, texts: texts, characters: characters, onCreate: onCreate, onGive: onGive, parent: context),
  );
}

class _CompendiumItemDialog extends StatefulWidget {
  const _CompendiumItemDialog({
    required this.engine,
    required this.item,
    required this.texts,
    required this.characters,
    required this.onCreate,
    required this.onGive,
    required this.parent,
  });

  final RulesEngine engine;
  final Map<String, dynamic> item;
  final ItemTexts? texts;
  final List<Character> characters;
  final VoidCallback? onCreate;
  final void Function(Character c, Map<String, dynamic> inv)? onGive;
  final BuildContext parent;

  @override
  State<_CompendiumItemDialog> createState() => _CompendiumItemDialogState();
}

class _CompendiumItemDialogState extends State<_CompendiumItemDialog> {
  Map<String, dynamic>? _detail;
  ItemTexts? _texts;
  Map<String, String>? _memory;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _texts = widget.texts;
    final sys = widget.engine.system.id;
    Future.wait([
      ItemData.detail(sys, widget.item['uuid'] as String?),
      ItemData.rules(),
      if (GameTranslations.language != null) ItemData.memory(sys, GameTranslations.language!) else Future.value(null),
    ]).then((r) {
      if (!mounted) return;
      setState(() {
        _detail = r[0];
        _texts ??= ItemTexts(r[1] as Map<String, dynamic>, sys);
        _memory = r[2] as Map<String, String>?;
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = widget.engine;
    final item = widget.item;
    final pt = GameTranslations.language != null;
    final tx = _texts;
    final kind = '${item['kind']}';
    final graded = e.gradeModel && (kind == 'weapon' || kind == 'armor' || kind == 'shield');
    final desc = ItemDescription.from(_detail, memory: _memory);
    final so = (_detail?['sistemaOriginal'] as Map?) ?? const {};
    final pub = (so['publication'] as Map?)?['title'];
    final traitIds = ((item['traitIds'] as List?) ?? const []).map((t) => '$t').toList();
    Widget kv(String k, String v) => v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '$k  ', style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
              TextSpan(text: v),
            ])),
          );
    final price = item['price'] as num?;
    return AlertDialog(
      title: Text(itemName(s, item)),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (tx != null && item['tipo'] != null) kv(s.t('item.kind'), tx.type('${item['tipo']}', pt: pt)),
            kv(s.t('itemc.category'), '${item['category']}${'${item['subcategory'] ?? ''}'.isEmpty ? '' : ' · ${item['subcategory']}'}'),
            kv(s.t('item.level'), (item['level'] as num? ?? 0) > 0 ? '${item['level']}' : ''),
            kv(s.t('item.rarity'), tx == null ? '${item['rarity'] ?? ''}' : tx.rarity(item['rarity'] as String?, pt: pt)),
            kv(
                s.t('itemc.price'),
                price != null
                    ? lotPrice(e.formatMoney(price.toInt(), s.pick), (item['per'] as num?)?.toInt(), pt: pt)
                    : item['priceUnknown'] == true
                        ? s.t('itemc.priceUnknown')
                        : '${item['priceText'] ?? ''}'),
            kv(s.t('itemc.bulk'), '${item['bulk'] ?? ''}'),
            if (traitIds.isNotEmpty && tx != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Wrap(spacing: 4, runSpacing: 4, children: [
                  for (final t in traitIds)
                    Tooltip(
                      message: tx.traitDescription(t, pt: pt) ?? '',
                      child: Chip(visualDensity: VisualDensity.compact, label: Text(tx.trait(t, pt: pt), style: const TextStyle(fontSize: 11))),
                    ),
                ]),
              )
            else
              kv(s.t('item.traits'), ((item['traits'] as List?) ?? const []).join(', ')),
            if ('${item['damage'] ?? ''}'.isNotEmpty) kv(s.t('itemc.damage'), '${item['damage']}'),
            if (item['ac'] != null) kv(s.t('itemc.ac'), '${item['ac']}'),
            if (pt && _detail?['resumoPt'] != null) kv(s.t('itemc.summaryPt'), '${_detail!['resumoPt']}'),
            if (pub != null) kv(s.t('itemc.source'), '$pub'),
            if (item['effectsPending'] == true)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(s.t('itemc.effectsPending'), style: const TextStyle(fontSize: 12, color: HubColors.ember)),
              ),
            const SizedBox(height: 6),
            if (_loading)
              const LinearProgressIndicator()
            else if (desc.en.isEmpty)
              Text(s.pick(item['summary']))
            else ...[
              if (pt && desc.pt != null) ...[
                Text(s.t(desc.ptState == 'community' ? 'itemc.descPtCommunity' : 'itemc.descPtPartial'),
                    style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                SelectableText(desc.pt!),
                const Divider(),
              ],
              if (pt && desc.pt == null)
                Text(s.t('itemc.descEnOnly'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
              SelectableText(desc.en, style: pt ? const TextStyle(color: HubColors.textMuted) : null),
            ],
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
        if (widget.onCreate != null)
          TextButton.icon(
            icon: const Icon(Icons.auto_fix_high, size: 18),
            label: Text(s.t('create.fromThis')),
            onPressed: () {
              Navigator.pop(context);
              widget.onCreate!();
            },
          ),
        if (widget.characters.isNotEmpty && widget.onGive != null)
          PopupMenuButton<Character>(
            tooltip: s.t('itemc.give'),
            onSelected: (c) {
              widget.onGive!(c, compendiumToInventory(e, s, item));
              Navigator.pop(context);
              ScaffoldMessenger.maybeOf(widget.parent)
                  ?.showSnackBar(SnackBar(content: Text(s.t('itemc.given', {'item': itemName(s, item), 'name': c.name}))));
            },
            itemBuilder: (_) => [
              for (final c in widget.characters)
                PopupMenuItem(value: c, child: Text(c.owner == 'DM' ? c.name : '${c.name} (${PlayerNames.of(c.owner)})')),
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
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.close'))),
      ],
    );
  }
}

/// Mestre: cria uma definição de item da campanha (em branco ou a partir de
/// [reference] do compêndio). Salvar só guarda o modelo na biblioteca da
/// campanha; não entrega a ninguém.
Future<void> createItemDefinition(BuildContext context,
    {required RulesEngine engine, Map<String, dynamic>? reference, VoidCallback? onSaved}) async {
  final s = context.strings;
  final cat = await ItemCatalog.load(engine.system.id);
  if (!context.mounted) return;
  final base = reference == null ? null : compendiumToInventory(engine, s, reference);
  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => ItemEditorDialog(
      engine: engine,
      initial: base == null
          ? null
          : <String, dynamic>{
              ...base,
              'nameEn': originalText(reference!['name']),
              'namePt': translatedText(reference['name']) ?? '',
              'price': reference['price'],
              'per': ?reference['per'],
              'rarity': reference['rarity'] ?? 'common',
              'level': reference['level'] ?? 0,
              'category': reference['category'],
              'derivaDe': reference['uuid'] ?? reference['id'],
            }
        ?..remove('id'),
      creation: ItemCreationContext(catalog: cat.items, reference: reference),
    ),
  );
  if (result == null || !context.mounted) return;
  final slug = '${result['nameEn'] ?? result['name']}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  CampaignItems.library.add({
    ...result,
    'id': Character.newId(),
    'idModelo': 'homebrew:${engine.system.id}:$slug',
    'modelVersion': 1,
  });
  CampaignItems.onChanged();
  onSaved?.call();
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('create.saved', {'item': '${result['name']}'}))));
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
    Widget tile(BuildContext context, int i) {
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
    }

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
                  // Telas baixas: filtros e lista rolam juntos (sem estouro).
                  child: LayoutBuilder(builder: (context, box) {
                    final filters = <Widget>[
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
                    ];
                    if (box.maxHeight < 360) {
                      return CustomScrollView(slivers: [
                        SliverList.list(children: filters),
                        SliverList.builder(itemCount: list.length, itemBuilder: tile),
                      ]);
                    }
                    return Column(children: [
                      ...filters,
                      Expanded(child: ListView.builder(itemCount: list.length, itemBuilder: tile)),
                    ]);
                  }),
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
