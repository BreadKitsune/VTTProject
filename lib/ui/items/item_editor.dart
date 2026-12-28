import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/json_util.dart';
import '../../core/l10n.dart';
import '../../games/translations.dart';
import '../../rules/character.dart';
import '../../rules/crafting.dart';
import '../../rules/item_rules.dart';
import '../../rules/item_tier.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../widgets/damage_icons.dart';
import '../widgets/hub_widgets.dart';
import 'craft_dialog.dart';
import 'item_drag.dart';
import 'item_compendium.dart' show createCustomItem;
import 'item_wizard.dart' show showItemWizard, pickVttItemIcon;
import 'item_aura.dart' show itemIconWidget, itemIconBytes;
import 'item_icons.dart' show annotationIcons;
import 'ammo_creator.dart';
import '../widgets/campaign_thumb.dart' show pickImagePng;
import '../../rules/ammo.dart' show ammoIcon;
import '../npc_abilities_ui.dart' show showAbilityLogicEditor, logicSummary;

const itemKinds = ['weapon', 'armor', 'shield', 'wondrous', 'consumable', 'gear', 'reading'];

/// Tags para organizar o inventário e dizer onde o item pode ser equipado.
const itemTagList = [
  'weapon', 'armor', 'shield', 'head', 'neck', 'cloak', 'hands', 'feet', 'belt', 'ring', 'backpack',
  'consumable', 'potion', 'scroll', 'food', 'ammo', 'tool', 'gear', 'wondrous', 'treasure',
];

/// Ícone do item na grade do inventário, pela tag principal.
IconData itemIcon(Map<String, dynamic> item) {
  final tags = ((item['tags'] as List?) ?? const []).map((e) => '$e').toList();
  final kind = item['kind'] as String?;
  for (final t in [...tags, ?kind]) {
    final icon = switch (t) {
      'weapon' => Icons.gavel,
      'armor' => Icons.shield_outlined,
      'shield' => Icons.shield,
      'head' => Icons.face_retouching_natural,
      'neck' => Icons.diamond_outlined,
      'cloak' => Icons.dry_cleaning_outlined,
      'hands' => Icons.back_hand_outlined,
      'feet' => Icons.hiking,
      'belt' => Icons.horizontal_rule,
      'backpack' => Icons.backpack_outlined,
      'ring' => Icons.radio_button_unchecked,
      'potion' => Icons.local_drink_outlined,
      'scroll' => Icons.description_outlined,
      'food' => Icons.restaurant,
      'ammo' => Icons.arrow_upward,
      'tool' => Icons.handyman_outlined,
      'treasure' => Icons.paid_outlined,
      'consumable' => Icons.science_outlined,
      'wondrous' => Icons.auto_awesome,
      'reading' => Icons.menu_book,
      _ => null,
    };
    if (icon != null) return icon;
  }
  return Icons.inventory_2_outlined;
}

/// Leitor de um item de leitura (nota, carta, livro), página por página.
Future<void> showReadingItem(BuildContext context, Map<String, dynamic> item) {
  final pages = ((item['pages'] as List?) ?? const []).map((p) => '$p').toList();
  if (pages.isEmpty) pages.add('');
  var page = 0;
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
      final s = ctx.strings;
      return AlertDialog(
        title: Row(children: [
          const Icon(Icons.menu_book, color: HubColors.gold),
          const SizedBox(width: 8),
          Expanded(child: Text('${item['name']}', style: const TextStyle(fontFamily: headingFont))),
        ]),
        content: SizedBox(
          width: 540,
          height: 440,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFF1E4C3),
              borderRadius: BorderRadius.circular(8),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8)],
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                pages[page].trim().isEmpty ? s.t('item.noPages') : pages[page],
                style: const TextStyle(color: Color(0xFF3B2A14), fontSize: 15, height: 1.45),
              ),
            ),
          ),
        ),
        actions: [
          if (pages.length > 1) ...[
            IconButton(
              icon: const Icon(Icons.chevron_left),
              onPressed: page > 0 ? () => setLocal(() => page--) : null,
            ),
            Text(s.t('item.pageOf', {'n': '${page + 1}', 'total': '${pages.length}'})),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: page < pages.length - 1 ? () => setLocal(() => page++) : null,
            ),
          ],
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
        ],
      );
    }),
  );
}

/// Texto curto que resume um item: "Espada longa +1 · 1d8 cortante · Queimando ao acertar".
String describeItem(AppStrings s, RulesEngine e, Map<String, dynamic> item) {
  final parts = <String>[s.t('item.kind.${item['kind'] ?? 'gear'}')];
  final weapon = e.weaponBase(item['baseId']);
  final armor = e.armorItems.where((a) => a['id'] == item['baseId']).firstOrNull;
  if (weapon != null) parts.add(s.pick(weapon['name']));
  if (armor != null) parts.add(s.pick(armor['name']));
  final grade = e.gradeOf(item);
  if (grade != null) parts.add(s.pick(grade['name']));
  final magic = e.magicBonus(item);
  if (magic != 0 && grade == null) parts.add('+$magic');
  if ((item['striking'] as num? ?? 0) > 0) {
    final names = (e.magicCfg['strikingNames'] as List?) ?? const [];
    final i = (item['striking'] as num).toInt();
    parts.add(i < names.length ? s.pick(names[i]) : 'striking $i');
  }
  if (item['level'] != null) parts.add(s.t('item.levelN', {'n': '${item['level']}'}));
  final restore = (item['use'] as Map?)?['restore'];
  if (restore is String) parts.add(s.t('item.restore.$restore'));
  for (final x in ((item['extraDamage'] as List?) ?? const []).whereType<Map>()) {
    parts.add('+${x['dice']} ${s.pick((e.system.raw['damageTypes'] as Map?)?[x['type']] ?? x['type'])}');
  }
  for (final h in ((item['onHit'] as List?) ?? const []).whereType<Map>()) {
    final cond = e.conditionDef('${h['condition']}');
    parts.add(s.t('item.onHitShort', {'cond': s.pick(cond?['name'] ?? h['condition'])}));
  }
  for (final m in ((item['skillMods'] as List?) ?? const []).whereType<Map>()) {
    final sk = e.system.skills.where((x) => x['id'] == m['skill']).firstOrNull;
    final n = (m['amount'] as num?) ?? 0;
    parts.add('${n >= 0 ? '+' : ''}$n ${s.pick(sk?['name'] ?? m['skill'])}');
  }
  for (final g in ((item['grants'] as List?) ?? const []).whereType<Map>()) {
    final sp = g['kind'] == 'spell' ? e.spellById(g['spellId']) : null;
    parts.add('${g['kind'] == 'spell' ? '✦' : '⚡'} ${sp != null ? s.pick(sp['name']) : g['name'] ?? ''}');
  }
  return parts.join(' · ');
}

/// Editor de item customizado.
/// Contexto do editor quando o mestre cria uma definição de campanha:
/// catálogo do sistema (para os comparáveis) e o item de origem.
class ItemCreationContext {
  const ItemCreationContext({required this.catalog, this.reference});
  final List<Map<String, dynamic>> catalog;
  final Map<String, dynamic>? reference;
}

class ItemEditorDialog extends StatefulWidget {
  const ItemEditorDialog({super.key, required this.engine, this.initial, this.creation});
  final RulesEngine engine;
  final Map<String, dynamic>? initial;

  /// Não nulo: criação de definição (prévia bilíngue, comparáveis e campos
  /// sem referência sinalizados).
  final ItemCreationContext? creation;

  @override
  State<ItemEditorDialog> createState() => _ItemEditorDialogState();
}

class _ItemEditorDialogState extends State<ItemEditorDialog> {
  late final Map<String, dynamic> _item = {
    'kind': 'gear',
    'qty': 1,
    ...?widget.initial?.map((k, v) => MapEntry(k, v is List ? List.of(v) : v)),
  };
  late final _name = TextEditingController(text: (_item['nameEn'] ?? _item['name']) as String? ?? '');
  late final _namePt = TextEditingController(text: _item['namePt'] as String? ?? '');
  late final _notes = TextEditingController(text: _item['notes'] as String? ?? '');

  /// Item de leitura (nota, carta, livro): só nome e páginas de texto livre.
  late final List<TextEditingController> _pages = [
    for (final p in ((_item['pages'] as List?) ?? const [])) TextEditingController(text: '$p'),
    // Anotação nova: já com a primeira página.
    if (_item['kind'] == 'reading' && ((_item['pages'] as List?) ?? const []).isEmpty) TextEditingController(),
  ];
  bool get _reading => kind == 'reading';

  @override
  void dispose() {
    _namePt.dispose();
    _runeText.dispose();
    for (final p in _pages) {
      p.dispose();
    }
    super.dispose();
  }

  Widget _modeSwitch(AppStrings s) => SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, icon: const Icon(Icons.inventory_2_outlined), label: Text(s.t('item.gameItem'))),
          ButtonSegment(value: true, icon: const Icon(Icons.menu_book), label: Text(s.t('item.readingItem'))),
        ],
        selected: {_reading},
        onSelectionChanged: (v) => setState(() {
          _item['kind'] = v.first ? 'reading' : 'gear';
          _item.remove('baseId');
          if (v.first && _pages.isEmpty) _pages.add(TextEditingController());
        }),
      );

  Widget _readingEditor(AppStrings s) => AlertDialog(
        title: Text(s.t(widget.initial == null ? 'item.new' : 'item.edit')),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              _modeSwitch(s),
              const SizedBox(height: 8),
              Text(s.t('item.readingHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
              const SizedBox(height: 8),
              _noteIcons(s),
              TextField(
                controller: _name,
                autofocus: true,
                maxLength: 60,
                decoration: InputDecoration(labelText: s.t('inv.name')),
                onChanged: (_) => setState(() {}),
              ),
              for (var i = 0; i < _pages.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextField(
                    controller: _pages[i],
                    minLines: 4,
                    maxLines: 14,
                    decoration: InputDecoration(
                      labelText: s.t('item.page', {'n': '${i + 1}'}),
                      alignLabelWithHint: true,
                      suffixIcon: _pages.length > 1
                          ? IconButton(
                              tooltip: s.t('item.removePage'),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => setState(() => _pages.removeAt(i).dispose()),
                            )
                          : null,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.note_add_outlined),
                  label: Text(s.t('item.addPage')),
                  onPressed: () => setState(() => _pages.add(TextEditingController())),
                ),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
          FilledButton(
            onPressed: _name.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, <String, dynamic>{
                      'id': _item['id'] ?? Character.newId(),
                      'kind': 'reading',
                      'name': _name.text.trim(),
                      'qty': (_item['qty'] as num?) ?? 1,
                      'pages': [for (final p in _pages) p.text],
                      // Ícone da anotação e o modelo da mesa (edição mantém).
                      for (final k in const ['icon', 'iconData', 'idModelo', 'modelVersion', 'group'])
                        if (_item[k] != null) k: _item[k],
                    }),
            child: Text(s.t('common.save')),
          ),
        ],
      );

  /// Ícone da anotação: os de texto/livro do VTT, importar um ou ver todos.
  Widget _noteIcons(AppStrings s) {
    final own = _item['icon'] as String?;
    Widget tile(Widget child, bool on, VoidCallback tap, {Key? key}) => InkWell(
          key: key,
          onTap: tap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: on ? HubColors.gold : Colors.transparent, width: 2),
            ),
            child: child,
          ),
        );
    final custom = itemIconBytes(_item);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(s.t('ci.noteIcon'), style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final a in annotationIcons)
          Tooltip(
            message: a.split('/').last.replaceAll('.png', '').replaceAll('-', ' '),
            child: tile(Image.asset(a, fit: BoxFit.contain), custom == null && (own ?? annotationIcons.first) == a, () => setState(() {
                  _item['icon'] = a;
                  _item.remove('iconData');
                }), key: Key('note-icon-${a.split('/').last}')),
          ),
        if (custom != null) tile(Image.memory(custom, fit: BoxFit.contain), true, () {}),
        Tooltip(
          message: s.t('iw.iconImport'),
          child: tile(const Icon(Icons.upload_file, color: HubColors.gold), false, () async {
            final png = await pickImagePng(max: 128);
            if (png == null || !mounted) return;
            setState(() {
              _item['iconData'] = base64Encode(png);
              _item.remove('icon');
            });
          }, key: const Key('note-icon-import')),
        ),
        Tooltip(
          message: s.t('iw.iconPick'),
          child: tile(const Icon(Icons.grid_view, color: HubColors.gold), false, () async {
            final path = await pickVttItemIcon(context, system: e.system.id, filter: 'texts');
            if (path == null || !mounted) return;
            setState(() {
              _item['icon'] = path;
              _item.remove('iconData');
            });
          }, key: const Key('note-icon-more')),
        ),
      ]),
    ]);
  }

  RulesEngine get e => widget.engine;
  String get kind => _item['kind'] as String;

  List<Map<String, dynamic>> _list(String key) => liveMapList(_item, key);

  Widget _num(String key, String label, {bool decimal = false, double width = 110}) => SizedBox(
        width: width,
        child: TextFormField(
          initialValue: _item[key] == null ? '' : '${_item[key]}',
          keyboardType: TextInputType.numberWithOptions(decimal: decimal, signed: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,-]'))],
          decoration: InputDecoration(labelText: label, isDense: true),
          onChanged: (v) {
            final n = num.tryParse(v.replaceAll(',', '.'));
            setState(() => n == null ? _item.remove(key) : _item[key] = n);
          },
        ),
      );

  final _runeText = TextEditingController();

  /// Runas de propriedade (PF2e): uma por ponto de potência; prévia do dano
  /// e do ataque, e aviso das que ficam sem espaço (não valem até o mestre
  /// resolver).
  List<Widget> _runeSection(AppStrings s) {
    final runes = e.propertyRunes(_item);
    final slots = e.propertySlots(_item);
    final over = e.runesOverflow(_item, slots);
    void setRunes(List<String> l) => setState(() => l.isEmpty ? _item.remove('propertyRunes') : _item['propertyRunes'] = l);
    final potency = ((_item['potency'] ?? _item['enhancement']) as num? ?? 0).toInt();
    return [
      const SizedBox(height: 8),
      Text(s.t('item.runes', {'n': '${runes.length}', 'max': '$slots'})),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final r in runes)
          InputChip(
            label: Text(r, style: TextStyle(decoration: over.contains(r) ? TextDecoration.lineThrough : null)),
            onDeleted: () => setRunes([...runes]..remove(r)),
          ),
        SizedBox(
          width: 200,
          child: TextField(
            key: const ValueKey('item-rune-add'),
            controller: _runeText,
            enabled: runes.length < slots,
            decoration: InputDecoration(isDense: true, hintText: s.t(runes.length < slots ? 'item.runeAdd' : 'item.runeNoSlot')),
            onSubmitted: (v) {
              final t = v.trim();
              if (t.isEmpty || runes.contains(t)) return;
              _runeText.clear();
              setRunes([...runes, t]);
            },
          ),
        ),
      ]),
      Text(
        [
          if (e.strikingPreview(_item).contains('→')) e.strikingPreview(_item),
          if (potency > 0) s.t('item.runeAttack', {'n': '$potency'}),
          for (final d in e.propertyRuneDamage(_item)) '+${d['dice']} ${d['type']}',
        ].join(' · '),
        style: const TextStyle(fontSize: 12, color: HubColors.textMuted),
      ),
      if (over.isNotEmpty)
        Text(s.t('item.runeOverflow', {'r': over.join(', ')}), style: const TextStyle(fontSize: 12, color: Color(0xFFE0A040))),
    ];
  }

  /// Alimentação da arma (SF2e): bateria, projétil, químico ou nenhuma, e
  /// quanto gasta por ataque.
  List<Widget> _feedSection(AppStrings s) {
    final feed = e.feedOf(_item);
    return [
      const SizedBox(height: 8),
      Text(s.t('ammo.feed')),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final f in const ['none', 'battery', 'projectile', 'chemical'])
          ChoiceChip(
            key: ValueKey('item-feed-$f'),
            label: Text(s.t('ammo.kind.$f')),
            selected: (feed ?? 'none') == f,
            onSelected: (_) => setState(() => _item['feed'] = f),
          ),
        if (feed != null) _numStepper(s.t('ammo.usage'), e.usageOf(_item), (v) => setState(() => _item['usage'] = v), min: 1, max: 20),
      ]),
    ];
  }

  /// Fonte de munição (bateria, carregador, tanque): capacidade e saldo.
  List<Widget> _sourceSection(AppStrings s) => [
        const SizedBox(height: 8),
        Text(s.t('ammo.source', {'k': s.t('ammo.kind.${ammoKindOf(_item)}')})),
        Wrap(spacing: 12, children: [
          _numStepper(s.t('ammo.max'), e.sourceMax(_item), (v) => setState(() {
                _item['max'] = v;
                if (e.sourceCharges(_item) > v) _item['charges'] = v;
              }), min: 1, max: 999),
          _numStepper(s.t('ammo.charges'), e.sourceCharges(_item), (v) => setState(() => _item['charges'] = v), min: 0, max: e.sourceMax(_item)),
        ]),
      ];

  Widget _numStepper(String label, int value, ValueChanged<int> on, {int min = 0, int max = 99}) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove, size: 16), onPressed: value <= min ? null : () => on(value - 1)),
        Text('$value', style: const TextStyle(fontWeight: FontWeight.w800)),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add, size: 16), onPressed: value >= max ? null : () => on(value + 1)),
      ]);

  Widget _chips(String key, int max, {List<Object?>? names, String prefix = '+'}) {
    final s = context.strings;
    final value = (_item[key] as num?)?.toInt() ?? 0;
    return Wrap(spacing: 6, children: [
      for (var i = 0; i <= max; i++)
        ChoiceChip(
          label: Text(names != null && i < names.length ? s.pick(names[i]) : (i == 0 ? '—' : '$prefix$i')),
          selected: value == i,
          onSelected: (_) => setState(() => i == 0 ? _item.remove(key) : _item[key] = i),
        ),
    ]);
  }

  /// Criação de definição: nomes EN/PT com prévia, preço/raridade/nível,
  /// ações, usos, recarga e efeito, dois comparáveis e o que falta decidir.
  List<Widget> _creationSection(AppStrings s) {
    final c = widget.creation!;
    final probe = {..._item, 'kind': kind};
    final comps = comparableItems(c.catalog, probe);
    final missing = unreferencedFields({..._item, if (_notes.text.trim().isNotEmpty) 'notes': _notes.text});
    final pt = GameTranslations.language != null;
    Widget text(String key, String label, {int lines = 1}) => TextFormField(
          initialValue: '${_item[key] ?? ''}',
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 3,
          decoration: InputDecoration(labelText: label, isDense: true),
          onChanged: (v) => setState(() => v.trim().isEmpty ? _item.remove(key) : _item[key] = v),
        );
    return [
      SectionTitle(s.t('create.section')),
      Text(s.t(e.system.id == 'sf2e' ? 'create.guideSf2e' : 'create.guidePf2e'),
          style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      TextField(
        controller: _namePt,
        decoration: InputDecoration(labelText: s.t('create.namePt'), isDense: true),
        onChanged: (_) => setState(() {}),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(s.t('create.preview', {'en': _name.text.trim(), 'pt': _namePt.text.trim().isEmpty ? '—' : _namePt.text.trim()}),
            style: const TextStyle(color: HubColors.gold)),
      ),
      if (c.reference != null)
        Text(s.t('create.derived', {'item': originalText(c.reference!['name'])}),
            style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      Wrap(spacing: 12, runSpacing: 12, children: [
        _num('price', s.t('create.price', {'unit': s.pick(e.currencyUnits.firstOrNull?['abbr'])}), width: 150),
        _num('per', s.t('create.per'), width: 90),
        SizedBox(width: 160, child: text('actions', s.t('create.actions'))),
        SizedBox(width: 120, child: text('uses', s.t('create.uses'))),
        SizedBox(width: 160, child: text('recharge', s.t('create.recharge'))),
      ]),
      const SizedBox(height: 8),
      text('effect', s.t('create.effect'), lines: 2),
      const SizedBox(height: 8),
      Text(s.t('create.comparables'), style: const TextStyle(fontWeight: FontWeight.w700)),
      if (comps.isEmpty)
        Text(s.t('create.noComparables'), style: const TextStyle(fontSize: 12, color: HubColors.ember))
      else
        for (final i in comps)
          Text(
            '• ${translatedText(i['name']) ?? originalText(i['name'])} · ${s.t('item.levelN', {'n': '${i['level'] ?? 0}'})} · '
            '${e.formatMoney((i['price'] as num).toInt(), s.pick)}${(i['per'] as num? ?? 1) > 1 ? (pt ? ' por ${i['per']}' : ' per ${i['per']}') : ''}'
            ' · ${i['rarity'] ?? 'common'}',
            style: const TextStyle(fontSize: 12),
          ),
      if (missing.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(s.t('create.missing', {'list': missing.map((k) => s.t('create.field.$k')).join(', ')}),
              style: const TextStyle(fontSize: 12, color: HubColors.ember)),
        ),
      const SizedBox(height: 4),
      Text(s.t('create.noGrant'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final weapon = e.weaponBase(_item['baseId']);
    final traitNames = (e.weaponsCfg['traitNames'] as Map?) ?? const {};
    final baseTraits = ((weapon?['traits'] as List?) ?? const []).cast<String>();
    final extraTraits = ((_item['traits'] as List?) ?? const []).cast<String>().toSet();
    final damageTypes = (e.system.raw['damageTypes'] as Map?) ?? const {};
    final magic = e.magicCfg;
    if (_reading) return _readingEditor(s);

    return AlertDialog(
      title: Text(s.t(widget.initial == null ? 'item.new' : 'item.edit')),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            _modeSwitch(s),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 60,
              decoration: InputDecoration(labelText: s.t('inv.name')),
              onChanged: (_) => setState(() {}),
            ),
            Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: InputDecoration(labelText: s.t('item.kind'), isDense: true),
                  items: [
                    for (final k in itemKinds.where((k) => k != 'reading'))
                      DropdownMenuItem(value: k, child: Text(s.t('item.kind.$k'))),
                  ],
                  onChanged: (v) => setState(() {
                    _item['kind'] = v;
                    _item.remove('baseId');
                  }),
                ),
              ),
              if (kind == 'weapon' && e.weaponBases.isNotEmpty)
                SizedBox(
                  width: 300,
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('weaponBase'),
                    initialValue: weapon?['id'] as String?,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: s.t('item.baseWeapon'), isDense: true),
                    items: [
                      for (final w in e.weaponBases)
                        DropdownMenuItem(
                          value: w['id'] as String,
                          child: DamageText('${s.pick(w['name'])} · ${w['damage']} ${damageLabel(s, damageTypes, w['damageType'] as String?)}', overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _item['baseId'] = v),
                  ),
                ),
              if (kind == 'armor' && e.armorItems.isNotEmpty)
                SizedBox(
                  width: 300,
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('armorBase'),
                    initialValue: _item['baseId'] as String?,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: s.t('item.baseArmor'), isDense: true),
                    items: [
                      for (final a in e.armorItems)
                        DropdownMenuItem(value: a['id'] as String, child: Text(s.pick(a['name']))),
                    ],
                    onChanged: (v) => setState(() => _item['baseId'] = v),
                  ),
                ),
            ]),
            // Consumível do mestre que recupera recursos ao ser usado.
            if (kind == 'consumable')
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: SizedBox(
                  width: 420,
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('item-restore'),
                    initialValue: (_item['use'] as Map?)?['restore'] as String?,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: s.t('item.restore'), isDense: true),
                    items: [
                      DropdownMenuItem<String>(value: null, child: Text(s.t('item.restore.none'))),
                      for (final r in const ['spells', 'rest', 'supreme']) DropdownMenuItem(value: r, child: Text(s.t('item.restore.$r'))),
                    ],
                    onChanged: (v) => setState(() {
                      final use = Map<String, dynamic>.from((_item['use'] as Map?) ?? const {});
                      if (v == null) {
                        use.remove('restore');
                      } else {
                        use['restore'] = v;
                      }
                      if (use.isEmpty) {
                        _item.remove('use');
                      } else {
                        _item['use'] = use;
                      }
                    }),
                  ),
                ),
              ),
            if (weapon != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: DamageText(
                  '${weapon['damage']} ${s.pick(damageTypes[weapon['damageType']] ?? weapon['damageType'])}'
                  ' · ${s.pick((e.weaponsCfg['categories'] as List?)?.whereType<Map>().where((c) => c['id'] == weapon['category']).firstOrNull?['name'] ?? weapon['category'])}',
                  style: const TextStyle(color: HubColors.textMuted),
                ),
              ),

            if (widget.creation != null) ..._creationSection(s),

            // ---------- Magia / nível ----------
            SectionTitle(s.t('item.magic')),
            Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<int>(
                  key: const ValueKey('itemTier'),
                  initialValue: itemTier(_item),
                  decoration: InputDecoration(labelText: s.t('item.tierField'), isDense: true),
                  items: [
                    for (var t = tierMin; t <= tierMax; t++) DropdownMenuItem(value: t, child: Text(s.t(tierKey(t)))),
                  ],
                  onChanged: (v) => setState(() => setItemTier(_item, v)),
                ),
              ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Checkbox(
                  value: isMagicItem(_item),
                  onChanged: (v) => setState(() => v == true ? _item['magic'] = true : _item.remove('magic')),
                ),
                Text(s.t('item.magicField'), style: const TextStyle(fontSize: 12)),
              ]),
            ]),
            const SizedBox(height: 8),
            Text(s.pick(magic['rules']), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            const SizedBox(height: 8),
            if (e.gradeModel) ...[
              Wrap(spacing: 12, runSpacing: 12, children: [_num('level', s.t('item.level'))]),
              if (kind == 'weapon' || kind == 'armor' || kind == 'shield') ...[
                const SizedBox(height: 8),
                Text(s.t('item.grade')),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final g in e.grades)
                    ChoiceChip(
                      label: Text(s.pick(g['name'])),
                      tooltip: kind == 'weapon'
                          ? s.t('item.gradeWeapon', {
                              'lvl': '${g['weaponLevel']}',
                              'trk': '${g['tracking']}',
                              'dice': '${g['dice']}',
                            })
                          : s.t('item.gradeArmor', {
                              'lvl': '${g['armorLevel']}',
                              'ac': '${g['ac']}',
                              'res': '${g['resilient']}',
                            }),
                      selected: (_item['grade'] ?? 'commercial') == g['id'],
                      onSelected: (_) => setState(() {
                        if (g['id'] == 'commercial') {
                          _item.remove('grade');
                        } else {
                          _item['grade'] = g['id'];
                        }
                        final lvl = g[kind == 'weapon' ? 'weaponLevel' : 'armorLevel'];
                        if (lvl is num && lvl > ((_item['level'] as num?) ?? 0)) _item['level'] = lvl;
                      }),
                    ),
                ]),
              ],
            ] else ...[
              Wrap(spacing: 12, runSpacing: 12, children: [_num('level', s.t('item.level'))]),
              const SizedBox(height: 8),
              if (kind == 'weapon' || kind == 'armor' || kind == 'shield') ...[
                Text(s.t('item.potency')),
                _chips('potency', (magic['maxPotency'] as num?)?.toInt() ?? 3),
              ],
              if (kind == 'weapon') ...[
                const SizedBox(height: 6),
                Text(s.t('item.striking')),
                _chips('striking', (magic['maxStriking'] as num?)?.toInt() ?? 3,
                    names: magic['strikingNames'] as List?),
                ..._runeSection(s),
              ],
            ],
            if (e.gradeModel && kind == 'weapon') ..._feedSection(s),
            if (e.gradeModel && ammoKindOf(_item) != null) ..._sourceSection(s),
            const SizedBox(height: 8),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String?>(
                initialValue: _item['rarity'] as String?,
                decoration: InputDecoration(labelText: s.t('item.rarity'), isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('—')),
                  for (final r in ((magic['rarities'] as List?) ?? const []).whereType<Map>())
                    DropdownMenuItem(value: r['id'] as String, child: Text(s.pick(r['name']))),
                ],
                onChanged: (v) => setState(() => v == null ? _item.remove('rarity') : _item['rarity'] = v),
              ),
            ),

            // ---------- Características da arma ----------
            if (kind == 'weapon' && traitNames.isNotEmpty) ...[
              SectionTitle(s.t('item.traits')),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in traitNames.keys.cast<String>())
                  FilterChip(
                    label: Text(s.pick(traitNames[t])),
                    selected: baseTraits.contains(t) || extraTraits.contains(t),
                    onSelected: baseTraits.contains(t)
                        ? null
                        : (on) => setState(() {
                              final l = extraTraits..toggle(t, on);
                              _item['traits'] = l.toList();
                            }),
                  ),
              ]),
            ],

            // ---------- Dano extra ----------
            if (kind == 'weapon') ...[
              SectionTitle(s.t('item.extraDamage')),
              for (final x in _list('extraDamage'))
                Row(key: ObjectKey(x), children: [
                  SizedBox(
                    width: 100,
                    child: TextFormField(
                      initialValue: '${x['dice'] ?? '1d6'}',
                      decoration: InputDecoration(labelText: s.t('item.dice'), isDense: true),
                      onChanged: (v) => x['dice'] = v.trim(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: x['type'] as String?,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: s.t('item.damageType'), isDense: true),
                      items: [
                        for (final t in damageTypes.keys.cast<String>())
                          DropdownMenuItem(
                            value: t,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(s.pick(damageTypes[t])),
                              const SizedBox(width: 4),
                              DamageTypeIcon(t),
                            ]),
                          ),
                      ],
                      onChanged: (v) => setState(() => x['type'] = v),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _list('extraDamage').remove(x)),
                  ),
                ]),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _item['extraDamage'] = [
                        ..._list('extraDamage'),
                        {'dice': '1d6', 'type': damageTypes.keys.contains('fire') ? 'fire' : null},
                      ]),
                  icon: const Icon(Icons.add),
                  label: Text(s.t('item.addDamage')),
                ),
              ),

              // ---------- Efeitos ao acertar ----------
              SectionTitle(s.t('item.onHit')),
              for (final h in _list('onHit'))
                Wrap(key: ObjectKey(h), spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.end, children: [
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      initialValue: h['condition'] as String?,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: s.t('item.condition'), isDense: true),
                      items: [
                        for (final c in e.system.conditions)
                          DropdownMenuItem(value: c['id'] as String, child: Text(s.pick(c['name']))),
                      ],
                      onChanged: (v) => setState(() => h['condition'] = v),
                    ),
                  ),
                  SizedBox(
                    width: 70,
                    child: TextFormField(
                      initialValue: '${h['value'] ?? 1}',
                      decoration: InputDecoration(labelText: s.t('item.value'), isDense: true),
                      onChanged: (v) => h['value'] = int.tryParse(v) ?? 1,
                    ),
                  ),
                  SizedBox(
                    width: 130,
                    child: DropdownButtonFormField<String?>(
                      initialValue: (h['save'] as Map?)?['attribute'] as String?,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: s.t('item.save'), isDense: true),
                      items: [
                        DropdownMenuItem(value: null, child: Text(s.t('item.noSave'))),
                        for (final sv in e.saves)
                          DropdownMenuItem(value: sv['id'] as String, child: Text(s.pick(sv['name']))),
                      ],
                      onChanged: (v) => setState(() => v == null
                          ? h.remove('save')
                          : h['save'] = {...?(h['save'] as Map?), 'attribute': v}),
                    ),
                  ),
                  if (h['save'] != null)
                    SizedBox(
                      width: 70,
                      child: TextFormField(
                        initialValue: '${(h['save'] as Map)['dc'] ?? 13}',
                        decoration: InputDecoration(labelText: s.t('item.dc'), isDense: true),
                        onChanged: (v) => (h['save'] as Map)['dc'] = int.tryParse(v) ?? 13,
                      ),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _list('onHit').remove(h)),
                  ),
                ]),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _item['onHit'] = [
                        ..._list('onHit'),
                        {'condition': e.system.conditions.firstOrNull?['id'], 'value': 1},
                      ]),
                  icon: const Icon(Icons.add),
                  label: Text(s.t('item.addEffect')),
                ),
              ),
            ],

            // ---------- Perícias alteradas ----------
            SectionTitle(s.t('item.skillMods')),
            Text(s.t('item.skillModsHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            for (final m in _list('skillMods'))
              Row(key: ObjectKey(m), children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: m['skill'] as String?,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: s.t('item.skill'), isDense: true),
                    items: [
                      for (final sk in e.system.skills)
                        DropdownMenuItem(value: sk['id'] as String, child: Text(s.pick(sk['name']))),
                    ],
                    onChanged: (v) => setState(() => m['skill'] = v),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 80,
                  child: TextFormField(
                    initialValue: '${m['amount'] ?? 1}',
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    decoration: InputDecoration(labelText: s.t('item.amount'), isDense: true),
                    onChanged: (v) => m['amount'] = int.tryParse(v.replaceAll('+', '')) ?? 0,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _list('skillMods').remove(m)),
                ),
              ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _item['skillMods'] = [
                      ..._list('skillMods'),
                      {'skill': e.system.skills.firstOrNull?['id'], 'amount': 1},
                    ]),
                icon: const Icon(Icons.add),
                label: Text(s.t('item.addSkillMod')),
              ),
            ),

            // ---------- Ações e magias concedidas ----------
            SectionTitle(s.t('item.grants')),
            Text(s.t('item.grantsHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            for (final g in _list('grants')) _grantRow(g),
            Wrap(spacing: 8, children: [
              TextButton.icon(
                onPressed: () => setState(() => _item['grants'] = [
                      ..._list('grants'),
                      {'kind': 'action', 'name': '', 'cost': 1},
                    ]),
                icon: const Icon(Icons.bolt),
                label: Text(s.t('item.addAction')),
              ),
              if (e.allSpells.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setState(() => _item['grants'] = [
                        ..._list('grants'),
                        {'kind': 'spell'},
                      ]),
                  icon: const Icon(Icons.auto_fix_high),
                  label: Text(s.t('item.addSpell')),
                ),
            ]),

            // ---------- Tags ----------
            SectionTitle(s.t('item.tags')),
            Text(s.t('item.tagsHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in itemTagList)
                FilterChip(
                  avatar: Icon(itemIcon({'tags': [t]}), size: 16),
                  label: Text(s.t('tag.$t')),
                  selected: e.itemTags(_item).contains(t),
                  onSelected: (on) => setState(() {
                    final tags = e.itemTags(_item).toSet();
                    on ? tags.add(t) : tags.remove(t);
                    _item['tags'] = tags.toList();
                  }),
                ),
            ]),

            // ---------- Outros ----------
            SectionTitle(s.t('item.other')),
            Wrap(spacing: 12, runSpacing: 12, children: [
              _num('qty', s.t('inv.qty'), width: 80),
              _num('weight', s.t('inv.weight'), decimal: true),
              if (kind != 'weapon') _num('acBonus', s.t('inv.acBonus')),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _notes,
              minLines: 2,
              maxLines: 6,
              decoration: InputDecoration(labelText: s.t('inv.notes')),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(
          onPressed: _name.text.trim().isEmpty || (kind == 'weapon' && weapon == null && e.weaponBases.isNotEmpty)
              ? null
              : () {
                  final pt = _namePt.text.trim();
                  final out = {
                    ..._item,
                    'id': _item['id'] ?? Character.newId(),
                    'name': widget.creation != null && pt.isNotEmpty && s.language == AppLanguage.pt ? pt : _name.text.trim(),
                    if (widget.creation != null) 'nameEn': _name.text.trim(),
                    if (widget.creation != null && pt.isNotEmpty) 'namePt': pt,
                    if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
                  };
                  if (_notes.text.trim().isEmpty) out.remove('notes');
                  out['grants'] = [
                    for (final g in _list('grants'))
                      if (g['kind'] == 'spell' ? g['spellId'] != null : '${g['name'] ?? ''}'.trim().isNotEmpty) g,
                  ];
                  for (final k in ['extraDamage', 'onHit', 'traits', 'skillMods', 'grants']) {
                    if ((out[k] as List?)?.isEmpty ?? false) out.remove(k);
                  }
                  Navigator.pop(context, out);
                },
          child: Text(s.t('common.save')),
        ),
      ],
    );
  }

  /// Linha de uma ação/magia concedida pelo item.
  Widget _grantRow(Map<String, dynamic> g) {
    final s = context.strings;
    const costs = <Object>[1, 2, 3, 'reaction', 'free'];
    Widget uses() => SizedBox(
          width: 90,
          child: TextFormField(
            initialValue: g['uses'] == null ? '' : '${g['uses']}',
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: s.t('item.usesPerDay'), isDense: true),
            onChanged: (v) => int.tryParse(v) == null ? g.remove('uses') : g['uses'] = int.parse(v),
          ),
        );
    final remove = IconButton(
      icon: const Icon(Icons.close),
      onPressed: () => setState(() => _list('grants').remove(g)),
    );
    if (g['kind'] == 'spell') {
      final current = e.spellById(g['spellId']);
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          const Icon(Icons.auto_fix_high, size: 18, color: Color(0xFF9B7BFF)),
          const SizedBox(width: 8),
          Expanded(
            child: Autocomplete<Map<String, dynamic>>(
              initialValue: TextEditingValue(text: current == null ? '' : s.pick(current['name'])),
              displayStringForOption: (o) => '${s.pick(o['name'])} (${o['level'] == 0 ? s.t('spell.cantrip') : o['level']})',
              optionsBuilder: (v) {
                final q = v.text.toLowerCase();
                if (q.isEmpty) return const [];
                return e.allSpells.where((sp) => s.pick(sp['name']).toLowerCase().contains(q)).take(30);
              },
              onSelected: (o) => setState(() => g['spellId'] = o['id']),
              fieldViewBuilder: (context, ctl, focus, onSubmit) => TextField(
                controller: ctl,
                focusNode: focus,
                decoration: InputDecoration(labelText: s.t('item.spell'), isDense: true),
              ),
            ),
          ),
          const SizedBox(width: 8),
          uses(),
          remove,
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(children: [
        Row(children: [
          const Icon(Icons.bolt, size: 18, color: HubColors.gold),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              initialValue: '${g['name'] ?? ''}',
              decoration: InputDecoration(labelText: s.t('item.actionName'), isDense: true),
              onChanged: (v) => g['name'] = v,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 120,
            child: DropdownButtonFormField<Object>(
              initialValue: costs.contains(g['cost']) ? g['cost'] : costs.first,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.t('item.cost'), isDense: true),
              items: [for (final c in costs) DropdownMenuItem(value: c, child: Text(costLabel(s, e, c)))],
              onChanged: (v) => setState(() => g['cost'] = v),
            ),
          ),
          const SizedBox(width: 8),
          uses(),
          // Regras da ação (efeitos, alvo, filtros de quem é afetado), com o
          // mesmo editor das habilidades das criaturas.
          IconButton(
            key: ValueKey('item-grant-logic-${_list('grants').indexOf(g)}'),
            tooltip: s.t('logic.configure'),
            icon: Icon(Icons.tune, color: g['logic'] is Map ? HubColors.gold : null),
            onPressed: () async {
              final edited = await showAbilityLogicEditor(context,
                  engine: e,
                  level: ((_item['level'] as num?) ?? 1),
                  ability: {'name': g['name'] ?? '', 'text': g['description'] ?? '', if (g['logic'] is Map) 'logic': g['logic']});
              if (edited == null || !mounted) return;
              setState(() => edited['logic'] is Map ? g['logic'] = edited['logic'] : g.remove('logic'));
            },
          ),
          remove,
        ]),
        if (g['logic'] is Map)
          Align(
            alignment: Alignment.centerLeft,
            child: Text(logicSummary(s, g['logic'] as Map, damageTypes: e.system.raw['damageTypes'] as Map?),
                style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ),
        TextFormField(
          initialValue: '${g['description'] ?? ''}',
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(labelText: s.t('item.actionEffect'), isDense: true),
          onChanged: (v) => g['description'] = v,
        ),
      ]),
    );
  }
}

/// Custo de uma ação: "1 ação", "Reação", "Livre", "Ação bônus"...
String costLabel(AppStrings s, RulesEngine e, Object? cost) {
  if (cost is num) return s.t(cost == 1 ? 'cost.one' : 'cost.n', {'n': '$cost'});
  if (cost == 'free') return s.t('cost.free');
  if (cost == 'reaction') return s.t('cost.reaction');
  final a = ((e.system.combat['actions'] as List?) ?? const []).whereType<Map>().where((a) => a['id'] == cost).firstOrNull;
  return a == null ? '$cost' : s.pick(a['name']);
}

extension on Set<String> {
  void toggle(String v, bool on) => on ? add(v) : remove(v);
}

/// Biblioteca de itens customizados da campanha aberta (o mestre reutiliza
/// pelo inventário e pela aba lateral). A tela da campanha preenche.
class CampaignItems {
  static List<Map<String, dynamic>> library = [];
  static VoidCallback onChanged = () {};
}

/// Itens customizados da mesa dentro do compêndio de itens (José, 24/12):
/// só o mestre vê, cria, edita, entrega e fabrica. Filtros (nome, tipo,
/// nível, raridade, grupo) e vista por grupos. "Criar novo item" pergunta se
/// parte de um item de origem (preenche as lacunas) ou do zero.
class CustomItemsView extends StatefulWidget {
  const CustomItemsView({
    super.key,
    required this.engine,
    required this.library,
    required this.characters,
    required this.onChanged,
    required this.pickOrigin,
    this.onLog,
  });

  final RulesEngine engine;
  final List<Map<String, dynamic>> library;
  final List<Character> characters;
  final VoidCallback onChanged;

  /// Escolhe um item do compêndio do sistema (já no formato de inventário).
  final Future<Map<String, dynamic>?> Function(BuildContext context) pickOrigin;

  /// Registro na mesa (fabricação: decisão do mestre e materiais gastos).
  final void Function(String line)? onLog;

  @override
  State<CustomItemsView> createState() => _CustomItemsViewState();
}

/// Grupos de itens já usados na mesa.
List<String> itemGroups(Iterable<Map> items) =>
    ({for (final i in items) if ('${i['group'] ?? ''}'.trim().isNotEmpty) '${i['group']}'.trim()}.toList()..sort());

class _CustomItemsViewState extends State<CustomItemsView> {
  String _filter = '';
  String? _kind, _group;
  final _rarities = <String>{};
  RangeValues _levels = const RangeValues(0, 30);
  bool _byGroup = true;

  List<String> get _groups => itemGroups(widget.library);

  Future<void> _edit(Map<String, dynamic> item) async {
    final result = item['kind'] == 'reading'
        ? await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ItemEditorDialog(engine: widget.engine, initial: item))
        : await showItemWizard(context, widget.engine, initial: item, groups: _groups);
    if (result == null) return;
    item
      ..clear()
      ..addAll(result);
    widget.onChanged();
    if (mounted) setState(() {});
  }

  /// Guarda na biblioteca da mesa um item feito fora do assistente.
  void _addToLibrary(Map<String, dynamic> item) {
    final slug = '${item['nameEn'] ?? item['name']}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    widget.library.add({
      ...item,
      'id': Character.newId(),
      'idModelo': 'homebrew:${widget.engine.system.id}:$slug',
      'modelVersion': 1,
    });
    CampaignItems.onChanged();
    widget.onChanged();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t('create.saved', {'item': '${item['name']}'}))));
    if (mounted) setState(() {});
  }

  /// Criar: primeiro o que é (item, munição ou anotação).
  Future<void> _create() async {
    final s = context.strings;
    final what = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.t('item.new')),
        children: [
          SimpleDialogOption(
            key: const ValueKey('ci-what-item'),
            onPressed: () => Navigator.pop(ctx, 'item'),
            child: ListTile(leading: const Icon(Icons.inventory_2_outlined), title: Text(s.t('ci.whatItem')), subtitle: Text(s.t('ci.whatItemHint'))),
          ),
          SimpleDialogOption(
            key: const ValueKey('ci-what-ammo'),
            onPressed: () => Navigator.pop(ctx, 'ammo'),
            child: ListTile(leading: Image.asset(ammoIcon('arrow'), width: 28, height: 28), title: Text(s.t('ci.whatAmmo')), subtitle: Text(s.t('ci.whatAmmoHint'))),
          ),
          SimpleDialogOption(
            key: const ValueKey('ci-what-note'),
            onPressed: () => Navigator.pop(ctx, 'note'),
            child: ListTile(leading: Image.asset(annotationIcons.first, width: 28, height: 28), title: Text(s.t('ci.whatNote')), subtitle: Text(s.t('ci.whatNoteHint'))),
          ),
        ],
      ),
    );
    if (what == null || !mounted) return;
    if (what == 'ammo') {
      final it = await showAmmoCreator(context, widget.engine);
      if (it != null && mounted) _addToLibrary(it);
      return;
    }
    if (what == 'note') {
      final it = await showDialog<Map<String, dynamic>>(
          context: context, builder: (_) => ItemEditorDialog(engine: widget.engine, initial: const {'kind': 'reading'}));
      if (it != null && mounted) _addToLibrary(it);
      return;
    }
    final how = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.t('item.new')),
        children: [
          SimpleDialogOption(
            key: const ValueKey('ci-origin'),
            onPressed: () => Navigator.pop(ctx, 'origin'),
            child: ListTile(leading: const Icon(Icons.content_copy), title: Text(s.t('ci.fromOrigin')), subtitle: Text(s.t('ci.fromOriginHint'))),
          ),
          SimpleDialogOption(
            key: const ValueKey('ci-scratch'),
            onPressed: () => Navigator.pop(ctx, 'scratch'),
            child: ListTile(leading: const Icon(Icons.auto_fix_high), title: Text(s.t('ci.fromScratch')), subtitle: Text(s.t('ci.fromScratchHint'))),
          ),
        ],
      ),
    );
    if (how == null || !mounted) return;
    Map<String, dynamic>? origin;
    if (how == 'origin') {
      final where = widget.library.isEmpty
          ? 'system'
          : await showDialog<String>(
              context: context,
              builder: (ctx) => SimpleDialog(title: Text(s.t('ci.originFrom')), children: [
                SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'system'), child: Text(s.t('ci.originSystem'))),
                SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'table'), child: Text(s.t('ci.originTable'))),
              ]),
            );
      if (where == null || !mounted) return;
      if (where == 'system') {
        origin = await widget.pickOrigin(context);
      } else {
        origin = await showDialog<Map<String, dynamic>>(
          context: context,
          builder: (ctx) => SimpleDialog(title: Text(s.t('ci.originTable')), children: [
            for (final i in widget.library)
              SimpleDialogOption(onPressed: () => Navigator.pop(ctx, i), child: Row(children: [itemIconWidget(i), const SizedBox(width: 8), Expanded(child: Text('${i['name']}'))])),
          ]),
        );
      }
      if (origin == null || !mounted) return;
    }
    final seed = origin == null
        ? null
        : ((jsonDecode(jsonEncode(origin)) as Map<String, dynamic>)
          ..remove('id')
          ..remove('gift'));
    if (!mounted || await createCustomItem(context, engine: widget.engine, library: widget.library, seed: seed) == null) return;
    widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _give(Map<String, dynamic> item) async {
    final s = context.strings;
    final target = await showDialog<Character>(
      context: context,
      builder: (c2) => SimpleDialog(
        title: Text(s.t('item.giveTo')),
        children: [
          for (final ch in widget.characters) SimpleDialogOption(onPressed: () => Navigator.pop(c2, ch), child: Text(ch.name)),
          if (widget.characters.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(s.t('sheet.none'))),
        ],
      ),
    );
    if (target == null || !mounted) return;
    target.inventory.add({...item, 'id': Character.newId(), 'qty': item['qty'] ?? 1, 'gift': Character.newId()});
    widget.onChanged();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('item.given', {'item': '${item['name']}', 'name': target.name}))));
  }

  bool _matches(Map<String, dynamic> i) {
    final q = _filter.toLowerCase();
    if (q.isNotEmpty && !'${i['name']} ${i['notes'] ?? ''} ${i['group'] ?? ''}'.toLowerCase().contains(q)) return false;
    if (_kind != null && (i['kind'] ?? 'gear') != _kind) return false;
    if (_group != null && '${i['group'] ?? ''}' != _group) return false;
    if (_rarities.isNotEmpty && !_rarities.contains('${i['rarity'] ?? 'common'}')) return false;
    final lv = ((i['level'] as num?) ?? 0).toDouble();
    return lv >= _levels.start && lv <= _levels.end;
  }

  Widget _row(BuildContext context, Map<String, dynamic> item) {
    final s = context.strings;
    final e = widget.engine;
    return itemDraggable(
      enabled: true,
      item: item,
      build: () => (jsonDecode(jsonEncode(item)) as Map<String, dynamic>)..['id'] = Character.newId(),
      child: Card(
        child: ListTile(
          dense: true,
          leading: itemIconWidget(item),
          title: Text('${item['name']}'),
          subtitle: Text(
            [
              s.t('item.kind.${item['kind'] ?? 'gear'}'),
              if ((item['level'] as num? ?? 0) > 0) s.t('item.levelN', {'n': '${item['level']}'}),
              describeItem(s, e, item),
            ].where((t) => t.isNotEmpty).join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => _edit(item),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: s.t('item.give'), icon: const Icon(Icons.card_giftcard), onPressed: () => _give(item)),
            IconButton(
              tooltip: s.t('craft.button'),
              icon: const Icon(Icons.handyman_outlined),
              onPressed: widget.characters.isEmpty
                  ? null
                  : () async {
                      final line = await showCraftDialog(context, engine: widget.engine, definition: item, characters: widget.characters);
                      if (line == null) return;
                      widget.onLog?.call(line);
                      widget.onChanged();
                    },
            ),
            IconButton(
              tooltip: s.t('saves.delete'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                widget.library.remove(item);
                widget.onChanged();
                setState(() {});
              },
            ),
          ]),
        ),
      ),
    );
  }

  Widget _filters(BuildContext context) {
    final s = context.strings;
    final kinds = itemKinds.where((k) => widget.library.any((i) => (i['kind'] ?? 'gear') == k)).toList();
    final groups = _groups;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: s.t('item.search')),
        onChanged: (v) => setState(() => _filter = v),
      ),
      if (kinds.length > 1)
        DropdownButtonFormField<String?>(
          initialValue: kinds.contains(_kind) ? _kind : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t('item.kind'), isDense: true),
          items: [DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))), for (final k in kinds) DropdownMenuItem(value: k, child: Text(s.t('item.kind.$k')))],
          onChanged: (v) => setState(() => _kind = v),
        ),
      const SizedBox(height: 6),
      Text('${s.t('bestiary.level')}: ${_levels.start.round()}–${_levels.end.round()}', style: const TextStyle(fontSize: 12)),
      RangeSlider(values: _levels, min: 0, max: 30, divisions: 30, onChanged: (v) => setState(() => _levels = v)),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final r in const ['common', 'uncommon', 'rare', 'unique'])
          FilterChip(
            label: Text(s.t('bestiary.rar.$r'), style: const TextStyle(fontSize: 11)),
            selected: _rarities.contains(r),
            onSelected: (v) => setState(() => _rarities.toggle(r, v)),
          ),
      ]),
      if (groups.isNotEmpty)
        DropdownButtonFormField<String?>(
          initialValue: groups.contains(_group) ? _group : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t('nw.group'), isDense: true),
          items: [DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))), for (final g in groups) DropdownMenuItem(value: g, child: Text(g))],
          onChanged: (v) => setState(() => _group = v),
        ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        value: _byGroup,
        title: Text(s.t('bestiary.byGroup'), style: const TextStyle(fontSize: 12)),
        onChanged: (v) => setState(() => _byGroup = v),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final items = widget.library.where(_matches).toList();
    // Por grupo (os sem grupo, pelo tipo).
    final sections = <String, List<Map<String, dynamic>>>{};
    for (final i in items) {
      final g = '${i['group'] ?? ''}'.trim();
      sections.putIfAbsent(_byGroup && g.isNotEmpty ? '👥 $g' : s.t('item.kind.${i['kind'] ?? 'gear'}'), () => []).add(i);
    }
    final keys = sections.keys.toList()..sort((a, b) => a.startsWith('👥') == b.startsWith('👥') ? a.compareTo(b) : (a.startsWith('👥') ? -1 : 1));
    final list = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: FilledButton.tonalIcon(key: const ValueKey('ci-new'), onPressed: _create, icon: const Icon(Icons.add), label: Text(s.t('ci.new'))),
      ),
      Expanded(
        child: items.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(s.t('item.none'), textAlign: TextAlign.center)))
            : ListView(padding: const EdgeInsets.all(8), children: [
                for (final k in keys) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
                    child: Text(k, style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
                  ),
                  for (final item in sections[k]!) _row(context, item),
                ],
              ]),
      ),
    ]);
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 640
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 250, child: SingleChildScrollView(padding: const EdgeInsets.all(8), child: _filters(context))),
              const VerticalDivider(width: 1),
              Expanded(child: list),
            ])
          : Column(children: [
              ExpansionTile(dense: true, title: Text(s.t('bestiary.filters'), style: const TextStyle(fontSize: 13)), children: [_filters(context)]),
              Expanded(child: list),
            ]),
    );
  }
}
