import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../games/game_system.dart';
import 'theme.dart';

/// Referência de regras organizada por grandes seções (estilo Archive of
/// Nethys): ações, movimento, combate, condições, perícias... com busca.
class RulesPanel extends StatefulWidget {
  const RulesPanel({super.key, required this.system});
  final GameSystem system;

  @override
  State<RulesPanel> createState() => _RulesPanelState();
}

class _RulesPanelState extends State<RulesPanel> {
  String _section = '';
  String _query = '';

  static const _icons = <String, IconData>{
    'bolt': Icons.bolt,
    'directions_run': Icons.directions_run,
    'sports_kabaddi': Icons.sports_kabaddi,
    'bedtime': Icons.bedtime_outlined,
    'auto_fix_high': Icons.auto_fix_high,
    'visibility': Icons.visibility_outlined,
    'military_tech': Icons.military_tech,
    'psychology': Icons.psychology_outlined,
    'explore': Icons.explore_outlined,
    'hourglass_bottom': Icons.hourglass_bottom,
    'warning': Icons.warning_amber,
    'person': Icons.person_outline,
    'list': Icons.list_alt,
  };

  /// Seções do JSON (`rulesReference`) + seções montadas a partir das regras.
  List<Map<String, dynamic>> _sections(AppStrings s) {
    final sys = widget.system;
    final out = sys.listOf('rulesReference');
    Map<String, dynamic> section(String id, String icon, String key, List<Map<String, dynamic>> entries) =>
        {'id': id, 'icon': icon, 'name': s.t(key), 'entries': entries};
    if (sys.conditions.isNotEmpty) {
      out.add(section('conditions', 'warning', 'campaign.conditions', [
        for (final c in sys.conditions) {'name': c['name'], 'text': c['description'], 'bg3': c['source'] == 'bg3'},
      ]));
    }
    if (sys.attributes.isNotEmpty) {
      out.add(section('attributes', 'person', 'campaign.attributes', [
        for (final a in sys.attributes) {'name': a['name'], 'text': a['description']},
      ]));
    }
    // Ancestralidades dos catálogos com a página de apresentação (SF2e):
    // texto completo e talentos padronizados, no idioma escolhido.
    final ancestries = [for (final a in sys.listOf('ancestries')) if (a['journal'] != null) a];
    if (ancestries.isNotEmpty) {
      out.add(section('ancestries', 'person', 'rules.ancestries', [
        for (final a in ancestries) {'name': a['name'], 'text': a['journal'], 'tag': a['rarity'] == 'common' ? null : a['rarity']},
      ]));
    }
    if (sys.skills.isNotEmpty) {
      final abbr = {for (final a in sys.attributes) a['id']: a['abbr']};
      out.add(section('skills', 'list', 'campaign.skills', [
        for (final sk in sys.skills)
          {'name': sk['name'], 'text': sk['description'] ?? '', 'tag': abbr[sk['attribute']]},
      ]));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final sections = _sections(s);
    if (sections.isEmpty) return Center(child: Text(s.t('rules.empty')));
    final current = sections.where((x) => x['id'] == _section).firstOrNull ?? sections.first;
    final q = _query.toLowerCase();

    // Na busca, procura em todas as seções.
    final List<(Map<String, dynamic>, Map)> entries = q.isEmpty
        ? [for (final e in (current['entries'] as List).whereType<Map>()) (current, e)]
        : [
            for (final sec in sections)
              for (final e in (sec['entries'] as List).whereType<Map>())
                if (s.pick(e['name']).toLowerCase().contains(q) || s.pick(e['text']).toLowerCase().contains(q))
                  (sec, e),
          ];

    final list = ListView(padding: const EdgeInsets.all(8), children: [
      for (final (sec, e) in entries)
        ExpansionTile(
          dense: true,
          initiallyExpanded: entries.length <= 3,
          leading: e['bg3'] == true ? const Icon(Icons.star, size: 16, color: HubColors.ember) : null,
          title: Text(s.pick(e['name']), style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
            [
              if (q.isNotEmpty) s.pick(sec['name']),
              if ((e['cost'] as String?)?.isNotEmpty ?? false) '${e['cost']}',
              if (e['tag'] != null) s.pick(e['tag']),
            ].join(' · '),
            style: const TextStyle(fontSize: 11, color: HubColors.textMuted),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: SelectableText(s.pick(e['text']), style: const TextStyle(height: 1.45)),
            ),
          ],
        ),
      if (entries.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(s.t('rules.noResults'))),
    ]);

    final search = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: TextField(
        decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: s.t('rules.search')),
        onChanged: (v) => setState(() => _query = v),
      ),
    );

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth > 620;
      final nav = [
        for (final sec in sections)
          (
            sec,
            ListTile(
              dense: true,
              selected: sec['id'] == current['id'] && q.isEmpty,
              selectedColor: HubColors.gold,
              leading: Icon(_icons[sec['icon']] ?? Icons.menu_book, size: 18),
              title: Text(s.pick(sec['name'])),
              trailing: Text('${(sec['entries'] as List).length}', style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
              onTap: () => setState(() {
                _section = sec['id'] as String;
                _query = '';
              }),
            ),
          ),
      ];
      if (wide) {
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: 230, child: ListView(children: [for (final n in nav) n.$2])),
          const VerticalDivider(width: 1),
          Expanded(child: Column(children: [search, Expanded(child: list)])),
        ]);
      }
      return Column(children: [
        search,
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            for (final (sec, _) in nav)
              Padding(
                padding: const EdgeInsets.only(right: 6, top: 6),
                child: ChoiceChip(
                  label: Text(s.pick(sec['name'])),
                  selected: sec['id'] == current['id'] && q.isEmpty,
                  onSelected: (_) => setState(() {
                    _section = sec['id'] as String;
                    _query = '';
                  }),
                ),
              ),
          ]),
        ),
        Expanded(child: list),
      ]);
    });
  }
}
