import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

/// Tokens em branco (José, 24/12): formato salvo; formato inválido vira token comum.
void main() {
  test('formato do token em branco vai e volta no JSON', () {
    final t = MapToken(id: 'b', name: 'Barril', x: 2, y: 3, shape: 'hex');
    final back = MapToken.fromJson(t.toJson());
    expect(back.isBlank, isTrue);
    expect(back.shape, 'hex');
    expect(back.name, 'Barril');
    expect(MapToken.fromJson({...t.toJson(), 'shape': 'triangle'}).isBlank, isFalse);
    expect(MapToken(id: 'n', name: 'N', x: 0, y: 0).toJson().containsKey('shape'), isFalse);
  });
}
