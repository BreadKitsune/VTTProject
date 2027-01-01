import 'package:material_ui/material_ui.dart';

import '../../combat/ability_actions.dart';
import '../../combat/feature_effects.dart';
import '../../games/translations.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../../core/l10n.dart';
import '../theme.dart';
import '../widgets/cost_icons.dart';
import 'ancestry_panel.dart';
import 'companions_card.dart';
import 'character_sheet.dart';
import 'proficiency_view.dart';
import '../widgets/safe_build.dart';
import 'sheet_icons.dart';
import 'sheet_style.dart';

/// Aba "Classe": só o que a classe concede: níveis por classe, subclasse,
/// habilidades de classe liberadas e as próximas, e os talentos de classe.
class ClassFeaturesTab extends StatelessWidget {
  const ClassFeaturesTab({super.key, required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final entries = e.classEntries(c);
    final classFeats = [
      for (final x in ownedFeatEntries(e, c))
        if (x.category == 'class') x,
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (entries.isEmpty) Text(s.t('class.none'), style: TextStyle(color: context.palette.inkMuted)),
        for (final entry in entries) _ClassCard(sheet: sheet, entry: entry),
        if (e.allowsMulticlass)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(s.t('class.multiclassHint'), style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
          ),
        if (classFeats.isNotEmpty) ...[
          SheetTitle(s.t('class.classFeats')),
          for (final x in classFeats) _FeatCard(sheet: sheet, raw: x.raw, grantedBy: x.grantedBy),
        ],
        CompanionsCard(sheet: sheet),
      ],
    );
  }
}

/// Aba "Habilidades": todas as habilidades da ficha (ancestralidade, herança,
/// classe, talentos de qualquer tipo e as anotadas à mão).
class AbilitiesTab extends StatelessWidget {
  const AbilitiesTab({super.key, required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final entries = e.classEntries(c);
    final structured = e.isStructuredAncestry(e.ancestryOf(c));
    final traits = structured ? e.ancestryAbilities(c) : [for (final t in ((e.ancestryOf(c)?['traits'] as List?) ?? const []).whereType<Map>()) e.localizedAbility(Map<String, dynamic>.from(t))];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Ancestralidade estruturada: escolhas (tamanho, variante, ataque
        // natural, sentidos...) e o resumo do que ela concede.
        if (structured) ...[
          SheetTitle(s.t('anc.title')),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AncestrySummary(engine: e, character: c),
                  const SizedBox(height: 8),
                  AncestryChoicesEditor(engine: e, character: c, onChanged: sheet.onChanged, locked: sheet.buildLocked),
                  if (sheet.isDm)
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.t('anc.unlockRare'), style: const TextStyle(fontSize: 12)),
                      value: c.choices['gm:rarity']?.contains('open') ?? false,
                      onChanged: (v) {
                        if (v) {
                          c.choices['gm:rarity'] = ['open'];
                        } else {
                          c.choices.remove('gm:rarity');
                        }
                        sheet.onChanged();
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
        // Traços da ancestralidade: ficam na ficha para consulta; os que
        // concedem ação também aparecem na hotbar.
        if (traits.isNotEmpty) ...[
          SheetTitle(s.t('sheet.ancestryTraits')),
          Card(
            child: Column(
              children: [
                for (final t in traits)
                  ExpansionTile(
                    dense: true,
                    leading: Icon(Icons.diversity_3, color: context.palette.accent, size: 20),
                    title: AbilityTitle(ability: Map<String, dynamic>.from(t)),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(s.pick(t['text'] ?? t['description']), style: const TextStyle(fontSize: 13, height: 1.4)),
                      ),
                      AncestryRecordInfo(record: Map<String, dynamic>.from(t)),
                      AbilityExtras(ability: Map<String, dynamic>.from(t)),
                    ],
                  ),
              ],
            ),
          ),
        ],
        if (entries.isNotEmpty) ...[
          SheetTitle(s.t('class.features')),
          Card(
            child: Column(
              children: [
                for (final entry in entries)
                  for (final f in e.featuresFor(c, entry)) FeatureTile(feature: f, subclass: e.subclassOf(entry)),
              ],
            ),
          ),
        ],
        if (ownedFeatEntries(e, c).isNotEmpty) ...[
          SheetTitle(s.t('lvl.chosenFeats')),
          _ChosenFeats(sheet: sheet),
        ],
        SheetTitle(e.allowsMulticlass ? s.t('class.extraFeats') : s.t('class.extraFeatsPaizo')),
        for (final f in c.features)
          Card(
            child: ListTile(
              dense: true,
              leading: Icon(Icons.star_outline, color: context.palette.accent),
              title: Text('${f['name']}'),
              subtitle: Text(
                [
                  if (fieldText(f['source']).isNotEmpty) fieldText(f['source']),
                  if (fieldText(f['description']).isNotEmpty) fieldText(f['description']),
                ].join(' · '),
              ),
              onTap: sheet.buildLocked ? null : () => _editFeature(context, f),
              trailing: sheet.buildLocked
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () {
                        c.features.remove(f);
                        sheet.onChanged();
                      },
                    ),
            ),
          ),
        if (!sheet.buildLocked)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: () => _editFeature(context, null), icon: const Icon(Icons.add), label: Text(s.t('class.addFeat'))),
          ),
      ],
    );
  }

  Future<void> _editFeature(BuildContext context, Map<String, dynamic>? f) async {
    final s = context.strings;
    final name = TextEditingController(text: f?['name'] as String? ?? '');
    final source = TextEditingController(text: f?['source'] as String? ?? '');
    final desc = TextEditingController(text: f?['description'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true,
        title: Text(s.t('class.addFeat')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: InputDecoration(labelText: s.t('inv.name')),
              ),
              TextField(
                controller: source,
                decoration: InputDecoration(labelText: s.t('class.featSource')),
              ),
              TextField(
                controller: desc,
                minLines: 3,
                maxLines: 8,
                decoration: InputDecoration(labelText: s.t('inv.notes')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.save'))),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    final data = {'name': name.text.trim(), 'source': source.text.trim(), 'description': desc.text.trim()};
    if (f == null) {
      sheet.character.features.add(data);
    } else {
      f
        ..clear()
        ..addAll(data);
    }
    sheet.onChanged();
  }
}

/// Talento da ficha: escolhido (em `c.feats`) ou concedido por outra origem
/// (ex.: Empatia Animal pela Voz da Natureza do druida), com o tipo.
typedef OwnedFeat = ({Map<String, dynamic> raw, String category, Object? grantedBy});

/// Tipos de talento para os filtros, na ordem dos botões.
const featCategories = ['ancestry', 'class', 'skill', 'general'];

/// Todos os talentos da ficha (José, 31/12): os escolhidos e os concedidos
/// por classe, ancestralidade ou outro talento, sem repetir.
List<OwnedFeat> ownedFeatEntries(RulesEngine e, Character c) {
  String cat(Object? type, Map? def) {
    final t = '${type ?? def?['type'] ?? def?['category'] ?? ''}';
    return featCategories.contains(t) ? t : 'any';
  }

  final out = <OwnedFeat>[
    for (final raw in c.feats) (raw: raw, category: cat(raw['type'], e.featDef(raw['id'])), grantedBy: null),
  ];
  final seen = {for (final x in out) '${e.featDef(x.raw['id'])?['id'] ?? x.raw['id']}'};
  for (final (id, _, from) in e.grantedFeats(c)) {
    final def = e.featDef(id);
    if (def == null || !seen.add('${def['id']}')) continue;
    out.add((raw: {'id': def['id'], 'type': cat(null, def)}, category: cat(null, def), grantedBy: from));
  }
  return out;
}

/// Lista dos talentos com busca pelo nome e filtro por tipo (ancestralidade,
/// classe, perícia, geral) e pelos concedidos.
class _ChosenFeats extends StatefulWidget {
  const _ChosenFeats({required this.sheet});
  final CharacterSheet sheet;

  @override
  State<_ChosenFeats> createState() => _ChosenFeatsState();
}

class _ChosenFeatsState extends State<_ChosenFeats> {
  String _filter = 'all';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = widget.sheet.engine;
    final all = ownedFeatEntries(e, widget.sheet.character);
    bool inFilter(OwnedFeat x, String f) => switch (f) {
          'all' => true,
          'granted' => x.grantedBy != null,
          _ => x.category == f,
        };
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final x in all)
        if (inFilter(x, _filter) && (q.isEmpty || s.featName(e.featWithDef(x.raw)).toLowerCase().contains(q))) x,
    ];
    final filters = ['all', ...featCategories, 'any', 'granted'].where((f) => f == 'all' || all.any((x) => inFilter(x, f)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        key: const ValueKey('feats-search'),
        decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search, size: 18), hintText: s.t('feats.search')),
        onChanged: (v) => setState(() => _query = v),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final f in filters)
          ChoiceChip(
            key: ValueKey('feats-filter-$f'),
            visualDensity: VisualDensity.compact,
            label: Text('${s.t('feats.filter.$f')} (${all.where((x) => inFilter(x, f)).length})', style: const TextStyle(fontSize: 12)),
            selected: _filter == f,
            onSelected: (_) => setState(() => _filter = f),
          ),
      ]),
      const SizedBox(height: 4),
      for (final x in shown) safeBuild('feat ${x.raw['id']}', () => _FeatCard(sheet: widget.sheet, raw: x.raw, grantedBy: x.grantedBy)),
    ]);
  }
}

/// Talento escolhido (nome, custo, tipo, texto); o mestre pode remover os
/// escolhidos (os concedidos saem junto com a origem).
class _FeatCard extends StatelessWidget {
  const _FeatCard({required this.sheet, required this.raw, this.grantedBy});
  final CharacterSheet sheet;
  final Map<String, dynamic> raw;

  /// Origem que concedeu o talento (null = escolhido na ficha).
  final Object? grantedBy;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final f = e.featWithDef(raw);
    void featsChanged() {
      e.syncGrants(c, itemName: (b) => s.pick(b['name']));
      sheet.onChanged();
    }

    return Card(
      child: ExpansionTile(
        dense: true,
        leading: Icon(Icons.stars, color: context.palette.accent),
        title: Row(
          children: [
            Flexible(child: Text(s.featName(f))),
            const SizedBox(width: 8),
            CostIcons(f['actions'], fallback: false),
          ],
        ),
        subtitle: Text(
            [
              s.t('lvl.feat.${f['type'] ?? 'any'}'),
              s.t('sheet.level', {'n': '${f['level'] ?? '?'}'}),
              if (grantedBy != null) s.t('feats.grantedBy', {'src': s.pick(grantedBy)}),
            ].join(' · '),
            style: const TextStyle(fontSize: 11)),
        children: [
          if ('${f['text'] ?? f['summary'] ?? ''}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(alignment: Alignment.centerLeft, child: Text(s.pick(f['text'] ?? f['summary']))),
            ),
          if (f['params'] != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('${s.t('lvl.params')}: ${s.pick(f['params'])}', style: TextStyle(fontSize: 12, color: context.palette.accent)),
              ),
            ),
          AncestryRecordInfo(record: f),
          if (f['kind'] != null) AbilityExtras(ability: f),
          // Concedido: sai junto com a origem (não se apaga sozinho).
          if (sheet.isDm && grantedBy == null)
            TextButton.icon(
              onPressed: () {
                c.feats.remove(raw);
                featsChanged();
              },
              icon: const Icon(Icons.delete_outline, size: 18),
              label: Text(s.t('saves.delete')),
            ),
        ],
      ),
    );
  }
}

/// Habilidade de classe com o nível, o texto e o efeito da subclasse.
class FeatureTile extends StatelessWidget {
  const FeatureTile({super.key, required this.feature, this.subclass, this.inset = false});
  final Map<String, dynamic> feature;
  final Map<String, dynamic>? subclass;

  /// Sem margem lateral (dentro do cartão da classe).
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final f = feature;
    final sub = subclass;
    return ExpansionTile(
      dense: true,
      tilePadding: inset ? EdgeInsets.zero : null,
      leading: CircleAvatar(
        radius: 13,
        backgroundColor: context.palette.accentDeep,
        child: Text('${f['level']}', style: const TextStyle(fontSize: 11, color: Colors.black)),
      ),
      title: AbilityTitle(ability: Map<String, dynamic>.from(f)),
      childrenPadding: const EdgeInsets.only(left: 40, bottom: 8, right: 8),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(s.pick(f['description']), style: const TextStyle(fontSize: 13, height: 1.4)),
        ),
        AbilityExtras(ability: Map<String, dynamic>.from(f)),
        // Mesma habilidade, efeito por subclasse (ex.: Canalizar Divindade).
        for (final v in (((f['bySubclass'] as Map?)?[sub?['id']] as List?) ?? const []).whereType<Map>())
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.palette.accent.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${s.pick(sub?['name'])}: ${s.pick(v['name'])}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: context.palette.accent),
                ),
                Text(s.pick(v['description']), style: const TextStyle(fontSize: 13, height: 1.4)),
              ],
            ),
          ),
      ],
    );
  }
}

class _ClassCard extends StatelessWidget {
  const _ClassCard({required this.sheet, required this.entry});
  final CharacterSheet sheet;
  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final cls = e.classById(entry['classId']);
    final level = (entry['level'] as num?)?.toInt() ?? 1;
    final subs = ((cls?['subclasses'] as List?) ?? const []).whereType<Map>().toList();
    final subLevel = (cls?['subclassLevel'] as num?)?.toInt() ?? 3;
    final unlocked = level >= subLevel;
    final have = e.featuresFor(c, entry);
    final next = e.featuresFor(c, entry, upcoming: true).take(4).toList();
    final sub = e.subclassOf(entry);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${s.pick(cls?['name'] ?? entry['classId'])} · ${s.t('sheet.level', {'n': '$level'})}',
                    style: const TextStyle(fontFamily: headingFont, fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            ClassProficiencies(engine: e, cls: cls),
            ClassTables(cls: cls),
            if (subs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Tooltip(
                message: unlocked ? '' : s.t('class.subclassAt', {'n': '$subLevel'}),
                child: DropdownButtonFormField<String?>(
                  key: ValueKey('${c.id}-${entry['classId']}-${entry['subclassId']}'),
                  initialValue: entry['subclassId'] as String?,
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: cls?['subclassLabel'] != null ? s.pick(cls!['subclassLabel']) : s.t('class.subclass'),
                    helperText: unlocked ? null : s.t('class.subclassAt', {'n': '$subLevel'}),
                  ),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('—')),
                    for (final sc in subs) DropdownMenuItem(value: sc['id'] as String, child: Text(s.pick(sc['name']))),
                  ],
                  onChanged: unlocked && entry['subclassId'] == null
                      ? (v) {
                          e.ensureClassLevels(c);
                          final target = c.classLevels.firstWhere((x) => x['classId'] == entry['classId']);
                          target['subclassId'] = v;
                          sheet.onChanged();
                        }
                      : null,
                ),
              ),
              if (sub?['description'] != null && s.pick(sub!['description']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(s.pick(sub['description']), style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
                ),
            ],
            SheetTitle(s.t('class.features')),
            for (final f in have) FeatureTile(feature: f, subclass: sub, inset: true),
            if (next.isNotEmpty) ...[
              SheetTitle(s.t('class.upcoming')),
              for (final f in next)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 13,
                    backgroundColor: Colors.white12,
                    child: Text('${f['level']}', style: const TextStyle(fontSize: 11)),
                  ),
                  title: Text(s.pick(f['name']), style: TextStyle(color: context.palette.inkMuted)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Nome da habilidade com o custo da ação que ela concede (dos dados) e um
/// ícone quando a ação aparece na hotbar. Sem ação concedida, o custo lido do
/// texto aparece só como referência (reações, por exemplo).
class AbilityTitle extends StatelessWidget {
  const AbilityTitle({super.key, required this.ability});
  final Map<String, dynamic> ability;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final acts = grantedActionsOf(ability);
    final cost = acts.isNotEmpty ? acts.first['cost'] : featureCost(ability, originalText(ability['description'] ?? ability['text']));
    return Row(
      children: [
        Flexible(child: Text(s.pick(ability['name']))),
        const SizedBox(width: 8),
        CostIcons(cost, fallback: false),
        if (acts.isNotEmpty)
          Tooltip(
            message: s.t('sheet.hotbarAction'),
            child: Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(Icons.bolt, size: 16, color: context.palette.accent),
            ),
          ),
      ],
    );
  }
}

/// Benefícios situacionais da habilidade (a rolagem pergunta se valem).
class AbilityExtras extends StatelessWidget {
  const AbilityExtras({super.key, required this.ability});
  final Map<String, dynamic> ability;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final list = situationalOf(ability);
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final x in list)
            Chip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.help_outline, size: 14),
              label: Text('${s.t('sheet.situational')}${x['condition'] == null ? '' : ': ${s.pick(x['condition'])}'}', style: const TextStyle(fontSize: 11)),
            ),
        ],
      ),
    );
  }
}
