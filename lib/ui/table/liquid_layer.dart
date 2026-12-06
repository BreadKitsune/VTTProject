import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../table/table_map.dart';
import '../widgets/turn_clock.dart' show ClockTick;
import 'tile_textures.dart';

/// Camada animada dos líquidos, entre o chão e os muros. Fica numa camada de
/// desenho própria (RepaintBoundary): só ela é redesenhada a cada quadro.
class LiquidLayer extends StatelessWidget {
  const LiquidLayer({super.key, required this.map, required this.version});
  final TableMap map;
  final int version;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(child: CustomPaint(painter: LiquidPainter(map, version))),
      );
}

class LiquidPainter extends CustomPainter {
  LiquidPainter(this.map, this.version, {this.animate = true})
      : super(repaint: animate ? Listenable.merge([ClockTick.instance, TileTextures.instance]) : TileTextures.instance);
  final TableMap map;
  final int version;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    TileTextures.tints = map.tints;
    final t = animate ? DateTime.now().millisecondsSinceEpoch / 1000.0 % 3600 : 0.0;
    canvas.save();
    canvas.clipRect(map.pixelRect);
    for (final body in map.liquids) {
      paintLiquidBody(canvas, body, t);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant LiquidPainter old) => old.version != version || !identical(old.map, map);
}

/// Contorno de uma parte (pinceladas e rios viram traço grosso).
void _partShape(Canvas canvas, FloorShape f, Paint paint) {
  switch (f.kind) {
    case 'rect':
      if (f.pts.length >= 2) canvas.drawRect(Rect.fromPoints(f.pts[0], f.pts[1]), paint);
    case 'circle':
      if (f.pts.isNotEmpty) canvas.drawCircle(f.pts.first, f.r, paint);
    case 'stroke' || 'river':
      if (f.pts.length == 1) {
        canvas.drawCircle(f.pts.first, f.r, paint);
      } else {
        final path = Path()..moveTo(f.pts.first.dx, f.pts.first.dy);
        for (final p in f.pts.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(
          path,
          Paint()
            ..blendMode = paint.blendMode
            ..color = paint.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = f.r * 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    default:
      if (f.pts.length >= 3) canvas.drawPath(Path()..addPolygon(f.pts, true), paint);
  }
}

/// Desenha um corpo de líquido no instante [t] (segundos). As partes viram
/// uma máscara única (sem emendas nem transparência dobrada) e a textura
/// corre por cima: nos rios, seguindo cada trecho do primeiro ao último ponto
/// (correnteza); nos lagos, uma ondulação lenta em duas camadas.
void paintLiquidBody(Canvas canvas, LiquidBody body, double t, {double opacityScale = 1}) {
  final def = body.def;
  final bounds = body.bounds.inflate(4);
  if (bounds.isEmpty) return;
  final opacity = (def?.opacity ?? 1) * opacityScale;
  final flow = def?.flow ?? 1;
  canvas.saveLayer(bounds, Paint()..color = Colors.white.withValues(alpha: opacity));
  // Máscara: partes em branco; as de borracha recortam.
  final solid = Paint()..color = Colors.white;
  final cut = Paint()..blendMode = BlendMode.clear;
  for (final part in body.parts) {
    _partShape(canvas, part, part.tile.isEmpty ? cut : solid);
  }
  const world = 120.0;
  final s = world / 256;
  final img = TileTextures.instance.image(body.tile);
  if (img == null) {
    canvas.drawRect(bounds, Paint()..color = Color(def?.color ?? 0xFF2B5C8A)..blendMode = BlendMode.srcIn);
    canvas.restore();
    return;
  }
  // Base: ondulação lenta.
  final drift = Offset(sin(t * 0.35 * flow) * 7, cos(t * 0.27 * flow) * 6);
  canvas.drawRect(
    bounds,
    TileTextures.instance.movingPaint(body.tile,
        matrix: Matrix4.translationValues(drift.dx, drift.dy, 0)..scaleByDouble(s, s, 1, 1), blend: BlendMode.srcIn)!,
  );
  // Segunda camada mais clara, em outro compasso: brilho que se mexe.
  canvas.drawRect(
    bounds,
    TileTextures.instance.movingPaint(body.tile,
        matrix: Matrix4.translationValues(-drift.dy * 1.6 + 40, drift.dx * 1.4 + 17, 0)..scaleByDouble(s * 1.35, s * 1.35, 1, 1),
        opacity: 0.32)!,
  );
  // Rios: a textura corre ao longo de cada trecho e riscos de correnteza descem.
  for (final part in body.parts.where((p) => p.kind == 'river' && p.pts.length >= 2 && p.tile.isNotEmpty)) {
    _river(canvas, part, body.tile, t * flow, s);
  }
  canvas.restore();
}

void _river(Canvas canvas, FloorShape part, String tile, double t, double s) {
  final pts = part.pts;
  final r = part.r;
  final speed = 34.0;
  var cum = 0.0; // comprimento já percorrido: a textura continua de um trecho ao outro
  for (var i = 0; i + 1 < pts.length; i++) {
    final a = pts[i], b = pts[i + 1];
    final d = b - a;
    final len = d.distance;
    if (len < 1) continue;
    final at = cum;
    cum += len;
    final dir = d / len;
    final n = Offset(-dir.dy, dir.dx) * (r * 1.3);
    // Trechos se sobrepõem um pouco: sem frestas nas curvas (o que passa
    // da margem é cortado pela máscara do corpo).
    final ext = min(r * 0.6, 14.0);
    final quad = Path()
      ..addPolygon([a + n - dir * ext, b + n + dir * ext, b - n + dir * ext, a - n - dir * ext], true);
    canvas.save();
    canvas.clipPath(quad);
    final ang = atan2(dir.dy, dir.dx);
    final m = Matrix4.translationValues(a.dx, a.dy, 0)
      ..rotateZ(ang)
      // Correnteza do primeiro ponto para o último.
      ..translateByDouble(t * speed - at, 0, 0, 1)
      ..scaleByDouble(s, s, 1, 1);
    final p = TileTextures.instance.movingPaint(tile, matrix: m);
    if (p != null) canvas.drawRect(quad.getBounds(), p);
    canvas.restore();
  }
  // Riscos claros descendo o rio em três faixas.
  final streak = Paint()
    ..blendMode = BlendMode.srcATop
    ..color = Colors.white.withValues(alpha: 0.22)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round;
  for (final lane in const [-0.45, 0.0, 0.45]) {
    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final prev = pts[max(0, i - 1)], next = pts[min(pts.length - 1, i + 1)];
      var d = next - prev;
      if (d.distance < 0.01) d = const Offset(1, 0);
      final nn = Offset(-d.dy, d.dx) / d.distance;
      final q = pts[i] + nn * (lane * r);
      if (i == 0) {
        path.moveTo(q.dx, q.dy);
      } else {
        path.lineTo(q.dx, q.dy);
      }
    }
    const dash = 16.0, period = 46.0;
    final shift = (t * speed * 1.3 + lane * 23) % period;
    for (final metric in path.computeMetrics()) {
      for (var at = shift - period; at < metric.length; at += period) {
        final from = max(0.0, at), to = min(metric.length, at + dash);
        if (to > from) canvas.drawPath(metric.extractPath(from, to), streak);
      }
    }
  }
}

/// Junta [part] aos líquidos do mapa: corpos da mesma textura que ela toca
/// viram um só (com a parte nova no fim). Borracha recorta todos os corpos
/// que ela toca. Corpos que ficam vazios somem.
void addLiquidPart(TableMap map, FloorShape part, String tile, String newId) {
  final pb = part.bounds;
  bool touches(LiquidBody b) {
    if (!b.bounds.overlaps(pb)) return false;
    // Amostra a parte nova: algum ponto dentro do corpo?
    for (final p in _samples(part)) {
      if (b.contains(p)) return true;
    }
    // Ou o corpo dentro da parte nova (parte grande cobrindo um lago).
    for (final bp in b.parts.where((x) => x.tile.isNotEmpty)) {
      for (final p in _samples(bp)) {
        if (part.contains(p)) return true;
      }
    }
    return false;
  }

  if (part.tile.isEmpty) {
    for (final b in map.liquids.where(touches).toList()) {
      b.parts.add(part);
    }
    map.liquids.removeWhere((b) => !_hasArea(b));
    return;
  }
  final hits = map.liquids.where((b) => b.tile == tile && touches(b)).toList();
  if (hits.isEmpty) {
    map.liquids.add(LiquidBody(id: newId, tile: tile, parts: [part]));
    return;
  }
  final first = hits.first;
  for (final other in hits.skip(1)) {
    first.parts.addAll(other.parts);
    map.liquids.remove(other);
  }
  first.parts.add(part);
}

Iterable<Offset> _samples(FloorShape f) sync* {
  final b = f.bounds;
  if (b.isEmpty) return;
  if (f.isStroke) {
    yield* f.pts;
    for (var i = 0; i + 1 < f.pts.length; i++) {
      yield (f.pts[i] + f.pts[i + 1]) / 2;
    }
  }
  for (var j = 0; j <= 6; j++) {
    for (var i = 0; i <= 6; i++) {
      final p = Offset(b.left + b.width * i / 6, b.top + b.height * j / 6);
      if (f.contains(p)) yield p;
    }
  }
}

bool _hasArea(LiquidBody b) {
  for (final part in b.parts.where((p) => p.tile.isNotEmpty)) {
    for (final p in _samples(part)) {
      if (b.contains(p)) return true;
    }
  }
  return false;
}

/// Miniatura animada? Não: só a cor média (lista de mapas).
ui.Color liquidColor(String tile) => Color(tileDef(tile)?.color ?? 0xFF2B5C8A);
