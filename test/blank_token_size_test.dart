import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

void main() {
  test('token em branco retangular ocupa largura × altura e vai pela rede', () {
    final t = MapToken(id: 'b', name: 'Carroça', x: 2, y: 3, shape: 'square', cellsW: 2, cellsH: 3);
    expect(t.footW, 2);
    expect(t.footH, 3);
    expect(t.covers(3, 5), isTrue);
    expect(t.covers(4, 3), isFalse);
    expect(t.overlaps(3, 5, 1, 1), isTrue);
    final back = MapToken.fromJson(t.toJson());
    expect([back.footW, back.footH], [2, 3]);
    // Limite: um acima do colossal (4).
    final big = MapToken.fromJson({...t.toJson(), 'cellsW': 9, 'cellsH': 0});
    expect([big.footW, big.footH], [MapToken.maxBlankCells, 1]);
    // Token comum ignora o tamanho livre.
    final c = MapToken(id: 'c', name: 'Orc', x: 0, y: 0, size: 'large', cellsW: 1, cellsH: 4);
    expect([c.footW, c.footH], [2, 2]);
  });
}
