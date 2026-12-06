import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../table/table_map.dart';
import 'view_cull.dart';

/// Fundo de espaço que aparece nos buracos do tile "Vazio": três camadas de
/// estrelas que flutuam devagar e se movem em parallax quando a mesa é
/// arrastada ou ampliada (as de longe andam menos que o mapa). Só desenha a
/// parte na tela, e só anima enquanto algum "Vazio" está à vista.
class SpaceBackdrop extends StatefulWidget {
  const SpaceBackdrop({super.key, required this.viewport, required this.map});
  final TableViewport viewport;
  final TableMap map;

  @override
  State<SpaceBackdrop> createState() => _SpaceBackdropState();
}

class _SpaceBackdropState extends State<SpaceBackdrop> {
  late GatedTick _tick = GatedTick(widget.viewport.transform, _onScreen);

  bool _onScreen() {
    final v = widget.viewport.scene();
    return widget.map.floors.any((f) => f.tile == spaceTile && (v == null || f.bounds.overlaps(v)));
  }

  @override
  void didUpdateWidget(covariant SpaceBackdrop old) {
    super.didUpdateWidget(old);
    if (old.viewport != widget.viewport) {
      _tick.dispose();
      _tick = GatedTick(widget.viewport.transform, _onScreen);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tick.recheck());
    }
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(child: CustomPaint(painter: _SpacePainter(widget.viewport, _tick))),
  );
}

class _Star {
  const _Star(this.p);
  final Offset p;
}

class _SpacePainter extends CustomPainter {
  _SpacePainter(this.viewport, Listenable tick) : super(repaint: Listenable.merge([tick, viewport.transform]));
  final TableViewport viewport;
  TransformationController get transform => viewport.transform;

  /// Profundidade de cada camada: quanto ela acompanha o mapa (1 = junto).
  static const _depth = [0.15, 0.35, 0.6];
  static const _drift = [Offset(2, 0.6), Offset(5, 1.5), Offset(9, 2.5)]; // px/s
  static const _density = [1 / 2600.0, 1 / 5200.0, 1 / 11000.0];
  static const _size = [1.4, 2.2, 3.2]; // diâmetro
  static const _tile = 1024.0; // as estrelas se repetem a cada 1024 px

  static final List<List<_Star>> _layers = _build();

  static List<List<_Star>> _build() {
    final rnd = Random(424242);
    return [
      for (var l = 0; l < 3; l++)
        [
          for (var i = 0; i < (_tile * _tile * _density[l]).round(); i++)
            _Star(Offset(rnd.nextDouble() * _tile, rnd.nextDouble() * _tile)),
        ],
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final view = viewport.scene(margin: 8);
    // Só a parte da mesa que está na tela.
    final rect = view == null ? full : full.intersect(view);
    if (rect.isEmpty) return;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(full.center, size.longestSide * 0.7, const [
          Color(0xFF111432),
          Color(0xFF05060F),
        ]),
    );
    canvas.save();
    canvas.clipRect(rect);
    final m = transform.value;
    final scale = max(0.01, m.getMaxScaleOnAxis());
    final t = Offset(m.storage[12], m.storage[13]);
    final sec = DateTime.now().millisecondsSinceEpoch / 1000.0;
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var l = 0; l < 3; l++) {
      // Posição na tela = escala·local + translação; para a estrela andar só
      // [depth] do que o mapa anda, desloca o local por -t·(1-depth)/escala.
      final shift = -t * (1 - _depth[l]) / scale + _drift[l] * (sec % 100000);
      final ox = shift.dx % _tile, oy = shift.dy % _tile;
      // 4 grupos que cintilam fora de fase: uma chamada de desenho por grupo.
      final groups = List.generate(4, (_) => <double>[]);
      final stars = _layers[l];
      for (var i = 0; i < stars.length; i++) {
        final g = groups[i & 3];
        // Primeira repetição da estrela a partir da borda visível.
        final sx = (stars[i].p.dx + ox) % _tile;
        final sy = (stars[i].p.dy + oy) % _tile;
        var x = sx + ((rect.left - sx) / _tile).ceilToDouble() * _tile;
        while (x < rect.right) {
          var y = sy + ((rect.top - sy) / _tile).ceilToDouble() * _tile;
          while (y < rect.bottom) {
            g
              ..add(x)
              ..add(y);
            y += _tile;
          }
          x += _tile;
        }
      }
      paint.strokeWidth = _size[l];
      for (var gi = 0; gi < 4; gi++) {
        final tw = 0.55 + 0.45 * sin(sec * (0.8 + l * 0.4) + gi * pi / 2);
        paint.color = Colors.white.withValues(alpha: (0.35 + l * 0.2) * tw);
        canvas.drawRawPoints(ui.PointMode.points, Float32List.fromList(groups[gi]), paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SpacePainter old) => old.viewport != viewport;
}
