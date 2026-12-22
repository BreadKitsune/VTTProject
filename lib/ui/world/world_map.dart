import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'star_extras.dart';
import 'zones.dart';

/// Mapa-mundi (imagem importada + regiões contornadas) ou mapa estelar
/// (Starfinder: planetas gerados por ruído e rotas de hiperespaço).
/// É só visual: quando o mestre mostra, os jogadores só consultam regiões.
///
/// Estado em `campaign['world']`:
/// `{image, regions:[{id,name,points:[[x,y]],image,description}],
///   planets:[{id,name,x,y,size,primary,secondary,image,description,fauna,satellites,seed,
///     ring,ringColor,belt,beltColor,moons:[{primary,secondary,seed}]}],
///   lanes:[{id,a,b,type}], sectors:[{id,name,color,description,points:[[x,y]]}], shown}`
/// (coordenadas de 0 a 1).
class WorldState {
  WorldState(this.campaign);
  final Map<String, dynamic> campaign;

  /// Estado do mundo. Um mapa de tipo fechado (ex.: `Map<String, Object>`)
  /// vira `Map<String, dynamic>` uma vez, para aceitar listas novas (setores).
  Map<String, dynamic> get data {
    final w = campaign['world'];
    if (w is Map<String, dynamic> && w is! Map<String, Object>) return w;
    return campaign['world'] = w is Map ? Map<String, dynamic>.from(w) : <String, dynamic>{};
  }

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
  List<Map<String, dynamic>> get sectors => _list('sectors');
  String? get image => data['image'] as String?;
  bool get shown => data['shown'] == true;

  static String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  /// Imagens usadas (para enviar aos jogadores), com os mapas das zonas.
  List<String> get assetPaths => [
        ?image,
        ...nodeImages(data),
        for (final p in planets) ?p['image'] as String?,
      ];
}

const laneTypes = ['common', 'commercial', 'military'];

/// Rotas: comum = branca, comercial = verde, militar = vermelha.
Color laneColor(String? type) => switch (type) {
      'commercial' => const Color(0xFF4CD964),
      'military' => const Color(0xFFE5332A),
      _ => const Color(0xFFFFFFFF),
    };

/// Tipos de ponto celeste do mapa estelar.
const celestialKinds = ['planet', 'nebula', 'blackhole', 'wormhole'];

/// Tamanho do "espaço" do mapa estelar em pixels (coordenadas 0..1 viram isso).
const Size starSpace = Size(2400, 1600);

/// Verde do marcador "os jogadores estão aqui".
const partyGreen = Color(0xFF39FF6A);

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
    this.path = const [],
    this.floor = const [],
    this.onPath,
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

  /// Mapa-mundi: zonas com mapa abertas, do mundo para dentro.
  final List<String> path;
  final ValueChanged<List<String>>? onPath;

  /// Jogador: mapa onde o mestre está (não sobe acima dele).
  final List<String> floor;

  @override
  State<WorldMapView> createState() => _WorldMapViewState();
}

class _WorldMapViewState extends State<WorldMapView> with TickerProviderStateMixin {
  String? _hover;

  /// Setor destacado por um clique (outro clique no mesmo desmarca).
  String? _sector;
  Offset? _doubleAt;

  /// Faixas e brilho dos setores (uma volta por minuto).
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(seconds: 60));

  // Mapa estelar: vista com arrastar/zoom.
  final _view = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  Animation<Matrix4>? _move;
  Size? _fittedFor;
  Size _viewport = Size.zero;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      final m = _move;
      if (m != null) _view.value = m.value;
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    _anim.dispose();
    _view.dispose();
    super.dispose();
  }

  static Offset _pos(Map<String, dynamic> p) =>
      Offset(((p['x'] as num?) ?? 0.5) * starSpace.width, ((p['y'] as num?) ?? 0.5) * starSpace.height);

  /// Enquadra todos os pontos celestes (o máximo de planetas possível).
  Matrix4 _fitMatrix() {
    final pts = widget.world.planets;
    Rect box;
    if (pts.isEmpty) {
      box = Offset.zero & starSpace;
    } else {
      box = Rect.fromCenter(center: _pos(pts.first), width: 0, height: 0);
      for (final p in pts) {
        final r = ((p['size'] as num?) ?? 22).toDouble();
        box = box.expandToInclude(Rect.fromCircle(center: _pos(p), radius: r));
      }
      box = box.inflate(90);
    }
    final v = _viewport;
    final scale = min(v.width / box.width, v.height / box.height).clamp(0.15, 1.6).toDouble();
    return Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(v.width / 2 - box.center.dx * scale, v.height / 2 - box.center.dy * scale, 0);
  }

  void _animateTo(Matrix4 target) {
    _move = Matrix4Tween(begin: _view.value, end: target)
        .animate(CurvedAnimation(parent: _anim, curve: Curves.easeInOutCubic));
    _anim.forward(from: 0);
  }

  /// Centraliza a vista (botão "Centralizar").
  void recenter() => _animateTo(_fitMatrix());

  /// Viaja até o outro lado do buraco de minhoca.
  void _jump(Map<String, dynamic> wormhole) {
    final other = widget.world.planets.where((p) => p['id'] == wormhole['link']).firstOrNull;
    if (other == null) return;
    final scale = _view.value.getMaxScaleOnAxis();
    final c = _pos(other);
    _animateTo(Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(_viewport.width / 2 - c.dx * scale, _viewport.height / 2 - c.dy * scale, 0));
    if (widget.isDm) widget.onSelect?.call(other['id'] as String);
  }

  String? _local(String? path) {
    if (path == null) return null;
    final p = widget.resolve?.call(path) ?? path;
    return File(p).existsSync() ? p : null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.stars) return _buildStars(context);
    final s = context.strings;
    final w = widget.world;
    final path = validPath(w.data, widget.path);
    final node = nodeAt(w.data, path);
    final img = _local(node == w.data ? w.image : node['image'] as String?);
    if (nodeList(node, 'regions').isNotEmpty && !_pulse.isAnimating) _pulse.repeat();
    final drawing = widget.drawingRegion;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: FutureBuilder<Size?>(
        future: imageSizeOf(img),
        builder: (context, snap) {
          final space = zoneSpace(snap.data);
          currentZoneSpace = space;
          final set = ShapeSet(nodeList(node, 'regions'), space);
          final pois = nodeList(node, 'pois');
          final k = space.width / 2400;
          return Stack(children: [
            const Positioned.fill(child: ColoredBox(color: HubColors.background)),
            Positioned.fill(
              child: InteractiveViewer(
                key: ValueKey('zone-view-${path.join('/')}'),
                minScale: 0.5,
                maxScale: 8,
                child: Center(
                  child: FittedBox(
                    child: SizedBox.fromSize(
                      key: const ValueKey('zone-space'),
                      size: space,
                      child: MouseRegion(
                        onHover: drawing != null ? (e) => set.hover(drawing, e.localPosition) : null,
                        onExit: drawing != null ? (_) => set.hover(drawing, null) : null,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) => _zoneTap(set, d.localPosition),
                          onDoubleTapDown: (d) => _doubleAt = d.localPosition,
                          onDoubleTap: () => _zoneDouble(context, set, path),
                          child: Stack(clipBehavior: Clip.none, children: [
                            Positioned.fill(
                              child: img != null
                                  ? Image.file(File(img), fit: BoxFit.fill)
                                  : Container(
                                      color: HubColors.panel,
                                      alignment: Alignment.center,
                                      child: Text(s.t('world.noImage'), style: TextStyle(color: HubColors.textMuted, fontSize: 28 * k)),
                                    ),
                            ),
                            Positioned.fill(
                              child: IgnorePointer(
                                child: ListenableBuilder(
                                  listenable: Listenable.merge([shapeAnchor, shapeHover, shapeArmed]),
                                  builder: (context, _) => CustomPaint(
                                    painter: ZonePainter(set: set, anim: _pulse, highlighted: widget.selectedId ?? _hover, drawing: drawing),
                                  ),
                                ),
                              ),
                            ),
                            for (final p in pois) _poi(context, p, space, k),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 8,
              top: 8,
              child: ZoneHierarchy(
                root: w.data,
                path: path,
                rootName: s.t('zone.world'),
                floor: widget.floor,
                onPath: (p) {
                  setState(() => _hover = null);
                  widget.onPath?.call(p);
                },
              ),
            ),
            if (drawing != null)
              Positioned(
                right: 10,
                top: 10,
                child: Chip(
                  avatar: const Icon(Icons.gesture, size: 16),
                  label: Text(s.t(drawing.startsWith('poi:') ? 'zone.placePoi' : 'world.drawing')),
                ),
              ),
          ]);
        },
      ),
    );
  }

  /// Ponto de interesse: ícone com o nome embaixo; dois cliques mostram o que é.
  Widget _poi(BuildContext context, Map<String, dynamic> p, Size space, double k) {
    final size = 46.0 * max(k, 0.5);
    final at = Offset(((p['x'] as num?) ?? 0.5) * space.width, ((p['y'] as num?) ?? 0.5) * space.height);
    return Positioned(
      left: at.dx - 80 * max(k, 0.5),
      top: at.dy - size / 2,
      width: 160 * max(k, 0.5),
      child: GestureDetector(
        key: ValueKey('poi-${p['id']}'),
        onDoubleTap: () => showPoiInfo(context, p),
        onTap: () => setState(() => _hover = p['id'] as String?),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: HubColors.panel.withValues(alpha: 0.85),
              shape: BoxShape.circle,
              border: Border.all(color: _hover == p['id'] ? Colors.white : HubColors.gold, width: 2 * max(k, 0.6)),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6)],
            ),
            alignment: Alignment.center,
            child: ZoneIcon((p['icon'] as String?) ?? 'star', size: size * 0.6),
          ),
          Text('${p['name'] ?? ''}',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 20 * max(k, 0.5), fontWeight: FontWeight.w700, color: Colors.white, shadows: const [Shadow(blurRadius: 4), Shadow(blurRadius: 2)])),
        ]),
      ),
    );
  }

  /// Um clique: marca o canto da zona sendo desenhada, ou destaca/desmarca
  /// a zona clicada.
  void _zoneTap(ShapeSet set, Offset pos) {
    if (widget.drawingRegion != null) {
      widget.onRegionPoint?.call(Offset(pos.dx / set.space.width, pos.dy / set.space.height));
      return;
    }
    final z = set.at(pos);
    final next = z == null || z['id'] == (widget.selectedId ?? _hover) ? null : z['id'] as String;
    setState(() => _hover = next);
    widget.onSelect?.call(next);
  }

  /// Dois cliques numa zona: com mapa, entra nele; sem, mostra a descrição.
  void _zoneDouble(BuildContext context, ShapeSet set, List<String> path) {
    final at = _doubleAt;
    if (at == null || widget.drawingRegion != null) return;
    final z = set.at(at);
    if (z == null) return;
    if (z['image'] != null) {
      setState(() => _hover = null);
      widget.onSelect?.call(null);
      widget.onPath?.call([...path, z['id'] as String]);
    } else {
      showZoneInfo(context, z);
    }
  }

  /// Clique no mapa estelar: marca canto do setor sendo desenhado, ou
  /// destaca/desmarca o setor clicado.
  void _starTap(Offset pos) {
    if (widget.drawingRegion != null) {
      widget.onRegionPoint?.call(Offset(pos.dx / starSpace.width, pos.dy / starSpace.height));
      return;
    }
    final sec = sectorAt(widget.world, pos);
    final cur = _sector ?? (widget.world.sectors.any((x) => x['id'] == widget.selectedId) ? widget.selectedId : null);
    final next = sec == null || sec['id'] == cur ? null : sec['id'] as String;
    setState(() => _sector = next);
    widget.onSelect?.call(next);
  }

  /// Dois cliques seguidos num setor: descrição e corpos celestes dele.
  void _starDouble(BuildContext context) {
    final at = _doubleAt;
    final sec = at == null ? null : sectorAt(widget.world, at);
    if (sec == null) return;
    setState(() => _sector = sec['id'] as String);
    widget.onSelect?.call(sec['id'] as String);
    showSectorInfo(context, widget.world, sec, resolve: _local);
  }

  Widget _buildStars(BuildContext context) {
    final s = context.strings;
    final w = widget.world;
    if (w.sectors.isNotEmpty && !_pulse.isAnimating) _pulse.repeat();
    final drawing = widget.drawingRegion != null;
    return LayoutBuilder(builder: (context, box) {
      final vp = Size(box.maxWidth, box.maxHeight);
      _viewport = vp;
      if (_fittedFor != vp && vp.width > 0 && vp.height > 0) {
        // Sempre abre centralizado mostrando o máximo de pontos.
        _fittedFor = vp;
        _view.value = _fitMatrix();
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Colors.black)),
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _view,
              constrained: false,
              boundaryMargin: const EdgeInsets.all(double.infinity),
              minScale: 0.1,
              maxScale: 6,
              onInteractionStart: (_) => _anim.stop(),
              child: SizedBox.fromSize(
                size: starSpace,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(
                    child: MouseRegion(
                      onHover: drawing ? (e) => hoverSector(w, widget.drawingRegion, e.localPosition) : null,
                      onExit: drawing ? (_) => hoverSector(w, widget.drawingRegion, null) : null,
                      child: GestureDetector(
                      key: const ValueKey('star-space'),
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => _starTap(d.localPosition),
                      onDoubleTapDown: drawing || w.sectors.isEmpty ? null : (d) => _doubleAt = d.localPosition,
                      onDoubleTap: drawing || w.sectors.isEmpty ? null : () => _starDouble(context),
                      child: const RepaintBoundary(child: CustomPaint(painter: _StarfieldPainter())),
                    ),
                    ),
                  ),
                  if (w.sectors.isNotEmpty)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: SectorPainter(
                            world: w,
                            anim: _pulse,
                            highlighted: _sector ?? widget.selectedId,
                            drawing: widget.drawingRegion,
                          ),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _WorldOverlayPainter(world: w, stars: true)),
                    ),
                  ),
                  for (final p in w.planets) _point(context, p),
                ]),
              ),
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: IconButton.filledTonal(
              tooltip: s.t('world.center'),
              icon: const Icon(Icons.center_focus_strong),
              onPressed: recenter,
            ),
          ),
          if (widget.isDm)
            Positioned(
              left: 10,
              bottom: 8,
              right: 60,
              child: Text(s.t('world.panHint'),
                  style: const TextStyle(fontSize: 11, color: Colors.white54, shadows: [Shadow(blurRadius: 3)])),
            )
          else if (w.planets.any((p) => p['kind'] == 'wormhole'))
            Positioned(
              left: 10,
              bottom: 8,
              child: Text(s.t('world.wormholeHint'),
                  style: const TextStyle(fontSize: 11, color: Colors.white54, shadows: [Shadow(blurRadius: 3)])),
            ),
        ]),
      );
    });
  }

  Widget _point(BuildContext context, Map<String, dynamic> p) {
    final r = ((p['size'] as num?) ?? 22).toDouble();
    final selected = p['id'] == widget.selectedId;
    final party = p['id'] == widget.world.data['partyAt'];
    final kind = (p['kind'] as String?) ?? 'planet';
    final c = _pos(p);
    return Positioned(
      left: c.dx - r - 40,
      top: c.dy - r,
      width: r * 2 + 80,
      height: r * 2 + 18,
      child: Column(children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (widget.isDm) {
              widget.onSelect?.call(p['id'] as String);
            } else {
              showPlanetInfo(context, p, resolve: _local);
            }
          },
          onDoubleTap: kind == 'wormhole' ? () => _jump(p) : null,
          onPanUpdate: widget.isDm
              ? (d) {
                  p['x'] = (((p['x'] as num?) ?? 0.5) + d.delta.dx / starSpace.width).clamp(0.0, 1.0);
                  p['y'] = (((p['y'] as num?) ?? 0.5) + d.delta.dy / starSpace.height).clamp(0.0, 1.0);
                  setState(() {});
                }
              : null,
          onPanEnd: widget.isDm ? (_) => widget.onChanged() : null,
          child: Container(
            width: r * 2,
            height: r * 2,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                if (party) ...[
                  const BoxShadow(color: partyGreen, blurRadius: 18, spreadRadius: 4),
                  BoxShadow(color: partyGreen.withValues(alpha: 0.5), blurRadius: 36, spreadRadius: 8),
                ] else if (kind == 'planet')
                  BoxShadow(
                      color: Color((p['primary'] as num?)?.toInt() ?? 0xFF2B5C8A).withValues(alpha: 0.6),
                      blurRadius: selected ? 22 : 10),
              ],
              border: party
                  ? Border.all(color: partyGreen, width: 3)
                  : selected
                      ? Border.all(color: Colors.white, width: 2)
                      : null,
            ),
            child: OrbitingBody(point: p, resolve: _local),
          ),
        ),
        IgnorePointer(
          child: Text('${p['name'] ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.visible,
              softWrap: false,
              style: TextStyle(
                  fontSize: 11, color: party ? partyGreen : Colors.white, shadows: const [Shadow(blurRadius: 4)])),
        ),
      ]),
    );
  }
}

/// Ficha do planeta para os jogadores (roleplay).
Future<void> showPlanetInfo(BuildContext context, Map<String, dynamic> p, {String? Function(String?)? resolve}) {
  final s = context.strings;
  final img = resolve?.call(p['image'] as String?);
  final kind = (p['kind'] as String?) ?? 'planet';
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${p['name'] ?? ''}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: celestialPreview(p, 140, resolve: (_) => img != null && File(img).existsSync() ? img : null)),
            const SizedBox(height: 6),
            Center(child: Text(s.t('world.kind.$kind'), style: const TextStyle(color: HubColors.textMuted))),
            if (kind == 'wormhole') ...[
              const SizedBox(height: 4),
              Center(
                  child: Text(s.t('world.wormholeHint'),
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: HubColors.textMuted))),
            ],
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

/// Desenho de um ponto celeste (planeta, nebulosa, buraco negro ou de minhoca).
class CelestialBody extends StatelessWidget {
  const CelestialBody({super.key, required this.point, this.resolve});
  final Map<String, dynamic> point;
  final String? Function(String?)? resolve;

  @override
  Widget build(BuildContext context) {
    final p = point;
    final kind = (p['kind'] as String?) ?? 'planet';
    final primary = Color((p['primary'] as num?)?.toInt() ?? 0xFF2B5C8A);
    final secondary = Color((p['secondary'] as num?)?.toInt() ?? 0xFF3E6B35);
    final seed = (p['seed'] as num?)?.toInt() ?? 1;
    if (kind == 'planet') {
      final img = resolve?.call(p['image'] as String?);
      return ClipOval(
        child: img != null
            ? Image.file(File(img), fit: BoxFit.cover)
            : CustomPaint(painter: PlanetPainter(primary: primary, secondary: secondary, seed: seed)),
      );
    }
    return CustomPaint(painter: CelestialPainter(kind: kind, primary: primary, secondary: secondary, seed: seed));
  }
}

class CelestialPainter extends CustomPainter {
  CelestialPainter({required this.kind, required this.primary, required this.secondary, required this.seed});
  final String kind;
  final Color primary;
  final Color secondary;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final rnd = Random(seed);
    switch (kind) {
      case 'nebula':
        for (var i = 0; i < 9; i++) {
          final a = rnd.nextDouble() * pi * 2, d = rnd.nextDouble() * r * 0.55;
          canvas.drawCircle(
            c + Offset(cos(a) * d, sin(a) * d),
            r * (0.35 + rnd.nextDouble() * 0.3),
            Paint()
              ..color = (i.isEven ? primary : secondary).withValues(alpha: 0.32)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.22),
          );
        }
        for (var i = 0; i < 10; i++) {
          final a = rnd.nextDouble() * pi * 2, d = rnd.nextDouble() * r * 0.8;
          canvas.drawCircle(c + Offset(cos(a) * d, sin(a) * d), 0.6 + rnd.nextDouble(), Paint()..color = Colors.white70);
        }
      case 'blackhole':
        canvas.drawCircle(
          c,
          r * 0.85,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.28
            ..color = const Color(0xFFFF9A3C).withValues(alpha: 0.8)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.12),
        );
        canvas.drawCircle(
          c,
          r * 0.7,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0xFFFFE2A8),
        );
        canvas.drawCircle(c, r * 0.62, Paint()..color = Colors.black);
      case 'wormhole':
        for (var i = 0; i < 6; i++) {
          final rr = r * (0.95 - i * 0.14);
          canvas.drawArc(
            Rect.fromCircle(center: c, radius: rr),
            i * 0.9 + rnd.nextDouble(),
            pi * 1.3,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2
              ..strokeCap = StrokeCap.round
              ..color = Color.lerp(primary, const Color(0xFF5CE1E6), i / 5)!,
          );
        }
        canvas.drawCircle(
          c,
          r * 0.25,
          Paint()
            ..shader = RadialGradient(colors: [Colors.white, const Color(0xFF5CE1E6).withValues(alpha: 0)])
                .createShader(Rect.fromCircle(center: c, radius: r * 0.25)),
        );
    }
  }

  @override
  bool shouldRepaint(covariant CelestialPainter old) =>
      old.kind != kind || old.primary != primary || old.secondary != secondary || old.seed != seed;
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
    final count = (260 * size.width * size.height / (1000 * 700)).clamp(260, 1600).toInt();
    for (var i = 0; i < count; i++) {
      final p = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      canvas.drawCircle(p, rnd.nextDouble() * 1.3 + 0.2, Paint()..color = Colors.white.withValues(alpha: rnd.nextDouble() * 0.7 + 0.2));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _WorldOverlayPainter extends CustomPainter {
  _WorldOverlayPainter({required this.world, required this.stars});
  final WorldState world;
  final bool stars;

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
          ..color = color.withValues(alpha: l['type'] == 'common' || l['type'] == null ? 0.75 : 0.9)
          ..strokeWidth = l['type'] == 'military' ? 3.5 : (l['type'] == 'commercial' ? 2.5 : 1.5)
          ..style = PaintingStyle.stroke;
        final pa = at(a['x'], a['y']), pb = at(b['x'], b['y']);
        if (l['type'] == 'common' || l['type'] == null) {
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
    }
  }

  @override
  bool shouldRepaint(covariant _WorldOverlayPainter old) => true;
}
