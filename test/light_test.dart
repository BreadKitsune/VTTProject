import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

void main() {
  test('luz estilo Minecraft: 15 na fonte, cai 1 por casa', () {
    final m = TableMap(id: 'm', name: 'm', width: 40, height: 5)..ambient = Ambient.dark;
    m.lights.add(LightSource(id: 'l', x: 0, y: 2));
    final l = lightLevels(m);
    expect(l[m.key(0, 2)], 15);
    expect(l[m.key(7, 2)], 8);
    expect(lightBand(l[m.key(7, 2)]), 'bright');
    expect(lightBand(l[m.key(8, 2)]), 'dim'); // 7
    expect(l[m.key(15, 2)], 0);
    expect(lightBand(0), 'dark');
  });

  test('parede sólida barra a luz; vidro deixa passar', () {
    final m = TableMap(id: 'm', name: 'm', width: 10, height: 1)..ambient = Ambient.dark;
    m.lights.add(LightSource(id: 'l', x: 0, y: 0));
    m.tiles[m.key(3, 0)] = 'steel_wall';
    expect(lightLevels(m)[m.key(4, 0)], 0);
    m.tiles[m.key(3, 0)] = 'glass';
    expect(lightLevels(m)[m.key(4, 0)], 11);
    expect(m.canEnter(3, 0), isFalse); // vidro barra a passagem
    expect(m.blocksSight(3, 0), isFalse); // mas não a visão
  });

  test('lava emite luz 10 (sempre clara no centro); penumbra no mínimo 7; claro é 15', () {
    final m = TableMap(id: 'm', name: 'm', width: 12, height: 1)..ambient = Ambient.dark;
    m.tiles[m.key(0, 0)] = 'lava';
    expect(tileById('lava')!.light, 10);
    expect(tileById('lava')!.difficult, isTrue);
    final l = lightLevels(m);
    expect(l[m.key(0, 0)], 15);
    expect(l[m.key(3, 0)], 7);
    m.ambient = Ambient.dim;
    expect(lightLevels(m)[m.key(11, 0)], 7);
    m.ambient = Ambient.bright;
    expect(lightLevels(m).every((v) => v == 15), isTrue);
    expect(tileById('tree'), isNotNull); // mapas antigos continuam abrindo
    expect(tileTypes.any((t) => t.id == 'tree'), isFalse);
  });

  test('tamanho do token pela categoria', () {
    MapToken t(String size) => MapToken(id: 'a', name: 'a', x: 0, y: 0, creature: {'size': size});
    expect(t('Tiny').footprint, 1);
    expect(t('Tiny').sizeCategory, 'tiny');
    expect(t('Medium').footprint, 1);
    expect(t('Large').footprint, 2);
    expect(t('Huge').footprint, 3);
    expect(t('Gargantuan').footprint, 4);
  });

  test('disposição e caminho salvam no token', () {
    final t = MapToken(id: 'a', name: 'Guarda', x: 1, y: 1, disposition: 'hostile', forceCombat: true)
      ..path.addAll(const [Point(1, 1), Point(4, 1)]);
    final back = MapToken.fromJson(jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>);
    expect(back.attitude, 'hostile');
    expect(back.forceCombat, isTrue);
    expect(back.path, const [Point(1, 1), Point(4, 1)]);
    expect(MapToken(id: 'b', name: 'b', x: 0, y: 0).attitude, 'neutral');
  });
}
