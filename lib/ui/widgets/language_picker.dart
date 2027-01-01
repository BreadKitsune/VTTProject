import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/languages.dart';
import '../sheet/sheet_style.dart';

/// Idiomas por seleção (José, 31/12): os fixos (da ancestralidade) ficam
/// sem apagar; os escolhidos podem sair; "+ Idioma" abre a lista do sistema
/// com busca, com os sugeridos pela ancestralidade primeiro.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({
    super.key,
    required this.system,
    required this.selected,
    required this.onChanged,
    this.fixed = const [],
    this.suggested = const [],
    this.enabled = true,
  });

  final String system;
  final List<String> selected;
  final List<String> fixed;
  final List<String> suggested;
  final bool enabled;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: Languages.load(),
        builder: (context, _) {
          final s = context.strings;
          return Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final l in fixed)
              Chip(key: ValueKey('lang-fixed-$l'), visualDensity: VisualDensity.compact, avatar: const Icon(Icons.lock_outline, size: 14), label: Text(s.pick(Languages.name(l)))),
            for (final l in selected)
              if (!fixed.contains(l))
                Chip(
                  key: ValueKey('lang-$l'),
                  visualDensity: VisualDensity.compact,
                  label: Text(s.pick(Languages.name(l))),
                  onDeleted: enabled ? () => onChanged([...selected]..remove(l)) : null,
                ),
            if (enabled)
              ActionChip(
                key: const ValueKey('lang-add'),
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.add, size: 16),
                label: Text(s.t('lang.add')),
                onPressed: () async {
                  final id = await _pick(context);
                  if (id != null) onChanged([...selected, id]);
                },
              ),
          ]);
        },
      );

  Future<String?> _pick(BuildContext context) {
    final s = context.strings;
    final taken = {...fixed, ...selected};
    final all = Languages.of(system).where((l) => !taken.contains(l)).toList();
    final sugg = [for (final l in suggested) if (all.contains(l)) l];
    var query = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
        bool hit(String l) => query.isEmpty || s.pick(Languages.name(l)).toLowerCase().contains(query);
        final others = [for (final l in all) if (!sugg.contains(l) && hit(l)) l]
          ..sort((a, b) => s.pick(Languages.name(a)).compareTo(s.pick(Languages.name(b))));
        Widget tile(String l) => ListTile(
              key: ValueKey('lang-opt-$l'),
              dense: true,
              title: Text(s.pick(Languages.name(l))),
              onTap: () => Navigator.pop(ctx, l),
            );
        return AlertDialog(
          title: Text(s.t('lang.pick')),
          content: SizedBox(
            width: 380,
            height: 460,
            child: Column(children: [
              TextField(
                key: const ValueKey('lang-search'),
                autofocus: true,
                decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search, size: 18), hintText: s.t('lang.search')),
                onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
              ),
              Expanded(
                child: ListView(children: [
                  if (sugg.where(hit).isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 2),
                      child: Text(s.t('lang.suggested'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.palette.accent)),
                    ),
                    for (final l in sugg.where(hit)) tile(l),
                    const Divider(),
                  ],
                  for (final l in others) tile(l),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel')))],
        );
      }),
    );
  }
}
