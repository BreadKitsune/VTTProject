import 'package:material_ui/material_ui.dart';

import 'action_icon.dart';

/// Ícones de custo (ação, duas/três ações, ação bônus, reação, ação livre)
/// para um custo do JSON: 1/2/3, 'action', 'bonus'... ou o texto de tempo de
/// conjuração ("1 bonus action", "Two Actions", "Single Action to Three
/// Actions"). Vazio quando o custo não é uma ação (ex.: "1 minute").
List<String> costKinds(Object? cost) {
  if (cost == null) return const [];
  if (cost is num || const {'action', 'bonus', 'reaction', 'free'}.contains(cost)) {
    return [TurnResourceIcon.kindFor(cost)!];
  }
  final t = '$cost'.toLowerCase();
  return [
    for (final m in RegExp(r'(?:single|one|two|three|[123])\s+(?:bonus\s+)?actions?|bonus action|reaction|free action')
        .allMatches(t))
      switch (m[0]!) {
        final w when w.contains('bonus') => 'bonus',
        'reaction' => 'reaction',
        'free action' => 'free',
        final w when w.startsWith('two') || w.startsWith('2') => 'two',
        final w when w.startsWith('three') || w.startsWith('3') => 'three',
        _ => 'action',
      },
  ];
}

/// Mostra o custo como ícones no lugar do texto ("Duas ações" → ◆◆). Com
/// faixa ("1 a 3 ações"), os ícones ficam ligados por "–"; com opções, "/".
/// Sem ícone possível, mostra o texto ([fallback]) ou nada.
class CostIcons extends StatelessWidget {
  const CostIcons(this.cost, {super.key, this.size = 18, this.fallback = true, this.style});

  final Object? cost;
  final double size;
  final bool fallback;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final kinds = costKinds(cost);
    final text = '${cost ?? ''}'.trim();
    if (kinds.isEmpty) return fallback && text.isNotEmpty ? Text(text, style: style) : const SizedBox.shrink();
    final sep = text.toLowerCase().contains(' to ') ? '–' : '/';
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < kinds.length; i++) ...[
        if (i > 0) Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: Text(sep, style: style)),
        TurnResourceIcon(kind: kinds[i], available: true, size: size),
      ],
    ]);
  }
}
