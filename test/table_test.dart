import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

void main() {
  test('distância: padrão conta diagonais como 1, PF2e alterna 1 e 2', () {
    expect(squaresBetween(0, 0, 4, 4), 4);
    expect(squaresBetween(0, 0, 4, 4, diagonal: 'alternate5-10'), 6);
    expect(squaresBetween(0, 0, 5, 2, diagonal: 'alternate5-10'), 6); // 3 retos + 2 diag (1+2)
    expect(squaresBetween(2, 3, 2, 9), 6);
  });

  test('paredes bloqueiam a linha de visão', () {
    final m = TableMap(id: 'm', name: 'm', width: 10, height: 5);
    for (var y = 0; y < 5; y++) {
      m.tiles[m.key(5, y)] = 'wall';
    }
    expect(hasLineOfSight(m, 1, 2, 4, 2), isTrue);
    expect(hasLineOfSight(m, 1, 2, 5, 2), isTrue); // a parede em si é vista
    expect(hasLineOfSight(m, 1, 2, 8, 2), isFalse);
    m.tiles[m.key(5, 2)] = 'door_open';
    expect(hasLineOfSight(m, 1, 2, 8, 2), isTrue);
  });

  test('névoa: luz plena, escuro com tocha e visão no escuro', () {
    final m = TableMap(id: 'm', name: 'm', width: 20, height: 20);
    final hero = MapToken(id: 't', name: 'Herói', x: 10, y: 10);
    m.tokens.add(hero);
    expect(visibleCells(m, [hero]).length, 400);

    m.ambient = Ambient.dark;
    expect(visibleCells(m, [hero]).length, 5); // no escuro só se vê a casa ao lado
    hero.lightRadius = 4;
    final withTorch = visibleCells(m, [hero]);
    expect(withTorch.contains(m.key(13, 10)), isTrue);
    // Luz carregada: plena até o alcance e penumbra por mais 7 casas.
    expect(withTorch.contains(m.key(16, 10)), isTrue);
    hero.lightRadius = 1;
    expect(visibleCells(m, [hero]).contains(m.key(19, 10)), isFalse);

    hero.lightRadius = 0;
    hero.darkvision = 6;
    expect(visibleCells(m, [hero]).contains(m.key(16, 10)), isTrue);

    // Uma lanterna do mestre longe ilumina o que o herói consegue ver.
    hero.darkvision = 0;
    m.lights.add(LightSource(id: 'l', x: 3, y: 3, radius: 2));
    expect(visibleCells(m, [hero]).contains(m.key(3, 3)), isTrue);
  });

  test('mapa salva e carrega; redimensionar mantém tiles', () {
    final m = TableMap(id: 'm', name: 'Cripta', width: 10, height: 10)
      ..tiles[23] = 'stone'
      ..tokens.add(MapToken(id: 't', name: 'Orc', x: 9, y: 9, hidden: true))
      ..ambient = Ambient.dim;
    final back = TableMap.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);
    expect(back.tiles[back.key(3, 2)], 'stone');
    expect(back.tokens.single.hidden, isTrue);
    expect(back.ambient, Ambient.dim);
    back.resize(5, 5);
    expect(back.tileAt(3, 2)?.id, 'stone');
    expect(back.tokens.single.x, 4);
  });
}
