import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../table/table_map.dart';
import '../theme.dart';
import 'map_draw.dart';
import 'relief_draw.dart';
import 'tile_textures.dart';

const double cellSize = TableMap.cell;

enum TablePart { all, base, top }

/// Desenha os tiles, a grade, as luzes e a névoa de guerra.
class TablePainter extends CustomPainter {
  TablePainter({
    required this.version,
    required this.map,
    required this.visible,
    required this.playerView,
    required this.showLights,
    this.hoverCell,
    this.light,
    this.sightPolys,
    this.dm = false,
    this.part = TablePart.all,
    this.viewLevel,
    this.mono,
    this.clear,
  }) : super(repaint: TileTextures.instance);

  /// Casas na visão verdadeira: sem escuridão (cor normal).
  final Set<int>? clear;

  /// Casas vistas só pela visão no escuro: menos escuras e em preto e branco.
  final Set<int>? mono;

  /// Altura de quem olha: pontes acima dela viram só uma sombra (penumbra).
  /// Null = vê todas.
  final int? viewLevel;

  /// Parte desenhada: com líquidos, a mesa vira duas camadas (chão embaixo;
  /// relevo, grade, muros, luz e névoa em cima) e os líquidos animados ficam
  /// no meio.
  final TablePart part;

  /// Polígonos do que cada token vê (muros desenhados): névoa precisa.
  final List<List<Offset>>? sightPolys;

  /// Mestre editando: mostra cadeados das portas.
  final bool dm;

  /// Nível de luz por casa (0–15); null com o mapa claro.
  final Uint8List? light;

  /// Versão do mapa: só redesenha quando ela (ou a névoa) muda.
  final int version;
  final TableMap map;

  /// Quadrados visíveis agora (null = névoa desligada).
  final Set<int>? visible;
  final bool playerView;
  final bool showLights;
  final Point<int>? hoverCell;

  // Camada fixa (tiles, chão, grade, muros e portas) vira uma imagem e só é
  // refeita quando o desenho do mapa muda: mover tokens não redesenha nada disso.
  static final Map<String, (ui.Image, double)> _staticCache = {};

  static (ui.Image, double) _staticImage(String key, Size size, void Function(Canvas) draw) {
    final hit = _staticCache.remove(key);
    if (hit != null) {
      _staticCache[key] = hit;
      return hit;
    }
    // Mapas grandes: imagem reduzida (no máximo 4096 px de lado).
    final scale = min(1.0, 4096 / max(size.width, size.height));
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(scale);
    draw(c);
    final pic = rec.endRecording();
    final img = pic.toImageSync(max(1, (size.width * scale).ceil()), max(1, (size.height * scale).ceil()));
    pic.dispose();
    final entry = (img, scale);
    _staticCache[key] = entry;
    while (_staticCache.length > 6) {
      final old = _staticCache.remove(_staticCache.keys.first);
      old?.$1.dispose();
    }
    return entry;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Com Vazio no mapa, o fundo é o espaço (desenhado por baixo da mesa).
    if (part != TablePart.top && !map.hasSpace) {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF14111A));
    }
    if (part != TablePart.top) paintMapBackground(canvas, map);
    final full = map.pixelSize;
    TileTextures.tints = map.tints;
    final (img, scale) = _staticImage('${map.layerSig}|${TileTextures.instance.loaded}|$dm|${part.name}', full, (c) {
      TileTextures.tints = map.tints;
      if (part != TablePart.top) _paintBase(c);
      if (part != TablePart.base) _paintTop(c);
    });
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(0, 0, img.width / scale, img.height / scale),
      Paint()..filterQuality = scale < 1 ? FilterQuality.medium : FilterQuality.none,
    );
    if (part != TablePart.base) _paintDynamic(canvas);
  }

  /// Imagem importada por baixo de tudo (recortada na grade).
  static void paintMapBackground(Canvas canvas, TableMap map) {
    final b = map.background;
    if (b == null) return;
    final img = TileTextures.instance.file(b.path);
    if (img == null) return;
    if (b.imgW == 0) {
      b.imgW = img.width;
      b.imgH = img.height;
    }
    canvas.save();
    canvas.clipRect(map.pixelRect);
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), b.rect,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Colors.white.withValues(alpha: b.opacity));
    canvas.restore();
  }

  void _paintBase(Canvas canvas) {

    for (var y = 0; y < map.height; y++) {
      for (var x = 0; x < map.width; x++) {
        final t = map.tileAt(x, y);
        // Com chão desenhado, o terreno especial (água, lava, abismo) vai por cima.
        if (t != null && (map.floors.isEmpty || !_special(t))) _drawTile(canvas, x, y, t);
      }
    }
    paintLayers(canvas, map, dm: dm);
    if (map.floors.isNotEmpty) {
      for (final e in map.tiles.entries) {
        final t = tileById(e.value, map.customTiles);
        if (t != null && _special(t)) _drawTile(canvas, e.key % map.width, e.key ~/ map.width, t);
      }
    }
  }

  void _paintTop(Canvas canvas) {
    paintRelief(canvas, map);

    // Grade (quadrados ou hexágonos).
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: map.gridAlpha)
      ..strokeWidth = 1;
    if (map.gridAlpha <= 0 || map.gridless) {
      // Sem grade (ou grid invisível).
    } else if (map.hex) {
      grid.style = PaintingStyle.stroke;
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          canvas.drawPath(Path()..addPolygon(map.polygon(x, y), true), grid);
        }
      }
    } else {
      for (var x = 0; x <= map.width; x++) {
        canvas.drawLine(Offset(x * cellSize, 0), Offset(x * cellSize, map.height * cellSize), grid);
      }
      for (var y = 0; y <= map.height; y++) {
        canvas.drawLine(Offset(0, y * cellSize), Offset(map.width * cellSize, y * cellSize), grid);
      }
    }

    // Casas cortadas pela borda da imagem calibrada: escurecidas e
    // riscadas (ninguém entra nelas).
    final cut = map.gridless ? const <int>{} : map.cutCells;
    if (cut.isNotEmpty) {
      final shade = Paint()..color = Colors.black.withValues(alpha: 0.45);
      final hatch = Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..strokeWidth = 1.5;
      for (final k in cut) {
        final poly = map.polygon(k % map.width, k ~/ map.width);
        canvas.drawPath(Path()..addPolygon(poly, true), shade);
        final r = Rect.fromPoints(poly.reduce((a, b) => Offset(min(a.dx, b.dx), min(a.dy, b.dy))),
            poly.reduce((a, b) => Offset(max(a.dx, b.dx), max(a.dy, b.dy))));
        canvas.drawLine(r.topLeft, r.bottomRight, hatch);
        canvas.drawLine(r.topRight, r.bottomLeft, hatch);
      }
    }

    paintWallsAndDoors(canvas, map, dm: dm);
  }

  void _paintDynamic(Canvas canvas) {
    // Pontes acima de quem olha: no lugar da ponte, só a penumbra embaixo dela
    // (dá para ver que há algo lá em cima).
    final vl = viewLevel;
    if (vl != null && map.bridges.isNotEmpty) {
      final shadow = Paint()
        ..color = Colors.black.withValues(alpha: 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      final edge = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.12);
      for (final k in map.bridges) {
        final x = k % map.width, y = k ~/ map.width;
        if (map.bridgeTop(x, y) <= vl) continue;
        final r = Rect.fromLTWH(x * cellSize, y * cellSize, cellSize, cellSize);
        canvas.drawRect(r.inflate(2), shadow);
        canvas.drawRect(r.deflate(3), edge);
      }
    }
    // Escuridão por nível de luz (estilo Minecraft): 15 = claro, 0 = escuro.
    final lv = light;
    if (lv != null) {
      final shade = Paint();
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          final k = map.key(x, y);
          final v = lv[k];
          if (v >= 15) continue;
          // Visão no escuro: enxerga como na penumbra (o cinza vem depois).
          if (clear != null && clear!.contains(k)) continue;
          final dark = mono != null && mono!.contains(k) ? 0.3 : (15 - v) / 15 * 0.72;
          shade.color = Colors.black.withValues(alpha: dark);
          if (map.hex) {
            canvas.drawPath(Path()..addPolygon(map.polygon(x, y), true), shade);
          } else {
            canvas.drawRect(Rect.fromLTWH(x * cellSize, y * cellSize, cellSize + 0.5, cellSize + 0.5), shade);
          }
        }
      }
    }

    // Visão no escuro: tira a cor (saturação do cinza por cima do mapa).
    final mc = mono;
    if (mc != null && mc.isNotEmpty) {
      final gray = Paint()
        ..color = const Color(0xFF808080)
        ..blendMode = BlendMode.saturation;
      for (final k in mc) {
        final x = k % map.width, y = k ~/ map.width;
        if (map.hex) {
          canvas.drawPath(Path()..addPolygon(map.polygon(x, y), true), gray);
        } else {
          canvas.drawRect(Rect.fromLTWH(x * cellSize, y * cellSize, cellSize + 0.5, cellSize + 0.5), gray);
        }
      }
    }

    // Luzes do mestre (marcador da fonte).
    if (showLights) {
      for (final l in map.lights) {
        final c = map.center(l.x, l.y);
        canvas.drawCircle(c, 9, Paint()..color = const Color(0xFFFFD27A).withValues(alpha: 0.35));
        canvas.drawCircle(c, 5, Paint()..color = const Color(0xFFFFD27A));
      }
    }

    // Névoa de guerra.
    final vis = visible;
    if (vis != null) {
      final hidden = Paint()..color = Colors.black.withValues(alpha: playerView ? 1 : 0.55);
      final explored = Paint()..color = Colors.black.withValues(alpha: playerView ? 0.62 : 0.3);
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          final k = map.key(x, y);
          if (vis.contains(k)) continue;
          final paint = map.explored.contains(k) ? explored : hidden;
          if (map.hex) {
            canvas.drawPath(Path()..addPolygon(map.polygon(x, y), true), paint);
          } else {
            canvas.drawRect(Rect.fromLTWH(x * cellSize, y * cellSize, cellSize + 0.5, cellSize + 0.5), paint);
          }
        }
      }
      // Muros desenhados: dentro das casas visíveis, o que fica atrás do muro
      // também escurece (recorte pelos polígonos de visão).
      final polys = sightPolys;
      if (polys != null && polys.isNotEmpty) {
        canvas.saveLayer(map.pixelRect.inflate(2), Paint());
        for (final k in vis) {
          final x = k % map.width, y = k ~/ map.width;
          final paint = map.explored.contains(k) ? explored : hidden;
          if (map.hex) {
            canvas.drawPath(Path()..addPolygon(map.polygon(x, y), true), paint);
          } else {
            canvas.drawRect(Rect.fromLTWH(x * cellSize, y * cellSize, cellSize + 0.5, cellSize + 0.5), paint);
          }
        }
        final clear = Paint()..blendMode = BlendMode.clear;
        for (final poly in polys) {
          if (poly.length >= 3) canvas.drawPath(Path()..addPolygon(poly, true), clear);
        }
        canvas.restore();
      }
    }

    final h = hoverCell;
    if (h != null && map.inside(h.x, h.y)) {
      canvas.drawPath(
        Path()..addPolygon(map.polygon(h.x, h.y), true),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = HubColors.gold,
      );
    }
  }

  static bool _special(TileType t) => t.impassable || t.difficult || t.light > 0 || t.custom || t.opaque;

  void _drawTile(Canvas canvas, int x, int y, TileType t) {
    final c = map.center(x, y);
    final r = Rect.fromCenter(center: c, width: cellSize, height: cellSize);
    final base = Color(t.color);
    if (map.hex) {
      final hexPath = Path()..addPolygon(map.polygon(x, y), true);
      canvas.drawPath(hexPath, Paint()..color = base);
      canvas.save();
      canvas.clipPath(hexPath);
      _drawPattern(canvas, r, x, y, t, base);
      canvas.restore();
      return;
    }
    canvas.drawRect(r, Paint()..color = base);
    _drawPattern(canvas, r, x, y, t, base);
  }

  void _drawPattern(Canvas canvas, Rect r, int x, int y, TileType t, Color base) {
    final detail = Paint()
      ..color = Color.lerp(base, Colors.black, 0.3)!
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final light = Paint()..color = Color.lerp(base, Colors.white, 0.18)!;
    final rnd = Random(x * 7919 + y * 104729);
    switch (t.pattern) {
      case 'bricks':
        for (var row = 0; row < 3; row++) {
          final yy = r.top + row * cellSize / 3;
          canvas.drawLine(Offset(r.left, yy), Offset(r.right, yy), detail);
          final off = row.isEven ? cellSize / 2 : cellSize / 4;
          canvas.drawLine(Offset(r.left + off, yy), Offset(r.left + off, yy + cellSize / 3), detail);
        }
      case 'planks':
        for (var i = 1; i < 4; i++) {
          final yy = r.top + i * cellSize / 4;
          canvas.drawLine(Offset(r.left, yy), Offset(r.right, yy), detail);
        }
      case 'grass':
        for (var i = 0; i < 6; i++) {
          final p = Offset(r.left + rnd.nextDouble() * cellSize, r.top + rnd.nextDouble() * cellSize);
          canvas.drawLine(p, p.translate(2, -6), Paint()..color = light.color..strokeWidth = 1.5);
        }
      case 'water':
        for (var i = 1; i < 3; i++) {
          final yy = r.top + i * cellSize / 3;
          final path = Path()..moveTo(r.left, yy);
          for (var s = 0; s < 4; s++) {
            path.relativeQuadraticBezierTo(cellSize / 8, -4, cellSize / 4, 0);
          }
          canvas.drawPath(path, Paint()
            ..color = light.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
        }
      case 'dots':
        for (var i = 0; i < 5; i++) {
          canvas.drawCircle(
              Offset(r.left + rnd.nextDouble() * cellSize, r.top + rnd.nextDouble() * cellSize), 1.6, detail);
        }
      case 'door':
        canvas.drawRect(r.deflate(6), detail);
        canvas.drawCircle(Offset(r.right - 13, r.center.dy), 2.5, light);
      case 'void':
        // Vazio/abismo: escuro com marcas diagonais discretas.
        final hatch = Paint()
          ..color = Colors.white.withValues(alpha: 0.05)
          ..strokeWidth = 1;
        for (var i = -1; i < 3; i++) {
          canvas.drawLine(Offset(r.left + i * cellSize / 2, r.bottom), Offset(r.left + (i + 1) * cellSize / 2, r.top), hatch);
        }
      case 'metal':
        // Placas de metal com rebites.
        canvas.drawRect(r.deflate(3), detail);
        for (final o in [r.topLeft + const Offset(7, 7), r.topRight + const Offset(-7, 7), r.bottomLeft + const Offset(7, -7), r.bottomRight + const Offset(-7, -7)]) {
          canvas.drawCircle(o, 1.8, light);
        }
      case 'steel':
        canvas.drawLine(Offset(r.left, r.center.dy), Offset(r.right, r.center.dy), detail);
        canvas.drawLine(Offset(r.center.dx, r.top), Offset(r.center.dx, r.center.dy), detail);
        canvas.drawLine(Offset(r.left + cellSize / 4, r.center.dy), Offset(r.left + cellSize / 4, r.bottom), detail);
        canvas.drawLine(r.topLeft + const Offset(2, 2), r.topRight + const Offset(-2, 2), Paint()..color = light.color..strokeWidth = 1);
      case 'glass':
        final shine = Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..strokeWidth = 2;
        canvas.drawLine(r.bottomLeft + const Offset(8, -14), r.topLeft + const Offset(22, 8), shine);
        canvas.drawLine(r.bottomLeft + const Offset(16, -8), r.topLeft + const Offset(30, 14), shine..strokeWidth = 1);
        canvas.drawRect(r.deflate(1), detail..color = Colors.white.withValues(alpha: 0.35));
      case 'lava':
        for (var i = 0; i < 5; i++) {
          canvas.drawCircle(Offset(r.left + rnd.nextDouble() * cellSize, r.top + rnd.nextDouble() * cellSize),
              2 + rnd.nextDouble() * 3, Paint()..color = const Color(0xFFFFC145));
        }
      case 'tree':
        canvas.drawCircle(r.center, cellSize * 0.42, Paint()..color = Color.lerp(base, Colors.black, 0.25)!);
        canvas.drawCircle(r.center.translate(-5, -5), cellSize * 0.28, light);
    }
  }

  @override
  bool shouldRepaint(covariant TablePainter old) =>
      old.version != version ||
      !identical(old.map, map) ||
      !identical(old.visible, visible) ||
      old.playerView != playerView ||
      old.showLights != showLights ||
      old.hoverCell != hoverCell ||
      old.dm != dm ||
      old.part != part ||
      old.viewLevel != viewLevel ||
      !identical(old.mono, mono) ||
      !identical(old.clear, clear) ||
      !identical(old.sightPolys, sightPolys) ||
      !identical(old.light, light);
}

/// Régua de movimento: linha do quadrado inicial até o atual com a distância.
class RulerPainter extends CustomPainter {
  RulerPainter({required this.from, required this.to, required this.label, required this.overLimit, this.below = false, this.color});

  /// Cor favorita de quem mede (null = dourado).
  final Color? color;

  final Offset from;
  final Offset to;
  final String label;
  final bool overLimit;

  /// Desenha o rótulo abaixo do ponto (perto do topo da tela).
  final bool below;

  @override
  void paint(Canvas canvas, Size size) {
    final color = overLimit ? HubColors.ember : (this.color ?? HubColors.gold);
    final p = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(from, to, p);
    canvas.drawCircle(from, 5, p);
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(color: color.computeLuminance() > 0.4 ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final box = Rect.fromCenter(center: to.translate(0, below ? 38 : -34), width: tp.width + 16, height: tp.height + 8);
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(8)), Paint()..color = color);
    tp.paint(canvas, box.topLeft.translate(8, 4));
  }

  @override
  bool shouldRepaint(covariant RulerPainter old) => true;
}
