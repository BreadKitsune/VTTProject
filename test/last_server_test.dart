import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/last_server.dart';

void main() {
  test('login do último servidor: salva, lê e apaga', () {
    LastServer.clear();
    expect(LastServer.load(), isNull);
    LastServer.save(name: 'Ana', code: 'ABCD2345', password: 'segredo', address: '25.1.2.3');
    expect(LastServer.load(), {'name': 'Ana', 'code': 'ABCD2345', 'password': 'segredo', 'address': '25.1.2.3'});
    LastServer.clear();
    expect(LastServer.load(), isNull);
  });
}
