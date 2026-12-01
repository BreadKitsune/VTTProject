import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Janela flutuante (pop-up) sobre a mesa, para desktop: arrasta pela barra
/// de título, redimensiona pelo canto e fecha no X.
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
  });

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
    return Positioned.fromRect(
      rect: rect,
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
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose,
                  ),
                ]),
              ),
            ),
            Expanded(child: child),
            // Canto para redimensionar.
            Align(
              alignment: Alignment.bottomRight,
              child: GestureDetector(
                onPanUpdate: (d) => onMove(Rect.fromLTWH(
                  rect.left,
                  rect.top,
                  (rect.width + d.delta.dx).clamp(minSize.width, 2000),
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
