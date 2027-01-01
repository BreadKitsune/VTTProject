import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../games/translations.dart';
import '../rules/rules_engine.dart';
import '../rules/spell_traits.dart';
import 'theme.dart';
import 'widgets/action_icon.dart';
import 'widgets/cost_icons.dart';
import 'widgets/spell_details.dart';
import 'widgets/trait_icons.dart';

/// Compêndio de magias na barra lateral (José, 31/12): todo mundo pode
/// buscar, filtrar e ler qualquer magia do sistema (texto completo, graus
/// de sucesso, traços clicáveis). Só leitura: nada vai à mesa.
class SpellCompendiumPanel extends StatefulWidget {
  const SpellCompendiumPanel({super.key, required this.engine});
  final RulesEngine engine;

  @override
  State<SpellCompendiumPanel> createState() => _SpellCompendiumPanelState();
}

/// Tipo de entrada: todas, magias comuns ou de foco.
enum _Kind { all, spells, focus }

class _SpellCompendiumPanelState extends State<SpellCompendiumPanel> {
  String _query = '';
  _Kind _kind = _Kind.all;

  /// Grau escolhido (0 = truque), ou null para todos.
  int? _rank;
  final Set<String> _traditions = {};
  String? _trait;
  String _rarity = 'any';

  RulesEngine get e => widget.engine;

  int _rankOf(Map sp) => e.isCantrip(sp as Map<String, dynamic>) ? 0 : ((sp['level'] as num?)?.toInt() ?? 1);

  String _rarityOf(Map sp) {
    final t = [for (final x in ((sp['traits'] as List?) ?? const [])) '$x'.toLowerCase()];
    return t.contains('unique') ? 'unique' : t.contains('rare') ? 'rare' : t.contains('uncommon') ? 'uncommon' : 'common';
  }

  /// Texto de busca: nomes (original e tradução), traços e alvo.
  String _haystack(Map sp) => [
        originalText(sp['name']),
        translatedText(sp['name']) ?? '',
        ...((sp['traits'] as List?) ?? const []).map((t) => '$t'),
        originalText(sp['target']),
        translatedText(sp['target']) ?? '',
      ].join(' ').toLowerCase();

  List<Map<String, dynamic>> get _filtered {
    final q = _query.trim().toLowerCase();
    final out = [
      for (final sp in e.allSpells)
        if ((_kind == _Kind.all || (_kind == _Kind.focus) == (sp['focus'] == true)) &&
            (_rank == null || _rankOf(sp) == _rank) &&
            (_traditions.isEmpty || ((sp['traditions'] as List?) ?? const []).any((t) => _traditions.contains('$t'))) &&
            (_trait == null || ((sp['traits'] as List?) ?? const []).any((t) => SpellTraits.slug(t) == _trait)) &&
            (_rarity == 'any' || _rarityOf(sp) == _rarity) &&
            (q.isEmpty || _haystack(sp).contains(q)))
          sp,
    ];
    final s = context.strings;
    out.sort((a, b) {
      final r = _rankOf(a).compareTo(_rankOf(b));
      return r != 0 ? r : s.pick(a['name']).compareTo(s.pick(b['name']));
    });
    return out;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: SpellTraits.load(),
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 640;
          final list = _filtered;
          final results = _results(context, list);
          final filters = _filters(context, wide);
          if (wide) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 250, child: SingleChildScrollView(padding: const EdgeInsets.all(10), child: filters)),
              const VerticalDivider(width: 1),
              Expanded(child: results),
            ]);
          }
          return Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(8, 8, 8, 0), child: _search(context)),
            ExpansionTile(
              key: const ValueKey('spellc-filters'),
              dense: true,
              title: Text(context.strings.t('spellc.filters'), style: const TextStyle(fontSize: 13)),
              childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              children: [filters],
            ),
            Expanded(child: results),
          ]);
        }),
      );

  Widget _search(BuildContext context) => TextField(
        key: const ValueKey('spellc-search'),
        decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search, size: 18), hintText: context.strings.t('spellc.search')),
        onChanged: (v) => setState(() => _query = v),
      );

  Widget _filters(BuildContext context, bool wide) {
    final s = context.strings;
    Widget title(String t) => Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: HubColors.gold)),
        );
    final traits = {
      for (final sp in e.allSpells)
        for (final t in ((sp['traits'] as List?) ?? const []))
          if (SpellTraits.of(e.system.id, t) case final info?) SpellTraits.slug(t): s.pick(info['name']),
    }.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    final traditions = {for (final sp in e.allSpells) ...((sp['traditions'] as List?) ?? const []).map((t) => '$t')}.toList()..sort();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (wide) _search(context),
      title(s.t('spellc.kind')),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final k in _Kind.values)
          ChoiceChip(
            key: ValueKey('spellc-kind-${k.name}'),
            visualDensity: VisualDensity.compact,
            label: Text(s.t('spellc.kind.${k.name}'), style: const TextStyle(fontSize: 12)),
            selected: _kind == k,
            onSelected: (_) => setState(() => _kind = k),
          ),
      ]),
      title(s.t('spellc.rank')),
      Wrap(spacing: 4, runSpacing: 4, children: [
        ChoiceChip(
          visualDensity: VisualDensity.compact,
          label: Text(s.t('spellc.any'), style: const TextStyle(fontSize: 12)),
          selected: _rank == null,
          onSelected: (_) => setState(() => _rank = null),
        ),
        for (var r = 0; r <= 10; r++)
          ChoiceChip(
            key: ValueKey('spellc-rank-$r'),
            visualDensity: VisualDensity.compact,
            label: Text(r == 0 ? s.t('spell.cantripShort') : '$r', style: const TextStyle(fontSize: 12)),
            selected: _rank == r,
            onSelected: (_) => setState(() => _rank = _rank == r ? null : r),
          ),
      ]),
      if (traditions.isNotEmpty) ...[
        title(s.t('spell.d.traditions')),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final t in traditions)
            FilterChip(
              key: ValueKey('spellc-trad-$t'),
              visualDensity: VisualDensity.compact,
              avatar: traditionIconAsset(t) == null ? null : TraitIcon(t, size: 18, tooltip: ''),
              label: Text(s.t('npcSpell.trad.$t'), style: const TextStyle(fontSize: 12)),
              selected: _traditions.contains(t),
              showCheckmark: false,
              onSelected: (v) => setState(() => v ? _traditions.add(t) : _traditions.remove(t)),
            ),
        ]),
      ],
      title(s.t('spellc.rarity')),
      DropdownButton<String>(
        key: const ValueKey('spellc-rarity'),
        isExpanded: true,
        isDense: true,
        value: _rarity,
        items: [
          for (final r in const ['any', 'common', 'uncommon', 'rare', 'unique'])
            DropdownMenuItem(value: r, child: Text(s.t('spellc.rarity.$r'), style: const TextStyle(fontSize: 13))),
        ],
        onChanged: (v) => setState(() => _rarity = v ?? 'any'),
      ),
      title(s.t('spellc.trait')),
      DropdownButton<String?>(
        key: const ValueKey('spellc-trait'),
        isExpanded: true,
        isDense: true,
        value: _trait,
        items: [
          DropdownMenuItem<String?>(value: null, child: Text(s.t('spellc.any'), style: const TextStyle(fontSize: 13))),
          for (final t in traits) DropdownMenuItem<String?>(value: t.key, child: Text(t.value, style: const TextStyle(fontSize: 13))),
        ],
        onChanged: (v) => setState(() => _trait = v),
      ),
      const SizedBox(height: 8),
      TextButton.icon(
        key: const ValueKey('spellc-clear'),
        onPressed: () => setState(() {
          _kind = _Kind.all;
          _rank = null;
          _traditions.clear();
          _trait = null;
          _rarity = 'any';
        }),
        icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
        label: Text(s.t('spellc.clear')),
      ),
    ]);
  }

  String _traitName(AppStrings s, Object? t) {
    final info = SpellTraits.of(e.system.id, t);
    return info == null ? '$t' : s.pick(info['name']);
  }

  Widget _results(BuildContext context, List<Map<String, dynamic>> list) {
    final s = context.strings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Text(s.t('spellc.count', {'n': '${list.length}'}), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      ),
      Expanded(
        child: list.isEmpty
            ? Center(child: Text(s.t('spellc.none'), style: const TextStyle(color: HubColors.textMuted)))
            : ListView.builder(
                key: const ValueKey('spellc-list'),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final sp = list[i];
                  final rank = _rankOf(sp);
                  final trads = [for (final t in ((sp['traditions'] as List?) ?? const [])) '$t'];
                  return ListTile(
                    key: ValueKey('spellc-${sp['id']}'),
                    dense: true,
                    // Ícone da magia (o mesmo da hotbar) e o grau no nome (José, 31/12).
                    leading: ActionIcon(spec: iconFor(sp, kind: ActionKind.spell), kind: ActionKind.spell, size: 34),
                    title: Row(children: [
                      Flexible(child: Text('[${rank == 0 ? s.t('spellc.cantripTag') : rank}] ${s.pick(sp['name'])}', overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 6),
                      CostIcons(sp['castingTime'] ?? sp['actions'], size: 14, fallback: false),
                    ]),
                    subtitle: Row(children: [
                      for (final t in trads) Padding(padding: const EdgeInsets.only(right: 3), child: TraitIcon(t, size: 15, tooltip: s.t('npcSpell.trad.$t'))),
                      if (trads.isNotEmpty) const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          [
                            if (sp['focus'] == true) s.t('spellc.kind.focus'),
                            if (rank == 0) s.t('spell.cantripShort') else s.t('spell.rankN', {'n': '$rank'}),
                            ...((sp['traits'] as List?) ?? const [])
                                .where((t) => !const {'cantrip', 'focus', 'common'}.contains('$t'.toLowerCase()))
                                .take(4)
                                .map((t) => _traitName(s, t)),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ]),
                    onTap: () => showSpellDetails(context, e, sp),
                  );
                },
              ),
      ),
    ]);
  }
}
