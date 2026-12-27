import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

/// Mobília (José, 27/12): peças medievais e sci-fi que ocupam casas, giram
/// e podem bloquear a passagem.
void main() {
  test('todas as peças têm textura', () {
    for (final f in furnitureCatalog) {
      expect(File(f.asset).existsSync(), isTrue, reason: f.asset);
    }
  });

  test('girar troca largura e altura; casas ocupadas', () {
    final f = FurnitureObj(id: 'a', tile: 'medieval_mesa_retangular', x: 2, y: 3);
    expect((f.w, f.h), (3, 2));
    expect(f.solid, isTrue);
    f.rot = 1;
    expect((f.w, f.h), (2, 3));
    expect(f.cells.length, 6);
    expect(f.covers(3, 5), isTrue);
    expect(f.covers(4, 3), isFalse);
  });

  test('peça sólida bloqueia (menos quem voa); cadeira não; volta do JSON', () {
    final m = TableMap(id: 'm', name: 'M', furniture: [
      FurnitureObj(id: 'b', tile: 'scifi_cama', x: 1, y: 1, rot: 1),
      FurnitureObj(id: 'c', tile: 'medieval_cadeira', x: 5, y: 5),
    ]);
    expect(m.canEnter(1, 1), isFalse);
    expect(m.canEnter(2, 1), isFalse);
    expect(m.canEnter(1, 2), isTrue);
    expect(m.canEnter(1, 1, fly: true), isTrue);
    expect(m.canEnter(5, 5), isTrue);
    final back = TableMap.fromJson(m.toJson());
    expect(back.furniture.length, 2);
    expect(back.furniture.first.rot, 1);
    expect(back.canEnter(2, 1), isFalse);
  });
}
