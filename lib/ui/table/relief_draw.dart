import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../table/table_map.dart';
import 'map_draw.dart' show paintFloorShape;
import 'tile_textures.dart';

const _cell = TableMap.cell;

/// Textura padrão da parede de relevo.
const defaultCliffTile = 'relief/rock';

/// Desenha o relevo (no estilo dos editores de RTS): cada nível clareia ou
/// escurece um pouco o chão, e entre casas de níveis diferentes aparece uma
/// parede de relevo na casa de baixo, com a textura escolhida (borda
/// ondulada nas texturas naturais, reta nas de metal/concreto). O abismo
/// é um poço escuro com fumaça preta no fundo. Rampas tiram as paredes
/// por onde passam; pontes ligam as bordas por cima do vão.
/// Tom do nível: mais claro subindo, mais escuro descendo. Cresce rápido
/// nos primeiros níveis e devagar depois, para +50/-10 não virarem chapados.
Color reliefTone(int e, {double gain = 1}) {
  if (e == 0) return const Color(0x00000000);
  final n = e.abs().toDouble();
  final t = n <= 3 ? n / 3 : 1 + log(n / 3) / log(50 / 3);
  return e > 0
      ? Colors.white.withValues(alpha: (0.135 * t * gain).clamp(0.0, 0.5))
      : Colors.black.withValues(alpha: (0.33 * t * gain).clamp(0.0, 0.75));
}

void paintRelief(Canvas canvas, TableMap map) {
  if (!map.hasRelief && map.bridges.isEmpty) return;
  if (map.hex) return; // relevo só na grade quadrada
  canvas.save();
  canvas.clipRect(map.pixelRect);
  if (map.reliefShapes.isEmpty) {
    _paintCellRelief(canvas, map);
  } else {
    _paintShapeRelief(canvas, map);
  }
  _paintBridgesAndRamps(canvas, map);
  canvas.restore();
}

/// Relevo por casa (mapas gerados e antigos): paredes nas bordas das casas.
void _paintCellRelief(Canvas canvas, TableMap map) {
  // 1) Tom de cada nível e o fundo dos abismos.
  for (var y = 0; y < map.height; y++) {
    for (var x = 0; x < map.width; x++) {
      final e = map.elevAt(x, y);
      if (e == 0 || map.isBridge(x, y)) continue;
      final r = Rect.fromLTWH(x * _cell, y * _cell, _cell + 0.5, _cell + 0.5);
      if (e <= TableMap.abyssLevel) {
        _abyss(canvas, r, x, y);
      } else {
        canvas.drawRect(r, Paint()..color = reliefTone(e));
      }
    }
  }

  // 2) Paredes de relevo: na casa de baixo, no lado da casa mais alta.
  for (var y = 0; y < map.height; y++) {
    for (var x = 0; x < map.width; x++) {
      final low = map.topLevel(x, y);
      for (final (dx, dy) in const [(0, -1), (1, 0), (-1, 0), (0, 1)]) {
        final nx = x + dx, ny = y + dy;
        if (!map.inside(nx, ny)) continue;
        final high = map.topLevel(nx, ny);
        if (high <= low || map.rampStep(x, y, nx, ny)) continue;
        final tile = map.cliffTiles[map.key(nx, ny)] ?? map.cliffTiles[map.key(x, y)] ?? defaultCliffTile;
        _cliff(canvas, x, y, dx, dy, high - low, tile, abyss: low <= TableMap.abyssLevel);
      }
      // Diagonais: quina de fora do platô (vizinho na diagonal mais alto e
      // os dois lados não). Sem isso sobrava um buraco no canto da parede.
      for (final (dx, dy) in const [(1, -1), (-1, -1), (1, 1), (-1, 1)]) {
        final nx = x + dx, ny = y + dy;
        if (!map.inside(nx, ny)) continue;
        final high = map.topLevel(nx, ny);
        if (high <= low) continue;
        final side1 = map.inside(nx, y) ? map.topLevel(nx, y) : low;
        final side2 = map.inside(x, ny) ? map.topLevel(x, ny) : low;
        if (side1 > low || side2 > low) continue;
        if (map.rampStep(x, y, nx, y) || map.rampStep(x, y, x, ny)) continue;
        final tile = map.cliffTiles[map.key(nx, ny)] ?? map.cliffTiles[map.key(x, y)] ?? defaultCliffTile;
        _corner(canvas, x, y, dx, dy, high - low, tile, abyss: low <= TableMap.abyssLevel);
      }
    }
  }

}

void _paintBridgesAndRamps(Canvas canvas, TableMap map) {
  // 3) Pontes: bordas escuras sobre o vão.
  final rail = Paint()
    ..color = Colors.black.withValues(alpha: 0.55)
    ..strokeWidth = 3;
  for (final k in map.bridges) {
    final x = k % map.width, y = k ~/ map.width;
    final r = Rect.fromLTWH(x * _cell, y * _cell, _cell, _cell);
    for (final (dx, dy) in const [(0, -1), (1, 0), (-1, 0), (0, 1)]) {
      final nx = x + dx, ny = y + dy;
      if (!map.inside(nx, ny) || map.isBridge(nx, ny) || map.topLevel(nx, ny) >= map.topLevel(x, y)) continue;
      final (a, b) = switch ((dx, dy)) {
        (0, -1) => (r.topLeft, r.topRight),
        (0, 1) => (r.bottomLeft, r.bottomRight),
        (1, 0) => (r.topRight, r.bottomRight),
        _ => (r.topLeft, r.bottomLeft),
      };
      canvas.drawLine(a, b, rail);
    }
  }

  // 4) Rampas: faixa clara com setas subindo.
  for (final ramp in map.ramps) {
    final cells = ramp.cells.where((c) => map.inside(c.$1, c.$2)).toList();
    if (cells.isEmpty) continue;
    final up = map.topLevel(ramp.bx, ramp.by) >= map.topLevel(ramp.ax, ramp.ay);
    _rampSides(canvas, map, up ? cells : cells.reversed.toList());
    final band = Paint()..color = const Color(0xFFFFE9B0).withValues(alpha: 0.10);
    final arrow = Paint()
      ..color = const Color(0xFFFFE9B0).withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (var i = 0; i < cells.length; i++) {
      final (x, y) = cells[i];
      canvas.drawRect(Rect.fromLTWH(x * _cell + 3, y * _cell + 3, _cell - 6, _cell - 6), band);
      // Direção do passo (de baixo para cima).
      final (px, py) = cells[max(0, i - 1)];
      final (qx, qy) = cells[min(cells.length - 1, i + 1)];
      var dir = Offset((qx - px).toDouble(), (qy - py).toDouble());
      if (dir == Offset.zero) dir = Offset((ramp.bx - ramp.ax).toDouble(), (ramp.by - ramp.ay).toDouble());
      if (dir == Offset.zero) continue;
      dir = dir / dir.distance * (up ? 1 : -1);
      final c = Offset((x + 0.5) * _cell, (y + 0.5) * _cell);
      final n = Offset(-dir.dy, dir.dx);
      final tip = c + dir * 8;
      canvas.drawPath(
        Path()
          ..moveTo((tip - dir * 9 + n * 9).dx, (tip - dir * 9 + n * 9).dy)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo((tip - dir * 9 - n * 9).dx, (tip - dir * 9 - n * 9).dy),
        arrow,
      );
    }
  }
}

/// Relevo desenhado em formas livres: o tom, as paredes e os poços seguem o
/// contorno de cada forma (pincel, círculo, polígono...), não as casas. Cada
/// nível vira uma máscara (as formas em ordem; as de outro nível apagam) e a
/// parede é a máscara deslocada para baixo menos a própria máscara. Casas
/// com relevo fora de qualquer forma (gerador) entram como quadrados.
void _paintShapeRelief(Canvas canvas, TableMap map) {
  final bounds = map.pixelRect.inflate(4);
  final shapes = map.reliefShapes;
  final covered = <int>{for (final r in shapes) ...map.cellsUnder(r.shape)};
  final base = <(Rect, int, String)>[];
  for (var y = 0; y < map.height; y++) {
    for (var x = 0; x < map.width; x++) {
      final k = map.key(x, y);
      final e = map.elevAt(x, y);
      if (e == 0 || covered.contains(k)) continue;
      base.add((Rect.fromLTWH(x * _cell, y * _cell, _cell, _cell), e, map.cliffTiles[k] ?? defaultCliffTile));
    }
  }
  final levels = {for (final b in base) b.$2, for (final s in shapes) s.level}..remove(0);
  if (levels.isEmpty) return;
  final rampRects = [
    for (final r in map.ramps)
      for (final (x, y) in r.cells) Rect.fromLTWH(x * _cell, y * _cell, _cell, _cell),
  ];
  final bridgeRects = [
    for (final k in map.bridges) Rect.fromLTWH(k % map.width * _cell, k ~/ map.width * _cell, _cell, _cell),
  ];

  void mask(bool Function(int level) test, Paint Function(String tile) paint,
      {BlendMode blend = BlendMode.srcOver, double shift = 0, bool noBridges = false}) {
    canvas.saveLayer(bounds, Paint()..blendMode = blend);
    canvas.translate(0, shift);
    for (final (r, e, t) in base) {
      if (test(e)) canvas.drawRect(r, paint(t));
    }
    for (final s in shapes) {
      paintFloorShape(canvas, s.shape, override: test(s.level) ? paint(s.tile) : (Paint()..blendMode = BlendMode.clear));
    }
    if (noBridges) {
      for (final r in bridgeRects) {
        canvas.drawRect(r, Paint()..blendMode = BlendMode.clear);
      }
    }
    canvas.restore();
  }

  Paint solid(Color c) => Paint()..color = c;
  Paint tex(String t) => TileTextures.instance.paint(t, world: 96);
  void cutRamps() {
    for (final r in rampRects) {
      canvas.drawRect(r, Paint()..blendMode = BlendMode.clear);
    }
  }

  // Poços (de raso a fundo): chão escurecido e a parede de dentro, ao norte.
  final down = levels.where((v) => v < 0).toList()..sort((a, b) => b.compareTo(a));
  for (final v in down) {
    bool le(int e) => e <= v;
    final abyss = v <= TableMap.abyssLevel;
    final d = _cell * (abyss ? 0.62 : 0.2 * min(-v, 4));
    if (abyss) {
      canvas.saveLayer(bounds, Paint());
      mask(le, (_) => solid(const Color(0xFF040305))..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2), noBridges: true);
      // Fumaça preta no fundo, igual sempre para a mesma casa.
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          final rnd = Random(x * 92821 + y * 68917);
          final c = Offset((x + rnd.nextDouble()) * _cell, (y + rnd.nextDouble()) * _cell);
          if (!bounds.contains(c) || rnd.nextDouble() > 0.45) continue;
          canvas.drawCircle(
              c,
              _cell * (0.25 + rnd.nextDouble() * 0.3),
              Paint()
                ..blendMode = BlendMode.srcATop
                ..color = const Color(0xFF2A2630).withValues(alpha: 0.35 + rnd.nextDouble() * 0.25)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
        }
      }
      canvas.restore();
    } else {
      mask((e) => e == v, (_) => solid(reliefTone(v)), noBridges: true);
    }
    canvas.saveLayer(bounds, Paint());
    mask(le, tex, noBridges: true);
    mask(le, (_) => solid(Colors.black.withValues(alpha: abyss ? 0.8 : 0.4)), blend: BlendMode.srcATop, shift: d * 0.5);
    mask(le, (_) => solid(Colors.white), blend: BlendMode.dstOut, shift: d);
    cutRamps();
    canvas.restore();
  }

  // Platôs (de baixo para cima): sombra, face da parede abaixo da borda,
  // tom do nível e uma beirada clara no alto.
  final up = levels.where((v) => v > 0).toList()..sort();
  for (final v in up) {
    bool ge(int e) => e >= v;
    final d = _cell * 0.22 * min(v, 4);
    canvas.saveLayer(bounds, Paint());
    mask(ge, (_) => solid(Colors.black.withValues(alpha: 0.45))..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        shift: d + 3);
    mask(ge, tex, shift: d);
    mask(ge, (_) => solid(Colors.black.withValues(alpha: 0.3)), blend: BlendMode.srcATop, shift: d * 0.55);
    mask(ge, (_) => solid(Colors.white), blend: BlendMode.dstOut);
    cutRamps();
    canvas.restore();
    mask((e) => e == v, (_) => solid(reliefTone(v)));
    canvas.saveLayer(bounds, Paint());
    mask(ge, (_) => solid(Colors.white.withValues(alpha: 0.22)));
    mask(ge, (_) => solid(Colors.white), blend: BlendMode.dstOut, shift: 1.5);
    canvas.restore();
  }
}

/// Ondulação da borda de baixo da parede (contínua entre casas vizinhas,
/// porque depende só da posição no mapa).
/// Laterais da rampa: a parede de relevo acompanha a subida, rente ao chão
/// na base e crescendo até a altura do topo, e o piso da rampa clareia aos
/// poucos. [cells] vão de baixo para cima.
void _rampSides(Canvas canvas, TableMap map, List<(int, int)> cells) {
  final low = map.topLevel(cells.first.$1, cells.first.$2);
  final high = map.topLevel(cells.last.$1, cells.last.$2);
  final rise = high - low;
  if (rise <= 0 || cells.length < 2) return;
  // A subida termina onde começa a primeira casa já no nível de cima.
  var k = cells.indexWhere((c) => map.topLevel(c.$1, c.$2) >= high);
  if (k <= 0) k = cells.length - 1;
  double heightAt(double i) => low + rise * (i / k).clamp(0.0, 1.0);
  final ramp = {for (final c in cells) map.key(c.$1, c.$2)};
  final tile = map.cliffTiles[map.key(cells.last.$1, cells.last.$2)] ?? defaultCliffTile;
  for (var i = 0; i < k; i++) {
    final (x, y) = cells[i];
    final (qx, qy) = cells[i + 1];
    final (px, py) = cells[max(0, i - 1)];
    // Direção da subida, presa aos eixos da grade.
    var dx = qx - px, dy = qy - py;
    if (dx.abs() >= dy.abs()) {
      dx = dx.sign;
      dy = 0;
    } else {
      dx = 0;
      dy = dy.sign;
    }
    if (dx == 0 && dy == 0) continue;
    final r = Rect.fromLTWH(x * _cell, y * _cell, _cell, _cell);
    final h0 = heightAt(i.toDouble()), h1 = heightAt(i + 1.0);
    // Piso subindo: cada vez mais claro.
    final tone = reliefTone(rise);
    canvas.drawRect(r, Paint()..color = tone.withValues(alpha: tone.a * (((h0 + h1) / 2 - low) / rise)));
    final dir = Offset(dx.toDouble(), dy.toDouble());
    for (final side in [Offset(-dir.dy, dir.dx), Offset(dir.dy, -dir.dx)]) {
      final nx = x + side.dx.round(), ny = y + side.dy.round();
      if (!map.inside(nx, ny) || ramp.contains(map.key(nx, ny))) continue;
      final floor = map.topLevel(nx, ny);
      final d0 = h0 - floor, d1 = h1 - floor;
      if (d0 <= 0 && d1 <= 0) continue;
      double width(double d) => d <= 0 ? 0 : (0.13 * min(d, 4.0)).clamp(0.04, 0.92) * _cell;
      final mid = r.center + side * (_cell / 2);
      final e0 = mid - dir * (_cell / 2), e1 = mid + dir * (_cell / 2);
      final wedge = Path()
        ..moveTo(e0.dx, e0.dy)
        ..lineTo(e1.dx, e1.dy)
        ..lineTo((e1 + side * width(d1)).dx, (e1 + side * width(d1)).dy)
        ..lineTo((e0 + side * width(d0)).dx, (e0 + side * width(d0)).dy)
        ..close();
      canvas.drawPath(
        wedge.shift(side * 2.5),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
      canvas.drawPath(wedge, TileTextures.instance.paint(tile, world: 96));
      canvas.drawPath(wedge, Paint()..color = Colors.black.withValues(alpha: 0.22));
      canvas.drawLine(e0, e1, Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..strokeWidth = 1.5);
    }
  }
}

double _wave(double t) => sin(t * 0.13) * 0.55 + sin(t * 0.047 + 1.7) * 0.3 + sin(t * 0.31 + 0.4) * 0.15;

void _cliff(Canvas canvas, int x, int y, int dx, int dy, int diff, String tile, {bool abyss = false}) {
  final def = tileDef(tile);
  final natural = def?.natural ?? true;
  final r = Rect.fromLTWH(x * _cell, y * _cell, _cell, _cell);
  // Largura da parede: maior quando se vê a face (casa alta ao norte).
  final d = min(diff, 4);
  final depth = abyss
      ? switch ((dx, dy)) { (0, -1) => 0.62, (0, 1) => 0.22, _ => 0.36 }
      : switch ((dx, dy)) { (0, -1) => 0.24 * d, (0, 1) => 0.07 * d, _ => 0.13 * d };
  final w = min(0.92, depth) * _cell;
  final amp = natural ? min(w * 0.35, 7.0) : 0.0;

  // Borda (lado da casa alta) e direção para dentro da casa de baixo.
  final horizontal = dy != 0;
  final Offset edgeA, edgeB, inward;
  if (dy == -1) {
    edgeA = r.topLeft;
    edgeB = r.topRight;
    inward = const Offset(0, 1);
  } else if (dy == 1) {
    edgeA = r.bottomLeft;
    edgeB = r.bottomRight;
    inward = const Offset(0, -1);
  } else if (dx == 1) {
    edgeA = r.topRight;
    edgeB = r.bottomRight;
    inward = const Offset(-1, 0);
  } else {
    edgeA = r.topLeft;
    edgeB = r.bottomLeft;
    inward = const Offset(1, 0);
  }
  final path = Path()..moveTo(edgeA.dx, edgeA.dy);
  path.lineTo(edgeB.dx, edgeB.dy);
  const steps = 12;
  for (var i = steps; i >= 0; i--) {
    final p = Offset.lerp(edgeA, edgeB, i / steps)!;
    final along = horizontal ? p.dx : p.dy;
    final off = w + (amp > 0 ? _wave(along + (horizontal ? p.dy : p.dx) * 0.7) * amp : 0);
    final q = p + inward * max(2.0, off);
    path.lineTo(q.dx, q.dy);
  }
  path.close();

  canvas.save();
  canvas.clipRect(r.inflate(0.5));
  // Sombra no chão logo abaixo da parede.
  canvas.drawPath(
    path.shift(inward * 3),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.45)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
  );
  canvas.drawPath(path, TileTextures.instance.paint(tile, world: 96));
  // Volume: a parede escurece de cima para baixo (e some no escuro do abismo).
  final far = edgeA + inward * (w + amp);
  final gradRect = horizontal
      ? Rect.fromLTRB(r.left, min(edgeA.dy, far.dy), r.right, max(edgeA.dy, far.dy))
      : Rect.fromLTRB(min(edgeA.dx, far.dx), r.top, max(edgeA.dx, far.dx), r.bottom);
  final (begin, end) = switch ((dx, dy)) {
    (0, -1) => (Alignment.topCenter, Alignment.bottomCenter),
    (0, 1) => (Alignment.bottomCenter, Alignment.topCenter),
    (1, 0) => (Alignment.centerRight, Alignment.centerLeft),
    _ => (Alignment.centerLeft, Alignment.centerRight),
  };
  canvas.drawPath(
    path,
    Paint()
      ..shader = LinearGradient(
        begin: begin,
        end: end,
        colors: abyss
            ? [Colors.black.withValues(alpha: 0.05), Colors.black.withValues(alpha: 0.85)]
            : [Colors.white.withValues(alpha: 0.10), Colors.black.withValues(alpha: 0.42)],
      ).createShader(gradRect),
  );
  // Beirada de cima.
  canvas.drawLine(
    edgeA,
    edgeB,
    Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1.5,
  );
  canvas.restore();
}

/// Quina da parede na diagonal: um quarto de elipse (natural) ou de
/// retângulo (reto) no canto da casa de baixo, com as mesmas larguras das
/// paredes vizinhas, para a parede contornar o platô sem falhas.
void _corner(Canvas canvas, int x, int y, int dx, int dy, int diff, String tile, {bool abyss = false}) {
  final def = tileDef(tile);
  final natural = def?.natural ?? true;
  final r = Rect.fromLTWH(x * _cell, y * _cell, _cell, _cell);
  final d = min(diff, 4);
  // Largura vertical (como a parede norte/sul) e horizontal (leste/oeste).
  final hDepth = abyss ? 0.36 : 0.13 * d;
  final vDepth = abyss ? (dy == -1 ? 0.62 : 0.22) : (dy == -1 ? 0.24 * d : 0.07 * d);
  final w = min(0.92, hDepth) * _cell, h = min(0.92, vDepth) * _cell;
  final corner = Offset(dx > 0 ? r.right : r.left, dy > 0 ? r.bottom : r.top);
  final box = Rect.fromCenter(center: corner, width: w * 2, height: h * 2);
  final path = natural ? (Path()..addOval(box)) : (Path()..addRect(box));
  canvas.save();
  canvas.clipRect(r.inflate(0.5));
  canvas.drawPath(
    path.shift(Offset(-dx * 2.0, -dy * 2.0 + 2)),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.4)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
  );
  canvas.drawPath(path, TileTextures.instance.paint(tile, world: 96));
  canvas.drawPath(
    path,
    Paint()
      ..shader = RadialGradient(
        colors: abyss
            ? [Colors.black.withValues(alpha: 0.05), Colors.black.withValues(alpha: 0.85)]
            : [Colors.white.withValues(alpha: 0.10), Colors.black.withValues(alpha: 0.42)],
      ).createShader(box),
  );
  canvas.restore();
}

void _abyss(Canvas canvas, Rect r, int x, int y) {
  canvas.drawRect(r, Paint()..color = const Color(0xFF040305));
  // Fumaça preta no fundo: manchas difusas, iguais sempre para a mesma casa.
  final rnd = Random(x * 92821 + y * 68917);
  for (var i = 0; i < 3; i++) {
    final c = Offset(r.left + rnd.nextDouble() * r.width, r.top + rnd.nextDouble() * r.height);
    canvas.drawCircle(
      c,
      _cell * (0.25 + rnd.nextDouble() * 0.3),
      Paint()
        ..color = const Color(0xFF2A2630).withValues(alpha: 0.35 + rnd.nextDouble() * 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
  }
}
