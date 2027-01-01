import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import 'sheet_style.dart';

/// Trocar magias conhecidas (José, 31/12; só o mestre, não é regra do
/// livro): marca de novo o repertório inteiro, truques incluídos, entre as
/// magias que a ficha já conhece e as da lista da tradição até o maior
/// círculo que ela tem (raras e incomuns também: o mestre decide).
class KnownSpellsDialog extends StatefulWidget {
  const KnownSpellsDialog({super.key, required this.engine, required this.character});
  final RulesEngine engine;
  final Character character;

  /// Magias que podem entrar no repertório (sem as de foco).
  static List<Map<String, dynamic>> candidates(RulesEngine e, Character c) {
    final maxRank = e.spellSlots(c).length;
    bool fits(Map<String, dynamic> sp) {
      final l = (sp['level'] as num?)?.toInt() ?? 0;
      return sp['focus'] != true && (e.isCantrip(sp) || (l >= 1 && l <= maxRank));
    }

    final known = [
      for (final k in c.spells)
        if (k['focus'] != true)
          if (k['custom'] == true ? k : e.spellById(k['id']) case final sp? when fits(sp)) sp,
    ];
    final ids = {for (final sp in known) sp['id']};
    return [
      ...known,
      for (final sp in e.spellsAvailable(c))
        if (fits(sp) && !ids.contains(sp['id'])) sp,
    ];
  }

  /// Grava: tira as desmarcadas (menos as de foco e as customizadas) e põe
  /// as novas; quem prepara recebe as novas sem preparar.
  static void apply(RulesEngine e, Character c, Set<Object?> chosen) {
    c.spells.removeWhere((k) => k['focus'] != true && k['custom'] != true && !chosen.contains(k['id']));
    final have = {for (final k in c.spells) k['id']};
    final prepares = e.casterClasses(c).any((x) => (x.$1['spellcasting'] as Map?)?['prepared'] == true);
    for (final id in chosen) {
      if (!have.contains(id)) c.spells.add({'id': id, 'prepared': !prepares});
    }
  }

  @override
  State<KnownSpellsDialog> createState() => _KnownSpellsDialogState();
}

class _KnownSpellsDialogState extends State<KnownSpellsDialog> {
  late final List<Map<String, dynamic>> _all = KnownSpellsDialog.candidates(widget.engine, widget.character);
  late final Set<Object?> _was = {
    for (final k in widget.character.spells)
      if (k['focus'] != true && _all.any((sp) => sp['id'] == k['id'])) k['id'],
  };
  late final Set<Object?> _chosen = {..._was};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = widget.engine;
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final sp in _all)
        if (q.isEmpty || '${sp['name']}'.toLowerCase().contains(q) || s.pick(sp['name']).toLowerCase().contains(q)) sp,
    ];
    final byRank = <int, List<Map<String, dynamic>>>{};
    for (final sp in shown) {
      byRank.putIfAbsent(e.isCantrip(sp) ? 0 : (sp['level'] as num?)?.toInt() ?? 1, () => []).add(sp);
    }
    for (final l in byRank.values) {
      l.sort((a, b) => s.pick(a['name']).compareTo(s.pick(b['name'])));
    }
    int count(bool Function(Object?) inRank, Set<Object?> set) => set.where(inRank).length;
    return AlertDialog(
      title: Text(s.t('spell.reknow')),
      content: SizedBox(
        width: 480,
        height: 520,
        child: Column(children: [
          Text(s.t('spell.reknowHint'), style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
          const SizedBox(height: 4),
          Text(s.t('spell.knownCount', {'n': '${_chosen.length}', 'was': '${_was.length}'}),
              key: const ValueKey('reknow-count'), style: TextStyle(color: context.palette.accent, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('common.search'), isDense: true),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(children: [
              for (final l in byRank.keys.toList()..sort()) ...[
                Builder(builder: (_) {
                  final ids = {for (final sp in byRank[l]!) sp['id']};
                  // Quantas há no círculo agora e antes, para trocar uma por uma.
                  final now = count(ids.contains, _chosen), before = count(ids.contains, _was);
                  return Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 2),
                    child: Text('${l == 0 ? s.t('spell.cantrips') : s.t('spell.rankN', {'n': '$l'})} · $now/$before',
                        style: TextStyle(color: now == before ? context.palette.accent : context.palette.danger, fontWeight: FontWeight.w700)),
                  );
                }),
                for (final sp in byRank[l]!)
                  CheckboxListTile(
                    key: ValueKey('reknow-${sp['id']}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _chosen.contains(sp['id']),
                    title: Text(s.pick(sp['name'])),
                    subtitle: sp['description'] == null
                        ? null
                        : Text(s.pick(sp['description']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                    onChanged: (v) => setState(() => v == true ? _chosen.add(sp['id']) : _chosen.remove(sp['id'])),
                  ),
              ],
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => setState(() => _chosen..clear()..addAll(_was)), child: Text(s.t('spell.reknowReset'))),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(
          key: const ValueKey('reknow-save'),
          onPressed: () => Navigator.pop(context, _chosen),
          child: Text(s.t('common.confirm')),
        ),
      ],
    );
  }
}
