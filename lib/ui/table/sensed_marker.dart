import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Criatura percebida por um sentido impreciso (faro, sentido sísmico...):
/// um contorno pulsando na casa dela, sem mostrar quem é.
class SensedMarker extends StatefulWidget {
  const SensedMarker({super.key});

  @override
  State<SensedMarker> createState() => _SensedMarkerState();
}

class _SensedMarkerState extends State<SensedMarker> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.35, end: 0.85).animate(_pulse),
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: HubColors.ember.withValues(alpha: 0.12),
          border: Border.all(color: HubColors.ember, width: 2),
        ),
        child: const FittedBox(
          child: Padding(
            padding: EdgeInsets.all(6),
            child: Icon(Icons.question_mark, color: HubColors.ember),
          ),
        ),
      ),
    );
  }
}
