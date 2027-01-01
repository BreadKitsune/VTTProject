import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/proficiencies.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import 'sheet_icons.dart';
import 'sheet_style.dart';

/// Proficiências que a classe entrega: armaduras e armas.
class ClassProficiencies extends StatelessWidget {
  const ClassProficiencies({super.key, required this.engine, required this.cls});
  final RulesEngine engine;
  final Map<String, dynamic>? cls;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final armor = (cls?['armorProficiencies'] as List?)?.map((x) => '$x').toList();
    final weapons = (cls?['weaponProficiencies'] as List?)?.map((x) => '$x').toList();
    if (armor == null && weapons == null) return const SizedBox.shrink();
    String armorName(String id) {
      const known = {'unarmored', 'light', 'medium', 'heavy', 'shield'};
      return known.contains(id) ? s.t('prof.a.$id') : id;
    }

    String weaponName(String id) {
      const known = {'unarmed', 'simple', 'martial', 'advanced'};
      if (known.contains(id)) return s.t('prof.w.$id');
      final base = engine.weaponBase(id);
      return base == null ? id : s.pick(base['name']);
    }

    Widget line(IconData icon, String label, List<String>? ids, String Function(String) name) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 16, color: context.palette.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: ids == null || ids.isEmpty ? s.t('prof.none') : ids.map(name).join(', ')),
              ])),
            ),
          ]),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.t('prof.title'), style: TextStyle(fontWeight: FontWeight.w700, color: context.palette.accent)),
        line(Icons.shield_outlined, s.t('prof.armor'), armor, armorName),
        line(Icons.gavel, s.t('prof.weapons'), weapons, weaponName),
      ]),
    );
  }
}

/// Selo com a CA atual do personagem.
class AcBadge extends StatelessWidget {
  const AcBadge({super.key, required this.engine, required this.character, this.size = 1});
  final RulesEngine engine;
  final Character character;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final ac = engine.currentAc(character);
    // Pathfinder e Starfinder: escudo com fita / camiseta das fichas.
    if (SheetStyle.of(context).acIcon != SheetAcIcon.shield) {
      return Tooltip(message: s.t('ac.current', {'n': '$ac'}), child: SheetAcBadge(ac: ac, label: s.t('ac.short'), scale: size));
    }
    return Tooltip(
      message: s.t('ac.current', {'n': '$ac'}),
      child: SizedBox(
        width: 46 * size,
        height: 50 * size,
        child: Stack(alignment: Alignment.center, children: [
          Icon(Icons.shield, size: 50 * size, color: context.palette.accentDeep),
          Padding(
            padding: EdgeInsets.only(bottom: 4 * size),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(s.t('ac.short'),
                  style: TextStyle(fontSize: 9 * size, color: Colors.black, fontWeight: FontWeight.w700, height: 1)),
              Text('$ac',
                  style: TextStyle(
                      fontFamily: headingFont, fontSize: 18 * size, color: Colors.black, fontWeight: FontWeight.w800, height: 1)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Linha "CA atual: N" com o selo (equipamento).
class AcLine extends StatelessWidget {
  const AcLine({super.key, required this.engine, required this.character});
  final RulesEngine engine;
  final Character character;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          AcBadge(engine: engine, character: character, size: 0.8),
          const SizedBox(width: 8),
          Text(context.strings.t('ac.current', {'n': '${engine.currentAc(character)}'}),
              style: TextStyle(fontWeight: FontWeight.w700, color: context.palette.accent)),
        ]),
      );
}

/// Tabelas da classe vindas do catálogo (progressão, espaços de magia...).
/// Fechadas por padrão: o conteúdo só é montado ao abrir.
class ClassTables extends StatelessWidget {
  const ClassTables({super.key, required this.cls});
  final Map<String, dynamic>? cls;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final tables = ((cls?['featureTables'] as List?) ?? const []).whereType<Map>().where((t) => ((t['rows'] as List?)?.length ?? 0) > 1).toList();
    if (tables.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < tables.length; i++)
        ExpansionTile(
          dense: true,
          tilePadding: EdgeInsets.zero,
          title: Text('${s.t('class.tables')} ${tables.length > 1 ? '${i + 1}' : ''}'.trim(), style: TextStyle(fontSize: 13, color: context.palette.accent)),
          children: [_table(context, s, (tables[i]['rows'] as List).whereType<List>().toList())],
        ),
    ]);
  }

  /// Tabela legível no PC e no celular (José, 31/12): linhas de uma célula
  /// só no começo viram título ("Spell Rank") e no fim viram notas ("* ..."),
  /// fora da grade, com o texto quebrando na largura da tela. Colunas de
  /// texto longo (ex.: Habilidades de classe) quebram linha na largura que
  /// sobra; tabelas só de números que não cabem rolam para o lado, com a
  /// barra de rolagem visível.
  Widget _table(BuildContext context, AppStrings s, List<List> rows) {
    bool single(List r) => r.where((v) => s.pick(v).trim().isNotEmpty).length <= 1;
    var start = 0, end = rows.length;
    while (start < end && single(rows[start])) {
      start++;
    }
    while (end > start && single(rows[end - 1])) {
      end--;
    }
    final titles = [for (final r in rows.sublist(0, start)) s.pick(r.firstOrNull).trim()]..removeWhere((t) => t.isEmpty);
    final notes = [for (final r in rows.sublist(end)) s.pick(r.firstOrNull).trim()]..removeWhere((t) => t.isEmpty);
    final grid = rows.sublist(start, end);
    final muted = TextStyle(fontSize: 11, color: context.palette.inkMuted, height: 1.35);
    final cols = grid.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    // Coluna de texto: algum valor longo (fora o cabeçalho).
    final wide = {
      for (var c = 0; c < cols; c++)
        if (grid.skip(1).any((r) => c < r.length && s.pick(r[c]).length > 24)) c,
    };
    return LayoutBuilder(builder: (context, box) {
      final narrow = box.maxWidth < 600;
      final line = context.palette.inkMuted.withValues(alpha: 0.25);
      Widget cell(Object? v, bool head) => Padding(
            padding: EdgeInsets.symmetric(horizontal: narrow ? 4 : 6, vertical: 4),
            child: Text(s.pick(v),
                softWrap: true,
                style: TextStyle(fontSize: narrow ? 11 : 12, height: 1.3, fontWeight: head ? FontWeight.w700 : FontWeight.normal)),
          );
      final table = Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {for (final c in wide) c: const FlexColumnWidth()},
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: line, width: 0.5),
        children: [
          for (var r = 0; r < grid.length; r++)
            TableRow(
              // Cabeçalho destacado e linhas alternadas para seguir a linha.
              decoration: BoxDecoration(
                color: r == 0
                    ? context.palette.accent.withValues(alpha: 0.14)
                    : (r.isEven ? context.palette.inkMuted.withValues(alpha: 0.06) : null),
              ),
              children: [for (var c = 0; c < cols; c++) cell(c < grid[r].length ? grid[r][c] : '', r == 0)],
            ),
        ],
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final t in titles)
          Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
        // Com coluna de texto, a tabela ocupa a largura e quebra linha;
        // só números: rola para o lado se não couber.
        if (grid.isEmpty)
          const SizedBox.shrink()
        else if (wide.isNotEmpty)
          table
        else
          _HScroll(child: ConstrainedBox(constraints: BoxConstraints(minWidth: box.maxWidth), child: table)),
        for (final n in notes) Padding(padding: const EdgeInsets.only(top: 6), child: Text(n, style: muted)),
        const SizedBox(height: 8),
      ]);
    });
  }
}

/// Rolagem lateral com a barra sempre visível (o celular mostra que tem mais).
class _HScroll extends StatefulWidget {
  const _HScroll({required this.child});
  final Widget child;

  @override
  State<_HScroll> createState() => _HScrollState();
}

class _HScrollState extends State<_HScroll> {
  final _ctl = ScrollController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
        controller: _ctl,
        thumbVisibility: true,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SingleChildScrollView(controller: _ctl, scrollDirection: Axis.horizontal, child: widget.child),
        ),
      );
}

/// "Proficiências atuais" (José, 31/12): o grau de cada categoria de
/// armadura e de arma, magia e CD de classe, com o bônus de proficiência
/// e a regra do PF2e/SF2e num toque.
class CurrentProficienciesView extends StatelessWidget {
  const CurrentProficienciesView({super.key, required this.engine, required this.character});
  final RulesEngine engine;
  final Character character;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final p = context.palette;
    final c = character;
    final cur = currentProficiencies(engine, c);
    final narrow = MediaQuery.sizeOf(context).width < 600;

    Widget rankPill(int r) {
      final colors = [p.inkMuted, p.ink, const Color(0xFF3F7FD0), const Color(0xFF8E52C9), const Color(0xFFD9A021)];
      final col = colors[r.clamp(0, 4)];
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: col.withValues(alpha: r == 0 ? 0.08 : 0.16),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: col.withValues(alpha: 0.6)),
        ),
        child: Text(s.pick(engine.ranks.elementAtOrNull(r)?.name ?? '$r'),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: r == 0 ? p.inkMuted : col == p.ink ? p.ink : col)),
      );
    }

    Widget row(String label, int r, {String? note, bool mark = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: label, style: TextStyle(fontWeight: mark ? FontWeight.w700 : FontWeight.w500, color: r == 0 ? p.inkMuted : p.ink)),
                if (note != null) TextSpan(text: '  $note', style: TextStyle(fontSize: 11, color: p.accent)),
              ])),
            ),
            rankPill(r),
            SizedBox(
              width: narrow ? 40 : 48,
              child: Text(r == 0 ? '+0' : '+${engine.profFor(c, r)}',
                  textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w700, color: r == 0 ? p.inkMuted : p.ink)),
            ),
          ]),
        );

    Widget group(IconData icon, String title, List<Widget> rows) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: EdgeInsets.fromLTRB(10, 6, 10, narrow ? 4 : 6),
          decoration: BoxDecoration(
            color: p.surface.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.accent.withValues(alpha: 0.3)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, size: 16, color: p.accent),
              const SizedBox(width: 6),
              Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: p.accent))),
            ]),
            const SizedBox(height: 2),
            ...rows,
          ]),
        );

    String weaponName(String id) {
      final base = engine.weaponBase(id);
      return base == null ? id : s.pick(base['name']);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      group(Icons.shield_outlined, s.t('prof.defense'), [
        for (final k in armorCategories) row(s.t('prof.a.$k'), cur.armor[k] ?? 0, note: k == cur.worn ? s.t('prof.worn') : null, mark: k == cur.worn),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(s.t('prof.shieldNote'), style: TextStyle(fontSize: 11, color: p.inkMuted)),
        ),
      ]),
      group(Icons.gavel, s.t('prof.attacks'), [
        for (final k in weaponCategories) row(s.t('prof.w.$k'), cur.weapons[k] ?? 0),
        if (cur.specificWeapons.isNotEmpty)
          row(cur.specificWeapons.map(weaponName).join(', '), cur.weapons['simple'] ?? 0, note: s.t('prof.specific')),
      ]),
      if (cur.spell > 0 || cur.classDc > 0)
        group(Icons.auto_fix_high, s.t('prof.other'), [
          if (cur.spell > 0) row(s.t('prof.spell'), cur.spell),
          if (cur.classDc > 0) row(s.t('prof.classDc'), cur.classDc),
        ]),
      ExpansionTile(
        key: const ValueKey('prof-rules'),
        dense: true,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        leading: Icon(Icons.menu_book_outlined, size: 18, color: p.accent),
        title: Text(s.t('prof.rulesTitle'), style: TextStyle(fontSize: 13, color: p.accent)),
        children: [
          for (final k in const ['prof.rule.bonus', 'prof.rule.armor', 'prof.rule.weapon', 'prof.rule.shield', 'prof.rule.spell'])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(s.t(k), style: TextStyle(fontSize: 12, color: p.ink)),
            ),
        ],
      ),
    ]);
  }
}
