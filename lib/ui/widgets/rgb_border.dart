import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Linha RGB animada em volta de uma área (modo de edição do mapa). As
/// cores giram pela borda; [dividers] são linhas verticais extras (x em
/// pixels), como a divisa entre a barra lateral e a mesa.
class RgbBorder extends StatefulWidget {
  const RgbBorder({super.key, this.dividers = const [], this.width = 3});
  final List<double> dividers;
  final double width;

  @override
  State<RgbBorder> createState() => _RgbBorderState();
}

class _RgbBorderState extends State<RgbBorder> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(child: CustomPaint(painter: _RgbPainter(_a, widget.dividers, widget.width))),
      );
}

class _RgbPainter extends CustomPainter {
  _RgbPainter(this.anim, this.dividers, this.width) : super(repaint: anim);
  final Animation<double> anim;
  final List<double> dividers;
  final double width;

  static const _colors = [
    Color(0xFFFF0040),
    Color(0xFFFF9900),
    Color(0xFFFFFF00),
    Color(0xFF00FF66),
    Color(0xFF00CCFF),
    Color(0xFF6633FF),
    Color(0xFFFF00CC),
    Color(0xFFFF0040),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(width / 2);
    final shader = SweepGradient(
      colors: _colors,
      transform: GradientRotation(anim.value * 2 * pi),
    ).createShader(Offset.zero & size);
    final p = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    // Brilho por baixo.
    final glow = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * 3
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    final r = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    canvas.drawRRect(r, glow);
    canvas.drawRRect(r, p);
    for (final x in dividers) {
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), glow);
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), p);
    }
  }

  @override
  bool shouldRepaint(covariant _RgbPainter old) => false;
}
