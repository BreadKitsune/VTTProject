import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/table/liquid_layer.dart';

TableMap blank([int w = 12, int h = 12]) => TableMap(id: 'm', name: 'M', width: w, height: h);

FloorShape rect(String tile, double x0, double y0, double x1, double y1) => FloorShape(
    id: TableMap.newId(),
    tile: tile,
    kind: 'rect',
    pts: [Offset(x0 * TableMap.cell, y0 * TableMap.cell), Offset(x1 * TableMap.cell, y1 * TableMap.cell)]);

void main() {
  test('líquidos da mesma textura que se tocam viram um corpo só', () {
    final m = blank();
    addLiquidPart(m, rect('liquid/shallow_water', 0, 0, 3, 3), 'liquid/shallow_water', 'a');
    addLiquidPart(m, rect('liquid/shallow_water', 6, 0, 9, 3), 'liquid/shallow_water', 'b');
    expect(m.liquids.length, 2);
    // Uma faixa ligando os dois junta tudo.
    addLiquidPart(m, rect('liquid/shallow_water', 2, 1, 7, 2), 'liquid/shallow_water', 'c');
    expect(m.liquids.length, 1);
    // Outra textura fica separada.
    addLiquidPart(m, rect('liquid/lava', 0, 8, 2, 10), 'liquid/lava', 'd');
    expect(m.liquids.length, 2);
    // Borracha cobrindo a lava inteira apaga o corpo.
    addLiquidPart(m, rect('', -1, 7, 4, 11), '', 'e');
    expect(m.liquids.length, 1);
    // Salva e carrega.
    final back = TableMap.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);
    expect(back.liquids.length, 1);
    expect(back.liquids.first.parts.length, 3);
  });

  test('token com metade ou mais dentro do líquido está em terreno difícil', () {
    final m = blank();
    addLiquidPart(m, rect('liquid/shallow_water', 0, 0, 4, 4), 'liquid/shallow_water', 'a');
    m.layersChanged();
    expect(m.difficultFor(1, 1, 1), isTrue);
    expect(m.difficultFor(8, 8, 1), isFalse);
    // 2x2 com metade dentro (x 3..4): conta.
    expect(m.difficultFor(3, 1, 2), isTrue);
    expect(m.difficultExtra(6, 1, 1, 1), greaterThan(0));
  });

  test('lava ilumina em volta mesmo no escuro', () {
    final m = blank()..ambient = Ambient.dark;
    addLiquidPart(m, rect('liquid/lava', 5, 5, 7, 7), 'liquid/lava', 'a');
    m.layersChanged();
    final l = lightLevels(m);
    expect(l[m.key(5, 5)], 15);
    expect(l[m.key(9, 5)], greaterThan(0));
    expect(l[m.key(0, 0)], 0);
  });

  test('parede de relevo bloqueia quem anda; rampa e voo passam', () {
    final m = blank();
    m.applyRelief(rect('', 6, 0, 12, 12), level: 2, tile: 'relief/rock');
    m.layersChanged();
    expect(m.elevAt(7, 3), 2);
    expect(m.pathClear(2, 3, 8, 3), isFalse);
    expect(m.pathClear(2, 3, 8, 3, fly: true), isTrue);
    // Rampa do centro de (4,3) ao centro de (7,3).
    m.ramps.add(Ramp(4, 3, 7, 3));
    m.layersChanged();
    expect(m.walkLevel(4, 3, 8, 3), 2);
    // Ainda bloqueado fora da rampa.
    expect(m.pathClear(2, 6, 8, 6), isFalse);
  });

  test('+3 sobre relevo negativo vira ponte; abismo é mortal', () {
    final m = blank();
    m.applyRelief(rect('', 4, 0, 6, 12), level: -4, tile: 'relief/rock');
    m.layersChanged();
    expect(m.deadlyAt(4, 3), isTrue);
    expect(m.pathClear(2, 3, 8, 3), isFalse);
    // Ponte (+3 pintado no vão): fica no nível das margens e liga os dois lados.
    m.applyRelief(rect('', 4, 3, 6, 4), level: 3, tile: 'relief/rock');
    m.layersChanged();
    expect(m.isBridge(4, 3), isTrue);
    expect(m.levelsAt(4, 3), containsAll([-4, 0]));
    expect(m.pathClear(2, 3, 8, 3), isTrue);
    expect(m.pathClear(2, 6, 8, 6), isFalse);
    final back = TableMap.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);
    expect(back.isBridge(5, 3), isTrue);
    expect(back.elevAt(4, 8), -4);
  });

  test('ao lado de um penhasco mais alto, a visão do alto fica escondida', () {
    final m = blank();
    m.applyRelief(rect('', 6, 0, 12, 12), level: 3, tile: 'relief/rock');
    m.layersChanged();
    final low = MapToken(id: 't', name: 'A', x: 5, y: 5);
    final v = visibleCells(m, [low]);
    // Logo acima do penhasco não se vê longe.
    expect(v.contains(m.key(10, 5)), isFalse);
    // Quem está no alto vê embaixo.
    final high = MapToken(id: 'h', name: 'B', x: 7, y: 5);
    expect(visibleCells(m, [high]).contains(m.key(2, 5)), isTrue);
  });

  test('tile com propriedade morte e intransitável em terra', () {
    final m = blank();
    m.customTiles.add(TileType('custom_pit', 'Poço', 'Pit', 0xFF000000, tags: {'impassable', 'deadly'}, custom: true));
    m.tiles[m.key(3, 3)] = 'custom_pit';
    m.layersChanged();
    expect(m.deadlyAt(3, 3), isTrue);
    expect(m.canEnter(3, 3), isFalse);
    expect(m.canEnter(3, 3, fly: true), isTrue);
  });

  test('tiro do alto: precisa ir até a beira para pegar quem se encosta na parede', () {
    final m = blank(14, 6);
    m.applyRelief(rect('', 0, 0, 6, 6), level: 2, tile: 'relief/rock');
    m.layersChanged();
    // Alvo embaixo, encostado na parede (x=6). Atirador longe da beira: tapado.
    expect(hasLineOfSight(m, 1, 3, 6, 3), isFalse);
    // Na beira (x=5): vê.
    expect(hasLineOfSight(m, 5, 3, 6, 3), isTrue);
    // Alvo longe da parede: o atirador de trás já vê.
    expect(hasLineOfSight(m, 3, 3, 13, 3), isTrue);
    // Terreno plano não muda nada.
    expect(hasLineOfSight(blank(), 0, 0, 9, 9), isTrue);
  });

  test('cobertura: criatura no meio é completa, na diagonal é parcial', () {
    final m = blank();
    final a = MapToken(id: 'a', name: 'A', x: 0, y: 5);
    final t = MapToken(id: 't', name: 'T', x: 8, y: 5);
    m.tokens.addAll([a, t]);
    expect(coverBetween(m, a, t), Cover.none);
    expect(creatureInTheWay(m, a, t), isFalse);
    final side = MapToken(id: 's', name: 'S', x: 4, y: 6);
    m.tokens.add(side);
    expect(coverBetween(m, a, t), Cover.partial);
    // Criatura menor que quem atira, na diagonal: não conta.
    side.size = 'tiny';
    expect(coverBetween(m, a, t), Cover.none);
    final mid = MapToken(id: 'm', name: 'M', x: 4, y: 5);
    m.tokens.add(mid);
    expect(coverBetween(m, a, t), Cover.full);
    expect(creatureInTheWay(m, a, t), isTrue);
  });
}
