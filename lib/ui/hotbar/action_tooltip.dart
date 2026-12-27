import 'package:material_ui/material_ui.dart';

import '../widgets/damage_icons.dart';

/// Conteúdo do pop-up de uma ação da hotbar (José, 27/12: no computador,
/// passar o mouse mostra um cartão como o da hotbar do BG3).
class ActionTip {
  const ActionTip({
    required this.title,
    this.subtitle,
    this.damage,
    this.damageType,
    this.heal = false,
    this.lines = const [],
    this.facts = const [],
    this.cost,
    this.costColor,
    this.blocked,
    this.icon,
  });

  final String title;

  /// Categoria (ex.: "Habilidades · Guerreiro", "Magia de 2º círculo").
  final String? subtitle;

  /// Dados de dano ou cura (ex.: "2d6+4") e o tipo.
  final String? damage;
  final String? damageType;
  final bool heal;

  /// Texto (descrição, munição, estado).
  final List<String> lines;

  /// Linha de rodapé: alcance, teste, recarga, usos.
  final List<(IconData, String)> facts;

  /// Custo ("1 ação", "Reação") com a cor do recurso.
  final String? cost;
  final Color? costColor;

  /// Por que não dá para usar agora.
  final String? blocked;

  /// Ícone da ação (o mesmo do atalho).
  final Widget? icon;
}

/// Menor e maior resultado de uma expressão de dados ("2d6+1d4+3" → 6~19).
(int, int)? diceRange(String? expr) {
  if (expr == null) return null;
  final clean = expr.replaceAll(' ', '').replaceAll('–', '-');
  final terms = RegExp(r'([+\-]?)(\d*)d(\d+)|([+\-]?)(\d+)(?!\d*d)').allMatches(clean).toList();
  if (terms.isEmpty || !clean.contains('d')) return null;
  var lo = 0, hi = 0;
  for (final m in terms) {
    if (m[3] != null) {
      final sign = m[1] == '-' ? -1 : 1;
      final n = int.tryParse(m[2] ?? '') ?? 1;
      final die = int.parse(m[3]!);
      lo += sign * n;
      hi += sign * n * die;
    } else if (m[5] != null) {
      final v = int.parse(m[5]!) * (m[4] == '-' ? -1 : 1);
      lo += v;
      hi += v;
    }
  }
  return (lo < 0 ? 0 : lo, hi < 0 ? 0 : hi);
}

/// O cartão do pop-up (escuro, borda dourada, como o da hotbar do BG3).
class ActionTooltipCard extends StatelessWidget {
  const ActionTooltipCard(this.tip, {super.key, this.damageWord = 'dano', this.healWord = 'cura', this.damageLabel});

  final ActionTip tip;
  final String damageWord, healWord;

  /// Nome do tipo de dano na língua do app.
  final String? damageLabel;

  static const _gold = Color(0xFFD8B26A);
  static const _ink = Color(0xFFF1E6D0);
  static const _muted = Color(0xFFB09A78);

  @override
  Widget build(BuildContext context) {
    final range = diceRange(tip.damage);
    final hasDamage = tip.damage != null && tip.damage!.trim().isNotEmpty;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360, minWidth: 220),
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xF0181410), Color(0xF0201828)],
          ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _gold.withValues(alpha: 0.75), width: 1.2),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14, offset: Offset(0, 4))],
        ),
        child: DefaultTextStyle(
          style: const TextStyle(color: _ink, fontSize: 13, height: 1.3),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tip.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                    if (tip.subtitle != null && tip.subtitle!.isNotEmpty)
                      Text(tip.subtitle!, style: const TextStyle(fontSize: 12, color: _muted)),
                    if (hasDamage) ...[
                      const SizedBox(height: 6),
                      if (range != null)
                        Text(
                          '${range.$1 == range.$2 ? '${range.$1}' : '${range.$1}~${range.$2}'} ${tip.heal ? healWord : damageWord}',
                          key: const ValueKey('tip-range'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                      const SizedBox(height: 2),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.casino_outlined, size: 18, color: Color(0xFF7FC8FF)),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            [tip.damage!, if (damageLabel != null && damageLabel!.isNotEmpty) damageLabel!].join(' '),
                            style: TextStyle(color: tip.heal ? const Color(0xFF8BE39B) : const Color(0xFF7FC8FF)),
                          ),
                        ),
                        if (tip.damageType != null) ...[
                          const SizedBox(width: 4),
                          DamageTypeIcon(tip.damageType, size: 16),
                        ],
                      ]),
                    ],
                  ]),
                ),
                if (tip.icon != null) Padding(padding: const EdgeInsets.only(left: 8), child: SizedBox(width: 56, height: 56, child: tip.icon)),
              ]),
            ),
            if (tip.lines.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (i, l) in tip.lines.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text.rich(
                        damageSpan(l, style: TextStyle(color: i == 0 ? _muted : _ink, fontSize: 12.5)),
                        maxLines: 10,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ]),
              ),
            if (tip.blocked != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: Text('⛔ ${tip.blocked}', style: const TextStyle(color: Color(0xFFFF8A7A), fontSize: 12)),
              ),
            if (tip.facts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
                child: Wrap(spacing: 14, runSpacing: 4, children: [
                  for (final (icon, label) in tip.facts)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(icon, size: 15, color: _muted),
                      const SizedBox(width: 4),
                      Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
                    ]),
                ]),
              ),
            if (tip.cost != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                  border: Border(top: BorderSide(color: _gold.withValues(alpha: 0.3))),
                ),
                child: Row(children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: tip.costColor ?? const Color(0xFF4CD964)),
                  ),
                  const SizedBox(width: 8),
                  Text(tip.cost!, style: const TextStyle(fontSize: 12.5)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
