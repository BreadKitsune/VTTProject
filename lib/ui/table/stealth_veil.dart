import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Vulto de vidro fosco: desfoca e distorce o cenário dentro de uma forma
/// genérica, com tom frio e borda irregular. Não mostra arte, nome nem PV
/// (só a casa onde a criatura está).
class FrostedVeil extends StatelessWidget {
  const FrostedVeil({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final s = c.biggest.shortestSide;
      final blur = (s / 64 * 3).clamp(1.5, 6.0);
      return ClipPath(
        clipper: _VeilClipper(),
        child: BackdropFilter(
          filter: ui.ImageFilter.compose(
            outer: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            // Deslocamento leve (refração).
            inner: ui.ImageFilter.matrix(Matrix4.translationValues(s * 0.025, -s * 0.02, 0).storage),
          ),
          child: CustomPaint(painter: _VeilPainter(), size: Size.square(s)),
        ),
      );
    });
  }
}

/// Silhueta genérica (cabeça e ombros) com a borda levemente ondulada.
Path _veilPath(Size size) {
  final w = size.width, h = size.height;
  return Path()
    ..moveTo(w * 0.18, h * 0.94)
    ..quadraticBezierTo(w * 0.16, h * 0.62, w * 0.34, h * 0.56)
    ..quadraticBezierTo(w * 0.26, h * 0.40, w * 0.34, h * 0.22)
    ..quadraticBezierTo(w * 0.50, h * 0.04, w * 0.66, h * 0.22)
    ..quadraticBezierTo(w * 0.75, h * 0.40, w * 0.66, h * 0.56)
    ..quadraticBezierTo(w * 0.86, h * 0.63, w * 0.82, h * 0.94)
    ..quadraticBezierTo(w * 0.50, h * 0.99, w * 0.18, h * 0.94)
    ..close();
}

class _VeilClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => _veilPath(size);
  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _VeilPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = _veilPath(size);
    // Tom frio (~18%) e borda pontilhada estática (modo acessível).
    canvas.drawPath(path, Paint()..color = const Color(0x2ECFEFFF));
    final border = Paint()
      ..color = const Color(0x99DFF6FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 6) {
        canvas.drawPath(m.extractPath(d, d + 3), border);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Pista de região: névoa neutra sobre a área do contato, sem seguir o token.
class RegionHint extends StatelessWidget {
  const RegionHint({super.key});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [
          const Color(0xFFCFEFFF).withValues(alpha: 0.22),
          const Color(0xFFCFEFFF).withValues(alpha: 0.08),
          const Color(0x00CFEFFF),
        ], stops: const [0, 0.6, 1]),
      ),
      child: Center(
        child: Icon(Icons.question_mark, size: 18, color: Colors.white.withValues(alpha: 0.45)),
      ),
    );
  }
}
