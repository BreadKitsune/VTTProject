import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../table/table_map.dart';
import 'table_painter.dart' show cellSize;

/// Escuridão mágica e névoa por cima do mapa: casas pretas (escuridão) ou
/// cinzentas (névoa) com fumaça se mexendo. Casas que quem olha enxerga
/// (visão do diabo/verdadeira, ou a casa ao lado) ficam translúcidas; o
/// mestre fora da visão de jogador vê tudo meio transparente.
class MagicFxLayer extends StatefulWidget {
  const MagicFxLayer({super.key, required this.map, required this.version, this.visible, this.dm = false});
  final TableMap map;
  final int version;

  /// Casas vistas agora (null = sem névoa de guerra).
  final Set<int>? visible;
  final bool dm;

  @override
  State<MagicFxLayer> createState() => _MagicFxLayerState();
}

class _MagicFxLayerState extends State<MagicFxLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(painter: _FxPainter(widget.map, widget.visible, widget.dm, _t)),
      );
}

class _FxPainter extends CustomPainter {
  _FxPainter(this.map, this.visible, this.dm, this.t) : super(repaint: t);
  final TableMap map;
  final Set<int>? visible;
  final bool dm;
  final Animation<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = t.value * 2 * pi;
    void layer(Map<int, int> cells, Color base, Color smoke) {
      if (cells.isEmpty) return;
      final fill = Paint();
      final puff = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      for (final k in cells.keys) {
        final x = k % map.width, y = k ~/ map.width;
        if (!map.inside(x, y)) continue;
        final seen = dm || (visible?.contains(k) ?? true);
        final a = dm ? 0.55 : (seen ? 0.45 : 1.0);
        final r = Rect.fromLTWH(x * cellSize, y * cellSize, cellSize + 0.5, cellSize + 0.5);
        fill.color = base.withValues(alpha: a);
        if (map.hex) {
          canvas.drawPath(Path()..addPolygon(map.polygon(x, y), true), fill);
        } else {
          canvas.drawRect(r, fill);
        }
        // Fumaça: três nuvens por casa girando devagar, cada casa num ritmo.
        final seed = (x * 73856093) ^ (y * 19349663);
        for (var i = 0; i < 3; i++) {
          final s = ((seed >> (i * 5)) & 31) / 31.0;
          final ang = phase * (0.6 + s * 0.6) + i * 2.1 + s * 6;
          final c = r.center + Offset(cos(ang), sin(ang * 0.8)) * cellSize * (0.18 + s * 0.12);
          puff.color = smoke.withValues(alpha: (seen ? 0.18 : 0.32) * (0.6 + 0.4 * sin(phase + s * 9).abs()));
          canvas.drawCircle(c, cellSize * (0.32 + s * 0.12), puff);
        }
      }
    }

    layer(map.darkCells, Colors.black, const Color(0xFF5A5470));
    layer(map.fogCells, const Color(0xFF8A9098), const Color(0xFFE4E8EE));
    // Gelo: chão azul claro com brilho, sem tapar a visão.
    if (map.iceCells.isNotEmpty) {
      final ice = Paint()..color = const Color(0xFFBFE6FF).withValues(alpha: 0.35);
      final glint = Paint()..color = Colors.white.withValues(alpha: 0.5 + 0.4 * sin(phase));
      final cs = cellSize;
      for (final k in map.iceCells.keys) {
        final x = k % map.width, y = k ~/ map.width;
        if (!map.inside(x, y)) continue;
        final r = Rect.fromLTWH(x * cs, y * cs, cs, cs);
        if (map.hex) {
          canvas.drawPath(Path()..addPolygon(map.polygon(x, y), true), ice);
        } else {
          canvas.drawRect(r, ice);
        }
        canvas.drawCircle(r.topLeft + Offset(cs * 0.3, cs * 0.3), cs * 0.05, glint);
        canvas.drawCircle(r.topLeft + Offset(cs * 0.7, cs * 0.6), cs * 0.04, glint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FxPainter old) => true;
}
