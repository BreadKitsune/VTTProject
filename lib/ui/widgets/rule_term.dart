import 'package:material_ui/material_ui.dart';

import '../../core/platform.dart';
import '../theme.dart';

/// Explicação de regra: no desktop aparece ao passar o mouse (após ~1 s);
/// no celular aparece ao tocar.
class RuleTooltip extends StatelessWidget {
  const RuleTooltip({
    super.key,
    required this.title,
    required this.explanation,
    required this.child,
  });

  final String title;
  final String explanation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (explanation.isEmpty) return child;
    return Tooltip(
      triggerMode: isMobile ? TooltipTriggerMode.tap : null,
      showDuration: isMobile ? const Duration(seconds: 6) : null,
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const EdgeInsets.all(12),
      richMessage: TextSpan(children: [
        if (title.isNotEmpty)
          TextSpan(
            text: '$title\n',
            style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold),
          ),
        TextSpan(text: explanation),
      ]),
      child: child,
    );
  }
}

/// Um termo de regra mostrado como chip, com explicação.
class RuleTerm extends StatelessWidget {
  const RuleTerm({super.key, required this.label, required this.explanation, this.leading});

  final String label;
  final String explanation;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return RuleTooltip(
      title: label,
      explanation: explanation,
      child: Chip(
        avatar: leading,
        label: Text(label),
        side: BorderSide(
          color: explanation.isEmpty
              ? Colors.transparent
              : HubColors.gold.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}
