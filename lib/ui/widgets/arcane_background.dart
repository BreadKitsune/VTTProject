import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Fundo animado: névoa colorida, brasas subindo e dados (d20) flutuando.
/// [blur] desfoca tudo (usado na introdução). Com [animate] falso, o fundo é
/// desenhado uma única vez (sem custo por quadro).
class ArcaneBackground extends StatefulWidget {
  const ArcaneBackground({super.key, this.blur = 0, this.animate = true});

  final double blur;
  final bool animate;

  @override
  State<ArcaneBackground> createState() => _ArcaneBackgroundState();
}

class _ArcaneBackgroundState extends State<ArcaneBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _time = ValueNotifier(12);

  @override
  void initState() {
    super.initState();
    // ~30 quadros por segundo bastam para a névoa e as brasas, e cortam pela
    // metade o custo do fundo enquanto um menu fica aberto.
    var last = Duration.zero;
    _ticker = createTicker((d) {
      if (d - last < const Duration(milliseconds: 32)) return;
      last = d;
      _time.value = 12 + d.inMicroseconds / 1e6;
    });
    if (widget.animate) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = RepaintBoundary(
      child: CustomPaint(
        painter: _ArcanePainter(_time),
        size: Size.infinite,
      ),
    );
    if (widget.blur <= 0.05) return painter;
    return ImageFiltered(
      imageFilter: ImageFilter.blur(
        sigmaX: widget.blur,
        sigmaY: widget.blur,
        tileMode: TileMode.mirror,
      ),
      child: painter,
    );
  }
}

class _ArcanePainter extends CustomPainter {
  _ArcanePainter(this.time) : super(repaint: time);

  final ValueNotifier<double> time;

  static final _rng = Random(42);
  static final _embers = List.generate(
    70,
    (_) => (
      x: _rng.nextDouble(),
      speed: 0.02 + _rng.nextDouble() * 0.05,
      phase: _rng.nextDouble(),
      size: 0.8 + _rng.nextDouble() * 2.2,
      sway: _rng.nextDouble() * 2 * pi,
    ),
  );
  static final _dice = List.generate(
    9,
    (i) => (
      x: _rng.nextDouble(),
      y: _rng.nextDouble(),
      size: 28 + _rng.nextDouble() * 60,
      spin: (_rng.nextDouble() - 0.5) * 0.4,
      drift: 0.3 + _rng.nextDouble(),
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final rect = Offset.zero & size;

    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF120A24), HubColors.background, Color(0xFF1A0707)],
          stops: [0, 0.55, 1],
        ).createShader(rect),
    );

    // Névoas coloridas.
    void orb(double cx, double cy, double r, Color c) {
      final center = Offset(cx * size.width, cy * size.height);
      final radius = r * size.shortestSide;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [c, c.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    orb(0.25 + 0.08 * sin(t * 0.13), 0.35 + 0.06 * cos(t * 0.17), 0.75,
        HubColors.arcane.withValues(alpha: 0.30));
    orb(0.78 + 0.07 * cos(t * 0.11), 0.6 + 0.08 * sin(t * 0.09), 0.7,
        HubColors.ember.withValues(alpha: 0.20));
    orb(0.5 + 0.1 * sin(t * 0.07), 0.15, 0.5,
        HubColors.gold.withValues(alpha: 0.12));

    // Dados (d20) em contorno.
    final diePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = HubColors.gold.withValues(alpha: 0.16);
    for (final d in _dice) {
      final cx = d.x * size.width + sin(t * 0.2 * d.drift) * 30;
      final cy = (d.y * size.height + t * 6 * d.drift) % (size.height + 120) - 60;
      _drawD20(canvas, Offset(cx, cy), d.size, t * d.spin, diePaint);
    }

    // Brasas subindo.
    for (final e in _embers) {
      final prog = (e.phase + t * e.speed) % 1.0;
      final y = size.height * (1.05 - prog * 1.1);
      final x = e.x * size.width + sin(t * 0.8 + e.sway) * 18;
      final alpha = sin(prog * pi).clamp(0.0, 1.0) * 0.8;
      // Halo + núcleo (mais barato que MaskFilter.blur em cada brasa).
      final color = Color.lerp(HubColors.gold, HubColors.ember, e.phase)!;
      canvas.drawCircle(Offset(x, y), e.size * 2.4, Paint()..color = color.withValues(alpha: alpha * 0.18));
      canvas.drawCircle(Offset(x, y), e.size, Paint()..color = color.withValues(alpha: alpha));
    }

    // Vinheta.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 1.1,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.75)],
          stops: const [0.55, 1],
        ).createShader(rect),
    );
  }

  /// Desenha um d20 estilizado: hexágono externo, triângulo central e arestas.
  void _drawD20(Canvas canvas, Offset c, double r, double angle, Paint paint) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final outer = [
      for (var i = 0; i < 6; i++)
        Offset(r * cos(pi / 6 + i * pi / 3), r * sin(pi / 6 + i * pi / 3)),
    ];
    final inner = [
      for (var i = 0; i < 3; i++)
        Offset(0.55 * r * cos(-pi / 2 + i * 2 * pi / 3),
            0.55 * r * sin(-pi / 2 + i * 2 * pi / 3)),
    ];
    canvas.drawPath(Path()..addPolygon(outer, true), paint);
    canvas.drawPath(Path()..addPolygon(inner, true), paint);
    // Liga cada vértice interno aos três vértices externos mais próximos.
    const links = [
      [3, 4, 5],
      [5, 0, 1],
      [1, 2, 3],
    ];
    for (var i = 0; i < 3; i++) {
      for (final o in links[i]) {
        canvas.drawLine(inner[i], outer[o], paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ArcanePainter oldDelegate) => false;
}
