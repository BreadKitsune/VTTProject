import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/json_util.dart';

void main() {
  test('cópia aberta aceita valores de outro tipo', () {
    final closed = <String, List<String>>{'a': ['x']};
    expect(isOpenJson(closed), isFalse);
    final open = mutableMap(closed);
    expect(isOpenJson(open), isTrue);
    open['a'] = <dynamic>[1, 'y'];
    open['b'] = {'c': 2};
    expect(open['a'], [1, 'y']);
    expect(closed['a'], ['x'], reason: 'o original não muda');
    expect(mutableMap(null), isEmpty);
  });
}
