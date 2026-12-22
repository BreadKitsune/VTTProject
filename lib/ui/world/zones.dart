import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'shapes.dart';

/// Zonas do mapa-mundi ("mapa-ception"): cada mapa (o mundo ou uma zona com
/// mapa próprio) tem `regions` (zonas) e `pois` (pontos de interesse). Uma
/// zona com `image` vira um mapa: clique duplo entra nele, com sub-zonas.
///
/// Zona: `{id, name, color, icon, description, points, cut, image,
/// regions, pois}`. Ponto: `{id, name, icon, description, x, y}`.

/// Lista de um mapa (zonas ou pontos), sempre como `Map<String, dynamic>`.
List<Map<String, dynamic>> nodeList(Map<String, dynamic> node, String key) {
  final raw = node[key];
  // Lista de tipo fechado (ex.: `List<Map<String, Object>>`) vira editável.
  if (raw is List<Map<String, dynamic>> && raw is! List<Map<String, Object>>) return raw;
  final l = ((raw as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  node[key] = l;
  return l;
}

/// O mapa no caminho [path] (ids de zonas com mapa, do mundo para dentro).
/// Para no primeiro id que não existe ou não tem mapa.
Map<String, dynamic> nodeAt(Map<String, dynamic> root, List<String> path) {
  var node = root;
  for (final id in path) {
    final z = nodeList(node, 'regions').where((r) => r['id'] == id).firstOrNull;
    if (z == null || z['image'] == null) break;
    node = z;
  }
  return node;
}

/// Caminho válido (corta o que não existe mais).
List<String> validPath(Map<String, dynamic> root, List<String> path) {
  final out = <String>[];
  var node = root;
  for (final id in path) {
    final z = nodeList(node, 'regions').where((r) => r['id'] == id).firstOrNull;
    if (z == null || z['image'] == null) break;
    out.add(id);
    node = z;
  }
  return out;
}

/// Todas as imagens dos mapas e zonas (para enviar aos jogadores).
Iterable<String> nodeImages(Map<String, dynamic> node) sync* {
  for (final z in nodeList(node, 'regions')) {
    if (z['image'] is String) yield z['image'] as String;
    yield* nodeImages(z);
  }
}

/// Tamanho do mapa em pixels para as contas das formas: proporção da
/// imagem, lado maior com 2400 px.
Size zoneSpace(Size? image) {
  if (image == null || image.width <= 0 || image.height <= 0) return const Size(2400, 1600);
  final k = 2400 / max(image.width, image.height);
  return Size(image.width * k, image.height * k);
}

/// Espaço do mapa aberto agora (o mestre desenha nele).
Size currentZoneSpace = const Size(2400, 1600);

final Map<String, Future<Size?>> _sizes = {};

/// Tamanho em pixels de uma imagem (guardado por caminho).
Future<Size?> imageSizeOf(String? path) {
  if (path == null) return Future.value(null);
  return _sizes[path] ??= () async {
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(path);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      final size = Size(desc.width.toDouble(), desc.height.toDouble());
      desc.dispose();
      buffer.dispose();
      return size;
    } catch (_) {
      return null;
    }
  }();
}

// ------------------------------------------------------------ Ícones

/// Ícones das zonas (acima do nome) e dos pontos de interesse.
const zoneIconIds = [
  'crown', 'castle', 'city', 'village', 'forest', 'tree', 'mountain', 'volcano', 'water', 'port',
  'desert', 'snow', 'plains', 'temple', 'ruins', 'danger', 'camp', 'treasure', 'star',
];

IconData? zoneIconData(String? id) => switch (id) {
      'castle' => Icons.castle,
      'city' => Icons.location_city,
      'village' => Icons.cottage,
      'forest' => Icons.forest,
      'tree' => Icons.park,
      'mountain' => Icons.landscape,
      'volcano' => Icons.volcano,
      'water' => Icons.water,
      'port' => Icons.anchor,
      'desert' => Icons.wb_sunny,
      'snow' => Icons.ac_unit,
      'plains' => Icons.grass,
      'temple' => Icons.account_balance,
      'ruins' => Icons.fort,
      'danger' => Icons.dangerous,
      'camp' => Icons.holiday_village,
      'treasure' => Icons.diamond,
      'star' => Icons.star,
      _ => null,
    };

/// Ícone da zona (a coroa é desenhada; os outros são do Material).
class ZoneIcon extends StatelessWidget {
  const ZoneIcon(this.id, {super.key, this.size = 20, this.color = HubColors.gold});
  final String? id;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (id == 'crown') return CustomPaint(size: Size.square(size), painter: _CrownPainter(color));
    final d = zoneIconData(id);
    return d == null ? SizedBox(width: size, height: size) : Icon(d, size: size, color: color);
  }
}

class _CrownPainter extends CustomPainter {
  _CrownPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => paintCrown(canvas, Offset.zero & size, color);

  @override
  bool shouldRepaint(covariant _CrownPainter old) => old.color != color;
}

/// Coroa em [r] (também usada no desenho do mapa).
void paintCrown(Canvas canvas, Rect r, Color color) {
  final w = r.width, h = r.height;
  final p = Path()
    ..moveTo(r.left + w * 0.1, r.top + h * 0.78)
    ..lineTo(r.left + w * 0.1, r.top + h * 0.3)
    ..lineTo(r.left + w * 0.32, r.top + h * 0.52)
    ..lineTo(r.left + w * 0.5, r.top + h * 0.18)
    ..lineTo(r.left + w * 0.68, r.top + h * 0.52)
    ..lineTo(r.left + w * 0.9, r.top + h * 0.3)
    ..lineTo(r.left + w * 0.9, r.top + h * 0.78)
    ..close();
  canvas.drawPath(p, Paint()..color = color);
  canvas.drawRect(Rect.fromLTRB(r.left + w * 0.1, r.top + h * 0.83, r.left + w * 0.9, r.top + h * 0.92), Paint()..color = color);
}

/// Pinta o ícone [id] centrado em [c] (no CustomPainter do mapa).
void paintZoneIcon(Canvas canvas, String? id, Offset c, double size, Color color) {
  if (id == 'crown') {
    paintCrown(canvas, Rect.fromCenter(center: c, width: size, height: size), color);
    return;
  }
  final d = zoneIconData(id);
  if (d == null) return;
  final tp = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(d.codePoint),
      style: TextStyle(fontSize: size, fontFamily: d.fontFamily, package: d.fontPackage, color: color, shadows: const [Shadow(blurRadius: 4)]),
    ),
  )..layout();
  tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
}

/// Cores das zonas (vivas, para aparecer sobre o mapa).
const zoneColors = [0xFFE8C26A, 0xFF5CE1E6, 0xFF39FF6A, 0xFFFF6B3D, 0xFFFF4B8B, 0xFFB388FF, 0xFF4D8BFF, 0xFFFFFFFF];

// ------------------------------------------------------------ Desenho

/// Zonas no mapa: contorno brilhante na cor, faixas por dentro, ícone acima
/// do nome no centro (mesmo visual dos setores do Starfinder).
class ZonePainter extends CustomPainter {
  ZonePainter({required this.set, required this.anim, this.highlighted, this.drawing}) : super(repaint: anim);
  final ShapeSet set;
  final Animation<double> anim;
  final String? highlighted;
  final String? drawing;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value * 60;
    final k = size.width / 2400; // traços proporcionais ao mapa
    for (final z in set.items) {
      final pts = set.points(z);
      if (pts.isEmpty) continue;
      final color = Color((z['color'] as num?)?.toInt() ?? zoneColors.first);
      final hi = z['id'] == highlighted;
      if (pts.length >= 3) {
        final path = set.path(z)!;
        final b = path.getBounds();
        canvas.save();
        canvas.clipPath(path);
        canvas.drawPath(path, Paint()..color = color.withValues(alpha: hi ? 0.14 : 0.05));
        final gap = 36.0 * max(k, 0.5);
        final shift = (t * 18 * max(k, 0.5)) % gap;
        final stripe = Paint()
          ..strokeWidth = 11 * max(k, 0.5)
          ..color = color.withValues(alpha: hi ? 0.18 : 0.07);
        for (var q = b.left - b.bottom - gap * 2 - shift; q < b.right - b.top + gap; q += gap) {
          canvas.drawLine(Offset(q + b.top, b.top), Offset(q + b.bottom, b.bottom), stripe);
        }
        canvas.restore();
        final pulse = 0.85 + 0.15 * sin(t * 2.2);
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (hi ? 14 : 8) * max(k, 0.5)
            ..color = color.withValues(alpha: (hi ? 0.75 : 0.4) * pulse)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, hi ? 8 : 5),
        );
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (hi ? 3 : 2) * max(k, 0.5)
            ..color = color,
        );
        final at = shapeLabelPoint(z, path);
        final fs = (hi ? 30.0 : 26.0) * max(k, 0.5);
        final tp = TextPainter(
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          text: TextSpan(
            text: '${z['name'] ?? ''}',
            style: TextStyle(
                fontSize: fs, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: color, shadows: const [Shadow(blurRadius: 6), Shadow(blurRadius: 2)]),
          ),
        )..layout(maxWidth: max(80, b.width));
        tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
        // Ícone acima do nome; zona com mapa ganha um selo de "entrar".
        if (z['icon'] != null) paintZoneIcon(canvas, z['icon'] as String?, at - Offset(0, tp.height / 2 + fs * 0.9), fs * 1.5, color);
        if (z['image'] != null) {
          final mark = TextPainter(
            textDirection: TextDirection.ltr,
            text: TextSpan(
              text: String.fromCharCode(Icons.zoom_in_map.codePoint),
              style: TextStyle(fontSize: fs * 0.8, fontFamily: Icons.zoom_in_map.fontFamily, package: Icons.zoom_in_map.fontPackage, color: color),
            ),
          )..layout();
          mark.paint(canvas, at + Offset(tp.width / 2 + 4, -mark.height / 2));
        }
      } else {
        canvas.drawPoints(ui.PointMode.polygon, pts, Paint()
          ..strokeWidth = 2 * max(k, 0.5)
          ..color = color);
      }
      if (z['id'] == drawing) {
        for (final p in pts) {
          canvas.drawCircle(p, 5 * max(k, 0.6), Paint()..color = color);
        }
      } else if (drawing != null) {
        for (final p in set.verts(z)) {
          canvas.drawCircle(p, 4 * max(k, 0.6), Paint()..color = Colors.white.withValues(alpha: 0.7));
        }
      }
    }
    final anchor = shapeAnchor.value;
    if (drawing != null && anchor != null) {
      canvas.drawCircle(anchor, 7 * max(k, 0.6), Paint()..color = Colors.white);
      final hover = shapeHover.value;
      if (hover != null && (hover - anchor).distance > 4) {
        final pre = Path()..addPolygon(twoClickShape(shapeTool.value, anchor, shapeArmed.value ?? hover), true);
        canvas.drawPath(pre, Paint()..color = Colors.white.withValues(alpha: 0.08));
        canvas.drawPath(pre, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.7));
      }
    }
    final armed = shapeArmed.value;
    if (drawing != null && armed != null) {
      canvas.drawCircle(armed, 8 * max(k, 0.6), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFFFFE066));
    }
  }

  @override
  bool shouldRepaint(covariant ZonePainter old) => true;
}

// ------------------------------------------------------------ Pop-ups

/// Zona sem mapa (ou o "i" da zona aberta): nome, ícone, descrição e os
/// pontos de interesse e sub-zonas de dentro.
Future<void> showZoneInfo(BuildContext context, Map<String, dynamic> zone, {VoidCallback? onEnter}) {
  final s = context.strings;
  final color = Color((zone['color'] as num?)?.toInt() ?? zoneColors.first);
  final subs = nodeList(zone, 'regions');
  final pois = nodeList(zone, 'pois');
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        if (zone['icon'] != null) ...[ZoneIcon(zone['icon'] as String?, size: 22, color: color), const SizedBox(width: 8)],
        Expanded(child: Text('${zone['name'] ?? ''}')),
      ]),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if ((zone['description'] as String?)?.isNotEmpty ?? false) Text('${zone['description']}'),
            if (subs.isNotEmpty) ...[
              SectionTitle(s.t('zone.subzones')),
              for (final z in subs)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: ZoneIcon((z['icon'] as String?) ?? 'star', size: 18, color: Color((z['color'] as num?)?.toInt() ?? zoneColors.first)),
                  title: Text('${z['name'] ?? ''}'),
                ),
            ],
            if (pois.isNotEmpty) ...[
              SectionTitle(s.t('zone.pois')),
              for (final p in pois)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: ZoneIcon((p['icon'] as String?) ?? 'star', size: 18),
                  title: Text('${p['name'] ?? ''}'),
                  onTap: () => showPoiInfo(ctx, p),
                ),
            ],
          ]),
        ),
      ),
      actions: [
        if (onEnter != null)
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              onEnter();
            },
            icon: const Icon(Icons.zoom_in_map),
            label: Text(s.t('zone.enter')),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
      ],
    ),
  );
}

/// Ponto de interesse: ícone, nome e descrição.
Future<void> showPoiInfo(BuildContext context, Map<String, dynamic> poi) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          ZoneIcon((poi['icon'] as String?) ?? 'star', size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text('${poi['name'] ?? ''}')),
        ]),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(child: Text('${poi['description'] ?? ''}')),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('common.close')))],
      ),
    );

/// Hierarquia de mapas e zonas, compacta (no canto do mapa): o caminho atual
/// e, aberta, a árvore toda; tocar numa zona com mapa entra nela.
class ZoneHierarchy extends StatefulWidget {
  const ZoneHierarchy({super.key, required this.root, required this.path, required this.onPath, required this.rootName, this.floor = const []});
  final Map<String, dynamic> root;
  final List<String> path;
  final ValueChanged<List<String>> onPath;
  final String rootName;

  /// Mapa mais alto que se pode abrir (jogador: onde o mestre está).
  final List<String> floor;

  bool _allowed(List<String> p) => p.length >= floor.length && p.take(floor.length).join('/') == floor.join('/');

  @override
  State<ZoneHierarchy> createState() => _ZoneHierarchyState();
}

class _ZoneHierarchyState extends State<ZoneHierarchy> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    // Caminho atual: Mundo › Zona › Sub-zona.
    final crumbs = <(String, List<String>)>[(widget.rootName, const [])];
    var node = widget.root;
    for (var i = 0; i < widget.path.length; i++) {
      final z = nodeList(node, 'regions').where((r) => r['id'] == widget.path[i]).firstOrNull;
      if (z == null) break;
      crumbs.add(('${z['name'] ?? ''}', widget.path.sublist(0, i + 1)));
      node = z;
    }
    Widget tree(Map<String, dynamic> n, List<String> at, int depth) {
      final zones = nodeList(n, 'regions');
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        for (final z in zones) ...[
          InkWell(
            key: ValueKey('zone-tree-${z['id']}'),
            onTap: z['image'] == null || !widget._allowed([...at, z['id'] as String]) ? null : () => widget.onPath([...at, z['id'] as String]),
            child: Padding(
              padding: EdgeInsets.only(left: 10.0 * depth, top: 2, bottom: 2, right: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ZoneIcon((z['icon'] as String?) ?? (z['image'] != null ? 'star' : null), size: 13, color: Color((z['color'] as num?)?.toInt() ?? zoneColors.first)),
                const SizedBox(width: 4),
                Flexible(
                  child: Text('${z['name'] ?? ''}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: z['image'] != null ? HubColors.text : HubColors.textMuted,
                        fontWeight: widget.path.join('/') == [...at, z['id']].join('/') ? FontWeight.w800 : FontWeight.normal,
                      )),
                ),
                if (z['image'] != null) const Icon(Icons.zoom_in_map, size: 12, color: HubColors.gold),
              ]),
            ),
          ),
          if (z['image'] != null) tree(z, [...at, z['id'] as String], depth + 1),
        ],
      ]);
    }

    return Material(
      color: HubColors.panel.withValues(alpha: 0.88),
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280, maxHeight: 360),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  key: const ValueKey('zone-tree-toggle'),
                  tooltip: s.t('zone.hierarchy'),
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  icon: Icon(_open ? Icons.account_tree : Icons.account_tree_outlined, color: HubColors.gold),
                  onPressed: () => setState(() => _open = !_open),
                ),
                Flexible(
                  child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                    for (var i = 0; i < crumbs.length; i++) ...[
                      if (i > 0) const Text(' › ', style: TextStyle(fontSize: 12, color: HubColors.textMuted)),
                      InkWell(
                        key: ValueKey('zone-crumb-$i'),
                        onTap: i == crumbs.length - 1 || !widget._allowed(crumbs[i].$2) ? null : () => widget.onPath(crumbs[i].$2),
                        child: Text(crumbs[i].$1,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: i == crumbs.length - 1 ? FontWeight.w800 : FontWeight.normal,
                                color: i == crumbs.length - 1 ? HubColors.gold : HubColors.text)),
                      ),
                    ],
                  ]),
                ),
              ]),
              if (_open) Padding(padding: const EdgeInsets.only(bottom: 4), child: tree(widget.root, const [], 0)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Lê a imagem como arquivo local (jogadores: o arquivo recebido do mestre).
String? localImage(String? path, String? Function(String path)? resolve) {
  if (path == null) return null;
  final p = resolve?.call(path) ?? path;
  return File(p).existsSync() ? p : null;
}
