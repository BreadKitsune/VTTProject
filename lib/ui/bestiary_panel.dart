import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../combat/ability_logic.dart' show logicOf, creatureTypeOf;
import '../core/image_store.dart';
import '../core/l10n.dart';
import '../core/platform.dart' show phoneLayout;
import '../games/creature_terms.dart';
import '../games/bestiary.dart';
import '../rules/creature_art.dart';
import '../rules/rules_engine.dart';
import 'creature_creator.dart';
import 'npc_abilities_ui.dart' show logicSummary;
import 'npc_wizard.dart';
import 'theme.dart';
import 'widgets/creature_trait_chips.dart';
import 'widgets/damage_icons.dart';
import 'widgets/floating_window.dart' show CompactPanel;
import 'widgets/hub_widgets.dart';
import 'widgets/pawn_drag.dart';
import 'widgets/trait_icons.dart';

/// Dados arrastados do compêndio para o mapa (o mestre solta e vira token).
class CreatureDrag {
  const CreatureDrag(this.creature);
  final Map<String, dynamic> creature;
}

/// Compêndio de monstros na barra lateral. O mestre vê tudo, ajusta para
/// fraca/forte (Paizo) e arrasta a criatura para o mapa. Os jogadores só veem
/// as criaturas presentes no mapa atual.
class BestiaryPanel extends StatefulWidget {
  const BestiaryPanel({
    super.key,
    required this.systemId,
    required this.isDm,
    required this.present,
    required this.onRoll,
    this.custom,
    this.onCustomChanged,
    this.engine,
    this.partyLevel = 1,
    this.onShowAppearance,
  });

  /// Motor do sistema (assistente de NPC); sem ele, o editor antigo.
  final RulesEngine? engine;

  /// Nível médio do grupo (criação rápida: "mais forte que o grupo"...).
  final int partyLevel;

  /// Mestre: mostra a imagem por extenso do NPC para os jogadores.
  final void Function(Map<String, dynamic> creature)? onShowAppearance;

  /// NPCs e criaturas customizadas desta campanha (`campaign['customCreatures']`).
  final List<Map<String, dynamic>>? custom;
  final VoidCallback? onCustomChanged;

  final String systemId;
  final bool isDm;

  /// Criaturas dos tokens visíveis no mapa atual.
  final List<Map<String, dynamic>> present;

  /// Rola uma expressão de dados (ataque/dano) no histórico.
  final void Function(String label, String expr) onRoll;

  @override
  State<BestiaryPanel> createState() => _BestiaryPanelState();
}

class _BestiaryPanelState extends State<BestiaryPanel> {
  Bestiary? _b;
  String _query = '';
  String? _adjust; // null, "weak" ou "elite"
  RangeValues? _levels;
  final _sizes = <String>{};
  final _rarities = <String>{};
  String? _trait, _source, _group;

  /// Custom: lista agrupada pelos grupos de NPCs.
  bool _byGroup = true;

  /// Aba do mestre: "existing" (compêndio) ou "custom" (NPCs e criaturas
  /// feitos na campanha, juntos: "Customizado").
  String _tab = 'existing';

  static const _sizeOrder = ['Tiny', 'Small', 'Medium', 'Large', 'Huge', 'Gargantuan'];

  @override
  void initState() {
    super.initState();
    Bestiary.load(widget.systemId).then((b) {
      if (!mounted) return;
      setState(() {
        _b = b;
        if (b.creatures.isNotEmpty) {
          final ls = b.creatures.map((c) => ((c['level'] as num?) ?? 0).toDouble());
          _levels = RangeValues(ls.reduce((a, b) => a < b ? a : b), ls.reduce((a, b) => a > b ? a : b));
        }
      });
    });
  }

  List<Map<String, dynamic>> get _pool {
    final b = _b!;
    if (_tab == 'existing') return b.creatures;
    return widget.custom ?? const [];
  }

  bool _matches(Map<String, dynamic> c) {
    final q = _query.toLowerCase();
    final traits = ((c['traits'] as List?) ?? const []).map((t) => '$t');
    if (q.isNotEmpty &&
        !Bestiary.nameOf(c).toLowerCase().contains(q) &&
        !traits.any((t) => t.toLowerCase().contains(q)) &&
        !'${c['group'] ?? ''}'.toLowerCase().contains(q)) {
      return false;
    }
    final lv = _levels;
    final l = ((c['level'] as num?) ?? 0).toDouble();
    if (_tab == 'existing' && lv != null && (l < lv.start || l > lv.end)) return false;
    if (_sizes.isNotEmpty && !_sizes.contains('${c['size']}')) return false;
    if (_rarities.isNotEmpty && !_rarities.contains('${c['rarity'] ?? 'common'}')) return false;
    if (_trait != null && !traits.contains(_trait)) return false;
    if (_source != null && c['source'] != _source) return false;
    if (_group != null && '${c['group'] ?? ''}' != _group) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final b = _b;
    if (b == null) return const Center(child: CircularProgressIndicator());

    // Jogadores: só os nomes de quem está no mapa (sem ficha: nada de
    // metagaming com os números das criaturas).
    if (!widget.isDm) {
      return ListView(padding: const EdgeInsets.all(12), children: [
        Text(s.t('bestiary.playersHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        const SizedBox(height: 8),
        if (widget.present.isEmpty) Text(s.t('bestiary.nonePresent'), style: const TextStyle(color: HubColors.textMuted)),
        for (final c in widget.present)
          Card(
            margin: const EdgeInsets.only(bottom: 4),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.pets, color: HubColors.gold),
              title: Text(Bestiary.nameOf(c), overflow: TextOverflow.ellipsis),
            ),
          ),
      ]);
    }

    final compact = CompactPanel.of(context);
    Widget? label(String key) => compact ? null : Text(s.t(key));
    final tabs = SegmentedButton<String>(
      showSelectedIcon: !compact,
      segments: [
        ButtonSegment(value: 'existing', label: label('bestiary.tab.existing'), tooltip: s.t('bestiary.tab.existing'), icon: const Icon(Icons.menu_book, size: 16)),
        ButtonSegment(value: 'custom', label: label('bestiary.tab.custom'), tooltip: s.t('bestiary.tab.custom'), icon: const Icon(Icons.build, size: 16)),
      ],
      selected: {_tab},
      onSelectionChanged: (v) => setState(() {
        _tab = v.first;
        _group = null;
      }),
    );
    final pool = _pool;
    final list = pool.where(_matches).toList();
    // Reduzida: só as abas e a lista (ícone e nome), sem filtros.
    if (compact) {
      return Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 8, 8, 4), child: tabs),
        Expanded(child: _tab == 'existing' ? _compendiumList(context, list) : _customList(context, b, list)),
      ]);
    }
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 640;
      final filters = _filters(context, b, pool);
      final results = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_tab != 'existing') _createButton(context, b),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: Text(s.t('bestiary.dragHint', {'n': '${list.length}'}), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ),
        Expanded(child: _tab == 'existing' ? _compendiumList(context, list) : _customList(context, b, list)),
      ]);
      return Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: tabs),
        Expanded(
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 250, child: SingleChildScrollView(padding: const EdgeInsets.all(8), child: filters)),
                  const VerticalDivider(width: 1),
                  Expanded(child: results),
                ])
              : Column(children: [
                  ExpansionTile(
                    dense: true,
                    title: Text(s.t('bestiary.filters'), style: const TextStyle(fontSize: 13)),
                    children: [ConstrainedBox(constraints: const BoxConstraints(maxHeight: 280), child: SingleChildScrollView(child: filters))],
                  ),
                  Expanded(child: results),
                ]),
        ),
      ]);
    });
  }

  /// Filtros (José, 24/12): nome/traço/grupo, nível, tamanho, raridade,
  /// traço, livro, grupo e o ajuste fraca/forte.
  Widget _filters(BuildContext context, Bestiary b, List<Map<String, dynamic>> pool) {
    final s = context.strings;
    final all = b.creatures.map((c) => ((c['level'] as num?) ?? 0).toDouble());
    final minL = all.isEmpty ? 0.0 : all.reduce((a, b) => a < b ? a : b);
    final maxL = all.isEmpty ? 1.0 : all.reduce((a, b) => a > b ? a : b);
    final lv = _levels;
    final traits = ({for (final c in pool) ...((c['traits'] as List?) ?? const []).map((t) => '$t')}.toList()..sort());
    final sources = ({for (final c in pool) if ('${c['source'] ?? ''}'.isNotEmpty) '${c['source']}'}.toList()..sort());
    final groups = npcGroups(pool);
    final sizes = _sizeOrder.where((z) => pool.any((c) => c['size'] == z)).toList();
    Widget label(String k) => Padding(padding: const EdgeInsets.only(top: 8, bottom: 2), child: Text(s.t(k), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        key: const ValueKey('bestiary-search'),
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('bestiary.search'), isDense: true),
        onChanged: (v) => setState(() => _query = v),
      ),
      if (_tab == 'existing' && lv != null && maxL > minL) ...[
        label('bestiary.level'),
        RangeSlider(
          values: lv,
          min: minL,
          max: maxL,
          divisions: (maxL - minL).round().clamp(1, 60),
          labels: RangeLabels('${lv.start.round()}', '${lv.end.round()}'),
          onChanged: (v) => setState(() => _levels = v),
        ),
        Text('${lv.start.round()} – ${lv.end.round()}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
      ],
      if (sizes.length > 1) ...[
        label('bestiary.size'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final z in sizes)
            FilterChip(
              label: Text(s.t('bestiary.sz.$z'), style: const TextStyle(fontSize: 11)),
              selected: _sizes.contains(z),
              onSelected: (v) => setState(() => v ? _sizes.add(z) : _sizes.remove(z)),
            ),
        ]),
      ],
      label('bestiary.rarity'),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final r in const ['common', 'uncommon', 'rare', 'unique'])
          FilterChip(
            label: Text(s.t('bestiary.rar.$r'), style: const TextStyle(fontSize: 11)),
            selected: _rarities.contains(r),
            onSelected: (v) => setState(() => v ? _rarities.add(r) : _rarities.remove(r)),
          ),
      ]),
      if (traits.isNotEmpty)
        DropdownButtonFormField<String?>(
          key: ValueKey('bt-$_tab'),
          initialValue: traits.contains(_trait) ? _trait : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t('itemc.trait'), isDense: true),
          items: [DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))), for (final t in traits) DropdownMenuItem(value: t, child: Text(t))],
          onChanged: (v) => setState(() => _trait = v),
        ),
      if (sources.length > 1)
        DropdownButtonFormField<String?>(
          key: ValueKey('bs-$_tab'),
          initialValue: sources.contains(_source) ? _source : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t('bestiary.source'), isDense: true),
          items: [DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))), for (final t in sources) DropdownMenuItem(value: t, child: Text(t))],
          onChanged: (v) => setState(() => _source = v),
        ),
      if (_tab != 'existing' && groups.isNotEmpty) ...[
        DropdownButtonFormField<String?>(
          key: ValueKey('bg-$_tab'),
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
      ],
      if (_tab == 'existing') ...[
        label('bestiary.adjust'),
        SegmentedButton<String?>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 'weak', label: Text(s.t('bestiary.weak'), style: const TextStyle(fontSize: 11))),
            ButtonSegment(value: null, label: Text(s.t('bestiary.normal'), style: const TextStyle(fontSize: 11))),
            ButtonSegment(value: 'elite', label: Text(s.t('bestiary.elite'), style: const TextStyle(fontSize: 11))),
          ],
          selected: {_adjust},
          onSelectionChanged: (v) => setState(() => _adjust = v.first),
        ),
      ],
      TextButton.icon(
        icon: const Icon(Icons.filter_alt_off, size: 16),
        label: Text(s.t('bestiary.clear')),
        onPressed: () => setState(() {
          _sizes.clear();
          _rarities.clear();
          _trait = _source = _group = null;
          if (b.creatures.isNotEmpty) _levels = RangeValues(minL, maxL);
        }),
      ),
    ]);
  }

  Widget _compendiumList(BuildContext context, List<Map<String, dynamic>> list) => ListView.builder(
        padding: const EdgeInsets.all(8),
        itemCount: list.length,
        itemBuilder: (context, i) => _tile(context, adjustCreature(list[i], _adjust), draggable: true),
      );

  Widget _createButton(BuildContext context, Bestiary b) {
    final s = context.strings;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(s.t('bestiary.customHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        const SizedBox(height: 6),
        FilledButton.tonalIcon(
          key: const ValueKey('bestiary-new'),
          onPressed: widget.custom == null
              ? null
              : () async {
                  final c = await _create(context, b, true);
                  if (c == null) return;
                  widget.custom!.add(c);
                  widget.onCustomChanged?.call();
                  setState(() {});
                },
          icon: const Icon(Icons.add),
          label: Text(s.t('bestiary.newCustom')),
        ),
      ]),
    );
  }

  /// NPCs ou criaturas customizadas da campanha (por grupo), com editar e apagar.
  Widget _customList(BuildContext context, Bestiary b, List<Map<String, dynamic>> list) {
    final s = context.strings;
    Widget row(Map<String, dynamic> c) => Row(children: [
          _portraitButton(context, c),
          Tooltip(
            message: s.t('ctype.${creatureTypeOf(c) ?? (c['npc'] == true ? 'humanoid' : 'beast')}'),
            child: creatureTypeIconAsset(creatureTypeOf(c) ?? (c['npc'] == true ? 'humanoid' : 'beast')) != null
                ? TraitIcon(creatureTypeOf(c) ?? (c['npc'] == true ? 'humanoid' : 'beast'), size: 18, tooltip: '')
                : Icon((creatureTypeOf(c) ?? (c['npc'] == true ? 'humanoid' : '')) == 'humanoid' ? Icons.person : Icons.pets,
                    size: 14, color: HubColors.textMuted),
          ),
          Expanded(child: _tile(context, c, draggable: true)),
          IconButton(
            tooltip: s.t('item.edit'),
            icon: const Icon(Icons.edit, size: 18),
            onPressed: () async {
              final edited = await _create(context, b, c['npc'] == true, c);
              if (edited == null) return;
              final i = widget.custom!.indexOf(c);
              if (i >= 0) widget.custom![i] = edited;
              widget.onCustomChanged?.call();
              setState(() {});
            },
          ),
          IconButton(
            tooltip: s.t('saves.delete'),
            icon: const Icon(Icons.delete_outline, size: 18, color: HubColors.ember),
            onPressed: () {
              widget.custom!.remove(c);
              widget.onCustomChanged?.call();
              setState(() {});
            },
          ),
        ]);
    if (!_byGroup) return ListView(padding: const EdgeInsets.all(8), children: [for (final c in list) row(c)]);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final c in list) {
      groups.putIfAbsent('${c['group'] ?? ''}'.trim(), () => []).add(c);
    }
    final keys = groups.keys.toList()..sort((a, b) => a.isEmpty ? 1 : (b.isEmpty ? -1 : a.compareTo(b)));
    return ListView(padding: const EdgeInsets.all(8), children: [
      for (final g in keys)
        ExpansionTile(
          key: PageStorageKey('grp-$_tab-$g'),
          initiallyExpanded: true,
          dense: true,
          leading: Icon(g.isEmpty ? Icons.person_outline : Icons.groups_2, color: HubColors.gold),
          title: Text(g.isEmpty ? s.t('bestiary.noGroup') : g, style: const TextStyle(fontWeight: FontWeight.w700)),
          trailing: Text('${groups[g]!.length}'),
          children: [for (final c in groups[g]!) row(c)],
        ),
    ]);
  }

  Future<Map<String, dynamic>?> _create(BuildContext context, Bestiary b, bool npc, [Map<String, dynamic>? initial]) {
    final e = widget.engine;
    return e == null
        ? showCreatureEditor(context, bestiary: b, npc: npc, initial: initial)
        : showNpcWizard(context, bestiary: b, engine: e, npc: npc, partyLevel: widget.partyLevel, initial: initial, custom: widget.custom ?? const []);
  }

  /// Imagem por extenso: tocar escolhe/troca, vê ou mostra aos jogadores
  /// ("Aparência de X").
  Widget _portraitButton(BuildContext context, Map<String, dynamic> c) {
    final s = context.strings;
    final path = c['portrait'] as String?;
    final has = path != null && File(path).existsSync();
    Future<void> choose() async {
      final dest = await ImageStore.pickAndImport('characters');
      if (dest == null) return;
      c['portrait'] = dest;
      widget.onCustomChanged?.call();
      if (mounted) setState(() {});
    }

    return PopupMenuButton<String>(
      key: ValueKey('npc-portrait-${c['id']}'),
      tooltip: s.t('nw.portrait'),
      onSelected: (v) async {
        switch (v) {
          case 'choose':
            await choose();
          case 'view':
            if (context.mounted) showAppearanceDialog(context, Bestiary.nameOf(c), path!);
          case 'show':
            widget.onShowAppearance?.call(c);
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('nw.shown', {'name': Bestiary.nameOf(c)}))));
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'choose', child: Text(s.t(has ? 'nw.replaceImage' : 'nw.chooseImage'))),
        if (has) PopupMenuItem(value: 'view', child: Text(s.t('nw.viewImage'))),
        if (has && widget.onShowAppearance != null) PopupMenuItem(value: 'show', child: Text(s.t('nw.showPlayers'))),
      ],
      child: Container(
        width: 34,
        height: 46,
        margin: const EdgeInsets.only(right: 4, bottom: 4),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: HubColors.gold.withValues(alpha: 0.5)),
          image: has ? DecorationImage(image: FileImage(File(path)), fit: BoxFit.cover) : null,
        ),
        child: has ? null : const Icon(Icons.add_photo_alternate_outlined, size: 18, color: HubColors.textMuted),
      ),
    );
  }

  Widget _tile(BuildContext context, Map<String, dynamic> c, {required bool draggable}) {
    final s = context.strings;
    final adj = c['adjust'] as String?;
    final compact = CompactPanel.of(context);
    // Imagem do token do bestiário atrás do nível.
    final art = switch (creatureArtFor(widget.systemId, c)) { final a? => AssetImage(a), _ => null };
    const levelShadow = [Shadow(blurRadius: 3)];
    final tile = Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: compact
          ? ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              leading: CircleAvatar(
                radius: 14,
                backgroundColor: adj == 'elite' ? HubColors.ember : (adj == 'weak' ? const Color(0xFF4A6FA5) : const Color(0xFF8B1E1E)),
                backgroundImage: art,
                child: Text(Bestiary.levelLabel(c),
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white, shadows: levelShadow)),
              ),
              title: Text('${adj == null ? '' : '${s.t('bestiary.$adj')} '}${Bestiary.nameOf(c)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              trailing: draggable && phoneLayout
                  ? PawnDragHandle<CreatureDrag>(key: ValueKey('creature-pawn-${c['id']}'), data: CreatureDrag(c), feedback: _feedback(c), tooltip: s.t('sheet.toGrid'))
                  : null,
              onTap: () => showCreatureSheet(context, c, onRoll: widget.onRoll),
            )
          : ListTile(
        dense: true,
        leading: CircleAvatar(
          backgroundColor: adj == 'elite'
              ? HubColors.ember
              : (adj == 'weak' ? const Color(0xFF4A6FA5) : const Color(0xFF8B1E1E)),
          backgroundImage: art,
          child: Text(Bestiary.levelLabel(c),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white, shadows: levelShadow)),
        ),
        // Ícone do tipo de criatura antes do nome (José, 31/12).
        title: Row(children: [
          if (creatureTypeIconAsset(creatureTypeOf(c)) != null) ...[
            TraitIcon(creatureTypeOf(c), size: 18, tooltip: s.t('ctype.${creatureTypeOf(c)}')),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              '${adj == null ? '' : '${s.t('bestiary.$adj')} '}${Bestiary.nameOf(c)}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ]),
        subtitle: Text(
          [
            '${s.t('bestiary.hpShort')} ${c['hpNow'] ?? c['hp']} · ${s.t('bestiary.acShort')} ${c['ac']} · ${s.t('bestiary.perceptionShort')} ${_signed((c['perception'] as num?) ?? 0)}'
                ' · ${s.t('bestiary.savesShort')} ${[for (final k in const ['fortitude', 'reflex', 'will']) _signed(((c['saves'] as Map?)?[k] as num?) ?? 0)].join('/')}',
            [
              if ('${c['size'] ?? ''}'.isNotEmpty) s.t('bestiary.sz.${c['size']}'),
              ...((c['traits'] as List?) ?? const []).take(3).map((t) => '$t'),
              if ('${c['group'] ?? ''}'.isNotEmpty) '👥 ${c['group']}',
              if ('${c['source'] ?? ''}'.isNotEmpty) '${c['source']}',
            ].join(' · '),
          ].join('\n'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11),
        ),
        // Celular: peão para arrastar (o cartão inteiro brigava com a rolagem).
        trailing: !draggable
            ? null
            : phoneLayout
                ? PawnDragHandle<CreatureDrag>(key: ValueKey('creature-pawn-${c['id']}'), data: CreatureDrag(c), feedback: _feedback(c), tooltip: s.t('sheet.toGrid'))
                : const Icon(Icons.drag_indicator, color: HubColors.textMuted),
        onTap: () => showCreatureSheet(context, c, onRoll: widget.onRoll),
      ),
    );
    if (!draggable || phoneLayout) return tile;
    return Draggable<CreatureDrag>(
      data: CreatureDrag(c),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _feedback(c),
      childWhenDragging: Opacity(opacity: 0.4, child: tile),
      child: tile,
    );
  }

  Widget _feedback(Map<String, dynamic> c) => Material(
        color: Colors.transparent,
        child: Transform.translate(
          offset: const Offset(-22, -22),
          child: CircleAvatar(
            radius: 22,
            backgroundColor: const Color(0xFF8B1E1E),
            child: Text(_initials(Bestiary.nameOf(c)), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ),
        ),
      );
}

String _initials(String name) =>
    name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase();

String _signed(num n) => n >= 0 ? '+$n' : '$n';

/// Ficha completa da criatura: defesas, atributos, perícias, ataques (com
/// rolagem) e habilidades.
Future<void> showCreatureSheet(BuildContext context, Map<String, dynamic> c,
    {required void Function(String label, String expr) onRoll}) {
  final s = context.strings;
  final name = Bestiary.nameOf(c);
  final adj = c['adjust'] as String?;
  // Ficha traduzida pela tabela de termos (José, 28/12).
  final pt = s.language == AppLanguage.pt;
  Map<String, dynamic> m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
  String join(Map<String, dynamic> map) => map.entries
      .map((e) => e.value == true ? CreatureTerms.damage(e.key, pt: pt) : '${CreatureTerms.damage(e.key, pt: pt)} ${e.value}')
      .join(', ');

  Widget kv(String k, String v) => v.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$k  ', style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
            TextSpan(text: v),
          ])),
        );

  // Sentidos e deslocamentos: os conhecidos abrem a descrição com um toque.
  Widget traits(String k, String text, String kind) => text.trim().isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: Text(k, style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
            ),
            Expanded(child: CreatureTraitChips(text: text, kind: kind)),
          ]),
        );

  final saves = m(c['saves']);
  final attrs = m(c['attrs']);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        Expanded(child: Text('${adj == null ? '' : '${s.t('bestiary.$adj')} '}$name')),
        Text(s.t('bestiary.creatureN', {'n': '${c['level']}'}),
            style: const TextStyle(fontSize: 14, color: HubColors.textMuted)),
      ]),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final (i, t) in [c['size'], ...((c['traits'] as List?) ?? const [])].indexed)
                if (t != null && '$t'.isNotEmpty)
                  Chip(
                      avatar: i > 0 && traitIconAsset('$t') != null ? TraitIcon('$t', size: 18) : null,
                      label: Text(i == 0 ? CreatureTerms.size('$t', pt: pt) : CreatureTerms.trait('$t', pt: pt), style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact),
            ]),
            const SizedBox(height: 8),
            kv(s.t('bestiary.perception'), _signed((c['perception'] as num?) ?? 0)),
            traits(s.t('bestiary.senses'), '${c['senses'] ?? ''}', 'sense'),
            kv(s.t('bestiary.languages'), CreatureTerms.languages('${c['languages'] ?? ''}', pt: pt)),
            kv(s.t('bestiary.skills'),
                m(c['skills']).entries.map((e) => '${CreatureTerms.skill(e.key, pt: pt)} ${_signed(e.value as num)}').join(', ')),
            Wrap(spacing: 12, children: [
              for (final e in attrs.entries)
                Text('${e.key.toUpperCase()} ${_signed(e.value as num)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
            const Divider(),
            Wrap(spacing: 16, children: [
              Text('${s.t('bestiary.acShort')} ${c['ac']}', style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${s.t('bestiary.hpShort')} ${c['hpNow'] != null ? '${c['hpNow']}/' : ''}${c['hp']}${c['hitDice'] != null ? ' (${c['hitDice']})' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              for (final e in saves.entries) Text('${s.t('bestiary.save.${e.key}')} ${_signed(e.value as num)}'),
            ]),
            const SizedBox(height: 6),
            kv(s.t('bestiary.immunities'), ((c['immunities'] as List?) ?? const []).map((x) => CreatureTerms.immunity('$x', pt: pt)).join(', ')),
            kv(s.t('bestiary.resistances'), join(m(c['resistances']))),
            kv(s.t('bestiary.weaknesses'), join(m(c['weaknesses']))),
            traits(s.t('bestiary.speed'), '${c['speed'] ?? ''}', 'move'),
            const Divider(),
            for (final st in creatureStrikes(c, unarmedName: s.t('bar.unarmed')))
              Row(children: [
                Icon(st['kind'] == 'ranged' ? Icons.my_location : Icons.gavel, size: 16, color: HubColors.gold),
                const SizedBox(width: 6),
                Expanded(
                  child: DamageText(
                      '${CreatureTerms.strike('${st['name']}', pt: pt)} ${_signed((st['bonus'] as num?) ?? 0)}${'${st['traits'] ?? ''}'.isEmpty ? '' : ' (${st['traits']})'} · ${CreatureTerms.damageText('${st['damage']}', pt: pt)}',
                      style: const TextStyle(fontSize: 13)),
                ),
                IconButton(
                  tooltip: s.t('bestiary.rollAttack'),
                  icon: const Icon(Icons.casino, size: 18, color: HubColors.gold),
                  onPressed: () => onRoll('$name · ${st['name']}', '1d20${_signed((st['bonus'] as num?) ?? 0)}'),
                ),
                IconButton(
                  tooltip: s.t('bestiary.rollDamage'),
                  icon: const Icon(Icons.local_fire_department, size: 18, color: HubColors.ember),
                  onPressed: () {
                    final dm = RegExp(r'\d+d\d+(?:\s*[+-]\s*\d+)?').firstMatch('${st['damage']}');
                    if (dm != null) onRoll('$name · ${st['name']} (${s.t('bestiary.damage')})', dm[0]!.replaceAll(' ', ''));
                  },
                ),
              ]),
            if (((c['abilities'] as List?) ?? const []).isNotEmpty) ...[
              SectionTitle(s.t('bestiary.abilities')),
              // Habilidades especiais e de roleplay (🎭, sem mecânica) na mesma seção.
              for (final a in ((c['abilities'] as List?) ?? const []).whereType<Map>())
                kv('${a['rp'] == true ? '🎭 ' : ''}${CreatureTerms.ability('${a['name']}', pt: pt)}', [
                  if (logicOf(a, (c['level'] as num?) ?? 1) case final Map l) logicSummary(s, l),
                  creatureAbilityText(a, s),
                ].where((t) => t.isNotEmpty).join('\n').replaceFirst(RegExp(r'^$'), '—')),
            ],
            if (c['spellcasting'] is Map) ...[
              SectionTitle(s.t('npcSpell.title')),
              Text(s.t('npcSpell.summary', {
                'n': '${((c['spellcasting'] as Map)['spells'] as List?)?.length ?? 0}',
                'dc': '${(c['spellcasting'] as Map)['dc']}',
                'atk': '${(c['spellcasting'] as Map)['attack']}',
              })),
              Text([for (final sp in (((c['spellcasting'] as Map)['spells'] as List?) ?? const []).whereType<Map>()) '${sp['id']} (${sp['rank']})'].join(', '),
                  style: const TextStyle(fontSize: 12)),
            ],
            // Roleplay do NPC (só o mestre vê a ficha).
            if (c['roleplay'] is Map) ...[
              SectionTitle(s.t('nw.roleplay')),
              for (final k in const ['history', 'appearance', 'function'])
                if ('${(c['roleplay'] as Map)[k] ?? ''}'.trim().isNotEmpty) kv(s.t('nw.rp.$k'), '${(c['roleplay'] as Map)[k]}'.trim()),
            ],
            if (((c['gear'] as List?) ?? const []).isNotEmpty) ...[
              SectionTitle(s.t('nw.step.items')),
              Text([
                for (final i in ((c['gear'] as List?) ?? const []).whereType<Map>()) '${i['name']}${((i['qty'] as num?) ?? 1) > 1 ? ' ×${i['qty']}' : ''}',
              ].join(', ')),
            ],
            const SizedBox(height: 6),
            Text('${c['source'] ?? ''}', style: const TextStyle(fontSize: 10, color: HubColors.textMuted)),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}

/// Imagem por extenso de um NPC, com a legenda "Aparência de X".
Future<void> showAppearanceDialog(BuildContext context, String name, String path) => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        key: const ValueKey('appearance-dialog'),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text(ctx.strings.t('nw.appearanceOf', {'name': name}),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: HubColors.gold)),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75, maxWidth: 720),
              child: Image.file(File(path), fit: BoxFit.contain, errorBuilder: (_, _, _) => const Icon(Icons.broken_image, size: 64)),
            ),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.strings.t('common.close'))),
        ]),
      ),
    );

/// Texto de uma habilidade de criatura: o da ficha, ou o resumo em português
/// do glossário (`creatureAbilityGlossary` no JSON do sistema).
String creatureAbilityText(Map a, AppStrings s, {Map<String, dynamic>? glossary}) {
  final own = '${a['text'] ?? ''}';
  if (own.isNotEmpty) return own;
  final g = glossary ?? creatureGlossary;
  final hit = g['${a['name']}'.toLowerCase()];
  return hit == null ? '' : s.pick(hit);
}

/// Glossário carregado com o sistema (preenchido pela tela da campanha).
Map<String, dynamic> creatureGlossary = const {};
