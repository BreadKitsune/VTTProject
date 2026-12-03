import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Faixa "Turno de X" que aparece no meio da mesa sempre que o turno passa
/// (ou é pulado). Não pega cliques.
class TurnBanner extends StatefulWidget {
  const TurnBanner({super.key, required this.turnKey, required this.text});

  /// Muda a cada turno (rodada + posição); a faixa aparece quando muda.
  final String turnKey;
  final String text;

  @override
  State<TurnBanner> createState() => _TurnBannerState();
}

class _TurnBannerState extends State<TurnBanner> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
  String _shown = '';

  @override
  void didUpdateWidget(covariant TurnBanner old) {
    super.didUpdateWidget(old);
    if (widget.turnKey.isNotEmpty && widget.turnKey != old.turnKey) {
      _shown = widget.text;
      _anim.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          final t = _anim.value;
          if (!_anim.isAnimating || t <= 0 || t >= 1) return const SizedBox.shrink();
          // entra (0–15%), fica, sai (80–100%)
          final opacity = t < 0.15 ? t / 0.15 : (t > 0.8 ? (1 - t) / 0.2 : 1.0);
          final scale = t < 0.15 ? 0.85 + 0.15 * Curves.easeOutBack.transform(t / 0.15) : 1.0 + (t - 0.15) * 0.04;
          return Center(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: scale,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 64, vertical: 16),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      Colors.black.withValues(alpha: 0),
                      Colors.black.withValues(alpha: 0.75),
                      Colors.black.withValues(alpha: 0.75),
                      Colors.black.withValues(alpha: 0),
                    ], stops: const [0, 0.2, 0.8, 1]),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 260, height: 1.5, color: HubColors.gold.withValues(alpha: 0.8)),
                    const SizedBox(height: 8),
                    Text(
                      _shown,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'CinzelDecorative',
                        fontWeight: FontWeight.w700,
                        fontSize: 38,
                        color: HubColors.gold,
                        letterSpacing: 1.5,
                        shadows: [
                          Shadow(color: Color(0xCCFFC86B), blurRadius: 18),
                          Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 2)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(width: 260, height: 1.5, color: HubColors.gold.withValues(alpha: 0.8)),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
