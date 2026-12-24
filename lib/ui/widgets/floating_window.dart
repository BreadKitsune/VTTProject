import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';

/// Janela reduzida (semiaberta): a lista fica, só com ícone e nome, sem os
/// filtros de pesquisa, para arrastar para a mesa (José, 24/12).
class CompactPanel extends InheritedWidget {
  const CompactPanel({super.key, required this.compact, required super.child});
  final bool compact;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<CompactPanel>()?.compact ?? false;

  @override
  bool updateShouldNotify(CompactPanel old) => old.compact != compact;
}

/// Janela flutuante (pop-up) sobre a mesa, para desktop: arrasta pela barra
/// de título, redimensiona pelo canto e fecha no X. Com [onMinimize], o "—"
/// reduz a janela para uma coluna estreita ([CompactPanel]).
class FloatingWindow extends StatelessWidget {
  const FloatingWindow({
    super.key,
    required this.title,
    required this.icon,
    required this.rect,
    required this.onMove,
    required this.onClose,
    required this.onFocus,
    required this.child,
    this.minSize = const Size(320, 240),
    this.minimized = false,
    this.onMinimize,
  });

  /// Largura da janela reduzida.
  static const compactWidth = 250.0;
  final bool minimized;
  final VoidCallback? onMinimize;

  final String title;
  final IconData icon;
  final Rect rect;
  final ValueChanged<Rect> onMove;
  final VoidCallback onClose;
  final VoidCallback onFocus;
  final Widget child;
  final Size minSize;

  @override
  Widget build(BuildContext context) {
    final small = minimized && onMinimize != null;
    return Positioned.fromRect(
      rect: small ? Rect.fromLTWH(rect.left, rect.top, compactWidth, rect.height) : rect,
      child: Listener(
        onPointerDown: (_) => onFocus(),
        child: Material(
          color: HubColors.panel.withValues(alpha: 0.97),
          elevation: 12,
          shadowColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: HubColors.gold.withValues(alpha: 0.45)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) => onMove(rect.shift(d.delta)),
              child: Container(
                height: 38,
                padding: const EdgeInsets.only(left: 12),
                color: HubColors.panelLight,
                child: Row(children: [
                  Icon(icon, size: 18, color: HubColors.gold),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: headingFont, fontWeight: FontWeight.w700)),
                  ),
                  if (onMinimize != null)
                    IconButton(
                      key: const ValueKey('win-minimize'),
                      visualDensity: VisualDensity.compact,
                      tooltip: context.strings.t(small ? 'win.restore' : 'win.minimize'),
                      icon: Icon(small ? Icons.open_in_full : Icons.minimize, size: 18),
                      onPressed: onMinimize,
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose,
                  ),
                ]),
              ),
            ),
            Expanded(child: CompactPanel(compact: small, child: child)),
            // Canto para redimensionar.
            Align(
              alignment: Alignment.bottomRight,
              child: GestureDetector(
                // Reduzida: só a altura muda (a largura volta ao restaurar).
                onPanUpdate: (d) => onMove(Rect.fromLTWH(
                  rect.left,
                  rect.top,
                  small ? rect.width : (rect.width + d.delta.dx).clamp(minSize.width, 2000),
                  (rect.height + d.delta.dy).clamp(minSize.height, 2000),
                )),
                child: const MouseRegion(
                  cursor: SystemMouseCursors.resizeDownRight,
                  child: Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(Icons.open_in_full, size: 14, color: HubColors.textMuted),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
