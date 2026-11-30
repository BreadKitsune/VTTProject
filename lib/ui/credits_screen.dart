import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget entry(String role, String name, {double size = 28}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            children: [
              Text(
                role.toUpperCase(),
                style: TextStyle(
                  letterSpacing: 3,
                  fontSize: 13,
                  color: HubColors.gold.withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: headingFont,
                  fontWeight: FontWeight.w700,
                  fontSize: size,
                  color: HubColors.text,
                ),
              ),
            ],
          ),
        );

    return HubScaffold(
      title: context.tr('credits.title'),
      maxWidth: 720,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        children: [
          const SizedBox(height: 8),
          const FittedBox(child: HubTitle(glow: 0.8)),
          const SizedBox(height: 24),
          entry(context.tr('credits.vision'), 'José Augusto Nunes Neto', size: 32),
          entry(context.tr('credits.code'), 'Claude & Anthropic'),
          entry(context.tr('credits.music'), "Azazel – Can't Stop Coming", size: 20),
          entry(context.tr('credits.font'),
              'Cinzel & Cinzel Decorative, Natanael Gama (SIL OFL)', size: 16),
          const SizedBox(height: 28),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.info_outline, color: HubColors.gold),
                      const SizedBox(width: 8),
                      Text(
                        context.tr('credits.disclaimerTitle'),
                        style: const TextStyle(
                          fontFamily: headingFont,
                          fontWeight: FontWeight.w700,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.tr('credits.disclaimer'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(height: 1.5, color: HubColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
