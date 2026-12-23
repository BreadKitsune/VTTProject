import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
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

  Widget _table(BuildContext context, AppStrings s, List<List> rows) {
    final cols = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    Widget cell(Object? v, bool head) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Text(s.pick(v), style: TextStyle(fontSize: 11, fontWeight: head ? FontWeight.w700 : FontWeight.normal)),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: context.palette.inkMuted.withValues(alpha: 0.25), width: 0.5),
        children: [
          for (var r = 0; r < rows.length; r++)
            TableRow(children: [for (var c = 0; c < cols; c++) cell(c < rows[r].length ? rows[r][c] : '', r == 0)]),
        ],
      ),
    );
  }
}
