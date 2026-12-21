import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'world_map.dart';

// ------------------------------------------------------------ Extras do planeta

/// Luas do planeta: `[{primary, secondary, seed}]`.
List<Map<String, dynamic>> moonsOf(Map p) =>
    ((p['moons'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();

/// Planeta com anéis, cinturão de meteoritos ou luas?
bool hasExtras(Map p) =>
    ((p['kind'] as String?) ?? 'planet') == 'planet' &&
    (p['ring'] == true || p['belt'] == true || ((p['moons'] as List?)?.isNotEmpty ?? false));

/// Ponto celeste com os extras girando em volta (anéis, luas, cinturão).
/// O que passa atrás do planeta é desenhado antes dele; o da frente, depois.
class OrbitingBody extends StatefulWidget {
  const OrbitingBody({super.key, required this.point, this.resolve});
  final Map<String, dynamic> point;
  final String? Function(String?)? resolve;

  @override
  State<OrbitingBody> createState() => _OrbitingBodyState();
}

class _OrbitingBodyState extends State<OrbitingBody> with SingleTickerProviderStateMixin {
  /// Um minuto por volta completa: todos os períodos dividem 60 s.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 60));

  void _sync() {
    if (hasExtras(widget.point)) {
      if (!_c.isAnimating) _c.repeat();
    } else if (_c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _sync();
    final body = CelestialBody(point: widget.point, resolve: widget.resolve);
    if (!hasExtras(widget.point)) return body;
    return Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
      IgnorePointer(child: CustomPaint(painter: PlanetExtrasPainter(widget.point, _c, front: false))),
      body,
      IgnorePointer(child: CustomPaint(painter: PlanetExtrasPainter(widget.point, _c, front: true))),
    ]);
  }
}

final Map<String, ui.Image> _moonCache = {};

/// Superfície da lua gerada como a dos planetas (ruído), guardada em imagem.
ui.Image moonImage(int primary, int secondary, int seed) => _moonCache.putIfAbsent('$primary/$secondary/$seed', () {
      final rec = ui.PictureRecorder();
      PlanetPainter(primary: Color(primary), secondary: Color(secondary), seed: seed).paint(Canvas(rec), const Size(48, 48));
      return rec.endRecording().toImageSync(48, 48);
    });

/// Raios (em raios do planeta) de cada extra: anel, luas e cinturão, de
/// dentro para fora, sem se sobrepor.
({double ringIn, double ringOut, double moon0, double moonStep, double beltIn, double beltOut}) extrasLayout(Map p) {
  final ring = p['ring'] == true;
  final moons = (p['moons'] as List?)?.length ?? 0;
  final moon0 = ring ? 2.15 : 1.55;
  const step = 0.42;
  final beltIn = moons > 0 ? moon0 + (moons - 1) * step + 0.4 : (ring ? 2.15 : 1.5);
  return (ringIn: 1.35, ringOut: 1.95, moon0: moon0, moonStep: step, beltIn: beltIn, beltOut: beltIn + 0.55);
}

/// Até onde os extras vão, em raios do planeta (para caber nas prévias).
double extrasExtent(Map p) {
  if (!hasExtras(p)) return 1;
  final lay = extrasLayout(p);
  final moons = (p['moons'] as List?)?.length ?? 0;
  if (p['belt'] == true) return lay.beltOut + 0.1;
  if (moons > 0) return lay.moon0 + (moons - 1) * lay.moonStep + 0.3;
  return lay.ringOut + 0.05;
}

/// Prévia do ponto celeste com os extras cabendo em [box].
Widget celestialPreview(Map<String, dynamic> p, double box, {String? Function(String?)? resolve}) {
  final d = box / extrasExtent(p);
  return SizedBox(
    width: box,
    height: box,
    child: Center(child: SizedBox(width: d, height: d, child: OrbitingBody(point: p, resolve: resolve))),
  );
}

const _moonPeriods = [10.0, 12.0, 15.0, 20.0, 30.0, 60.0];

class PlanetExtrasPainter extends CustomPainter {
  PlanetExtrasPainter(this.point, this.anim, {required this.front}) : super(repaint: anim);
  final Map<String, dynamic> point;
  final Animation<double> anim;

  /// Metade da frente (passa por cima do planeta) ou de trás.
  final bool front;

  /// Achatamento das órbitas (vistas de lado).
  static const flat = 0.32;

  @override
  void paint(Canvas canvas, Size size) {
    final p = point;
    final r = size.shortestSide / 2;
    final seed = (p['seed'] as num?)?.toInt() ?? 1;
    final t = anim.value * 60;
    final lay = extrasLayout(p);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate((Random(seed).nextDouble() - 0.5) * 0.9);
    Offset orbit(double a, double phi) => Offset(a * cos(phi), a * flat * sin(phi));
    bool mine(double phi) => (sin(phi) > 0) == front;

    // Anéis: faixas concêntricas; a metade de cima fica atrás do planeta.
    if (p['ring'] == true) {
      final color = Color((p['ringColor'] as num?)?.toInt() ?? 0xFFC2A66B);
      final rnd = Random(seed * 7 + 3);
      canvas.save();
      final big = r * 4;
      canvas.clipRect(front ? Rect.fromLTRB(-big, 0, big, big) : Rect.fromLTRB(-big, -big, big, 0));
      const bands = 6;
      for (var i = 0; i < bands; i++) {
        final a = r * (lay.ringIn + (lay.ringOut - lay.ringIn) * (i + 0.5) / bands);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: a * 2, height: a * 2 * flat),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * (lay.ringOut - lay.ringIn) / bands * 0.9
            ..color = Color.lerp(color, Colors.white, rnd.nextDouble() * 0.3)!.withValues(alpha: 0.25 + rnd.nextDouble() * 0.4),
        );
      }
      canvas.restore();
      // Grumos mais claros dão a ideia do anel girando.
      final glint = Paint()..color = Colors.white.withValues(alpha: 0.55);
      for (var i = 0; i < 6; i++) {
        final phi = i * pi / 3 + rnd.nextDouble() + t * 2 * pi / 30;
        if (!mine(phi)) continue;
        final a = r * (lay.ringIn + (lay.ringOut - lay.ringIn) * rnd.nextDouble());
        canvas.drawCircle(orbit(a, phi), max(0.8, r * 0.04), glint);
      }
    }

    // Cinturão de meteoritos: pedrinhas em volta, as de dentro mais rápidas.
    if (p['belt'] == true) {
      final color = Color((p['beltColor'] as num?)?.toInt() ?? 0xFF9E9E9E);
      final rnd = Random(seed * 31 + 7);
      final paint = Paint();
      final mid = (lay.beltIn + lay.beltOut) / 2;
      for (var i = 0; i < 110; i++) {
        final k = lay.beltIn + (lay.beltOut - lay.beltIn) * rnd.nextDouble();
        final phi0 = rnd.nextDouble() * 2 * pi;
        final rock = (0.5 + rnd.nextDouble() * 1.1) * max(1, r / 22);
        final shade = rnd.nextDouble();
        final phi = phi0 + t * 2 * pi / 60 * (k < mid ? 2 : 1);
        if (!mine(phi)) continue;
        paint.color = Color.lerp(color, shade > 0.5 ? Colors.white : Colors.black, (shade - 0.5).abs() * 0.7)!;
        canvas.drawCircle(orbit(r * k, phi), rock, paint);
      }
    }

    // Luas: cada uma na sua órbita e no seu ritmo.
    final moons = moonsOf(p);
    for (var i = 0; i < moons.length; i++) {
      final m = moons[i];
      final ms = (m['seed'] as num?)?.toInt() ?? i + 1;
      final rnd = Random(ms);
      final phi = rnd.nextDouble() * 2 * pi + t * 2 * pi / _moonPeriods[i % _moonPeriods.length];
      if (!mine(phi)) continue;
      final rad = r * (0.17 + rnd.nextDouble() * 0.1);
      final at = orbit(r * (lay.moon0 + i * lay.moonStep), phi);
      final img = moonImage((m['primary'] as num?)?.toInt() ?? 0xFF9E9E9E, (m['secondary'] as num?)?.toInt() ?? 0xFF6B4F34, ms);
      final dst = Rect.fromCircle(center: at, radius: rad);
      canvas.save();
      canvas.clipPath(Path()..addOval(dst));
      canvas.drawImageRect(img, const Rect.fromLTWH(0, 0, 48, 48), dst, Paint()..filterQuality = FilterQuality.medium);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PlanetExtrasPainter old) => true;
}

// ------------------------------------------------------------ Setores

/// Cores dos setores (vivas, para brilhar no preto).
const sectorColors = [
  0xFF5CE1E6,
  0xFF39FF6A,
  0xFFFFD54F,
  0xFFFF6B3D,
  0xFFFF4B8B,
  0xFFB388FF,
  0xFF4D8BFF,
  0xFFFFFFFF,
];

Offset _starPos(Map p) =>
    Offset(((p['x'] as num?) ?? 0.5) * starSpace.width, ((p['y'] as num?) ?? 0.5) * starSpace.height);

/// Cantos do setor em pixels do mapa estelar.
List<Offset> sectorPoints(Map sector) => [
      for (final e in ((sector['points'] as List?) ?? const []))
        if (e is List && e.length >= 2) Offset((e[0] as num) * starSpace.width, (e[1] as num) * starSpace.height),
    ];

/// Partes recortadas do setor (por setores que cortaram o espaço dele).
List<List<Offset>> sectorCuts(Map sector) => [
      for (final c in ((sector['cut'] as List?) ?? const []))
        if (c is List)
          [
            for (final e in c)
              if (e is List && e.length >= 2) Offset((e[0] as num) * starSpace.width, (e[1] as num) * starSpace.height),
          ],
    ];

/// Área do setor: contorno menos os recortes (null sem contorno fechado).
Path? sectorPath(Map sector) {
  final pts = sectorPoints(sector);
  if (pts.length < 3) return null;
  var path = Path()..addPolygon(pts, true);
  for (final c in sectorCuts(sector)) {
    if (c.length >= 3) path = Path.combine(PathOperation.difference, path, Path()..addPolygon(c, true));
  }
  return path;
}

bool sectorContains(Map sector, Offset pos) => sectorPath(sector)?.contains(pos) ?? false;

/// Área aproximada (px²) de um caminho, somando os contornos.
double pathArea(Path p) {
  var area = 0.0;
  for (final m in p.computeMetrics()) {
    final n = max(8, (m.length / 6).ceil());
    final pts = [for (var i = 0; i < n; i++) m.getTangentForOffset(m.length * i / n)!.position];
    var a = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final p1 = pts[i], p2 = pts[(i + 1) % pts.length];
      a += p1.dx * p2.dy - p2.dx * p1.dy;
    }
    area += a / 2; // furos vêm no sentido contrário e descontam
  }
  return area.abs();
}

/// Ferramenta de desenho de setor: 'poly' (cantos), 'rect', 'circle' ou
/// 'semi' (semicírculo). As formas de dois cliques viram polígono.
final sectorTool = ValueNotifier<String>('poly');

/// Ímã: encaixa o clique nos cantos/bordas dos outros setores.
final sectorSnap = ValueNotifier<bool>(true);

/// Primeiro clique das formas de dois cliques.
final sectorAnchor = ValueNotifier<Offset?>(null);

List<Offset> _vertsOf(Map s) => [...sectorPoints(s), for (final c in sectorCuts(s)) ...c];

/// Encaixa o ponto (px) no canto mais perto dos outros setores; senão, na
/// borda mais perto. Raio de 1,5% da largura do mapa.
Offset snapSectorPoint(WorldState w, Map sector, Offset p) {
  const r = 36.0;
  Offset? best;
  var bd = r;
  for (final s in w.sectors) {
    if (identical(s, sector)) continue;
    for (final v in _vertsOf(s)) {
      final d = (v - p).distance;
      if (d < bd) (best, bd) = (v, d);
    }
  }
  if (best != null) return best;
  bd = r * 0.7;
  for (final s in w.sectors) {
    if (identical(s, sector)) continue;
    for (final ring in [sectorPoints(s), ...sectorCuts(s)]) {
      for (var i = 0; i < ring.length && ring.length >= 2; i++) {
        final a = ring[i], b = ring[(i + 1) % ring.length], ab = b - a;
        final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
        if (len2 == 0) continue;
        final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
        final q = a + ab * t;
        final d = (q - p).distance;
        if (d < bd) (best, bd) = (q, d);
      }
    }
  }
  return best ?? p;
}

/// Entre dois cantos do mesmo setor vizinho, segue a borda dele pelo lado
/// mais curto (os dois setores ficam colados, sem vão).
List<Offset> _followBorder(WorldState w, Map sector, Offset from, Offset to) {
  for (final s in w.sectors) {
    if (identical(s, sector)) continue;
    final ring = sectorPoints(s);
    final i = ring.indexOf(from), j = ring.indexOf(to);
    if (i < 0 || j < 0 || i == j) continue;
    final n = ring.length;
    final fwd = [for (var k = (i + 1) % n; k != j; k = (k + 1) % n) ring[k]];
    final back = [for (var k = (i - 1 + n) % n; k != j; k = (k - 1 + n) % n) ring[k]];
    double len(List<Offset> mid) {
      final all = [from, ...mid, to];
      var d = 0.0;
      for (var k = 0; k + 1 < all.length; k++) {
        d += (all[k + 1] - all[k]).distance;
      }
      return d;
    }

    return len(fwd) <= len(back) ? fwd : back;
  }
  return const [];
}

List<double> _norm(Offset p) => [p.dx / starSpace.width, p.dy / starSpace.height];

/// Clique no mapa desenhando o setor (`norm` de 0 a 1). Devolve true quando
/// a forma ficou pronta (retângulo, círculo e semicírculo fecham no 2º clique).
bool addSectorPoint(WorldState w, Map<String, dynamic> sector, Offset norm) {
  var p = Offset(norm.dx * starSpace.width, norm.dy * starSpace.height);
  if (sectorSnap.value) p = snapSectorPoint(w, sector, p);
  final tool = sectorTool.value;
  if (tool == 'poly') {
    final pts = sectorPoints(sector);
    final mid = pts.isEmpty ? const <Offset>[] : _followBorder(w, sector, pts.last, p);
    sector['points'] = [for (final q in [...pts, ...mid, p]) _norm(q)];
    return false;
  }
  final a = sectorAnchor.value;
  if (a == null) {
    sectorAnchor.value = p;
    return false;
  }
  sectorAnchor.value = null;
  if ((p - a).distance < 4) return false;
  sector['points'] = [for (final q in sectorShape(tool, a, p)) _norm(q)];
  sector.remove('cut');
  return true;
}

/// Contorno das formas de dois cliques, em px: retângulo (cantos opostos),
/// círculo (centro e borda) e semicírculo (meio do lado reto e topo do arco).
List<Offset> sectorShape(String tool, Offset a, Offset b) {
  switch (tool) {
    case 'rect':
      return [a, Offset(b.dx, a.dy), b, Offset(a.dx, b.dy)];
    case 'circle':
      final r = (b - a).distance;
      return [for (var i = 0; i < 48; i++) a + Offset.fromDirection(2 * pi * i / 48, r)];
    default:
      final r = (b - a).distance, th = (b - a).direction;
      return [for (var i = 0; i <= 24; i++) a + Offset.fromDirection(th - pi / 2 + pi * i / 24, r)];
  }
}

/// Depois de desenhar: se o setor novo invade outro, o mestre escolhe quem
/// corta quem, ou remove o novo (setores nunca ficam uns sobre os outros).
/// Devolve true se mudou algo.
Future<bool> resolveSectorOverlap(BuildContext context, WorldState w, Map<String, dynamic> sector) async {
  final mine = sectorPath(sector);
  if (mine == null) return false;
  final hits = [
    for (final o in w.sectors)
      if (!identical(o, sector))
        if (sectorPath(o) case final op?)
          if (pathArea(Path.combine(PathOperation.intersect, mine, op)) > 40) o,
  ];
  if (hits.isEmpty) return false;
  final s = context.strings;
  final choice = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('sector.overlap')),
      content: Text(s.t('sector.overlapBody', {'a': '${sector['name'] ?? ''}', 'b': hits.map((o) => '${o['name'] ?? ''}').join(', ')})),
      actions: [
        TextButton(
          key: const ValueKey('sector-ov-remove'),
          onPressed: () => Navigator.pop(ctx, 'remove'),
          child: Text(s.t('sector.removeNew'), style: const TextStyle(color: HubColors.ember)),
        ),
        OutlinedButton(key: const ValueKey('sector-ov-old'), onPressed: () => Navigator.pop(ctx, 'old'), child: Text(s.t('sector.oldCuts'))),
        FilledButton(key: const ValueKey('sector-ov-new'), onPressed: () => Navigator.pop(ctx, 'new'), child: Text(s.t('sector.newCuts'))),
      ],
    ),
  );
  applySectorOverlap(w, sector, hits, choice ?? 'remove');
  return true;
}

/// Aplica a escolha: 'new' (o novo corta os antigos), 'old' (os antigos
/// cortam o novo) ou 'remove' (tira o novo). Setor que fica sem área sai.
void applySectorOverlap(WorldState w, Map<String, dynamic> sector, List<Map<String, dynamic>> hits, String choice) {
  List<List<double>> outline(Map s) => [for (final p in sectorPoints(s)) _norm(p)];
  bool empty(Map s) => pathArea(sectorPath(s) ?? Path()) < 40;
  switch (choice) {
    case 'new':
      for (final o in hits) {
        o['cut'] = [...((o['cut'] as List?) ?? const []), outline(sector)];
        if (empty(o)) w.sectors.remove(o);
      }
    case 'old':
      sector['cut'] = [...((sector['cut'] as List?) ?? const []), for (final o in hits) outline(o)];
      if (empty(sector)) w.sectors.remove(sector);
    default:
      w.sectors.remove(sector);
  }
}

/// Setor no ponto (o de cima, se houver mais de um).
Map<String, dynamic>? sectorAt(WorldState w, Offset pos) =>
    w.sectors.reversed.where((s) => sectorContains(s, pos)).firstOrNull;

/// Corpos celestes dentro do setor.
List<Map<String, dynamic>> sectorBodies(WorldState w, Map sector) =>
    [for (final p in w.planets) if (sectorContains(sector, _starPos(p))) p];

/// Setores: contorno brilhante na cor escolhida e faixas na diagonal
/// (de cima à esquerda para baixo à direita) descendo devagar por dentro.
class SectorPainter extends CustomPainter {
  SectorPainter({required this.world, required this.anim, this.highlighted, this.drawing}) : super(repaint: anim);
  final WorldState world;
  final Animation<double> anim;
  final String? highlighted;
  final String? drawing;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value * 60;
    for (final s in world.sectors) {
      final pts = sectorPoints(s);
      if (pts.isEmpty) continue;
      final color = Color((s['color'] as num?)?.toInt() ?? sectorColors.first);
      final hi = s['id'] == highlighted;
      final draw = s['id'] == drawing;
      if (pts.length >= 3) {
        final path = sectorPath(s)!;
        final b = path.getBounds();
        canvas.save();
        canvas.clipPath(path);
        canvas.drawPath(path, Paint()..color = color.withValues(alpha: hi ? 0.10 : 0.04));
        const gap = 36.0;
        final shift = (t * 18) % gap;
        final stripe = Paint()
          ..strokeWidth = 11
          ..color = color.withValues(alpha: hi ? 0.2 : 0.09);
        // Faixas x − y = q; descer (y cresce) é q diminuindo.
        for (var q = b.left - b.bottom - gap * 2 - shift; q < b.right - b.top + gap; q += gap) {
          canvas.drawLine(Offset(q + b.top, b.top), Offset(q + b.bottom, b.bottom), stripe);
        }
        canvas.restore();
        final pulse = 0.85 + 0.15 * sin(t * 2.2);
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = hi ? 14 : 8
            ..color = color.withValues(alpha: (hi ? 0.75 : 0.45) * pulse)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, hi ? 8 : 5),
        );
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = hi ? 3 : 2
            ..color = color,
        );
        final tp = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: '${s['name'] ?? ''}',
            style: TextStyle(
                fontSize: hi ? 18 : 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: color.withValues(alpha: hi ? 1 : 0.8),
                shadows: const [Shadow(blurRadius: 6)]),
          ),
        )..layout();
        tp.paint(canvas, Offset(b.center.dx - tp.width / 2, b.top + 8));
      } else {
        canvas.drawPoints(ui.PointMode.polygon, pts, Paint()
          ..strokeWidth = 2
          ..color = color);
      }
      if (draw) {
        for (final p in pts) {
          canvas.drawCircle(p, 5, Paint()..color = color);
        }
      } else if (drawing != null) {
        // Cantos dos outros setores: pontos de encaixe para o setor novo.
        for (final p in _vertsOf(s)) {
          canvas.drawCircle(p, 4, Paint()..color = Colors.white.withValues(alpha: 0.7));
          canvas.drawCircle(p, 4, Paint()
            ..style = PaintingStyle.stroke
            ..color = color);
        }
      }
    }
    final anchor = sectorAnchor.value;
    if (drawing != null && anchor != null) canvas.drawCircle(anchor, 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant SectorPainter old) => true;
}

/// Descrição do setor e os corpos celestes dentro dele.
Future<void> showSectorInfo(BuildContext context, WorldState w, Map<String, dynamic> sector,
    {String? Function(String?)? resolve}) {
  final s = context.strings;
  final color = Color((sector['color'] as num?)?.toInt() ?? sectorColors.first);
  final bodies = sectorBodies(w, sector);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        Container(width: 14, height: 14, decoration: BoxDecoration(color: color, shape: BoxShape.circle, boxShadow: [BoxShadow(color: color, blurRadius: 8)])),
        const SizedBox(width: 8),
        Expanded(child: Text('${sector['name'] ?? ''}')),
      ]),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if ((sector['description'] as String?)?.isNotEmpty ?? false) Text('${sector['description']}'),
            SectionTitle(s.t('world.sectorBodies')),
            if (bodies.isEmpty)
              Text(s.t('world.sectorEmpty'), style: const TextStyle(color: HubColors.textMuted))
            else
              for (final p in bodies)
                ListTile(
                  key: ValueKey('sector-body-${p['id']}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(width: 28, height: 28, child: CelestialBody(point: p, resolve: resolve)),
                  title: Text('${p['name'] ?? ''}'),
                  subtitle: Text(s.t('world.kind.${(p['kind'] as String?) ?? 'planet'}')),
                  onTap: () => showPlanetInfo(ctx, p, resolve: resolve),
                ),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}
