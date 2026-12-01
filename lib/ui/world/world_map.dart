import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';

/// Mapa-mundi (imagem importada + regiões contornadas) ou mapa estelar
/// (Starfinder: planetas gerados por ruído e rotas de hiperespaço).
/// É só visual: quando o mestre mostra, os jogadores só consultam regiões.
///
/// Estado em `campaign['world']`:
/// `{image, regions:[{id,name,points:[[x,y]],image,description}],
///   planets:[{id,name,x,y,size,primary,secondary,image,description,fauna,satellites,seed}],
///   lanes:[{id,a,b,type}], shown}` (coordenadas de 0 a 1).
class WorldState {
  WorldState(this.campaign);
  final Map<String, dynamic> campaign;

  Map<String, dynamic> get data =>
      (campaign['world'] as Map<String, dynamic>?) ?? (campaign['world'] = <String, dynamic>{});

  List<Map<String, dynamic>> _list(String key) {
    final raw = data[key];
    if (raw is List<Map<String, dynamic>>) return raw;
    final l = ((raw as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    data[key] = l;
    return l;
  }

  List<Map<String, dynamic>> get regions => _list('regions');
  List<Map<String, dynamic>> get planets => _list('planets');
  List<Map<String, dynamic>> get lanes => _list('lanes');
  String? get image => data['image'] as String?;
  bool get shown => data['shown'] == true;

  static String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  /// Imagens usadas (para enviar aos jogadores).
  List<String> get assetPaths => [
        ?image,
        for (final r in regions) ?r['image'] as String?,
        for (final p in planets) ?p['image'] as String?,
      ];
}

const laneTypes = ['common', 'commercial', 'military'];

Color laneColor(String? type) => switch (type) {
      'commercial' => const Color(0xFFE8C26A),
      'military' => const Color(0xFFE5533D),
      _ => const Color(0xFF8FA3B8),
    };

/// Vista grande do mapa-mundi / estelar.
class WorldMapView extends StatefulWidget {
  const WorldMapView({
    super.key,
    required this.world,
    required this.stars,
    required this.isDm,
    required this.onChanged,
    this.resolve,
    this.drawingRegion,
    this.onRegionPoint,
    this.selectedId,
    this.onSelect,
  });

  final WorldState world;
  final bool stars;
  final bool isDm;
  final VoidCallback onChanged;

  /// Converte caminhos do mestre em arquivos locais (jogadores).
  final String? Function(String path)? resolve;

  /// Mestre desenhando o contorno desta região.
  final String? drawingRegion;
  final ValueChanged<Offset>? onRegionPoint;
  final String? selectedId;
  final ValueChanged<String?>? onSelect;

  @override
  State<WorldMapView> createState() => _WorldMapViewState();
}

class _WorldMapViewState extends State<WorldMapView> {
  String? _hover;
  String? _laneFrom;

  String? _local(String? path) {
    if (path == null) return null;
    final p = widget.resolve?.call(path) ?? path;
    return File(p).existsSync() ? p : null;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final w = widget.world;
    return LayoutBuilder(builder: (context, box) {
      final size = Size(box.maxWidth, box.maxHeight);
      final img = _local(w.image);
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 6,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _tap(context, d.localPosition, size),
                onPanUpdate: widget.isDm && widget.stars ? (d) => _dragPlanet(d.localPosition, size) : null,
                child: SizedBox.fromSize(
                  size: size,
                  child: Stack(fit: StackFit.expand, children: [
                    if (widget.stars)
                      const RepaintBoundary(child: CustomPaint(painter: _StarfieldPainter()))
                    else if (img != null)
                      Image.file(File(img), fit: BoxFit.contain)
                    else
                      Container(
                        color: HubColors.panel,
                        alignment: Alignment.center,
                        child: Text(s.t('world.noImage'), style: const TextStyle(color: HubColors.textMuted)),
                      ),
                    CustomPaint(
                      painter: _WorldOverlayPainter(
                        world: w,
                        stars: widget.stars,
                        selected: widget.selectedId ?? _hover,
                        drawing: widget.drawingRegion,
                        laneFrom: _laneFrom,
                      ),
                    ),
                    if (widget.stars)
                      for (final p in w.planets) _planet(p, size),
                  ]),
                ),
              ),
            ),
          ),
          if (widget.drawingRegion != null)
            Positioned(
              left: 10,
              top: 10,
              child: Chip(avatar: const Icon(Icons.gesture, size: 16), label: Text(s.t('world.drawing'))),
            ),
          if (_laneFrom != null)
            Positioned(
              left: 10,
              top: 10,
              child: Chip(avatar: const Icon(Icons.timeline, size: 16), label: Text(s.t('world.pickLaneEnd'))),
            ),
        ]),
      );
    });
  }

  Widget _planet(Map<String, dynamic> p, Size size) {
    final r = ((p['size'] as num?) ?? 22).toDouble();
    final img = _local(p['image'] as String?);
    final selected = p['id'] == widget.selectedId;
    return Positioned(
      left: ((p['x'] as num?) ?? 0.5) * size.width - r,
      top: ((p['y'] as num?) ?? 0.5) * size.height - r,
      width: r * 2,
      height: r * 2 + 16,
      child: IgnorePointer(
        child: Column(children: [
          Container(
            width: r * 2,
            height: r * 2,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: Color((p['primary'] as num?)?.toInt() ?? 0xFF2B5C8A).withValues(alpha: 0.6), blurRadius: selected ? 22 : 10),
              ],
              border: selected ? Border.all(color: Colors.white, width: 2) : null,
            ),
            child: ClipOval(
              child: img != null
                  ? Image.file(File(img), fit: BoxFit.cover)
                  : CustomPaint(
                      painter: PlanetPainter(
                        primary: Color((p['primary'] as num?)?.toInt() ?? 0xFF2B5C8A),
                        secondary: Color((p['secondary'] as num?)?.toInt() ?? 0xFF3E6B35),
                        seed: (p['seed'] as num?)?.toInt() ?? 1,
                      ),
                    ),
            ),
          ),
          Text('${p['name'] ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.visible,
              softWrap: false,
              style: const TextStyle(fontSize: 11, color: Colors.white, shadows: [Shadow(blurRadius: 4)])),
        ]),
      ),
    );
  }

  Map<String, dynamic>? _planetAt(Offset pos, Size size) {
    for (final p in widget.world.planets.reversed) {
      final c = Offset(((p['x'] as num?) ?? 0.5) * size.width, ((p['y'] as num?) ?? 0.5) * size.height);
      if ((c - pos).distance <= ((p['size'] as num?) ?? 22) + 6) return p;
    }
    return null;
  }

  Map<String, dynamic>? _regionAt(Offset pos, Size size) {
    for (final r in widget.world.regions.reversed) {
      final pts = ((r['points'] as List?) ?? const [])
          .map((e) => Offset(((e as List)[0] as num) * size.width, (e[1] as num) * size.height))
          .toList();
      if (pts.length < 3) continue;
      if ((Path()..addPolygon(pts, true)).contains(pos)) return r;
    }
    return null;
  }

  void _tap(BuildContext context, Offset pos, Size size) {
    final norm = Offset(pos.dx / size.width, pos.dy / size.height);
    if (widget.drawingRegion != null) {
      widget.onRegionPoint?.call(norm);
      return;
    }
    if (widget.stars) {
      final p = _planetAt(pos, size);
      if (_laneFrom != null) {
        if (p != null && p['id'] != _laneFrom) {
          widget.world.lanes.add({'id': WorldState.newId(), 'a': _laneFrom, 'b': p['id'], 'type': 'common'});
          widget.onChanged();
        }
        setState(() => _laneFrom = null);
        return;
      }
      if (p == null) {
        widget.onSelect?.call(null);
        return;
      }
      if (widget.isDm) {
        widget.onSelect?.call(p['id'] as String);
      } else {
        showPlanetInfo(context, p, resolve: _local);
      }
      return;
    }
    final r = _regionAt(pos, size);
    setState(() => _hover = r?['id'] as String?);
    widget.onSelect?.call(r?['id'] as String?);
    if (r != null) showRegionPopup(context, r, resolve: _local);
  }

  void _dragPlanet(Offset pos, Size size) {
    final id = widget.selectedId;
    final p = widget.world.planets.where((x) => x['id'] == id).firstOrNull;
    if (p == null) return;
    p['x'] = (pos.dx / size.width).clamp(0.0, 1.0);
    p['y'] = (pos.dy / size.height).clamp(0.0, 1.0);
    setState(() {});
  }

  /// Chamado pelo painel para começar uma rota a partir de um planeta.
  void startLane(String from) => setState(() => _laneFrom = from);
}

/// Pop-up da região: imagem do mapa da região, nome e descrição.
Future<void> showRegionPopup(BuildContext context, Map<String, dynamic> r, {String? Function(String?)? resolve}) {
  final img = resolve?.call(r['image'] as String?) ?? r['image'] as String?;
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 760),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('${r['name'] ?? ''}',
                style: const TextStyle(fontFamily: headingFont, fontSize: 22, color: HubColors.gold)),
          ),
          if (img != null && File(img).existsSync())
            Flexible(child: InteractiveViewer(maxScale: 5, child: Image.file(File(img), fit: BoxFit.contain))),
          if ((r['description'] as String?)?.isNotEmpty ?? false)
            Padding(padding: const EdgeInsets.all(12), child: Text('${r['description']}')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('common.close'))),
        ]),
      ),
    ),
  );
}

/// Ficha do planeta para os jogadores (roleplay).
Future<void> showPlanetInfo(BuildContext context, Map<String, dynamic> p, {String? Function(String?)? resolve}) {
  final s = context.strings;
  final img = resolve?.call(p['image'] as String?);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${p['name'] ?? ''}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(
              child: SizedBox(
                width: 140,
                height: 140,
                child: ClipOval(
                  child: img != null && File(img).existsSync()
                      ? Image.file(File(img), fit: BoxFit.cover)
                      : CustomPaint(
                          painter: PlanetPainter(
                            primary: Color((p['primary'] as num?)?.toInt() ?? 0xFF2B5C8A),
                            secondary: Color((p['secondary'] as num?)?.toInt() ?? 0xFF3E6B35),
                            seed: (p['seed'] as num?)?.toInt() ?? 1,
                          ),
                        ),
                ),
              ),
            ),
            for (final (key, label) in [
              ('description', 'planet.description'),
              ('fauna', 'planet.fauna'),
              ('satellites', 'planet.satellites'),
            ])
              if ((p[key] as String?)?.isNotEmpty ?? false) ...[
                SectionTitle(s.t(label)),
                Text('${p[key]}'),
              ],
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}

/// Planeta padrão: cor principal (oceanos) e secundária (terras) por uma
/// máscara de ruído; a secundária cobre menos área. Com sombra de esfera.
class PlanetPainter extends CustomPainter {
  PlanetPainter({required this.primary, required this.secondary, required this.seed});
  final Color primary;
  final Color secondary;
  final int seed;

  static final Map<int, List<double>> _cache = {};
  static const _n = 40;

  List<double> _noise() => _cache.putIfAbsent(seed, () {
        final rnd = Random(seed);
        // Ruído de valor em duas oitavas, interpolado.
        final g1 = List.generate(9 * 9, (_) => rnd.nextDouble());
        final g2 = List.generate(17 * 17, (_) => rnd.nextDouble());
        double sample(List<double> g, int w, double x, double y) {
          final x0 = x.floor(), y0 = y.floor();
          final fx = x - x0, fy = y - y0;
          double v(int i, int j) => g[(j.clamp(0, w - 1)) * w + i.clamp(0, w - 1)];
          final sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy);
          final a = v(x0, y0) + (v(x0 + 1, y0) - v(x0, y0)) * sx;
          final b = v(x0, y0 + 1) + (v(x0 + 1, y0 + 1) - v(x0, y0 + 1)) * sx;
          return a + (b - a) * sy;
        }

        return [
          for (var j = 0; j < _n; j++)
            for (var i = 0; i < _n; i++)
              sample(g1, 9, i / _n * 8, j / _n * 8) * 0.65 + sample(g2, 17, i / _n * 16, j / _n * 16) * 0.35,
        ];
      });

  @override
  void paint(Canvas canvas, Size size) {
    final noise = _noise();
    final cell = size.width / _n;
    final paint = Paint();
    canvas.drawRect(Offset.zero & size, Paint()..color = primary);
    for (var j = 0; j < _n; j++) {
      for (var i = 0; i < _n; i++) {
        final v = noise[j * _n + i];
        if (v < 0.58) continue; // terras: só os picos do ruído (menos área)
        paint.color = Color.lerp(secondary, Colors.white, ((v - 0.58) * 1.2).clamp(0.0, 0.35))!;
        canvas.drawRect(Rect.fromLTWH(i * cell, j * cell, cell + 0.6, cell + 0.6), paint);
      }
    }
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.4),
          radius: 0.95,
          colors: [Colors.white.withValues(alpha: 0.18), Colors.transparent, Colors.black.withValues(alpha: 0.65)],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant PlanetPainter old) =>
      old.primary != primary || old.secondary != secondary || old.seed != seed;
}

class _StarfieldPainter extends CustomPainter {
  const _StarfieldPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    final rnd = Random(7);
    for (var i = 0; i < 260; i++) {
      final p = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      canvas.drawCircle(p, rnd.nextDouble() * 1.3 + 0.2, Paint()..color = Colors.white.withValues(alpha: rnd.nextDouble() * 0.7 + 0.2));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _WorldOverlayPainter extends CustomPainter {
  _WorldOverlayPainter({required this.world, required this.stars, this.selected, this.drawing, this.laneFrom});
  final WorldState world;
  final bool stars;
  final String? selected;
  final String? drawing;
  final String? laneFrom;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Object? x, Object? y) => Offset(((x as num?) ?? 0.5) * size.width, ((y as num?) ?? 0.5) * size.height);
    if (stars) {
      final byId = {for (final p in world.planets) p['id']: p};
      for (final l in world.lanes) {
        final a = byId[l['a']], b = byId[l['b']];
        if (a == null || b == null) continue;
        final color = laneColor(l['type'] as String?);
        final paint = Paint()
          ..color = color.withValues(alpha: 0.85)
          ..strokeWidth = l['type'] == 'military' ? 3.5 : (l['type'] == 'commercial' ? 2.5 : 1.5)
          ..style = PaintingStyle.stroke;
        final pa = at(a['x'], a['y']), pb = at(b['x'], b['y']);
        if (l['type'] == 'common') {
          // Tracejado para rotas comuns.
          final d = pb - pa;
          final len = d.distance;
          for (var t = 0.0; t < len; t += 12) {
            canvas.drawLine(pa + d * (t / len), pa + d * ((t + 6).clamp(0, len) / len), paint);
          }
        } else {
          canvas.drawLine(pa, pb, paint);
        }
      }
      return;
    }
    for (final r in world.regions) {
      final pts = ((r['points'] as List?) ?? const []).map((e) => at((e as List)[0], e[1])).toList();
      if (pts.isEmpty) continue;
      final isSel = r['id'] == selected || r['id'] == drawing;
      final path = Path()..addPolygon(pts, r['id'] != drawing);
      if (isSel) {
        canvas.drawPath(path, Paint()..color = HubColors.gold.withValues(alpha: 0.12));
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..color = HubColors.gold.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSel ? 3 : 1.6
          ..color = isSel ? HubColors.gold : Colors.white.withValues(alpha: 0.75),
      );
      if (r['id'] == drawing) {
        for (final p in pts) {
          canvas.drawCircle(p, 4, Paint()..color = HubColors.gold);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WorldOverlayPainter old) => true;
}
