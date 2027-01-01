import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../games/game_system.dart';
import '../rules/spell_traits.dart';
import '../games/translations.dart' show originalText;
import 'theme.dart';
import 'widgets/cost_icons.dart';
import '../combat/movement_modes.dart' show moveModeIcons;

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

  /// Seções extras comuns aos sistemas (games/_shared/rules_extra.json).
  static List<Map<String, dynamic>>? _extra;

  /// O que cada perícia faz e um exemplo de uso (games/_shared/skill_guide.json).
  static Map<String, dynamic>? _skillGuide;

  @override
  void initState() {
    super.initState();
    if (_skillGuide == null) {
      rootBundle.loadString('games/_shared/skill_guide.json').then((text) {
        _skillGuide = Map<String, dynamic>.from(jsonDecode(text) as Map);
        if (mounted) setState(() {});
      }, onError: (_) {
        _skillGuide = const {};
      });
    }
    SpellTraits.load().then((_) {
      if (mounted) setState(() {});
    });
    if (_extra == null) {
      rootBundle.loadString('games/_shared/rules_extra.json').then((text) {
        _extra = [
          for (final x in ((jsonDecode(text) as Map)['sections'] as List).whereType<Map>()) Map<String, dynamic>.from(x),
        ];
        if (mounted) setState(() {});
      }, onError: (_) {
        _extra = const [];
      });
    }
  }

  static const _icons = <String, IconData>{
    'bolt': Icons.bolt,
    'handshake': Icons.handshake_outlined,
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
    'pest_control': Icons.pest_control_outlined,
    'call_split': Icons.call_split,
    'trending_up': Icons.trending_up,
    'workspace_premium': Icons.workspace_premium_outlined,
    'rocket_launch': Icons.rocket_launch_outlined,
  };

  /// Ações básicas dos dados (nome e descrição traduzidos, custo, ícone),
  /// pelo nome em inglês, para a seção de ações básicas.
  Map<String, Map<String, dynamic>> get _actionsByName => {
        for (final a in widget.system.listOf('basicActions'))
          (a['name'] is Map ? '${(a['name'] as Map)['en']}' : '${a['name']}').toLowerCase(): a,
      };

  /// Seção de ações básicas com o texto traduzido das ações e o ícone.
  Map<String, dynamic> _withActions(Map<String, dynamic> sec) {
    final by = _actionsByName;
    return {
      ...sec,
      'entries': [
        for (final e in (sec['entries'] as List).whereType<Map>())
          if (by['${e['name'] is Map ? (e['name'] as Map)['en'] : e['name']}'.toLowerCase()] case final a?)
            {
              ...e,
              'name': a['name'],
              'text': a['description'] is Map ? a['description'] : e['text'],
              'original': a['description'] is Map ? e['text'] : null,
              'cost': a['cost'] ?? e['cost'],
              if ('${a['icon'] ?? ''}'.startsWith('actions/')) 'icon': a['icon'],
              if (a['moveMode'] != null) 'anim': a['moveMode'],
              if (a['id'] == 'stride') 'anim': 'walk',
              if (a['id'] == 'leap') 'anim': 'leap',
            }
          else
            e,
      ],
    };
  }

  /// Seções do JSON (`rulesReference`) + seções montadas a partir das regras.
  List<Map<String, dynamic>> _sections(AppStrings s) {
    final sys = widget.system;
    final out = [for (final sec in sys.listOf('rulesReference')) sec['id'] == 'basic' ? _withActions(sec) : sec];
    // Ícones de ação e movimento logo no começo; o resto das seções extras
    // depois das do sistema.
    final extra = _extra ?? const [];
    out.insertAll(0, [for (final x in extra) if (x['id'] == 'actionicons' || x['id'] == 'movement') x]);
    out.addAll([for (final x in extra) if (x['id'] != 'actionicons' && x['id'] != 'movement') x]);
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
        for (final sk in sys.skills) _skillEntry(sk, abbr[sk['attribute']]),
      ]));
    }
    // Traços das magias (José, 31/12), com a descrição completa.
    final traits = SpellTraits.all(sys.id)..sort((a, b) => s.pick(a['name']).compareTo(s.pick(b['name'])));
    if (traits.isNotEmpty) {
      out.add(section('spelltraits', 'auto_fix_high', 'rules.spellTraits', [
        for (final t in traits) {'name': t['name'], 'text': t['text']},
      ]));
    }
    return out;
  }

  /// Perícia com o que ela faz e um exemplo (texto do sistema, se houver, vence).
  Map<String, dynamic> _skillEntry(Map sk, Object? tag) {
    final g = _skillGuide?['${sk['id']}'] as Map?;
    Map<String, String>? part(int i) => g == null ? null : {for (final l in const ['pt', 'en']) l: '${(g[l] as List)[i]}'};
    final own = sk['description'];
    return {
      'name': sk['name'],
      'text': (own != null && '$own'.isNotEmpty) ? own : (part(0) ?? ''),
      'example': ?part(1),
      'tag': tag,
    };
  }

  /// Ícone da regra: o da ação (movimento pelo modo) ou nada.
  Widget? _leading(Map e) {
    final anim = e['anim'];
    final icon = anim is String && e['icon'] == null
        ? switch (anim) {
            'leap' => 'actions/saltar',
            'fall' => 'actions/cair_voluntariamente',
            _ => moveModeIcons[anim] ?? moveModeIcons['walk']!,
          }
        : '${e['icon'] ?? ''}';
    if (icon.startsWith('actions/')) {
      return Container(
        width: 40,
        height: 40,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF14141C), border: Border.all(color: const Color(0xFFB08D3C))),
        child: Image.asset('assets/icons/$icon.png', errorBuilder: (_, _, _) => const Icon(Icons.bolt, size: 18)),
      );
    }
    if (e['bg3'] == true) return const Icon(Icons.star, size: 16, color: HubColors.ember);
    return null;
  }

  /// Caixa de exemplo prático.
  Widget _example(AppStrings s, Object? text) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: HubColors.gold.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: const Border(left: BorderSide(color: HubColors.gold, width: 3)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.lightbulb_outline, size: 16, color: HubColors.gold),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${s.t('rules.example')} ', style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
              TextSpan(text: s.pick(text)),
            ]), style: const TextStyle(height: 1.4, fontSize: 13)),
          ),
        ]),
      );

  /// Cabeçalho da seção aberta.
  Widget _header(AppStrings s, Map<String, dynamic> sec) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: LinearGradient(colors: [HubColors.gold.withValues(alpha: 0.22), Colors.transparent]),
        ),
        child: Row(children: [
          Icon(_icons[sec['icon']] ?? Icons.menu_book, color: HubColors.gold),
          const SizedBox(width: 10),
          Expanded(child: Text(s.pick(sec['name']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: HubColors.gold))),
          Text(s.t('rules.count', {'n': '${(sec['entries'] as List).length}'}), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        ]),
      );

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
      if (q.isEmpty) _header(s, current),
      for (final (sec, e) in entries)
        Card(
          margin: const EdgeInsets.only(bottom: 6),
          color: const Color(0xFF1C1A22),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0x33B08D3C))),
          clipBehavior: Clip.antiAlias,
          // Chave por seção e regra: abrir uma regra não abre a da mesma
          // posição em outra seção.
          key: ValueKey('rule-${sec['id']}-${originalText(e['name'])}'),
          child: ExpansionTile(
            dense: true,
            initiallyExpanded: entries.length <= 3,
            leading: _leading(e),
            title: Text(s.pick(e['name']), style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              [
                if (q.isNotEmpty) s.pick(sec['name']),
                if (e['cost'] != null && costKinds(e['cost']).isEmpty && '${e['cost']}'.isNotEmpty) '${e['cost']}',
                if (e['tag'] != null) s.pick(e['tag']),
              ].join(' · '),
              style: const TextStyle(fontSize: 11, color: HubColors.textMuted),
            ),
            trailing: costKinds(e['cost']).isEmpty ? null : CostIcons(e['cost'], size: 18, fallback: false),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(s.pick(e['text']), style: const TextStyle(height: 1.45)),
              ),
              if (e['example'] != null) _example(s, e['example']),
              if (e['original'] != null)
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    dense: true,
                    tilePadding: EdgeInsets.zero,
                    title: Text(s.t('rules.original'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                    children: [SelectableText(s.pick(e['original']), style: const TextStyle(fontSize: 12, color: HubColors.textMuted))],
                  ),
                ),
            ],
          ),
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
