import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';
import 'arcane_background.dart';

/// O título estilizado do app, em dourado com brilho.
class HubTitle extends StatelessWidget {
  const HubTitle({super.key, this.glow = 1});

  /// Intensidade do brilho (0 a 1+).
  final double glow;

  @override
  Widget build(BuildContext context) {
    const parts = ['Hub bizarro de', 'Tabuleiros Virtuais', 'de Augusto!'];
    final shadows = [
      Shadow(color: HubColors.gold.withValues(alpha: 0.55 * glow), blurRadius: 24 * glow),
      Shadow(color: HubColors.ember.withValues(alpha: 0.35 * glow), blurRadius: 60 * glow),
      const Shadow(color: Colors.black, offset: Offset(0, 4), blurRadius: 8),
    ];
    Text line(String s, double size) => Text(
          s,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: titleFont,
            fontWeight: FontWeight.w700,
            fontSize: size,
            height: 1.05,
            color: Colors.white,
            letterSpacing: 1.5,
            shadows: shadows,
          ),
        );
    return Semantics(
      header: true,
      label: AppStrings.appTitle,
      child: ExcludeSemantics(
        child: ShaderMask(
          blendMode: BlendMode.modulate,
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF4CF), HubColors.gold, HubColors.goldDeep],
            stops: [0, 0.5, 1],
          ).createShader(r),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              line(parts[0], 54),
              line(parts[1], 86),
              line(parts[2], 70),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botão grande do menu principal, com brilho ao passar o mouse.
class MenuButton extends StatefulWidget {
  const MenuButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  State<MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends State<MenuButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final active = _hover;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: AnimatedScale(
        scale: active ? 1.04 : 1,
        duration: const Duration(milliseconds: 160),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              colors: [
                HubColors.panelLight.withValues(alpha: active ? 0.95 : 0.8),
                HubColors.panel.withValues(alpha: active ? 0.95 : 0.8),
              ],
            ),
            border: Border.all(
              color: HubColors.gold.withValues(alpha: active ? 0.9 : 0.4),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: HubColors.gold.withValues(alpha: active ? 0.35 : 0.08),
                blurRadius: active ? 24 : 10,
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: widget.onPressed,
              onHover: (h) => setState(() => _hover = h),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                child: Row(
                  children: [
                    Icon(widget.icon, color: HubColors.gold),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        widget.label,
                        style: const TextStyle(
                          fontFamily: headingFont,
                          fontWeight: FontWeight.w700,
                          fontSize: 20,
                          letterSpacing: 1.1,
                          color: HubColors.text,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right,
                        color: HubColors.gold.withValues(alpha: active ? 1 : 0.4)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Estrutura padrão das telas secundárias: fundo arcano desfocado,
/// barra superior com botão de voltar e conteúdo centralizado.
class HubScaffold extends StatelessWidget {
  const HubScaffold({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.maxWidth = 900,
    this.inGame = false,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final double maxWidth;

  /// Dentro do jogo o fundo é um gradiente fixo: nada de animação do Hub
  /// competindo com a mesa e as fichas.
  final bool inGame;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: inGame
                ? const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF120A24), HubColors.background, Color(0xFF140808)],
                      ),
                    ),
                  )
                // Menus: animação leve, sem desfoque em tempo real (o desfoque
                // fica só na introdução da tela inicial).
                : const RepaintBoundary(child: ArcaneBackground()),
          ),
          SafeArea(
            child: Column(
              children: [
                AppBar(
                  title: Text(title),
                  leading: Navigator.canPop(context)
                      ? IconButton(
                          tooltip: context.tr('common.back'),
                          icon: const Icon(Icons.arrow_back),
                          // maybePop: telas com confirmação (a mesa) podem segurar.
                          onPressed: () => Navigator.maybePop(context),
                        )
                      : null,
                  actions: actions,
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: child,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Transição com fade usada entre as telas do hub.
Route<T> fadeRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 350),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    );

/// Título de seção dentro dos painéis.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            fontFamily: headingFont,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
            fontSize: 13,
            color: HubColors.gold.withValues(alpha: 0.85),
          ),
        ),
      );
}
