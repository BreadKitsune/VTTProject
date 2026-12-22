import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';

/// Formas desenhadas sobre um mapa (setores do mapa estelar, zonas do
/// mapa-mundi e dos mapas dentro das zonas): contorno com cantos de 0 a 1
/// (`points: [[x, y]]`) e recortes (`cut: [[[x, y]]]`).
///
/// [space] é o tamanho do mapa em pixels: as contas (ímã, áreas, formas de
/// dois cliques) usam pixels, e o que fica salvo é de 0 a 1.
class ShapeSet {
  const ShapeSet(this.items, this.space);
  final List<Map<String, dynamic>> items;
  final Size space;

  Offset px(Object? x, Object? y) => Offset(((x as num?) ?? 0.5) * space.width, ((y as num?) ?? 0.5) * space.height);
  List<double> norm(Offset p) => [p.dx / space.width, p.dy / space.height];

  /// Cantos da forma em pixels.
  List<Offset> points(Map s) => [
        for (final e in ((s['points'] as List?) ?? const []))
          if (e is List && e.length >= 2) px(e[0], e[1]),
      ];

  /// Partes recortadas da forma (por outras que cortaram o espaço dela).
  List<List<Offset>> cuts(Map s) => [
        for (final c in ((s['cut'] as List?) ?? const []))
          if (c is List) [for (final e in c) if (e is List && e.length >= 2) px(e[0], e[1])],
      ];

  /// Área: contorno menos os recortes (null sem contorno fechado).
  Path? path(Map s) {
    final pts = points(s);
    if (pts.length < 3) return null;
    var path = Path()..addPolygon(pts, true);
    for (final c in cuts(s)) {
      if (c.length >= 3) path = Path.combine(PathOperation.difference, path, Path()..addPolygon(c, true));
    }
    return path;
  }

  bool contains(Map s, Offset pos) => path(s)?.contains(pos) ?? false;

  /// A forma no ponto (a de cima, se houver mais de uma).
  Map<String, dynamic>? at(Offset pos) => items.reversed.where((s) => contains(s, pos)).firstOrNull;

  List<Offset> verts(Map s) => [...points(s), for (final c in cuts(s)) ...c];

  /// Canto de outra forma perto do ponto (px), ou null.
  Offset? nearVertex(Map? self, Offset p, {double r = shapeSnapR}) {
    Offset? best;
    var bd = r;
    for (final s in items) {
      if (identical(s, self)) continue;
      for (final v in verts(s)) {
        final d = (v - p).distance;
        if (d < bd) (best, bd) = (v, d);
      }
    }
    return best;
  }

  /// Encaixa o ponto no canto mais perto das outras formas; senão, na borda.
  Offset snap(Map self, Offset p) {
    Offset? best = nearVertex(self, p);
    if (best != null) return best;
    var bd = shapeSnapR * 0.7;
    for (final s in items) {
      if (identical(s, self)) continue;
      for (final ring in [points(s), ...cuts(s)]) {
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

  /// Entre dois cantos da mesma forma vizinha, segue a borda dela pelo lado
  /// mais curto (as duas ficam coladas, sem vão).
  List<Offset> followBorder(Map self, Offset from, Offset to) {
    for (final s in items) {
      if (identical(s, self)) continue;
      final ring = points(s);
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

  /// Mouse sobre o mapa desenhando: guarda a posição (prévia das formas) e
  /// destaca o canto vizinho que um clique vai usar.
  void hover(String? drawingId, Offset? pos) {
    shapeHover.value = pos;
    final self = items.where((s) => s['id'] == drawingId).firstOrNull;
    shapeArmed.value = pos == null || self == null || !shapeSnap.value ? null : nearVertex(self, pos);
  }

  /// Clique no mapa desenhando a forma (`norm` de 0 a 1). Devolve true quando
  /// a forma ficou pronta (retângulo, círculo e semicírculo fecham no 2º clique).
  bool addPoint(Map<String, dynamic> self, Offset normPos) {
    var p = Offset(normPos.dx * space.width, normPos.dy * space.height);
    if (shapeSnap.value) {
      final v = nearVertex(self, p);
      if (v != null && shapeArmed.value != v) {
        // Toque perto de um canto: destaca primeiro; o próximo toque confirma.
        shapeArmed.value = v;
        return false;
      }
      p = v ?? snap(self, p);
    }
    final tool = shapeTool.value;
    if (tool == 'poly') {
      final pts = points(self);
      final mid = pts.isEmpty ? const <Offset>[] : followBorder(self, pts.last, p);
      self['points'] = [for (final q in [...pts, ...mid, p]) norm(q)];
      return false;
    }
    final a = shapeAnchor.value;
    if (a == null) {
      shapeAnchor.value = p;
      return false;
    }
    shapeAnchor.value = null;
    if ((p - a).distance < 4) return false;
    self['points'] = [for (final q in twoClickShape(tool, a, p)) norm(q)];
    self.remove('cut');
    return true;
  }

  /// Outras formas que a forma invade (área em comum).
  List<Map<String, dynamic>> overlaps(Map<String, dynamic> self) {
    final mine = path(self);
    if (mine == null) return const [];
    return [
      for (final o in items)
        if (!identical(o, self))
          if (path(o) case final op?)
            if (pathArea(Path.combine(PathOperation.intersect, mine, op)) > 40) o,
    ];
  }

  /// Aplica a escolha: 'new' (a nova corta as antigas), 'old' (as antigas
  /// cortam a nova) ou 'remove' (tira a nova). Forma que fica sem área sai.
  void applyOverlap(Map<String, dynamic> self, List<Map<String, dynamic>> hits, String choice) {
    List<List<double>> outline(Map s) => [for (final p in points(s)) norm(p)];
    bool empty(Map s) => pathArea(path(s) ?? Path()) < 40;
    switch (choice) {
      case 'new':
        for (final o in hits) {
          o['cut'] = [...((o['cut'] as List?) ?? const []), outline(self)];
          if (empty(o)) {
            items.remove(o);
          } else {
            bakeCuts(o);
          }
        }
      case 'old':
        self['cut'] = [...((self['cut'] as List?) ?? const []), for (final o in hits) outline(o)];
        if (empty(self)) {
          items.remove(self);
        } else {
          bakeCuts(self);
        }
      default:
        items.remove(self);
    }
  }

  /// Recorte que deixa uma peça só (sem furo): os cantos passam a seguir a
  /// borda nova (os do recorte e os cruzamentos), e o recorte some.
  void bakeCuts(Map<String, dynamic> s) {
    final p = path(s);
    if (p == null || cuts(s).isEmpty) return;
    final contours = p.computeMetrics().toList();
    if (contours.length != 1) return;
    final rings = [points(s), ...cuts(s)];
    final cand = <Offset>[for (final r in rings) ...r];
    for (var i = 0; i < rings.length; i++) {
      for (var j = i + 1; j < rings.length; j++) {
        cand.addAll(_crossings(rings[i], rings[j]));
      }
    }
    final m = contours.single;
    final n = max(16, (m.length / 2).ceil());
    final dense = [for (var i = 0; i < n; i++) m.getTangentForOffset(m.length * i / n)!.position];
    final simple = _simplify([...dense, dense.first], 1.2)..removeLast();
    final out = <Offset>[];
    for (final q in simple) {
      Offset? best;
      var bd = 4.0;
      for (final c in cand) {
        final d = (c - q).distance;
        if (d < bd) (best, bd) = (c, d);
      }
      final v = best ?? q;
      if (out.isEmpty || (out.last - v).distance > 0.5) out.add(v);
    }
    if (out.length > 2 && (out.first - out.last).distance <= 0.5) out.removeLast();
    if (out.length < 3) return;
    s['points'] = [for (final q in out) norm(q)];
    s.remove('cut');
  }
}

const shapeSnapR = 48.0;

/// Ferramenta de desenho: 'poly' (cantos), 'rect', 'circle' ou 'semi'
/// (semicírculo). As formas de dois cliques viram polígono.
final shapeTool = ValueNotifier<String>('poly');

/// Ímã: encaixa o clique nos cantos/bordas das outras formas.
final shapeSnap = ValueNotifier<bool>(true);

/// Primeiro clique das formas de dois cliques.
final shapeAnchor = ValueNotifier<Offset?>(null);

/// Posição do mouse no mapa (px) enquanto desenha.
final shapeHover = ValueNotifier<Offset?>(null);

/// Canto vizinho destacado: o próximo clique perto dele encaixa nele. No
/// celular (sem mouse), o 1º toque destaca e o 2º confirma.
final shapeArmed = ValueNotifier<Offset?>(null);

/// Contorno das formas de dois cliques, em px: retângulo (cantos opostos),
/// círculo (centro e borda) e semicírculo (meio do lado reto e topo do arco).
List<Offset> twoClickShape(String tool, Offset a, Offset b) {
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

/// Cruzamentos entre as arestas de dois anéis.
List<Offset> _crossings(List<Offset> a, List<Offset> b) {
  final out = <Offset>[];
  for (var i = 0; i < a.length; i++) {
    final p = a[i], r = a[(i + 1) % a.length] - p;
    for (var j = 0; j < b.length; j++) {
      final q = b[j], s = b[(j + 1) % b.length] - q;
      final den = r.dx * s.dy - r.dy * s.dx;
      if (den.abs() < 1e-9) continue;
      final qp = q - p;
      final t = (qp.dx * s.dy - qp.dy * s.dx) / den, u = (qp.dx * r.dy - qp.dy * r.dx) / den;
      if (t >= 0 && t <= 1 && u >= 0 && u <= 1) out.add(p + r * t);
    }
  }
  return out;
}

/// Douglas–Peucker: tira os pontos a menos de [eps] px da reta.
List<Offset> _simplify(List<Offset> pts, double eps) {
  if (pts.length < 3) return pts;
  var idx = 0;
  var dmax = 0.0;
  final a = pts.first, b = pts.last, ab = b - a;
  final len = ab.distance;
  for (var i = 1; i < pts.length - 1; i++) {
    final d = len == 0 ? (pts[i] - a).distance : ((pts[i] - a).dx * ab.dy - (pts[i] - a).dy * ab.dx).abs() / len;
    if (d > dmax) (idx, dmax) = (i, d);
  }
  if (dmax <= eps) return [a, b];
  final left = _simplify(pts.sublist(0, idx + 1), eps), right = _simplify(pts.sublist(idx), eps);
  return [...left..removeLast(), ...right];
}

/// Ponto para o nome da forma: o mais afastado das bordas dentro dela
/// (no "pac-man", fica no corpo e não no vão). Guardado por contorno.
final Map<String, Offset> _labelCache = {};
Offset shapeLabelPoint(Map s, Path path) {
  final b = path.getBounds();
  final key = '${s['points']}|${s['cut']}|${b.width.round()}x${b.height.round()}';
  final hit = _labelCache[key];
  if (hit != null) return hit;
  final edge = <Offset>[
    for (final m in path.computeMetrics())
      for (var i = 0; i < 64; i++) m.getTangentForOffset(m.length * i / 64)!.position,
  ];
  var best = b.center;
  var bd = -1.0;
  for (var y = 1; y < 20; y++) {
    for (var x = 1; x < 20; x++) {
      final p = Offset(b.left + b.width * x / 20, b.top + b.height * y / 20);
      if (!path.contains(p)) continue;
      var d = double.infinity;
      for (final e in edge) {
        d = min(d, (e - p).distanceSquared);
      }
      // Leve preferência pelo centro do contorno.
      d -= (p - b.center).distanceSquared * 0.02;
      if (d > bd) (best, bd) = (p, d);
    }
  }
  if (_labelCache.length > 200) _labelCache.clear();
  return _labelCache[key] = best;
}

/// Depois de desenhar: se a forma nova invade outra, o mestre escolhe quem
/// corta quem, ou remove a nova. Devolve true se mudou algo.
Future<bool> resolveShapeOverlap(BuildContext context, ShapeSet set, Map<String, dynamic> self) async {
  final hits = set.overlaps(self);
  if (hits.isEmpty) return false;
  final s = context.strings;
  final choice = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('sector.overlap')),
      content: Text(s.t('sector.overlapBody', {'a': '${self['name'] ?? ''}', 'b': hits.map((o) => '${o['name'] ?? ''}').join(', ')})),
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
  set.applyOverlap(self, hits, choice ?? 'remove');
  return true;
}
