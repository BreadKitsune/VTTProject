import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Roda de cores RGB (matiz em volta, saturação do centro para fora) com
/// barra de brilho. Toque ou arraste na roda para escolher.
class ColorWheel extends StatefulWidget {
  const ColorWheel({super.key, required this.color, required this.onChanged, this.size = 200});
  final Color color;
  final ValueChanged<Color> onChanged;
  final double size;

  @override
  State<ColorWheel> createState() => _ColorWheelState();
}

class _ColorWheelState extends State<ColorWheel> {
  late HSVColor _hsv = HSVColor.fromColor(widget.color.withValues(alpha: 1));

  void _pick(Offset local) {
    final r = widget.size / 2;
    final d = local - Offset(r, r);
    final hue = (atan2(d.dy, d.dx) * 180 / pi + 360) % 360;
    final sat = (d.distance / r).clamp(0.0, 1.0);
    setState(() => _hsv = _hsv.withHue(hue).withSaturation(sat));
    widget.onChanged(_hsv.toColor());
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(
        onPanDown: (d) => _pick(d.localPosition),
        onPanUpdate: (d) => _pick(d.localPosition),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(painter: _WheelPainter(_hsv)),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        const Icon(Icons.brightness_6, size: 18),
        Expanded(
          child: Slider(
            value: _hsv.value,
            onChanged: (v) {
              setState(() => _hsv = _hsv.withValue(v));
              widget.onChanged(_hsv.toColor());
            },
          ),
        ),
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(color: _hsv.toColor(), shape: BoxShape.circle, border: Border.all(color: Colors.white54)),
        ),
      ]),
    ]);
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.hsv);
  final HSVColor hsv;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const SweepGradient(colors: [
          Color(0xFFFF0000),
          Color(0xFFFFFF00),
          Color(0xFF00FF00),
          Color(0xFF00FFFF),
          Color(0xFF0000FF),
          Color(0xFFFF00FF),
          Color(0xFFFF0000),
        ]).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()..shader = const RadialGradient(colors: [Colors.white, Color(0x00FFFFFF)]).createShader(rect),
    );
    // Brilho escolhido escurece a roda inteira.
    canvas.drawCircle(c, r, Paint()..color = Colors.black.withValues(alpha: 1 - hsv.value));
    final a = hsv.hue * pi / 180;
    final p = c + Offset(cos(a), sin(a)) * (hsv.saturation * r);
    canvas.drawCircle(p, 8, Paint()..color = hsv.toColor());
    canvas.drawCircle(
        p,
        8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) => old.hsv != hsv;
}
