import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../table/table_map.dart';

/// Um alerta (ping) ativo: casa, cor e quando apareceu nesta tela.
class PingInfo {
  const PingInfo(this.id, this.cell, this.color, this.seen);
  final String id;
  final Point<int> cell;
  final Color color;
  final DateTime seen;

  /// Quanto tempo o alerta fica na tela.
  static const duration = Duration(milliseconds: 3000);
}

/// Círculos vazados que se expandem e um pino flutuando sobre a casa. Usa um
/// único AnimationController e some sozinho no fim.
class PingMarker extends StatefulWidget {
  const PingMarker({super.key, required this.color, required this.start});
  final Color color;
  final DateTime start;

  @override
  State<PingMarker> createState() => _PingMarkerState();
}

class _PingMarkerState extends State<PingMarker> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: PingInfo.duration);

  @override
  void initState() {
    super.initState();
    final done = DateTime.now().difference(widget.start).inMilliseconds / PingInfo.duration.inMilliseconds;
    _a.forward(from: done.clamp(0.0, 1.0));
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(painter: _MarkerPainter(_a, widget.color)),
      );
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.anim, this.color) : super(repaint: anim);
  final Animation<double> anim;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    if (t >= 1) return;
    final c = size.center(Offset.zero);
    final fade = t < 0.8 ? 1.0 : (1 - t) / 0.2;
    // Três ondas saindo do centro, em sequência.
    for (var i = 0; i < 3; i++) {
      final k = ((t * 3 - i * 0.35) % 1.0);
      if (t * 3 < i * 0.35) continue;
      canvas.drawCircle(
        c,
        6 + k * 50,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - k) + 0.8
          ..color = color.withValues(alpha: (1 - k) * 0.9 * fade),
      );
    }
    // Pino flutuando.
    final bob = sin(t * pi * 6) * 4;
    final tip = c + Offset(0, -6 + bob);
    final head = tip + const Offset(0, -22);
    final pin = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(head.dx - 12, head.dy + 6, head.dx - 10, head.dy)
      ..arcToPoint(Offset(head.dx + 10, head.dy), radius: const Radius.circular(10))
      ..quadraticBezierTo(head.dx + 12, head.dy + 6, tip.dx, tip.dy)
      ..close();
    canvas.drawPath(pin.shift(const Offset(1.5, 2)), Paint()..color = Colors.black.withValues(alpha: 0.4 * fade));
    canvas.drawPath(pin, Paint()..color = color.withValues(alpha: fade));
    canvas.drawPath(
        pin,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.black.withValues(alpha: 0.6 * fade));
    canvas.drawCircle(head, 4, Paint()..color = Colors.white.withValues(alpha: 0.9 * fade));
  }

  @override
  bool shouldRepaint(covariant _MarkerPainter old) => old.color != color;
}

/// Setas na borda da tela apontando para alertas fora da vista (ou em casas
/// que este jogador não enxerga). Redesenha com a vista e com o tempo.
class PingArrows extends StatefulWidget {
  const PingArrows({super.key, required this.pings, required this.map, required this.transform, required this.hidden});
  final List<PingInfo> pings;
  final TableMap map;
  final TransformationController transform;
  final bool Function(Point<int> cell) hidden;

  @override
  State<PingArrows> createState() => _PingArrowsState();
}

class _PingArrowsState extends State<PingArrows> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: PingInfo.duration)..forward();

  @override
  void didUpdateWidget(covariant PingArrows old) {
    super.didUpdateWidget(old);
    if (!_a.isAnimating) _a.forward(from: 0);
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _ArrowsPainter(widget, Listenable.merge([_a, widget.transform])),
          ),
        ),
      );
}

class _ArrowsPainter extends CustomPainter {
  _ArrowsPainter(this.w, Listenable repaint) : super(repaint: repaint);
  final PingArrows w;

  @override
  void paint(Canvas canvas, Size size) {
    final now = DateTime.now();
    final m = w.transform.value;
    final view = Offset.zero & size;
    final inner = view.deflate(28);
    for (final p in w.pings) {
      final age = now.difference(p.seen).inMilliseconds / PingInfo.duration.inMilliseconds;
      if (age >= 1) continue;
      final scene = w.map.center(p.cell.x, p.cell.y);
      final screen = MatrixUtils.transformPoint(m, scene);
      final off = !view.deflate(8).contains(screen);
      if (!off && !w.hidden(p.cell)) continue;
      final fade = age < 0.8 ? 1.0 : (1 - age) / 0.2;
      final center = size.center(Offset.zero);
      Offset at;
      Offset dir;
      if (off) {
        // Na borda, na direção do alerta.
        dir = screen - center;
        if (dir.distance < 1) continue;
        dir = dir / dir.distance;
        final tx = dir.dx.abs() < 1e-6 ? double.infinity : ((dir.dx > 0 ? inner.right : inner.left) - center.dx) / dir.dx;
        final ty = dir.dy.abs() < 1e-6 ? double.infinity : ((dir.dy > 0 ? inner.bottom : inner.top) - center.dy) / dir.dy;
        at = center + dir * min(tx, ty);
      } else {
        // Na tela, mas no escuro para este jogador: seta logo acima apontando.
        dir = const Offset(0, 1);
        at = screen + Offset(0, -46 + sin(age * pi * 6) * 4);
      }
      final n = Offset(-dir.dy, dir.dx);
      final tip = at + dir * 14;
      final path = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo((at - dir * 8 + n * 11).dx, (at - dir * 8 + n * 11).dy)
        ..lineTo((at - dir * 2).dx, (at - dir * 2).dy)
        ..lineTo((at - dir * 8 - n * 11).dx, (at - dir * 8 - n * 11).dy)
        ..close();
      canvas.drawPath(path.shift(const Offset(1, 2)), Paint()..color = Colors.black.withValues(alpha: 0.45 * fade));
      canvas.drawPath(path, Paint()..color = p.color.withValues(alpha: fade));
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = Colors.white.withValues(alpha: 0.8 * fade));
    }
  }

  @override
  bool shouldRepaint(covariant _ArrowsPainter old) => true;
}
