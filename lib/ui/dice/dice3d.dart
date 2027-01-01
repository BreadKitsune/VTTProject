import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';

/// Dados 3D desenhados em código: poliedros projetados com sombreamento
/// simples, sem modelos nem texturas (leve e sem lag).

class _V {
  const _V(this.x, this.y, this.z);
  final double x, y, z;
  _V operator +(_V o) => _V(x + o.x, y + o.y, z + o.z);
  _V operator -(_V o) => _V(x - o.x, y - o.y, z - o.z);
  _V operator *(double k) => _V(x * k, y * k, z * k);
  double dot(_V o) => x * o.x + y * o.y + z * o.z;
  _V cross(_V o) => _V(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get len => sqrt(dot(this));
  _V get unit => this * (1 / len);
}

/// Matriz de rotação 3x3 (linhas).
class _M {
  const _M(this.m);
  final List<double> m;
  static const identity = _M([1, 0, 0, 0, 1, 0, 0, 0, 1]);

  _V apply(_V v) => _V(
        m[0] * v.x + m[1] * v.y + m[2] * v.z,
        m[3] * v.x + m[4] * v.y + m[5] * v.z,
        m[6] * v.x + m[7] * v.y + m[8] * v.z,
      );

  _M operator *(_M o) {
    final r = List<double>.filled(9, 0);
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        r[i * 3 + j] = m[i * 3] * o.m[j] + m[i * 3 + 1] * o.m[3 + j] + m[i * 3 + 2] * o.m[6 + j];
      }
    }
    return _M(r);
  }

  /// Rotação de [angle] em torno de [axis] (Rodrigues).
  factory _M.axisAngle(_V axis, double angle) {
    final a = axis.unit, c = cos(angle), s = sin(angle), t = 1 - c;
    return _M([
      t * a.x * a.x + c, t * a.x * a.y - s * a.z, t * a.x * a.z + s * a.y,
      t * a.x * a.y + s * a.z, t * a.y * a.y + c, t * a.y * a.z - s * a.x,
      t * a.x * a.z - s * a.y, t * a.y * a.z + s * a.x, t * a.z * a.z + c,
    ]);
  }

  /// Rotação que leva o vetor [from] até [to].
  factory _M.align(_V from, _V to) {
    final f = from.unit, t = to.unit;
    final axis = f.cross(t);
    final d = f.dot(t).clamp(-1.0, 1.0);
    if (axis.len < 1e-6) return d > 0 ? identity : _M.axisAngle(const _V(1, 0, 0), pi);
    return _M.axisAngle(axis, acos(d));
  }
}

class _Solid {
  _Solid(this.vertices, this.faces) {
    // Garante a orientação das faces (normal para fora).
    for (var i = 0; i < faces.length; i++) {
      final f = faces[i];
      final c = centroid(i);
      final n = (vertices[f[1]] - vertices[f[0]]).cross(vertices[f[2]] - vertices[f[0]]);
      if (n.dot(c) < 0) faces[i] = f.reversed.toList();
    }
  }

  final List<_V> vertices;
  final List<List<int>> faces;

  _V centroid(int face) {
    var s = const _V(0, 0, 0);
    for (final i in faces[face]) {
      s = s + vertices[i];
    }
    return s * (1 / faces[face].length);
  }

  _V normal(int face) => centroid(face).unit;
}

final double _phi = (1 + sqrt(5)) / 2;

_Solid _tetra() => _Solid(
      const [_V(1, 1, 1), _V(-1, -1, 1), _V(-1, 1, -1), _V(1, -1, -1)],
      [
        [0, 1, 2],
        [0, 3, 1],
        [0, 2, 3],
        [1, 3, 2],
      ],
    );

_Solid _cube() {
  final v = <_V>[
    for (final x in [-1.0, 1.0])
      for (final y in [-1.0, 1.0])
        for (final z in [-1.0, 1.0]) _V(x, y, z),
  ];
  return _Solid(v, [
    [0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3],
  ]);
}

_Solid _octa() => _Solid(
      const [_V(1, 0, 0), _V(-1, 0, 0), _V(0, 1, 0), _V(0, -1, 0), _V(0, 0, 1), _V(0, 0, -1)],
      [
        [0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4], [2, 0, 5], [1, 2, 5], [3, 1, 5], [0, 3, 5],
      ],
    );

_Solid _icosa() {
  final p = _phi;
  final v = <_V>[
    for (final a in [-1.0, 1.0])
      for (final b in [-p, p]) ...[_V(0, a, b), _V(a, b, 0), _V(b, 0, a)],
  ];
  final faces = <List<int>>[];
  for (var i = 0; i < v.length; i++) {
    for (var j = i + 1; j < v.length; j++) {
      for (var k = j + 1; k < v.length; k++) {
        bool edge(int a, int b) => ((v[a] - v[b]).len - 2).abs() < 1e-6;
        if (edge(i, j) && edge(j, k) && edge(i, k)) faces.add([i, j, k]);
      }
    }
  }
  return _Solid(v, faces);
}

/// Dodecaedro como dual do icosaedro (vértices = centros das faces).
_Solid _dodeca() {
  final ico = _icosa();
  final verts = [for (var i = 0; i < ico.faces.length; i++) ico.centroid(i)];
  final faces = <List<int>>[];
  for (var vi = 0; vi < ico.vertices.length; vi++) {
    final around = [for (var f = 0; f < ico.faces.length; f++) if (ico.faces[f].contains(vi)) f];
    final axis = ico.vertices[vi].unit;
    final ref = (verts[around.first] - axis * verts[around.first].dot(axis)).unit;
    final ref2 = axis.cross(ref);
    around.sort((a, b) {
      double ang(int f) {
        final d = verts[f] - axis * verts[f].dot(axis);
        return atan2(d.dot(ref2), d.dot(ref));
      }

      return ang(a).compareTo(ang(b));
    });
    faces.add(around);
  }
  return _Solid(verts, faces);
}

/// Trapezoedro pentagonal (d10).
_Solid _d10() {
  const h = 1.0, a = 0.12, r = 1.0;
  final v = <_V>[const _V(0, 0, h), const _V(0, 0, -h)];
  for (var k = 0; k < 10; k++) {
    final ang = k * pi / 5;
    v.add(_V(r * cos(ang), r * sin(ang), k.isEven ? a : -a));
  }
  int ring(int k) => 2 + (k % 10);
  final faces = <List<int>>[
    for (var i = 0; i < 5; i++) [0, ring(2 * i), ring(2 * i + 1), ring(2 * i + 2)],
    for (var i = 0; i < 5; i++) [1, ring(2 * i + 1), ring(2 * i + 2), ring(2 * i + 3)],
  ];
  return _Solid(v, faces);
}

final Map<int, _Solid> _solids = {};

_Solid _solidFor(int sides) => _solids.putIfAbsent(sides, () => switch (sides) {
      4 => _tetra(),
      6 => _cube(),
      8 => _octa(),
      10 || 100 => _d10(),
      12 => _dodeca(),
      _ => _icosa(),
    });

/// Visual configurável do dado.
class DiceStyle {
  const DiceStyle({
    this.fill = const Color(0xFF6A3FD0),
    this.edge = const Color(0xFFE8C26A),
    this.edgeWidth = 2,
    this.number = Colors.white,
    this.rgb = false,
  });

  /// Estilo das configurações (cores, espessura e o modo RGB).
  factory DiceStyle.of(AppSettings st) =>
      DiceStyle(fill: Color(st.diceFill), edge: Color(st.diceEdge), edgeWidth: st.diceEdgeWidth, rgb: st.diceRgb);

  /// RGB (José, 31/12): o interior e a aresta giram pelo arco-íris; o
  /// número fica na cor oposta à do interior, para sempre dar para ler.
  final bool rgb;

  /// Cores do modo RGB no instante [t] (0..1 = uma volta no arco-íris).
  static (Color fill, Color edge, Color number) rgbAt(double t) {
    final h = (t * 360) % 360;
    return (
      HSVColor.fromAHSV(1, h, 0.9, 0.55).toColor(),
      HSVColor.fromAHSV(1, (h + 120) % 360, 1, 1).toColor(),
      HSVColor.fromAHSV(1, (h + 180) % 360, 0.85, 1).toColor(),
    );
  }

  final Color fill;
  final Color edge;
  final double edgeWidth;
  final Color number;
}

class _DicePainter extends CustomPainter {
  _DicePainter({
    required this.sides,
    required this.rotation,
    required this.style,
    required this.faceValues,
    required this.resultFace,
    required this.landed,
    this.hue = 0,
  });

  /// Posição no arco-íris (modo RGB).
  final double hue;

  final int sides;
  final _M rotation;
  final DiceStyle style;
  final List<int> faceValues;
  final int resultFace;
  final bool landed;

  static const _light = _V(-0.4, -0.55, 0.75);

  @override
  void paint(Canvas canvas, Size size) {
    final solid = _solidFor(sides);
    final maxR = solid.vertices.fold<double>(0, (a, v) => max(a, v.len));
    final scale = size.shortestSide * 0.42 / maxR;
    final center = size.center(Offset.zero);
    final pts = solid.vertices.map(rotation.apply).toList();
    Offset project(_V v) {
      final persp = 1 / (1 - v.z * 0.08);
      return center + Offset(v.x, v.y) * scale * persp;
    }

    final light = _light.unit;
    final (fillC, edgeC, numberC) = style.rgb ? DiceStyle.rgbAt(hue) : (style.fill, style.edge, style.number);
    final order = [for (var i = 0; i < solid.faces.length; i++) i]
      ..sort((a, b) => _depth(pts, solid.faces[a]).compareTo(_depth(pts, solid.faces[b])));

    for (final fi in order) {
      final f = solid.faces[fi];
      final n = rotation.apply(solid.normal(fi));
      if (n.z <= 0.02) continue; // face de trás
      final shade = (0.45 + 0.55 * max(0.0, n.dot(light))).clamp(0.0, 1.0);
      final path = Path()..addPolygon([for (final i in f) project(pts[i])], true);
      canvas.drawPath(path, Paint()..color = Color.lerp(Colors.black, fillC, shade)!);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = style.edgeWidth
          ..color = edgeC,
      );
      // Número da face (maior e mais nítido quanto mais de frente).
      final c = project(rotation.apply(solid.centroid(fi)));
      final value = fi == resultFace && landed ? faceValues[fi] : faceValues[fi];
      final tp = TextPainter(
        text: TextSpan(
          text: sides == 100 ? '${value % 10}0' : '$value',
          style: TextStyle(
            color: numberC.withValues(alpha: (n.z * 1.2).clamp(0.0, 1.0)),
            fontSize: scale * (sides <= 6 ? 0.9 : sides >= 12 ? 0.42 : 0.6) * (0.55 + 0.45 * n.z),
            fontWeight: FontWeight.w900,
            shadows: const [Shadow(color: Colors.black54, blurRadius: 3)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }

  static double _depth(List<_V> pts, List<int> face) =>
      face.fold<double>(0, (a, i) => a + pts[i].z) / face.length;

  @override
  bool shouldRepaint(covariant _DicePainter old) =>
      old.rotation != rotation || old.landed != landed || old.style != style || old.hue != hue;
}

/// Um dado 3D que rola e para mostrando [result] de frente.
class Dice3D extends StatefulWidget {
  const Dice3D({
    super.key,
    required this.sides,
    required this.result,
    this.style = const DiceStyle(),
    this.size = 140,
    this.duration = const Duration(milliseconds: 1300),
    this.idleSpin = false,
    this.onLanded,
  });

  final int sides;
  final int result;
  final DiceStyle style;
  final double size;
  final Duration duration;

  /// Gira sem parar (para a prévia nas configurações).
  final bool idleSpin;
  final VoidCallback? onLanded;

  @override
  State<Dice3D> createState() => _Dice3DState();
}

class _Dice3DState extends State<Dice3D> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);

  /// Volta no arco-íris do modo RGB (só roda com ele ligado).
  late final AnimationController _hue = AnimationController(vsync: this, duration: const Duration(seconds: 4));
  final _rng = Random();
  late _M _final;
  late _V _axis;
  late double _spin;
  late List<int> _values;
  late int _resultFace;

  @override
  void initState() {
    super.initState();
    _setup();
    if (widget.style.rgb) _hue.repeat();
    if (widget.idleSpin) {
      _c.duration = const Duration(seconds: 8);
      _c.repeat();
    } else {
      _c.forward().whenComplete(() => widget.onLanded?.call());
    }
  }

  void _setup() {
    final solid = _solidFor(widget.sides);
    final n = solid.faces.length;
    // Valores das faces: 1..n embaralhados, com o resultado numa face escolhida.
    _values = [for (var i = 1; i <= n; i++) i]..shuffle(_rng);
    final res = widget.sides == 100 ? (widget.result ~/ 10) % 10 : widget.result;
    final idx = _values.indexOf(widget.sides == 10 || widget.sides == 100 ? (res == 0 ? 10 : res) : res);
    _resultFace = idx < 0 ? 0 : idx;
    if (widget.sides == 10 || widget.sides == 100) {
      _values = _values.map((v) => v == 10 ? 0 : v).toList();
      if (widget.sides == 10) _values = _values.map((v) => v == 0 ? 10 : v).toList();
    }
    // Rotação final: face do resultado virada para a câmera, com um giro aleatório no plano.
    final align = _M.align(solid.normal(_resultFace), const _V(0, 0, 1));
    // Leve inclinação para o dado parecer 3D mesmo com a face de frente.
    final tilt = _M.axisAngle(const _V(1, -0.8, 0), 0.42);
    _final = tilt * _M.axisAngle(const _V(0, 0, 1), _rng.nextDouble() * 2 * pi) * align;
    _axis = _V(_rng.nextDouble() - 0.5, _rng.nextDouble() - 0.5, _rng.nextDouble() * 0.3).unit;
    _spin = 6 * pi + _rng.nextDouble() * 4 * pi;
  }

  @override
  void didUpdateWidget(covariant Dice3D old) {
    super.didUpdateWidget(old);
    if (widget.style.rgb && !_hue.isAnimating) _hue.repeat();
    if (!widget.style.rgb && _hue.isAnimating) _hue.stop();
  }

  @override
  void dispose() {
    _hue.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_c, _hue]),
        builder: (context, _) {
          final t = widget.idleSpin ? _c.value : Curves.easeOutCubic.transform(_c.value);
          final rot = widget.idleSpin
              ? _M.axisAngle(const _V(0.3, 1, 0.2), t * 2 * pi) * _M.axisAngle(const _V(1, 0, 0), 0.5)
              : _final * _M.axisAngle(_axis, (1 - t) * _spin);
          // Pequeno "quique" ao cair.
          final bounce = widget.idleSpin ? 0.0 : -sin(t * pi * 3) * (1 - t) * widget.size * 0.12;
          return Transform.translate(
            offset: Offset(0, bounce),
            child: CustomPaint(
              size: Size.square(widget.size),
              painter: _DicePainter(
                sides: widget.sides,
                rotation: rot,
                style: widget.style,
                faceValues: _values,
                resultFace: _resultFace,
                landed: _c.isCompleted,
                hue: _hue.value,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Mostra a rolagem 3D sobre a tela (não bloqueia a mesa). Toque para fechar.
void showDiceRoll(
  BuildContext context, {
  required List<int> naturals,
  required int sides,
  required String label,
  required String resultText,
  required DiceStyle style,
  bool critical = false,
  bool fumble = false,
}) {
  final overlay = Overlay.of(context);
  late OverlayEntry entry;
  var removed = false;
  void remove() {
    if (removed) return;
    removed = true;
    entry.remove();
  }

  entry = OverlayEntry(
    builder: (ctx) => _DiceOverlay(
      naturals: naturals,
      sides: sides,
      label: label,
      resultText: resultText,
      style: style,
      critical: critical,
      fumble: fumble,
      onDone: remove,
    ),
  );
  overlay.insert(entry);
}

class _DiceOverlay extends StatefulWidget {
  const _DiceOverlay({
    required this.naturals,
    required this.sides,
    required this.label,
    required this.resultText,
    required this.style,
    required this.critical,
    required this.fumble,
    required this.onDone,
  });

  final List<int> naturals;
  final int sides;
  final String label;
  final String resultText;
  final DiceStyle style;
  final bool critical;
  final bool fumble;
  final VoidCallback onDone;

  @override
  State<_DiceOverlay> createState() => _DiceOverlayState();
}

class _DiceOverlayState extends State<_DiceOverlay> with SingleTickerProviderStateMixin {
  bool _landed = false;
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 350), value: 1);

  void _landedNow() {
    if (!mounted) return;
    setState(() => _landed = true);
    Future<void>.delayed(const Duration(milliseconds: 1600), _close);
  }

  Future<void> _close() async {
    if (!mounted) return;
    await _fade.reverse();
    widget.onDone();
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glow = widget.critical
        ? const Color(0xFFE8C26A)
        : widget.fumble
            ? const Color(0xFFFF5A3C)
            : Colors.transparent;
    return Positioned.fill(
      child: FadeTransition(
        opacity: _fade,
        child: GestureDetector(
          onTap: _close,
          behavior: HitTestBehavior.translucent,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < widget.naturals.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Dice3D(
                        sides: widget.sides,
                        result: widget.naturals[i],
                        style: widget.style,
                        size: 150,
                        onLanded: i == 0 ? _landedNow : null,
                      ),
                    ),
                ]),
                AnimatedOpacity(
                  opacity: _landed ? 1 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: glow == Colors.transparent ? Colors.white24 : glow, width: 2),
                      boxShadow: [if (glow != Colors.transparent) BoxShadow(color: glow.withValues(alpha: 0.6), blurRadius: 18)],
                    ),
                    child: Column(children: [
                      Text(widget.label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                      Text(widget.resultText,
                          style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
