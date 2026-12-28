import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/json_util.dart';
import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../widgets/campaign_thumb.dart' show pickImagePng;
import '../widgets/damage_icons.dart';
import 'item_aura.dart' show customItemIcon;
import 'item_icons.dart' show isAnnotationIcon;
import '../../rules/ammo.dart' show ammoFamilies, ammoIcon;
import 'item_editor.dart' show ItemEditorDialog, itemIcon, itemKinds;
import 'pf2e_item_wizard.dart';
import 'sf2e_item_wizard.dart';

/// Criação de itens em etapas (José, 24/12), como a criação de ficha:
/// tipo → mecânica → magia/grau (do sistema) → efeitos ao acertar →
/// habilidades especiais (conjunto) → nome, lore e ícone → resumo.
///
/// O que muda entre PF2e e SF2e fica em [ItemWizardSystem]
/// (`pf2e_item_wizard.dart` e `sf2e_item_wizard.dart`).
abstract class ItemWizardSystem {
  ItemWizardSystem(this.engine);
  final RulesEngine engine;

  static ItemWizardSystem of(RulesEngine e) => e.system.id == 'sf2e' ? Sf2eItemWizard(e) : Pf2eItemWizard(e);

  /// Dados de dano oferecidos.
  List<int> get dieSizes => const [4, 6, 8, 10, 12];

  /// Tipo de dano sugerido ao trocar corpo a corpo/distância.
  String defaultDamageType(bool ranged);

  /// Alcance sugerido (metros) para arma à distância.
  double get defaultRange;

  /// Texto curto de orientação do sistema (chave de tradução).
  String get guideKey;

  /// Traços sugeridos para a arma (ids de `weapons.traitNames`).
  List<String> suggestedTraits({required bool ranged});

  /// Etapa de magia/grau do sistema.
  Widget magicStep(BuildContext context, Map<String, dynamic> item, VoidCallback changed);

  /// Arma-modelo (proficiência) da categoria: a primeira do sistema que bate
  /// com corpo a corpo/distância.
  String? modelWeapon(String category, {required bool ranged}) {
    final bases = engine.weaponBases;
    return (bases.where((w) => w['category'] == category && (w['ranged'] == true) == ranged).firstOrNull ??
            bases.where((w) => w['category'] == category).firstOrNull ??
            bases.where((w) => w['category'] != 'unarmed').firstOrNull)?['id'] as String?;
  }
}

/// Abre o assistente. [initial]: editar um item já criado (ou, com
/// [fromOrigin], um item de origem que só preenche as lacunas). [groups]:
/// grupos de itens já usados na mesa.
Future<Map<String, dynamic>?> showItemWizard(BuildContext context, RulesEngine engine,
        {Map<String, dynamic>? initial, bool fromOrigin = false, List<String> groups = const []}) =>
    showDialog<Map<String, dynamic>>(
        context: context, builder: (_) => ItemWizardDialog(engine: engine, initial: initial, fromOrigin: fromOrigin, groups: groups));

class ItemWizardDialog extends StatefulWidget {
  const ItemWizardDialog({super.key, required this.engine, this.initial, this.fromOrigin = false, this.groups = const []});
  final RulesEngine engine;
  final Map<String, dynamic>? initial;
  final bool fromOrigin;
  final List<String> groups;

  @override
  State<ItemWizardDialog> createState() => _ItemWizardDialogState();
}

class _ItemWizardDialogState extends State<ItemWizardDialog> {
  late final Map<String, dynamic> item = {
    'kind': 'weapon',
    'qty': 1,
    ...?jsonDecode(jsonEncode(widget.initial ?? const {})) as Map<String, dynamic>?,
  };
  late final ItemWizardSystem sys = ItemWizardSystem.of(widget.engine);
  int step = 0;

  RulesEngine get e => widget.engine;
  String get kind => '${item['kind']}';
  bool get weapon => kind == 'weapon';
  Map<String, dynamic> get custom => (item['custom'] as Map<String, dynamic>?) ?? (item['custom'] = <String, dynamic>{});

  /// Etapas que valem para o tipo escolhido.
  List<String> get steps => [
        'kind',
        'mechanics',
        'magic',
        if (weapon) 'effects',
        'special',
        'identity',
        'review',
      ];

  void _changed() => setState(() {});

  List<Map<String, dynamic>> _list(String key) => liveMapList(item, key);

  bool get _canNext => switch (steps[step]) {
        'identity' => '${item['name'] ?? ''}'.trim().isNotEmpty,
        'mechanics' => !weapon || item['baseId'] != null || e.weaponBases.isEmpty,
        _ => true,
      };

  /// Arma nova: valores iniciais e arma-modelo da categoria.
  void _ensureWeapon() {
    if (!weapon) return;
    custom.putIfAbsent('dice', () => 1);
    custom.putIfAbsent('die', () => 6);
    custom.putIfAbsent('ranged', () => false);
    custom.putIfAbsent('type', () => sys.defaultDamageType(false));
    item.putIfAbsent('category', () => 'simple');
    item['baseId'] ??= sys.modelWeapon('${item['category']}', ranged: custom['ranged'] == true);
  }

  Map<String, dynamic> _result() {
    final out = jsonDecode(jsonEncode(item)) as Map<String, dynamic>;
    out['id'] ??= Character.newId();
    if (!weapon) {
      out.remove('custom');
      out.remove('onHit');
    } else {
      // Mesmo dano no texto (lista, compêndio, quem não usa o motor).
      out['damage'] = '${custom['dice']}d${custom['die']}';
      out['damageType'] = custom['type'];
    }
    for (final k in ['onHit', 'setBonuses', 'traits']) {
      if ((out[k] as List?)?.isEmpty ?? false) out.remove(k);
    }
    if ('${out['set'] ?? ''}'.trim().isEmpty) {
      out
        ..remove('set')
        ..remove('setSize')
        ..remove('setBonuses');
    }
    if (out['key'] == true) out['weight'] = 0;
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final id = steps[step.clamp(0, steps.length - 1)];
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.construction, color: HubColors.gold),
        const SizedBox(width: 10),
        Expanded(child: Text(s.t(widget.initial == null || widget.fromOrigin ? 'iw.title' : 'iw.titleEdit'))),
      ]),
      content: SizedBox(
        width: 620,
        height: 520,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Trilha das etapas.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < steps.length; i++) ...[
                if (i > 0) const Icon(Icons.chevron_right, size: 16, color: HubColors.textMuted),
                ChoiceChip(
                  key: ValueKey('iw-step-${steps[i]}'),
                  label: Text(s.t('iw.step.${steps[i]}'), style: const TextStyle(fontSize: 12)),
                  selected: i == step,
                  onSelected: i < step ? (_) => setState(() => step = i) : null,
                ),
              ],
            ]),
          ),
          const Divider(),
          Expanded(child: SingleChildScrollView(child: _stepBody(context, id))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        if (step > 0) OutlinedButton(onPressed: () => setState(() => step--), child: Text(s.t('iw.back'))),
        if (step < steps.length - 1)
          FilledButton(
            key: const ValueKey('iw-next'),
            onPressed: _canNext
                ? () => setState(() {
                      if (id == 'kind') _ensureWeapon();
                      step++;
                    })
                : null,
            child: Text(s.t('iw.next')),
          )
        else
          FilledButton(
            key: const ValueKey('iw-done'),
            onPressed: '${item['name'] ?? ''}'.trim().isEmpty ? null : () => Navigator.pop(context, _result()),
            child: Text(s.t('iw.done')),
          ),
      ],
    );
  }

  Widget _stepBody(BuildContext context, String id) => switch (id) {
        'kind' => _kindStep(context),
        'mechanics' => _mechanicsStep(context),
        'magic' => sys.magicStep(context, item, _changed),
        'effects' => _effectsStep(context),
        'special' => _specialStep(context),
        'identity' => _identityStep(context),
        _ => _reviewStep(context),
      };

  // ------------------------------------------------------------ 1. Tipo

  Widget _kindStep(BuildContext context) {
    final s = context.strings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('iw.kindHint'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final k in itemKinds.where((k) => k != 'reading'))
          ChoiceChip(
            key: ValueKey('iw-kind-$k'),
            avatar: Icon(itemIcon({'kind': k, 'tags': [k]}), size: 18),
            label: Text(s.t('item.kind.$k')),
            selected: kind == k,
            onSelected: (_) => setState(() {
              item['kind'] = k;
              if (k != 'weapon') item.remove('baseId');
            }),
          ),
      ]),
      const SizedBox(height: 12),
      SwitchListTile(
        key: const ValueKey('iw-key'),
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.vpn_key, color: HubColors.gold),
        value: item['key'] == true,
        title: Text(s.t('item.keyItem')),
        subtitle: Text(s.t('item.keyItemHint'), style: const TextStyle(fontSize: 12)),
        onChanged: (v) => setState(() => v ? item['key'] = true : item.remove('key')),
      ),
      const Divider(),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.menu_book),
          label: Text(s.t('iw.readingItem')),
          onPressed: () async {
            final r = await showDialog<Map<String, dynamic>>(
              context: context,
              builder: (_) => ItemEditorDialog(engine: e, initial: const {'kind': 'reading'}),
            );
            if (r != null && context.mounted) Navigator.pop(context, r);
          },
        ),
      ),
      Text(s.t(sys.guideKey), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
    ]);
  }

  // ------------------------------------------------------- 2. Mecânica

  Widget _mechanicsStep(BuildContext context) {
    final s = context.strings;
    if (weapon) return _weaponMechanics(context);
    final children = <Widget>[Text(s.t('iw.mech.$kind'), style: const TextStyle(color: HubColors.textMuted))];
    switch (kind) {
      case 'armor':
        children.add(DropdownButtonFormField<String>(
          key: const ValueKey('iw-armor'),
          initialValue: item['baseId'] as String?,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t('item.baseArmor')),
          items: [for (final a in e.armorItems) DropdownMenuItem(value: a['id'] as String, child: Text(s.pick(a['name'])))],
          onChanged: (v) => setState(() => item['baseId'] = v),
        ));
      case 'shield':
        children.add(_number(context, 'acBonus', s.t('inv.acBonus'), min: 0, max: 6));
      case 'consumable':
        children.add(DropdownButtonFormField<String?>(
          initialValue: (item['use'] as Map?)?['restore'] as String?,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t('item.restore')),
          items: [
            DropdownMenuItem<String?>(value: null, child: Text(s.t('item.restore.none'))),
            for (final r in const ['spells', 'rest', 'supreme']) DropdownMenuItem(value: r, child: Text(s.t('item.restore.$r'))),
          ],
          onChanged: (v) => setState(() => v == null ? item.remove('use') : item['use'] = {'restore': v}),
        ));
    }
    children.add(_number(context, 'weight', s.t('inv.weight'), min: 0, max: 20, enabled: item['key'] != true));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget _weaponMechanics(BuildContext context) {
    final s = context.strings;
    final types = (e.system.raw['damageTypes'] as Map?) ?? const {};
    final ranged = custom['ranged'] == true;
    final categories = ((e.weaponsCfg['categories'] as List?) ?? const []).whereType<Map>().where((c) => c['id'] != 'unarmed');
    void model() => item['baseId'] = sys.modelWeapon('${item['category']}', ranged: ranged);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('iw.mech.weapon'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, icon: const Icon(Icons.gavel), label: Text(s.t('iw.melee'))),
          ButtonSegment(value: true, icon: const Icon(Icons.my_location), label: Text(s.t('iw.ranged'))),
        ],
        selected: {ranged},
        onSelectionChanged: (v) => setState(() {
          custom['ranged'] = v.first;
          custom['type'] = sys.defaultDamageType(v.first);
          if (v.first) custom['range'] ??= sys.defaultRange;
          model();
        }),
      ),
      const SizedBox(height: 12),
      // Dano: quantidade de dados, dado e tipo.
      Text(s.t('iw.damage'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 90,
          child: DropdownButtonFormField<int>(
            key: const ValueKey('iw-dice'),
            initialValue: (custom['dice'] as num?)?.toInt() ?? 1,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.t('iw.diceCount'), isDense: true),
            items: [for (var n = 1; n <= 6; n++) DropdownMenuItem(value: n, child: Text('$n'))],
            onChanged: (v) => setState(() => custom['dice'] = v),
          ),
        ),
        SizedBox(
          width: 90,
          child: DropdownButtonFormField<int>(
            key: const ValueKey('iw-die'),
            initialValue: (custom['die'] as num?)?.toInt() ?? 6,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.t('iw.die'), isDense: true),
            items: [for (final d in sys.dieSizes) DropdownMenuItem(value: d, child: Text('d$d'))],
            onChanged: (v) => setState(() => custom['die'] = v),
          ),
        ),
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<String>(
            key: const ValueKey('iw-type'),
            initialValue: types.containsKey(custom['type']) ? custom['type'] as String : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.t('item.damageType'), isDense: true),
            items: [
              for (final t in types.keys.cast<String>())
                DropdownMenuItem(
                  value: t,
                  child: Row(children: [Expanded(child: Text(s.pick(types[t]), overflow: TextOverflow.ellipsis)), DamageTypeIcon(t)]),
                ),
            ],
            onChanged: (v) => setState(() => custom['type'] = v),
          ),
        ),
        DamageText('${custom['dice']}d${custom['die']} ${damageLabel(s, types, custom['type'] as String?)}',
            style: const TextStyle(fontWeight: FontWeight.w800, color: HubColors.gold)),
      ]),
      const SizedBox(height: 12),
      if (ranged)
        _numberIn(context, custom, 'range', s.t('iw.rangeM'), min: 1.5, max: 300, step: 1.5),
      if (!ranged) ...[
        CheckboxListTile(
          key: const ValueKey('iw-thrown'),
          contentPadding: EdgeInsets.zero,
          value: custom['thrown'] == true,
          title: Text(s.t('iw.thrown')),
          onChanged: (v) => setState(() {
            custom['thrown'] = v == true;
            if (v != true) custom.remove('returning');
          }),
        ),
      ],
      if (ranged || custom['thrown'] == true)
        CheckboxListTile(
          key: const ValueKey('iw-returning'),
          contentPadding: EdgeInsets.zero,
          value: custom['returning'] == true,
          title: Text(s.t('iw.returning')),
          subtitle: Text(s.t('iw.returningHint'), style: const TextStyle(fontSize: 12)),
          onChanged: (v) => setState(() => custom['returning'] = v == true),
        ),
      // Munição da arma à distância (família) e arma que gera a própria.
      if (ranged && custom['thrown'] != true) ...[
        DropdownButtonFormField<String?>(
          key: const ValueKey('iw-ammo-family'),
          initialValue: item['ammoFamily'] as String?,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t('ammo.feed')),
          items: [
            DropdownMenuItem(value: null, child: Text(s.t('iw.ammoAuto'))),
            DropdownMenuItem(value: 'none', child: Text(s.t('ammo.kind.none'))),
            for (final f in ammoFamilies)
              DropdownMenuItem(
                value: f,
                child: Row(children: [Image.asset(ammoIcon(f), width: 18, height: 18), const SizedBox(width: 6), Text(s.t('ammo.family.$f'))]),
              ),
          ],
          onChanged: (v) => setState(() => v == null ? item.remove('ammoFamily') : item['ammoFamily'] = v),
        ),
        CheckboxListTile(
          key: const ValueKey('iw-self-ammo'),
          contentPadding: EdgeInsets.zero,
          value: item['selfAmmo'] == true,
          title: Text(s.t('item.selfAmmo')),
          subtitle: Text(s.t('ammo.selfNote'), style: const TextStyle(fontSize: 12)),
          onChanged: (v) => setState(() => v == true ? item['selfAmmo'] = true : item.remove('selfAmmo')),
        ),
      ],
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        key: const ValueKey('iw-category'),
        initialValue: '${item['category'] ?? 'simple'}',
        isExpanded: true,
        decoration: InputDecoration(labelText: s.t('iw.category')),
        items: [for (final c in categories) DropdownMenuItem(value: '${c['id']}', child: Text(s.pick(c['name'])))],
        onChanged: (v) => setState(() {
          item['category'] = v;
          model();
        }),
      ),
      const SizedBox(height: 8),
      Text(s.t('item.traits'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final t in sys.suggestedTraits(ranged: ranged))
          FilterChip(
            label: Text(s.pick(((e.weaponsCfg['traitNames'] as Map?) ?? const {})[t] ?? t)),
            selected: ((item['traits'] as List?) ?? const []).contains(t),
            onSelected: (on) => setState(() {
              final l = {...((item['traits'] as List?) ?? const []).cast<String>()};
              on ? l.add(t) : l.remove(t);
              item['traits'] = l.toList();
            }),
          ),
      ]),
      const SizedBox(height: 8),
      _number(context, 'weight', s.t('inv.weight'), min: 0, max: 20, enabled: item['key'] != true),
    ]);
  }

  // ------------------------------------------------ 4. Efeitos ao acertar

  Widget _effectsStep(BuildContext context) {
    final s = context.strings;
    final list = _list('onHit');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('iw.effectsHint'), style: const TextStyle(color: HubColors.textMuted)),
      for (final h in list)
        Card(
          key: ObjectKey(h),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.end, children: [
              SizedBox(
                width: 130,
                child: DropdownButtonFormField<bool>(
                  initialValue: h['remove'] == true,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('iw.fx.does'), isDense: true),
                  items: [
                    DropdownMenuItem(value: false, child: Text(s.t('iw.fx.add'))),
                    DropdownMenuItem(value: true, child: Text(s.t('iw.fx.remove'))),
                  ],
                  onChanged: (v) => setState(() => v == true ? h['remove'] = true : h.remove('remove')),
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  initialValue: h['condition'] as String?,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('item.condition'), isDense: true),
                  items: [for (final c in e.system.conditions) DropdownMenuItem(value: c['id'] as String, child: Text(s.pick(c['name'])))],
                  onChanged: (v) => setState(() => h['condition'] = v),
                ),
              ),
              SizedBox(width: 70, child: _intField(h, 'value', s.t('item.value'), 1)),
              SizedBox(
                width: 130,
                child: DropdownButtonFormField<String>(
                  initialValue: h['who'] == 'self' ? 'self' : 'target',
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('iw.fx.who'), isDense: true),
                  items: [
                    DropdownMenuItem(value: 'target', child: Text(s.t('iw.fx.target'))),
                    DropdownMenuItem(value: 'self', child: Text(s.t('iw.fx.self'))),
                  ],
                  onChanged: (v) => setState(() => h['who'] = v),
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
                    for (final sv in e.saves) DropdownMenuItem(value: sv['id'] as String, child: Text(s.pick(sv['name']))),
                  ],
                  onChanged: (v) => setState(() => v == null ? h.remove('save') : h['save'] = {...?(h['save'] as Map?), 'attribute': v, 'dc': (h['save'] as Map?)?['dc'] ?? 15}),
                ),
              ),
              if (h['save'] != null) SizedBox(width: 70, child: _intField(h['save'] as Map, 'dc', s.t('item.dc'), 15)),
              IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _list('onHit').remove(h))),
            ]),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('iw-add-effect'),
          icon: const Icon(Icons.add),
          label: Text(s.t('item.addEffect')),
          onPressed: () => setState(() => item['onHit'] = [
                ..._list('onHit'),
                {'condition': e.system.conditions.firstOrNull?['id'], 'value': 1, 'who': 'target'},
              ]),
        ),
      ),
    ]);
  }

  // ------------------------------------- 5. Habilidades especiais (conjunto)

  Widget _specialStep(BuildContext context) {
    final s = context.strings;
    final types = (e.system.raw['damageTypes'] as Map?) ?? const {};
    final bonuses = _list('setBonuses');
    const effects = ['extraDamage', 'attack', 'noMap', 'noAmmo'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('iw.specialHint'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextFormField(
            key: const ValueKey('iw-set'),
            initialValue: '${item['set'] ?? ''}',
            decoration: InputDecoration(labelText: s.t('iw.setName'), hintText: s.t('iw.setNameHint')),
            onChanged: (v) => setState(() => item['set'] = v.trim()),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(width: 160, child: _number(context, 'setSize', s.t('iw.setSize'), min: 2, max: 12)),
      ]),
      if ('${item['set'] ?? ''}'.trim().isNotEmpty) ...[
        for (final b in bonuses)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.end, children: [
                SizedBox(
                  width: 120,
                  child: DropdownButtonFormField<Object>(
                    initialValue: b['need'] ?? 2,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: s.t('iw.need'), isDense: true),
                    items: [
                      for (var n = 2; n <= 12; n++) DropdownMenuItem<Object>(value: n, child: Text(s.t('iw.needN', {'n': '$n'}))),
                      DropdownMenuItem<Object>(value: 'all', child: Text(s.t('iw.needAll'))),
                    ],
                    onChanged: (v) => setState(() => b['need'] = v),
                  ),
                ),
                SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    initialValue: effects.contains(b['effect']) ? b['effect'] as String : effects.first,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: s.t('iw.bonus'), isDense: true),
                    items: [for (final x in effects) DropdownMenuItem(value: x, child: Text(s.t('iw.bonus.$x')))],
                    onChanged: (v) => setState(() => b['effect'] = v),
                  ),
                ),
                if (b['effect'] == 'extraDamage') ...[
                  SizedBox(
                    width: 80,
                    child: TextFormField(
                      initialValue: '${b['dice'] ?? '1d6'}',
                      decoration: InputDecoration(labelText: s.t('item.dice'), isDense: true),
                      onChanged: (v) => b['dice'] = v.trim(),
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<String>(
                      initialValue: types.containsKey(b['type']) ? b['type'] as String : null,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: s.t('item.damageType'), isDense: true),
                      items: [
                        for (final t in types.keys.cast<String>())
                          DropdownMenuItem(value: t, child: Row(children: [Expanded(child: Text(s.pick(types[t]))), DamageTypeIcon(t)])),
                      ],
                      onChanged: (v) => setState(() => b['type'] = v),
                    ),
                  ),
                ],
                if (b['effect'] == 'attack') SizedBox(width: 80, child: _intField(b, 'amount', s.t('item.amount'), 1)),
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _list('setBonuses').remove(b))),
              ]),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('iw-add-bonus'),
            icon: const Icon(Icons.add),
            label: Text(s.t('iw.addBonus')),
            onPressed: () => setState(() => item['setBonuses'] = [
                  ..._list('setBonuses'),
                  {'need': 2, 'effect': 'extraDamage', 'dice': '1d6', 'type': types.keys.contains('fire') ? 'fire' : types.keys.firstOrNull},
                ]),
          ),
        ),
      ],
    ]);
  }

  // ------------------------------------------- 6. Nome, lore e ícone

  Widget _identityStep(BuildContext context) {
    final s = context.strings;
    final preview = customItemIcon(item, 56) ?? Icon(itemIcon(item), size: 44, color: HubColors.gold);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextFormField(
        key: const ValueKey('iw-name'),
        initialValue: '${item['name'] ?? ''}',
        autofocus: true,
        maxLength: 60,
        decoration: InputDecoration(labelText: s.t('inv.name')),
        onChanged: (v) => setState(() => item['name'] = v.trim()),
      ),
      TextFormField(
        key: const ValueKey('iw-lore'),
        initialValue: '${item['notes'] ?? ''}',
        minLines: 3,
        maxLines: 8,
        decoration: InputDecoration(labelText: s.t('iw.lore'), alignLabelWithHint: true),
        onChanged: (v) => v.trim().isEmpty ? item.remove('notes') : item['notes'] = v.trim(),
      ),
      // Grupo (José, 24/12): o compêndio mostra os itens da mesa por grupo.
      Autocomplete<String>(
        initialValue: TextEditingValue(text: '${item['group'] ?? ''}'),
        optionsBuilder: (v) => widget.groups.where((g) => g.toLowerCase().contains(v.text.toLowerCase())),
        onSelected: (v) => item['group'] = v,
        fieldViewBuilder: (context, ctl, focus, _) => TextField(
          key: const ValueKey('iw-group'),
          controller: ctl,
          focusNode: focus,
          decoration: InputDecoration(labelText: s.t('nw.group'), prefixIcon: const Icon(Icons.folder_outlined), helperText: s.t('iw.groupHint')),
          onChanged: (v) => v.trim().isEmpty ? item.remove('group') : item['group'] = v.trim(),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8), border: Border.all(color: HubColors.gold.withValues(alpha: 0.5))),
          child: preview,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              key: const ValueKey('iw-icon-import'),
              icon: const Icon(Icons.upload_file),
              label: Text(s.t('iw.iconImport')),
              onPressed: () async {
                final png = await pickImagePng(max: 128);
                if (png == null) return;
                setState(() {
                  item['iconData'] = base64Encode(png);
                  item.remove('icon');
                });
              },
            ),
            OutlinedButton.icon(
              key: const ValueKey('iw-icon-pick'),
              icon: const Icon(Icons.grid_view),
              label: Text(s.t('iw.iconPick')),
              onPressed: () async {
                final path = await pickVttItemIcon(context, system: e.system.id);
                if (path == null) return;
                setState(() {
                  item['icon'] = path;
                  item.remove('iconData');
                });
              },
            ),
            if (item['icon'] != null || item['iconData'] != null)
              TextButton(
                onPressed: () => setState(() => item
                  ..remove('icon')
                  ..remove('iconData')),
                child: Text(s.t('iw.iconAuto')),
              ),
          ]),
        ),
      ]),
      const SizedBox(height: 8),
      _number(context, 'qty', s.t('inv.qty'), min: 1, max: 99),
    ]);
  }

  // --------------------------------------------------------- 7. Resumo

  Widget _reviewStep(BuildContext context) {
    final s = context.strings;
    final types = (e.system.raw['damageTypes'] as Map?) ?? const {};
    final lines = <String>[
      '${s.t('item.kind')}: ${s.t('item.kind.$kind')}${item['key'] == true ? ' · ${s.t('item.keyItem')}' : ''}',
      if (weapon)
        '${s.t('iw.damage')}: ${custom['dice']}d${custom['die']} ${damageLabel(s, types, custom['type'] as String?)} · '
            '${s.t(custom['ranged'] == true ? 'iw.ranged' : 'iw.melee')}'
            '${custom['ranged'] == true ? ' ${custom['range']} m' : ''}'
            '${custom['thrown'] == true ? ' · ${s.t('iw.thrown')}' : ''}'
            '${custom['returning'] == true ? ' · ${s.t('iw.returning')}' : ''}',
      if ((item['level'] as num?) != null) s.t('item.levelN', {'n': '${item['level']}'}),
      for (final h in _list('onHit'))
        '${s.t('item.onHit')}: ${s.t(h['remove'] == true ? 'iw.fx.remove' : 'iw.fx.add')} ${s.pick(e.conditionDef('${h['condition']}')?['name'] ?? h['condition'])} ${h['value'] ?? 1} → ${s.t(h['who'] == 'self' ? 'iw.fx.self' : 'iw.fx.target')}',
      if ('${item['set'] ?? ''}'.isNotEmpty)
        '${s.t('iw.setName')}: ${item['set']} (${item['setSize'] ?? '?'})${[
          for (final b in _list('setBonuses'))
            '\n  • ${b['need'] == 'all' ? s.t('iw.needAll') : s.t('iw.needN', {'n': '${b['need']}'})}: ${s.t('iw.bonus.${b['effect']}')}${b['effect'] == 'extraDamage' ? ' ${b['dice']} ${damageLabel(s, types, b['type'] as String?)}' : ''}${b['effect'] == 'attack' ? ' +${b['amount'] ?? 1}' : ''}',
        ].join()}',
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        SizedBox(width: 56, height: 56, child: customItemIcon(item, 52) ?? Icon(itemIcon(item), size: 40, color: HubColors.gold)),
        const SizedBox(width: 10),
        Expanded(child: Text('${item['name'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: HubColors.gold))),
      ]),
      const SizedBox(height: 8),
      for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 4), child: DamageText(l)),
      if ('${item['notes'] ?? ''}'.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text('${item['notes']}', style: const TextStyle(fontStyle: FontStyle.italic, color: HubColors.textMuted))),
      const Divider(),
      Text(s.t('iw.fullEditorHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.tune),
          label: Text(s.t('iw.fullEditor')),
          onPressed: () async {
            final r = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ItemEditorDialog(engine: e, initial: _result()));
            if (r != null) setState(() => item.addAll(r));
          },
        ),
      ),
    ]);
  }

  // ------------------------------------------------------------ Campos

  Widget _number(BuildContext context, String key, String label, {required num min, required num max, bool enabled = true}) =>
      _numberIn(context, item, key, label, min: min, max: max, enabled: enabled);

  Widget _numberIn(BuildContext context, Map<String, dynamic> m, String key, String label,
      {required num min, required num max, num step = 1, bool enabled = true}) {
    final v = (m[key] as num?) ?? min;
    String fmt(num n) => n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(1);
    return Row(children: [
      Expanded(child: Text(label)),
      IconButton(
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.remove),
        onPressed: !enabled || v <= min ? null : () => setState(() => m[key] = v - step),
      ),
      SizedBox(width: 56, child: Text(fmt(v), key: ValueKey('iw-n-$key'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))),
      IconButton(
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.add),
        onPressed: !enabled || v >= max ? null : () => setState(() => m[key] = v + step),
      ),
    ]);
  }

  Widget _intField(Map m, String key, String label, int def) => TextFormField(
        initialValue: '${m[key] ?? def}',
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9-]'))],
        decoration: InputDecoration(labelText: label, isDense: true),
        onChanged: (v) => m[key] = int.tryParse(v) ?? def,
      );
}

/// Filtros do seletor de ícones: textos/anotações/livros, mochilas e munição.
bool _iconInFilter(String a, String? filter) => switch (filter) {
      'texts' => isAnnotationIcon(a),
      'bags' => a.contains('/general/mochila'),
      'ammo' => a.contains('/general/municao') || a.contains('/general/aljava'),
      _ => true,
    };

/// Escolher um ícone que já vem no VTT (itens do PF2e, SF2e, luzes,
/// suprimentos e os gerais). [filter]: 'texts', 'bags' ou 'ammo' já marcado.
Future<String?> pickVttItemIcon(BuildContext context, {String? system, String? filter}) async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final all = manifest.listAssets().where((a) => a.startsWith('assets/icons/items/') && a.endsWith('.png')).toList()
    ..sort((a, b) {
      // Os do sistema da campanha primeiro.
      final pa = system != null && a.contains('/$system/') ? 0 : 1, pb = system != null && b.contains('/$system/') ? 0 : 1;
      return pa != pb ? pa.compareTo(pb) : a.compareTo(b);
    });
  if (!context.mounted) return null;
  var query = '';
  var group = filter;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final s = ctx.strings;
        final shown = all.where((a) => _iconInFilter(a, group) && (query.isEmpty || a.toLowerCase().contains(query))).toList();
        return AlertDialog(
          title: Text(s.t('iw.iconPick')),
          content: SizedBox(
            width: 560,
            height: 460,
            child: Column(children: [
              TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('iw.iconSearch'), isDense: true),
                onChanged: (v) => setLocal(() => query = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 6, children: [
                for (final g in const [null, 'texts', 'bags', 'ammo'])
                  ChoiceChip(
                    key: Key('iw-icon-filter-${g ?? 'all'}'),
                    label: Text(s.t('iw.iconFilter.${g ?? 'all'}'), style: const TextStyle(fontSize: 12)),
                    selected: group == g,
                    onSelected: (_) => setLocal(() => group = g),
                  ),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.extent(
                  maxCrossAxisExtent: 64,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  children: [
                    for (final a in shown)
                      Tooltip(
                        message: a.split('/').last.replaceAll('.png', '').replaceAll(RegExp(r'[_-]'), ' '),
                        child: InkWell(
                          onTap: () => Navigator.pop(ctx, a),
                          child: Container(
                            decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(6)),
                            padding: const EdgeInsets.all(6),
                            child: Image.asset(a, fit: BoxFit.contain),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel')))],
        );
      },
    ),
  );
}

/// Nível e raridade (os dois sistemas).
Widget levelAndRarity(BuildContext context, RulesEngine e, Map<String, dynamic> item, VoidCallback changed) {
  final s = context.strings;
  final level = (item['level'] as num?)?.toInt() ?? 0;
  return Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
    Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(s.t('item.level'), overflow: TextOverflow.ellipsis)),
      IconButton(
        icon: const Icon(Icons.remove),
        onPressed: level <= 0
            ? null
            : () {
                item['level'] = level - 1;
                changed();
              },
      ),
      Text('$level', key: const ValueKey('iw-level'), style: const TextStyle(fontWeight: FontWeight.w800)),
      IconButton(
        icon: const Icon(Icons.add),
        onPressed: level >= 25
            ? null
            : () {
                item['level'] = level + 1;
                changed();
              },
      ),
    ]),
    SizedBox(
      width: 200,
      child: DropdownButtonFormField<String?>(
        initialValue: item['rarity'] as String?,
        isExpanded: true,
        decoration: InputDecoration(labelText: s.t('item.rarity'), isDense: true),
        items: [
          const DropdownMenuItem(value: null, child: Text('—')),
          for (final r in ((e.magicCfg['rarities'] as List?) ?? const []).whereType<Map>())
            DropdownMenuItem(value: r['id'] as String, child: Text(s.pick(r['name']))),
        ],
        onChanged: (v) {
          v == null ? item.remove('rarity') : item['rarity'] = v;
          changed();
        },
      ),
    ),
    Row(mainAxisSize: MainAxisSize.min, children: [
      Checkbox(
        value: item['magic'] == true,
        onChanged: (v) {
          v == true ? item['magic'] = true : item.remove('magic');
          changed();
        },
      ),
      Flexible(child: Text(s.t('item.magicField'), overflow: TextOverflow.ellipsis)),
    ]),
  ]);
}
