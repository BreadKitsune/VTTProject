import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/table/relief_draw.dart';

const c = TableMap.cell;

TableMap blank([int w = 10, int h = 10]) => TableMap(id: 'm', name: 'M', width: w, height: h);

FloorShape rect(String tile, double x0, double y0, double x1, double y1) => FloorShape(
    id: TableMap.newId(), tile: tile, kind: 'rect', pts: [ui.Offset(x0 * c, y0 * c), ui.Offset(x1 * c, y1 * c)]);

TableMap roundTrip(TableMap m) => TableMap.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);

void main() {
  test('imagem de fundo: escala por pixels, grade cobre a imagem, esticar e calibrar', () {
    final m = blank();
    m.background = MapBackground(path: 'mapa.png', imgW: 300, imgH: 150);
    // 15 px da imagem = 1 quadrado: 20 × 10 casas.
    m.setPxPerSquare(15);
    expect(m.background!.pxPerSquareX, closeTo(15, 1e-9));
    m.fitGridToBackground();
    expect((m.width, m.height), (20, 10));
    // Grade fixa e imagem esticada nela (deforma) ou encaixada (sem deformar).
    m.resize(30, 30);
    m.fitBackgroundToGrid();
    expect(m.background!.rect, ui.Rect.fromLTWH(0, 0, 30 * c, 30 * c));
    m.fitBackgroundToGrid(keepAspect: true);
    expect(m.background!.sx, m.background!.sy);
    expect(m.background!.w, closeTo(30 * c, 1e-6));
    expect(m.background!.y, closeTo(7.5 * c, 1e-6));
    // Calibrar: caixa de 1,5 casa sobre um quadrado da imagem.
    m.background!
      ..x = 0
      ..y = 0
      ..sx = 1
      ..sy = 1;
    m.calibrateBackground(ui.Rect.fromLTWH(10, 10, 72, 72));
    expect(m.background!.sx, closeTo(c / 72, 1e-9));
    // O canto do quadrado calibrado cai num canto da grade.
    expect(m.background!.x + 10 * m.background!.sx, closeTo(0, 1e-6));
    // Salva, carrega e vai para os jogadores como arquivo da campanha.
    m.gridAlpha = 0;
    final back = roundTrip(m);
    expect(back.background!.path, 'mapa.png');
    expect(back.background!.imgW, 300);
    expect(back.gridAlpha, 0);
    expect(HostSession.assetPathsOf({'maps': [m.toJson()]}), contains('mapa.png'));
  });

  test('mapa de imagem: sai o tileset normal, ficam zonas e muros invisíveis', () {
    final m = blank();
    m.floors.add(rect('floor/green_grass', 0, 0, 10, 10));
    m.floors.add(rect('floor/zone_blocked', 0, 0, 2, 2));
    m.walls.add(WallLine(id: 'a', tile: 'wall/stone_brick', pts: [ui.Offset.zero, ui.Offset(c, 0)]));
    m.walls.add(WallLine(id: 'b', tile: 'wall/invisible', pts: [ui.Offset.zero, ui.Offset(0, c)]));
    m.applyRelief(rect('floor/green_grass', 4, 4, 6, 6), level: 2, tile: 'relief/rock');
    expect(m.hasTileContent, isTrue);
    m.clearTileContent();
    expect(m.hasTileContent, isFalse);
    expect(m.floors.map((f) => f.tile), ['floor/zone_blocked']);
    expect(m.walls.map((w) => w.tile), ['wall/invisible']);
    expect(m.elevAt(5, 5), 0);
  });

  test('camadas: a borracha só abre a própria camada; camada escondida não vale', () {
    final m = blank();
    m.floors.add(rect('floor/zone_blocked', 0, 0, 4, 4));
    m.drawLayers.add(DrawLayer(id: 'l2', name: 'Rio'));
    m.floors.add(rect('floor/zone_difficult', 0, 0, 4, 4)..layer = 'l2');
    m.layersChanged();
    expect(m.canEnter(1, 1), isTrue); // a de cima (difícil) cobre a intransitável
    expect(m.difficultFor(1, 1, 1), isTrue);
    // Borracha na camada de cima: volta a valer a Base.
    m.floors.add(rect('', 0, 0, 2, 2)..layer = 'l2');
    m.layersChanged();
    expect(m.canEnter(1, 1), isFalse);
    expect(m.difficultFor(3, 3, 1), isTrue);
    // Escondida: só a Base.
    m.drawLayers.first.visible = false;
    m.layersChanged();
    expect(m.difficultFor(3, 3, 1), isFalse);
    final back = roundTrip(m);
    expect(back.drawLayers.single.visible, isFalse);
    expect(back.floors.where((f) => f.layer == 'l2').length, 2);
  });

  test('ponte com altura: nível próprio, só sobre casas mais baixas', () {
    final m = blank();
    m.applyRelief(rect('', 0, 0, 3, 1), level: TableMap.bridgeBrush, tile: 'relief/rock', bridgeHeight: 14);
    expect(m.isBridge(1, 0), isTrue);
    expect(m.bridgeTop(1, 0), 14);
    expect(m.levelsAt(1, 0), [0, 14]);
    final back = roundTrip(m);
    expect(back.bridgeTop(1, 0), 14);
    // Sem altura: só sobre relevo negativo (como antes).
    m.applyRelief(rect('', 5, 5, 6, 6), level: TableMap.bridgeBrush, tile: 'relief/rock');
    expect(m.isBridge(5, 5), isFalse);
  });

  test('grid à mão: a casa escolhida vira uma casa do grid', () {
    final m = blank();
    m.background = MapBackground(path: 'x.png', imgW: 1000, imgH: 1000);
    // Na imagem, uma casa mede 40x50 px e começa em (100, 200).
    m.calibrateBackground(const ui.Rect.fromLTWH(100, 200, 40, 50));
    final b = m.background!;
    expect(b.pxPerSquareX, closeTo(40, 0.01));
    expect(b.pxPerSquareY, closeTo(50, 0.01));
    // O canto da casa escolhida cai num canto do grid.
    final x = b.x + 100 * b.sx, y = b.y + 200 * b.sy;
    expect(x % c, closeTo(0, 0.01));
    expect(y % c, closeTo(0, 0.01));
  });

  test('porta simples: vale no mapa de imagem, alcance de 3 m', () {
    expect(tileDef('door/plain')!.forImage, isTrue);
    expect(tileDef('door/wooden')!.forImage, isFalse);
    final m = blank();
    final d = DoorObj(id: 'd', tile: 'door/plain', a: ui.Offset(c * 4, c * 2), b: ui.Offset(c * 5, c * 2));
    m.doors.add(d);
    expect(d.plain, isTrue);
    expect(m.nearDoor(d, 4, 5), isFalse);
    expect(m.nearDoor(d, 4, 4, reach: 2), isTrue);
    expect(m.nearDoor(d, 4, 4), isFalse);
  });

  test('tocha: token acende luz de 4 quadrados; NPC humanoide', () {
    final t = MapToken(id: 't', name: 'Goblin', x: 0, y: 0, creature: {'traits': ['Goblin', 'Humanoid']});
    expect(t.light, 0);
    t.torch = true;
    expect(t.light, MapToken.torchRadius);
    expect(MapToken.fromJson(t.toJson()).torch, isTrue);
    expect(isHumanoid(t.creature), isTrue);
    expect(isHumanoid({'traits': ['Beast']}), isFalse);
    expect(isTorchItem({'name': 'Torch'}), isTrue);
    expect(isTorchItem({'name': 'Tocha'}), isTrue);
    expect(isTorchItem({'name': 'Torchbearer cloak'}), isFalse);
  });

  test('zonas invisíveis e muros invisíveis valem para as regras', () {
    final m = blank();
    m.floors.add(rect('floor/green_grass', 0, 0, 10, 10));
    m.floors.add(rect('floor/zone_blocked', 0, 0, 2, 2));
    m.floors.add(rect('floor/zone_difficult', 4, 4, 6, 6));
    m.layersChanged();
    expect(m.canEnter(1, 1), isFalse);
    expect(m.canEnter(3, 3), isTrue);
    expect(m.difficultFor(4, 4, 1), isTrue);
    expect(m.difficultFor(8, 8, 1), isFalse);
    // Vidro invisível: bloqueia o passo, mas deixa ver.
    m.walls.add(WallLine(id: 'g', tile: 'wall/invisible_glass', pts: [ui.Offset(7 * c, 0), ui.Offset(7 * c, 10 * c)]));
    m.layersChanged();
    expect(m.walls.first.seeThrough, isTrue);
    expect(m.stepBlocked(6, 5, 7, 5), isTrue);
  });

  test('relevo guarda a forma desenhada e desenha pelo contorno', () {
    final m = blank();
    final circle = FloorShape(id: 'r', tile: 'floor/green_grass', kind: 'circle', pts: [ui.Offset(5 * c, 5 * c)], r: 2.4 * c);
    m.applyRelief(circle, level: 2, tile: 'relief/rock');
    m.applyRelief(rect('floor/green_grass', 1, 1, 3, 3), level: TableMap.abyssLevel, tile: 'relief/rock');
    expect(m.reliefShapes.length, 2);
    expect(m.elevAt(5, 5), 2);
    expect(m.elevAt(1, 1), TableMap.abyssLevel);
    final back = roundTrip(m);
    expect(back.reliefShapes.map((r) => r.level), [2, TableMap.abyssLevel]);
    expect(back.reliefShapes.first.shape.kind, 'circle');
    // Desenha sem erro (máscaras por nível).
    final rec = ui.PictureRecorder();
    paintRelief(ui.Canvas(rec), back);
    rec.endRecording().dispose();
  });
}
