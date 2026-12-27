import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../table/table_map.dart';
import '../theme.dart';
import 'table_controller.dart';
import 'liquid_layer.dart';
import 'tile_textures.dart';

const _bg = Color(0xFF14111A);

// ============================================================================
// Desenho das camadas (chão, muros, portas)
// ============================================================================

Path _polyPath(List<Offset> pts, {bool close = true}) {
  final p = Path();
  if (pts.isEmpty) return p;
  p.moveTo(pts.first.dx, pts.first.dy);
  for (final q in pts.skip(1)) {
    p.lineTo(q.dx, q.dy);
  }
  if (close) p.close();
  return p;
}

void paintFloorShape(Canvas canvas, FloorShape f, {Paint? override, bool dm = false, bool clearEmpty = false}) {
  final def = override == null ? tileDef(f.tile) : null;
  // Zona invisível: só o mestre vê (cor translúcida).
  if (def != null && def.hidden && !dm) return;
  final paint = override ??
      (def != null && def.hidden
          ? (Paint()..color = Color(def.color).withValues(alpha: 0.3))
          : f.tile.isEmpty
          // Borracha: com imagem de fundo, abre até a imagem.
          ? (clearEmpty ? (Paint()..blendMode = BlendMode.clear) : (Paint()..color = _bg))
          // Vazio: abre um buraco no chão (o espaço aparece por baixo).
          : f.tile == spaceTile
              ? (Paint()..blendMode = BlendMode.clear)
              : TileTextures.instance.paint(f.tile, world: 96));
  // Borda suave: a pincelada esmaece nas beiradas.
  final sigma = f.soft && f.kind == 'stroke' ? f.r * 0.4 : 0.0;
  if (sigma > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
  final rr = sigma > 0 ? max(2.0, f.r - sigma * 0.6) : f.r;
  switch (f.kind) {
    case 'rect':
      if (f.pts.length >= 2) canvas.drawRect(Rect.fromPoints(f.pts[0], f.pts[1]), paint);
    case 'circle':
      if (f.pts.isNotEmpty) canvas.drawCircle(f.pts.first, f.r, paint);
    case 'stroke' || 'river':
      if (f.pts.length == 1) {
        canvas.drawCircle(f.pts.first, rr, paint);
      } else {
        // Mesmo pincel (com a tonalidade) em forma de traço.
        canvas.drawPath(
          _polyPath(f.pts, close: false),
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = rr * 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    default:
      if (f.pts.length >= 3) canvas.drawPath(_polyPath(f.pts), paint);
  }
}

void paintWall(Canvas canvas, WallLine w, {double opacity = 1, bool dm = false}) {
  final path = _polyPath(w.path, close: false);
  final def = tileDef(w.tile);
  if (def != null && def.hidden) {
    // Muro invisível: o mestre vê uma linha tracejada; os jogadores, nada.
    if (!dm && opacity >= 1) return;
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(3.0, w.width * 0.45)
      ..strokeCap = StrokeCap.butt
      ..color = Color(def.color).withValues(alpha: 0.85 * opacity);
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 14) {
        canvas.drawPath(metric.extractPath(d, min(d + 8, metric.length)), dash);
      }
    }
    return;
  }
  final glass = w.seeThrough;
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w.width + 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.black.withValues(alpha: (glass ? 0.35 : 0.7) * opacity),
  );
  final tex = TileTextures.instance.paint(w.tile, world: 64, opacity: (glass ? 0.7 : 1) * opacity);
  canvas.drawPath(
    path,
    Paint()
      ..shader = tex.shader
      ..color = tex.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w.width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
}

/// Uma folha da porta, de [hinge] com comprimento [len], girada [angle].
void _leaf(Canvas canvas, DoorObj d, Offset hinge, double len, double angle, {required bool flip, double opacity = 1}) {
  canvas.save();
  canvas.translate(hinge.dx, hinge.dy);
  canvas.rotate(angle);
  final r = Rect.fromLTWH(0, -d.width / 2, len, d.width);
  canvas.drawRect(r.inflate(1.5), Paint()..color = Colors.black.withValues(alpha: 0.75 * opacity));
  final img = TileTextures.instance.image(d.tile);
  if (img != null) {
    // A textura (porta vista de frente) deitada ao longo da folha.
    canvas.save();
    canvas.clipRect(r);
    if (flip) {
      canvas.translate(len, 0);
      canvas.scale(-1, 1);
    }
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(0, -d.width / 2, len, d.width), Paint()..color = Colors.white.withValues(alpha: opacity));
    canvas.restore();
  } else {
    canvas.drawRect(r, Paint()..color = Color(tileDef(d.tile)?.color ?? 0xFF7A5230).withValues(alpha: opacity));
  }
  canvas.restore();
}

void paintDoor(Canvas canvas, DoorObj d, {bool showState = false, double opacity = 1}) {
  final dir = d.b - d.a;
  final len = dir.distance;
  if (len < 1) return;
  if (d.plain) {
    _plainDoor(canvas, d, opacity);
  } else {
    _texturedDoor(canvas, d, dir, len, opacity);
  }
  if (showState && d.locked) {
    final c = d.mid;
    canvas.drawCircle(c, 7, Paint()..color = Colors.black.withValues(alpha: 0.8));
    final tp = TextPainter(
      text: const TextSpan(text: '🔒', style: TextStyle(fontSize: 9)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }
}

/// Porta simples (mapa de imagem): fechada é um muro marrom; aberta, um
/// pontilhado branco no lugar (dá para clicar e fechar de novo).
void _plainDoor(Canvas canvas, DoorObj d, double opacity) {
  if (!d.open) {
    canvas.drawLine(d.a, d.b, Paint()
      ..strokeWidth = d.width
      ..strokeCap = StrokeCap.square
      ..color = const Color(0xFF8B5A2B).withValues(alpha: opacity));
    canvas.drawLine(d.a, d.b, Paint()
      ..strokeWidth = max(1.5, d.width * 0.25)
      ..color = const Color(0xFF5A3A1A).withValues(alpha: opacity));
    return;
  }
  final dir = d.b - d.a, len = dir.distance, u = dir / len;
  final dot = Paint()..color = Colors.white.withValues(alpha: 0.85 * opacity);
  final r = max(1.6, d.width * 0.16);
  for (var t = 0.0; t <= len; t += r * 4) {
    canvas.drawCircle(d.a + u * t, r, dot);
  }
}

void _texturedDoor(Canvas canvas, DoorObj d, Offset dir, double len, double opacity) {
  final ang = atan2(dir.dy, dir.dx);
  final swingAng = d.side * -pi / 2; // gira para o lado de abertura
  if (!d.isDouble) {
    _leaf(canvas, d, d.a, len, ang + (d.open ? swingAng : 0), flip: false, opacity: opacity);
  } else {
    _leaf(canvas, d, d.a, len / 2, ang + (d.open ? swingAng : 0), flip: false, opacity: opacity);
    _leaf(canvas, d, d.b, len / 2, ang + pi + (d.open ? -swingAng : 0), flip: true, opacity: opacity);
  }
  if (d.open) {
    // Arco do caminho da porta (discreto).
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.18 * opacity);
    final r = d.isDouble ? len / 2 : len;
    final start = d.side == 1 ? ang - pi / 2 : ang;
    canvas.drawArc(Rect.fromCircle(center: d.a, radius: r), start, pi / 2, false, arc);
    if (d.isDouble) {
      final start2 = d.side == 1 ? ang + pi : ang + pi / 2;
      canvas.drawArc(Rect.fromCircle(center: d.b, radius: r), start2, pi / 2, false, arc);
    }
  }
}

/// Chão, muros e portas do mapa (abaixo da grade, da luz e da névoa).
void paintLayers(Canvas canvas, TableMap map, {bool dm = false}) {
  // Nada é pintado fora da grade.
  canvas.save();
  canvas.clipRect(map.pixelRect);
  // Cada camada numa folha própria: a borracha (transparente) só abre a
  // própria camada e deixa ver as de baixo.
  for (final layer in map.floorsByLayer) {
    if (layer.isEmpty) continue;
    canvas.saveLayer(map.pixelRect, Paint());
    for (final f in layer) {
      paintFloorShape(canvas, f, dm: dm, clearEmpty: true);
    }
    canvas.restore();
  }
  canvas.restore();
}

void paintWallsAndDoors(Canvas canvas, TableMap map, {bool dm = false}) {
  canvas.save();
  canvas.clipRect(map.pixelRect);
  for (final w in map.walls) {
    paintWall(canvas, w, dm: dm);
  }
  for (final d in map.doors) {
    paintDoor(canvas, d, showState: dm);
  }
  canvas.restore();
}

// ============================================================================
// Sessão de desenho do editor (rascunho da forma que está sendo feita)
// ============================================================================

/// Rascunho da ferramenta atual. A mesa repassa toques/arrastos para cá e
/// desenha [MapDrawOverlay] por cima do mapa.
class MapDrawSession extends ChangeNotifier {
  MapDrawSession(this.ctl);
  final TableController ctl;

  TableMap get map => ctl.map;

  /// Vértices do rascunho (polígono, muro em linha, curva, porta).
  final List<Offset> pts = [];

  /// Pincelada em andamento.
  final List<Offset> stroke = [];
  Offset? hover;
  Offset? dragA, dragB;

  /// Avisos para a tela (ex.: porta fora de um muro).
  void Function(String key)? onMessage;

  /// Mestre tocou numa porta no modo "selecionar".
  void Function(DoorObj d)? onEditDoor;

  /// Mestre: abrir/configurar o baú tocado com "selecionar".
  void Function(ChestObj c)? onEditChest;

  bool get busy => pts.isNotEmpty || stroke.isNotEmpty || dragA != null;

  /// Arrasto curto numa ferramenta de toques (linha, polígono, curva,
  /// porta): ao soltar, conta como toque onde o dedo parou.
  Offset? _pendingTap;
  String get tool => ctl.shapeTool;

  /// Camadas pintadas por área (chão, líquidos, relevo).
  bool get area => ctl.layer == EditLayer.floor || ctl.layer == EditLayer.liquid || ctl.layer == EditLayer.relief;

  /// Textura da camada atual ('' = borracha).
  String get areaTile => tool == 'erase'
      ? ''
      : switch (ctl.layer) {
          EditLayer.liquid => ctl.liquidTile,
          EditLayer.relief => ctl.reliefTile,
          _ => ctl.floorTile,
        };

  /// Borda suave só no pincel/linha do chão.
  bool get _soft => ctl.layer == EditLayer.floor && tool != 'erase' && ctl.softBrush;

  /// Centro da casa sob o ponto (rampas vão de centro a centro).
  Offset cellCenter(Offset p) {
    final c = map.cellAt(p);
    return map.center(c.x.clamp(0, map.width - 1), c.y.clamp(0, map.height - 1));
  }

  void cancel() {
    pts.clear();
    stroke.clear();
    dragA = dragB = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------- Encaixe

  static const double _snapDist = 14;

  Offset _gridSnap(Offset p, {double step = TableMap.cell / 2}) =>
      Offset((p.dx / step).roundToDouble() * step, (p.dy / step).roundToDouble() * step);

  /// Vértice de muro mais perto (até [_snapDist]).
  Offset? _vertexNear(Offset p) {
    Offset? best;
    var bd = _snapDist;
    for (final w in map.walls) {
      for (final v in w.vertices) {
        final d = (v - p).distance;
        if (d < bd) {
          bd = d;
          best = v;
        }
      }
    }
    for (final d in map.doors) {
      for (final v in [d.a, d.b]) {
        final dist = (v - p).distance;
        if (dist < bd) {
          bd = dist;
          best = v;
        }
      }
    }
    return best;
  }

  /// Ponto de encaixe: vértice existente > grade (meia casa) > livre.
  Offset snap(Offset p, {bool grid = true, double? step}) {
    final v = area ? null : _vertexNear(p);
    if (v != null) return v;
    if (grid && ctl.snap) return _gridSnap(p, step: step ?? TableMap.cell / 2);
    return p;
  }

  /// Ponto num muro reto (para prender porta): (muro, índice do trecho, ponto).
  (WallLine, int, Offset)? _onWall(Offset p) {
    (WallLine, int, Offset)? best;
    var bd = _snapDist;
    for (final w in map.walls.where((w) => !w.curve)) {
      final path = w.path;
      for (var i = 0; i + 1 < path.length; i++) {
        final a = path[i], b = path[i + 1];
        final d = distToSegment(p, a, b);
        if (d >= bd) continue;
        // Projeta (com encaixe na grade, se ligado) sobre o trecho.
        final g = ctl.snap ? _gridSnap(p, step: TableMap.cell / 4) : p;
        final ab = b - a;
        final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
        if (len2 == 0) continue;
        final t = (((g.dx - a.dx) * ab.dx + (g.dy - a.dy) * ab.dy) / len2).clamp(0.0, 1.0);
        bd = d;
        best = (w, i, a + ab * t);
      }
    }
    return best;
  }

  // ---------------------------------------------------------------- Eventos

  /// Pontos sempre dentro da grade do mapa.
  Offset _in(Offset p) {
    final r = map.pixelRect;
    return Offset(p.dx.clamp(r.left, r.right), p.dy.clamp(r.top, r.bottom));
  }

  void hoverAt(Offset p) {
    p = _in(p);
    hover = p; // na curva, o ponteiro define para onde ela entorta
    notifyListeners();
  }

  void panStart(Offset p) {
    p = _in(p);
    hover = p;
    switch (tool) {
      case 'brush':
      case 'erase':
        if (area) {
          stroke
            ..clear()
            ..add(p);
        }
      case 'rect':
      case 'circle':
        if (pts.isEmpty) {
          dragA = tool == 'rect' ? snap(p, step: TableMap.cell) : snap(p);
          dragB = dragA;
        }
      case 'calibrate':
        // Caixa livre sobre um quadrado da imagem (sem encaixe).
        if (pts.isEmpty) dragA = dragB = p;
      case 'treeBrush':
        ctl.pushUndo();
        _treeLast = p;
        _treeBrush(p);
      default:
        _pendingTap = p;
    }
    if ((tool == 'brush' || tool == 'erase') && !area) _pendingTap = p;
    notifyListeners();
  }

  void panUpdate(Offset p) {
    p = _in(p);
    hover = p;
    if (tool == 'treeBrush') {
      if (_treeLast == null || (_treeLast! - p).distance > ctl.brush * 0.6) {
        _treeLast = p;
        _treeBrush(p);
      }
    } else if (stroke.isNotEmpty) {
      if ((stroke.last - p).distance > ctl.brush / 3) stroke.add(p);
    } else if (dragA != null) {
      dragB = tool == 'rect' ? snap(p, step: TableMap.cell) : p;
    }
    notifyListeners();
  }

  void panEnd() {
    if (tool == 'treeBrush') {
      _treeLast = null;
      notifyListeners();
      return;
    }
    final pending = _pendingTap;
    _pendingTap = null;
    if (pending != null) {
      tap(hover ?? pending);
      return;
    }
    if (stroke.isNotEmpty) {
      _commitFloor(FloorShape(
        id: TableMap.newId(),
        tile: areaTile,
        kind: 'stroke',
        pts: List.of(stroke),
        r: ctl.brush,
        soft: _soft,
      ));
      stroke.clear();
    } else if (dragA != null && dragB != null) {
      final a = dragA!, b = dragB!;
      dragA = dragB = null;
      if ((a - b).distance > 4) _commitShape(a, b);
    }
    notifyListeners();
  }

  void tap(Offset raw) {
    raw = _in(raw);
    hover = raw;
    switch (tool) {
      case 'brush':
      case 'erase':
        if (area) {
          _commitFloor(FloorShape(
              id: TableMap.newId(),
              tile: areaTile,
              kind: 'stroke',
              pts: [raw],
              r: ctl.brush,
              soft: _soft));
        } else {
          _eraseAt(raw);
        }
      case 'rect':
      case 'circle':
        // Também funciona com dois toques: canto/centro e depois o outro ponto.
        final p = tool == 'rect' ? snap(raw, step: TableMap.cell) : (pts.isEmpty ? snap(raw) : raw);
        if (pts.isEmpty) {
          pts.add(p);
        } else {
          final a = pts.first;
          pts.clear();
          if ((a - p).distance > 4) _commitShape(a, p);
        }
      case 'calibrate':
        if (pts.isEmpty) {
          pts.add(raw);
        } else {
          final a = pts.first;
          pts.clear();
          if ((a - raw).distance > 4) _commitShape(a, raw);
        }
      case 'ramp':
        final c = cellCenter(raw);
        if (pts.isEmpty) {
          pts.add(c);
        } else {
          final a = map.cellAt(pts.first), b = map.cellAt(c);
          pts.clear();
          if (a != b) {
            ctl.pushUndo();
            map.ramps.add(Ramp(a.x, a.y, b.x, b.y));
            _changed();
          }
        }
      case 'poly':
      case 'line':
      case 'river':
        final p = tool == 'river' ? raw : snap(raw);
        if (pts.isNotEmpty && (p - pts.first).distance < _snapDist && pts.length >= 3) {
          finish(close: true);
          return;
        }
        // Dois cliques no mesmo ponto final encerram.
        if (pts.isNotEmpty && (p - pts.last).distance < 8) {
          finish();
          return;
        }
        pts.add(p);
      case 'curve':
        if (pts.length < 2) {
          pts.add(snap(raw));
        } else {
          _commitCurve(raw);
        }
      case 'door':
        _doorTap(raw);
      case 'chest':
        _placeChest(raw);
      case 'furniture':
        _placeFurniture(raw);
      case 'tree':
        _placeTree(raw);
      case 'treeBrush':
        ctl.pushUndo();
        _treeBrush(raw);
      case 'select':
        final d = map.doorAt(raw, tol: 16);
        final cc = map.cellAt(raw);
        final chest = d == null ? map.chestAt(cc.x, cc.y) : null;
        if (d != null) onEditDoor?.call(d);
        if (chest != null) onEditChest?.call(chest);
    }
    notifyListeners();
  }

  /// Concluir (botão, clique direito, tocar no último vértice de novo).
  void finish({bool close = false}) {
    if (tool == 'river' && pts.length >= 2) {
      // Rio: estica do primeiro ponto ao último; a correnteza segue essa ordem.
      _commitFloor(FloorShape(id: TableMap.newId(), tile: areaTile, kind: 'river', pts: smoothPolyline(pts), r: ctl.brush));
    } else if (tool == 'poly' && pts.length >= 3) {
      if (area) {
        _commitFloor(FloorShape(id: TableMap.newId(), tile: areaTile, kind: 'poly', pts: List.of(pts)));
      } else {
        _commitWall(WallLine(id: TableMap.newId(), tile: ctl.wallTile, pts: List.of(pts), closed: true, thickness: ctl.wallThickness));
      }
    } else if (tool == 'line' && pts.length >= 2 && area) {
      // Chão em linhas retas: uma pincelada que segue os vértices.
      _commitFloor(FloorShape(
          id: TableMap.newId(),
          tile: areaTile,
          kind: 'stroke',
          pts: [...pts, if (close) pts.first],
          r: ctl.brush,
          soft: _soft));
    } else if (tool == 'line' && pts.length >= 2) {
      _commitWall(WallLine(
          id: TableMap.newId(), tile: ctl.wallTile, pts: List.of(pts), closed: close && pts.length >= 3, thickness: ctl.wallThickness));
    }
    cancel();
  }

  void _commitShape(Offset a, Offset b) {
    if (tool == 'calibrate') {
      ctl.pushUndo();
      map.calibrateBackground(Rect.fromPoints(a, b), centered: ctl.gridCenter);
      ctl.setTool(TableTool.move);
      onMessage?.call('bg.calibrated');
      _changed();
      return;
    }
    if (area) {
      _commitFloor(tool == 'rect'
          ? FloorShape(id: TableMap.newId(), tile: areaTile, kind: 'rect', pts: [a, b])
          : FloorShape(id: TableMap.newId(), tile: areaTile, kind: 'circle', pts: [a], r: (b - a).distance));
      return;
    }
    if (tool == 'rect') {
      final r = Rect.fromPoints(a, b);
      _commitWall(WallLine(
          id: TableMap.newId(),
          tile: ctl.wallTile,
          pts: [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft],
          closed: true,
          thickness: ctl.wallThickness));
    } else {
      // Muro em círculo: polígono de 24 lados.
      final rad = (b - a).distance;
      _commitWall(WallLine(
          id: TableMap.newId(),
          tile: ctl.wallTile,
          pts: [for (var i = 0; i < 24; i++) a + Offset(cos(i * pi / 12), sin(i * pi / 12)) * rad],
          closed: true,
          thickness: ctl.wallThickness));
    }
  }

  /// Ponto de controle da curva a partir de onde o ponteiro está.
  Offset curveControl(Offset p) {
    // Com o ponteiro em p, a curva passa por p no meio: c = 2p - (a+b)/2.
    final a = pts[0], b = pts[1];
    return p * 2 - (a + b) / 2;
  }

  void _commitCurve(Offset p) {
    final a = pts[0], b = pts[1];
    _commitWall(WallLine(
        id: TableMap.newId(), tile: ctl.wallTile, pts: [a, curveControl(p), b], curve: true, thickness: ctl.wallThickness));
    pts.clear();
  }

  void _eraseAt(Offset p) {
    final cc = map.cellAt(p);
    // Árvore: o tronco na casa ou, sem tronco, a copa mais perto do toque.
    final tree = ctl.layer == EditLayer.object ? (map.treeAt(cc.x, cc.y) ?? _canopyAt(p)) : null;
    if (tree != null) {
      ctl.pushUndo();
      map.trees.remove(tree);
      _changed();
      return;
    }
    final chest = ctl.layer == EditLayer.object ? map.chestAt(cc.x, cc.y) : null;
    if (chest != null) {
      ctl.pushUndo();
      map.chests.remove(chest);
      _changed();
      return;
    }
    final furn = ctl.layer == EditLayer.object ? map.furnitureAt(cc.x, cc.y) : null;
    if (furn != null) {
      ctl.pushUndo();
      map.furniture.remove(furn);
      _changed();
      return;
    }
    final d = map.doorAt(p, tol: 16);
    if (d != null) {
      ctl.pushUndo();
      map.doors.remove(d);
      _changed();
      return;
    }
    WallLine? hit;
    for (final w in map.walls.reversed) {
      final path = w.path;
      for (var i = 0; i + 1 < path.length; i++) {
        if (distToSegment(p, path[i], path[i + 1]) <= max(10, w.width / 2 + 4)) {
          hit = w;
          break;
        }
      }
      if (hit != null) break;
    }
    if (hit == null) return;
    ctl.pushUndo();
    map.walls.remove(hit);
    _changed();
  }

  // ---------------------------------------------------------------- Baús

  /// Baú: uma casa livre (sem token, sem outro baú, sem muro).
  void _placeChest(Offset raw) {
    final c = map.cellAt(raw);
    if (!map.inside(c.x, c.y)) return;
    final k = map.key(c.x, c.y);
    if (map.chestAt(c.x, c.y) != null ||
        map.furnitureAt(c.x, c.y) != null ||
        map.tokens.any((t) => t.covers(c.x, c.y)) ||
        ((map.walls.isNotEmpty || map.doors.isNotEmpty) && map.geo.solid[k] == 1)) {
      onMessage?.call('chest.cellBusy');
      return;
    }
    ctl.pushUndo();
    map.chests.add(ChestObj(id: TableMap.newId(), tile: ctl.chestTile, x: c.x, y: c.y));
    _changed();
  }

  // ---------------------------------------------------------------- Mobília

  /// Peça de mobília que a ferramenta colocaria com o ponteiro em [raw]
  /// (o ponteiro fica no meio da peça).
  FurnitureObj furnitureAtPointer(Offset raw) {
    final c = map.cellAt(raw);
    final f = FurnitureObj(id: '', tile: ctl.furnitureTile, x: 0, y: 0, rot: ctl.furnitureRot, solid: ctl.furnitureSolid, layer: ctl.drawLayer);
    return f
      ..x = c.x - (f.w - 1) ~/ 2
      ..y = c.y - (f.h - 1) ~/ 2;
  }

  /// A peça cabe? Casas dentro do mapa, sem baú, tronco, outra peça, token
  /// ou muro.
  bool furnitureFits(FurnitureObj f) {
    for (final (x, y) in f.cells) {
      if (!map.inside(x, y) || map.chestAt(x, y) != null || map.treeAt(x, y) != null || map.furnitureAt(x, y) != null) return false;
      if (map.tokens.any((t) => t.covers(x, y))) return false;
      if ((map.walls.isNotEmpty || map.doors.isNotEmpty) && map.geo.solid[map.key(x, y)] == 1) return false;
    }
    return true;
  }

  void _placeFurniture(Offset raw) {
    final f = furnitureAtPointer(raw);
    if (!furnitureFits(f)) {
      onMessage?.call('chest.cellBusy');
      return;
    }
    ctl.pushUndo();
    map.furniture.add(FurnitureObj(id: TableMap.newId(), tile: f.tile, x: f.x, y: f.y, rot: f.rot, solid: f.solid, layer: f.layer));
    _changed();
  }

  // ---------------------------------------------------------------- Árvores

  Offset? _treeLast;
  final _rng = Random();

  /// A casa pode receber um tronco (sem token, baú, outro tronco ou muro)?
  bool _treeFits(int x, int y) {
    if (!map.inside(x, y) || map.treeAt(x, y) != null || map.chestAt(x, y) != null || map.furnitureAt(x, y) != null) return false;
    if (map.tokens.any((t) => t.covers(x, y))) return false;
    return !((map.walls.isNotEmpty || map.doors.isNotEmpty) && map.geo.solid[map.key(x, y)] == 1);
  }

  TreeObj _newTree(int x, int y, {bool vary = false}) => TreeObj(
        id: TableMap.newId(),
        x: x,
        y: y,
        top: ctl.treeTop,
        bottom: ctl.treeBottom,
        canopy: vary ? randomCanopy(_rng, ctl.treeCanopy) : ctl.treeCanopy,
        solid: ctl.treeSolid,
        dx: vary ? (_rng.nextDouble() - 0.5) * 0.6 : 0,
        dy: vary ? (_rng.nextDouble() - 0.5) * 0.6 : 0,
        rot: vary ? _rng.nextDouble() : 0,
        layer: ctl.drawLayer,
      );

  /// Árvore: uma casa livre.
  void _placeTree(Offset raw) {
    final c = map.cellAt(raw);
    if (!_treeFits(c.x, c.y)) {
      onMessage?.call('chest.cellBusy');
      return;
    }
    ctl.pushUndo();
    map.trees.add(_newTree(c.x, c.y, vary: ctl.treeVary));
    _changed();
  }

  /// Pincel de árvores: espalha árvores no círculo do pincel (densidade por
  /// casa), com copas variadas e sem encostar tronco em tronco.
  void _treeBrush(Offset p) {
    final r = max(ctl.brush, TableMap.cell * 0.75);
    final cells = <Point<int>>[];
    final c0 = map.cellAt(p);
    final reach = (r / TableMap.cell).ceil();
    for (var y = c0.y - reach; y <= c0.y + reach; y++) {
      for (var x = c0.x - reach; x <= c0.x + reach; x++) {
        if (!map.inside(x, y) || (map.center(x, y) - p).distance > r) continue;
        cells.add(Point(x, y));
      }
    }
    cells.shuffle(_rng);
    var want = max(1, (cells.length * ctl.treeDensity).round());
    var added = 0;
    for (final c in cells) {
      if (want <= 0) break;
      // Um tronco por vizinhança (troncos colados parecem um muro).
      if (map.trees.any((t) => (t.x - c.x).abs() <= 1 && (t.y - c.y).abs() <= 1)) continue;
      if (!_treeFits(c.x, c.y)) continue;
      map.trees.add(_newTree(c.x, c.y, vary: true));
      want--;
      added++;
    }
    if (added > 0) _changed();
  }

  /// Copa sob o ponto (a mais de cima).
  TreeObj? _canopyAt(Offset p) {
    for (final t in map.trees.reversed) {
      final c = map.center(t.x, t.y) + Offset(t.dx, t.dy) * TableMap.cell;
      if ((c - p).distance <= t.canopy * TableMap.cell / 2) return t;
    }
    return null;
  }

  // ---------------------------------------------------------------- Portas

  /// Porta: 1º toque = vértice/ponto de muro A; 2º = B; 3º = lado de abertura.
  void _doorTap(Offset raw) {
    if (pts.length < 2) {
      final v = _vertexNear(raw);
      final on = v == null ? _onWall(raw) : null;
      final p = v ?? on?.$3;
      if (p == null) {
        onMessage?.call('editor.doorNeedsWall');
        return;
      }
      if (pts.length == 1 && (p - pts.first).distance < 8) return;
      pts.add(p);
      return;
    }
    final a = pts[0], b = pts[1];
    final side = _cross(b - a, raw - a) <= 0 ? 1 : -1;
    _placeDoor(a, b, side);
    pts.clear();
  }

  static double _cross(Offset u, Offset v) => u.dx * v.dy - u.dy * v.dx;

  /// Lado (1/-1) que o ponteiro indica para a porta a→b.
  int sideFor(Offset p) => pts.length < 2 ? 1 : (_cross(pts[1] - pts[0], p - pts[0]) <= 0 ? 1 : -1);

  void _placeDoor(Offset a, Offset b, int side) {
    ctl.pushUndo();
    // Se A e B caem no mesmo trecho de um muro, abre o vão no muro.
    var thickness = ctl.wallThickness;
    for (final w in List.of(map.walls)) {
      if (w.curve) continue;
      final path = w.path;
      for (var i = 0; i + 1 < path.length; i++) {
        final p0 = path[i], p1 = path[i + 1];
        if (distToSegment(a, p0, p1) < 1 || distToSegment(b, p0, p1) < 1) thickness = w.thickness;
        if (distToSegment(a, p0, p1) > 1 || distToSegment(b, p0, p1) > 1) continue;
        _splitWall(w, i, a, b);
        break;
      }
    }
    map.doors.add(DoorObj(
      id: TableMap.newId(),
      tile: ctl.doorTile,
      a: a,
      b: b,
      side: side,
      isDouble: ctl.doubleDoor,
      openable: ctl.doorOpenable,
      thickness: thickness,
    ));
    _changed();
  }

  /// Corta o trecho [i] do muro entre [a] e [b] (vão da porta).
  void _splitWall(WallLine w, int i, Offset a, Offset b) {
    final path = w.path;
    final p0 = path[i];
    // a = ponto mais perto do início do trecho.
    if ((b - p0).distance < (a - p0).distance) {
      final t = a;
      a = b;
      b = t;
    }
    final idx = map.walls.indexOf(w);
    map.walls.removeAt(idx);
    final parts = <List<Offset>>[];
    if (w.closed) {
      // Fechado: vira uma linha aberta que dá a volta de b até a.
      final ring = path.sublist(0, path.length - 1); // sem o ponto repetido
      final n = ring.length;
      parts.add([b, for (var k = 1; k <= n; k++) ring[(i + k) % n], a]);
    } else {
      parts.add([...path.sublist(0, i + 1), a]);
      parts.add([b, ...path.sublist(i + 1)]);
    }
    var at = idx;
    for (final pts in parts) {
      final clean = <Offset>[];
      for (final p in pts) {
        if (clean.isEmpty || (clean.last - p).distance > 0.5) clean.add(p);
      }
      if (clean.length < 2) continue;
      map.walls.insert(at++, WallLine(id: TableMap.newId(), tile: w.tile, pts: clean, thickness: w.thickness, blocksFly: w.blocksFly));
    }
  }

  // ---------------------------------------------------------------- Gravar

  /// Grava uma forma da camada atual: chão, líquido (junta com os corpos
  /// que ela toca) ou relevo (casas cobertas mudam de nível).
  void _commitFloor(FloorShape f) {
    ctl.pushUndo();
    switch (ctl.layer) {
      case EditLayer.liquid:
        addLiquidPart(map, f, ctl.liquidTile, TableMap.newId());
      case EditLayer.relief:
        // Relevo é um desenho próprio: muda só a altura, sem repintar o chão.
        if (tool == 'erase') {
          map.removeRampsIn(f);
          map.applyRelief(f, level: 0, tile: ctl.reliefTile, erase: true);
        } else {
          map.applyRelief(f, level: ctl.reliefLevel ?? 0, tile: ctl.reliefTile, bridgeHeight: ctl.bridgeHeight);
        }
      default:
        // Escuridão mágica: vira casas de efeito (sem duração); a borracha
        // com ela escolhida apaga só a escuridão.
        if (ctl.layer == EditLayer.floor && ctl.floorTile == magicDarkTile) {
          final cells = map.cellsUnder(f);
          if (tool == 'erase') {
            cells.forEach(map.darkCells.remove);
          } else {
            map.addFx('dark', cells);
          }
          ctl.save();
          ctl.touch();
          return;
        }
        f.layer = ctl.drawLayer;
        map.floors.add(f);
    }
    _changed();
  }

  void _commitWall(WallLine w) {
    ctl.pushUndo();
    w.blocksFly = ctl.wallBlocksFly;
    map.walls.add(w);
    _changed();
  }

  void _changed() {
    map.layersChanged();
    ctl.save();
  }
}

// ============================================================================
// Rascunho por cima do mapa
// ============================================================================

class MapDrawOverlay extends CustomPainter {
  MapDrawOverlay(this.s) : super(repaint: s);
  final MapDrawSession s;

  @override
  void paint(Canvas canvas, Size size) {
    final ctl = s.ctl;
    final map = s.map;
    final gold = Paint()
      ..color = HubColors.gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final fill = Paint()..color = HubColors.gold.withValues(alpha: 0.18);
    final h = s.hover;

    // Casas que viraram sólidas pela regra dos 40% (só ao editar muros/objetos).
    if (!s.area && (map.walls.isNotEmpty || map.doors.isNotEmpty)) {
      final solid = map.geo.solid;
      final mark = Paint()..color = HubColors.ember.withValues(alpha: 0.16);
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          if (solid[map.key(x, y)] == 1) canvas.drawPath(Path()..addPolygon(map.polygon(x, y), true), mark);
        }
      }
      // Vértices dos muros (pontos de encaixe).
      final dot = Paint()..color = Colors.white.withValues(alpha: 0.55);
      for (final w in map.walls) {
        for (final v in w.vertices) {
          canvas.drawCircle(v, 3, dot);
        }
      }
    }

    // Relevo: o nível de cada casa (e as casas da rampa em andamento).
    if (ctl.layer == EditLayer.relief || (ctl.layer == EditLayer.floor && ctl.reliefLevel != null && ctl.reliefLevel != 0) ||
        map.hasRelief) {
      _reliefMarks(canvas, map, s, h);
    }

    // Pincel de árvores: o círculo onde elas vão nascer; árvore única: a casa.
    if (s.tool == 'treeBrush' && h != null) {
      canvas.drawCircle(h, max(ctl.brush, TableMap.cell * 0.75), gold);
      return;
    }
    if (s.tool == 'tree' && h != null) {
      final c = map.cellAt(h);
      if (map.inside(c.x, c.y)) {
        canvas.drawCircle(map.center(c.x, c.y), ctl.treeCanopy * TableMap.cell / 2, gold);
        canvas.drawPath(Path()..addPolygon(map.polygon(c.x, c.y), true), fill);
      }
      return;
    }

    // Pincel.
    if (s.area && (s.tool == 'brush' || s.tool == 'erase')) {
      if (s.stroke.isNotEmpty) {
        final shape = FloorShape(id: '', tile: s.areaTile, kind: 'stroke', pts: s.stroke, r: ctl.brush, soft: s._soft);
        if (ctl.layer == EditLayer.floor) {
          paintFloorShape(canvas, shape, override: _previewPaint(s.areaTile));
        } else {
          paintFloorShape(canvas, shape, override: Paint()..color = _areaPreview(ctl, s.tool));
        }
      }
      if (h != null) canvas.drawCircle(h, ctl.brush, gold);
    }

    // Retângulo / círculo (arrastando ou no 2º toque).
    final boxTool = s.tool == 'rect' || s.tool == 'circle' || s.tool == 'calibrate';
    final a = s.dragA ?? (s.pts.isNotEmpty && boxTool ? s.pts.first : null);
    final b = s.dragB ?? (a != null ? h : null);
    if (a != null && b != null && boxTool) {
      final bb = s.tool == 'rect' && s.dragB == null ? s.snap(b, step: TableMap.cell) : b;
      if (s.tool == 'calibrate') {
        canvas.drawRect(Rect.fromPoints(a, bb), Paint()..color = const Color(0x334FC3F7));
        canvas.drawRect(Rect.fromPoints(a, bb), gold);
      } else if (s.tool == 'rect') {
        final r = Rect.fromPoints(a, bb);
        if (s.area) canvas.drawRect(r, fill);
        canvas.drawRect(r, gold);
      } else {
        final rad = (bb - a).distance;
        if (s.area) canvas.drawCircle(a, rad, fill);
        canvas.drawCircle(a, rad, gold);
        canvas.drawCircle(a, 3, gold);
      }
    }

    // Polígono / muro em linha.
    if ((s.tool == 'poly' || s.tool == 'line' || s.tool == 'river') && s.pts.isNotEmpty) {
      final next = h == null ? null : (s.tool == 'river' ? h : s.snap(h));
      final pts = [...s.pts, ?next];
      if (s.tool == 'poly' && s.area && pts.length >= 3) {
        canvas.drawPath(_polyPath(pts), fill);
      }
      if (s.tool == 'river' && pts.length >= 2) {
        paintFloorShape(canvas, FloorShape(id: '', tile: ctl.liquidTile, kind: 'river', pts: smoothPolyline(pts), r: ctl.brush),
            override: Paint()..color = _areaPreview(ctl, 'river'));
      }
      if (s.tool == 'line' && ctl.layer == EditLayer.floor && pts.length >= 2) {
        paintFloorShape(
            canvas, FloorShape(id: '', tile: ctl.floorTile, kind: 'stroke', pts: pts, r: ctl.brush, soft: ctl.softBrush),
            override: _previewPaint(ctl.floorTile));
      }
      final line = Paint()
        ..color = HubColors.gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = ctl.layer == EditLayer.wall ? 12 * ctl.wallThickness : 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (ctl.layer == EditLayer.wall) line.color = HubColors.gold.withValues(alpha: 0.45);
      canvas.drawPath(_polyPath(pts, close: s.tool == 'poly'), line);
      for (final p in s.pts) {
        canvas.drawCircle(p, 4, Paint()..color = HubColors.gold);
      }
      canvas.drawCircle(s.pts.first, SessionHints.closeRadius, gold..strokeWidth = 1);
    }

    // Curva: dois pontos e o ponteiro entorta.
    if (s.tool == 'curve' && s.pts.isNotEmpty) {
      for (final p in s.pts) {
        canvas.drawCircle(p, 4, Paint()..color = HubColors.gold);
      }
      if (s.pts.length == 2 && h != null) {
        final w = WallLine(id: '', tile: ctl.wallTile, pts: [s.pts[0], s.curveControl(h), s.pts[1]], curve: true, thickness: ctl.wallThickness);
        paintWall(canvas, w, opacity: 0.7);
      } else if (h != null) {
        canvas.drawLine(s.pts.first, s.snap(h), gold);
      }
    }

    // Porta: vértices e seta do lado de abertura.
    if (s.tool == 'door') {
      for (final p in s.pts) {
        canvas.drawCircle(p, 5, Paint()..color = HubColors.gold);
      }
      if (s.pts.length == 1 && h != null) canvas.drawLine(s.pts.first, h, gold);
      if (s.pts.length == 2) {
        final side = h == null ? 1 : s.sideFor(h);
        final d = DoorObj(id: '', tile: ctl.doorTile, a: s.pts[0], b: s.pts[1], side: side, isDouble: ctl.doubleDoor, thickness: ctl.wallThickness);
        paintDoor(canvas, d, opacity: 0.8);
        _arrow(canvas, d.mid, d.mid + d.swingDir * 26);
      }
    }

    // Mobília: as casas que a peça vai ocupar (vermelho = não cabe).
    if (s.tool == 'furniture' && h != null) {
      final f = s.furnitureAtPointer(h);
      final ok = s.furnitureFits(f);
      final bad = Paint()..color = Colors.red.withValues(alpha: 0.25);
      for (final (x, y) in f.cells) {
        final poly = Path()..addPolygon(map.polygon(x, y), true);
        canvas.drawPath(poly, ok ? fill : bad);
        canvas.drawPath(poly, ok ? gold : (Paint()..color = Colors.redAccent..style = PaintingStyle.stroke..strokeWidth = 2));
      }
      return;
    }

    // Baú: a casa onde ele vai ficar.
    if (s.tool == 'chest' && h != null) {
      final c = map.cellAt(h);
      if (map.inside(c.x, c.y)) {
        final poly = Path()..addPolygon(map.polygon(c.x, c.y), true);
        canvas.drawPath(poly, fill);
        canvas.drawPath(poly, gold);
      }
      return;
    }

    // Mira com encaixe.
    if (h != null && s.tool != 'brush' && s.tool != 'erase' && s.tool != 'select') {
      final p = s.tool == 'door' ? h : s.snap(h, step: s.tool == 'rect' ? TableMap.cell : null);
      canvas.drawCircle(p, 4, gold..strokeWidth = 1.5);
    }
  }

  /// Cor do rascunho nas camadas de líquido e relevo.
  Color _areaPreview(TableController ctl, String tool) {
    if (tool == 'erase') return Colors.black.withValues(alpha: 0.45);
    if (ctl.layer == EditLayer.liquid) return Color(tileDef(ctl.liquidTile)?.color ?? 0xFF2B5C8A).withValues(alpha: 0.6);
    final lv = ctl.reliefLevel ?? 0;
    if (lv == TableMap.bridgeBrush) return HubColors.gold.withValues(alpha: 0.35);
    final n = lv <= TableMap.abyssLevel ? 4 : min(lv.abs(), 4);
    return (lv >= 0 ? Colors.white : Colors.black).withValues(alpha: 0.12 + 0.08 * n);
  }

  /// Números de nível nas casas e o rascunho da rampa.
  void _reliefMarks(Canvas canvas, TableMap map, MapDrawSession s, Offset? h) {
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var y = 0; y < map.height; y++) {
      for (var x = 0; x < map.width; x++) {
        final e = map.elevAt(x, y);
        final bridge = map.isBridge(x, y);
        if (e == 0 && !bridge) continue;
        final label = bridge ? '⌒' : (e <= TableMap.abyssLevel ? '∞' : (e > 0 ? '+$e' : '$e'));
        tp.text = TextSpan(
            text: label,
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: e > 0 ? const Color(0xFFFFE9B0) : const Color(0xFF9FC4FF),
                shadows: const [Shadow(blurRadius: 3)]));
        tp.layout();
        tp.paint(canvas, map.center(x, y) - Offset(tp.width / 2, tp.height / 2));
      }
    }
    if (s.tool == 'ramp' && s.pts.isNotEmpty && h != null) {
      final a = map.cellAt(s.pts.first), b = map.cellAt(h);
      final mark = Paint()..color = HubColors.gold.withValues(alpha: 0.25);
      for (final (x, y) in Ramp(a.x, a.y, b.x, b.y).cells) {
        if (map.inside(x, y)) canvas.drawRect(Rect.fromLTWH(x * TableMap.cell, y * TableMap.cell, TableMap.cell, TableMap.cell), mark);
      }
      canvas.drawLine(s.pts.first, s.cellCenter(h),
          Paint()
            ..color = HubColors.gold
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round);
    }
  }

  /// Pré-visualização: o Vazio aparece azul-escuro (não abre buraco na tela).
  Paint? _previewPaint(String tile) =>
      tile == spaceTile ? (Paint()..color = const Color(0xFF070814).withValues(alpha: 0.85)) : null;

  void _arrow(Canvas canvas, Offset from, Offset to) {
    final p = Paint()
      ..color = HubColors.gold
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(from, to, p);
    final dir = (to - from) / max(1e-6, (to - from).distance);
    final n = Offset(-dir.dy, dir.dx);
    canvas.drawPath(
      Path()
        ..moveTo(to.dx + dir.dx * 8, to.dy + dir.dy * 8)
        ..lineTo(to.dx + n.dx * 7, to.dy + n.dy * 7)
        ..lineTo(to.dx - n.dx * 7, to.dy - n.dy * 7)
        ..close(),
      Paint()..color = HubColors.gold,
    );
  }

  @override
  bool shouldRepaint(covariant MapDrawOverlay old) => true;
}

class SessionHints {
  static const double closeRadius = 14;
}
