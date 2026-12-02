import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/net/udp_link.dart';

void main() {
  Future<(UdpMux, UdpMux, UdpLink, UdpLink)> pair({double drop = 0, String password = 'segredo'}) async {
    final host = await UdpMux.bind();
    final client = await UdpMux.bind();
    host.dropRate = drop;
    client.dropRate = drop;
    host.hostKey = UdpMux.roomKey('ABCD2345', 'segredo');
    final accepted = Completer<UdpLink>();
    host.onAccept = accepted.complete;
    final c = await client.connect(InternetAddress.loopbackIPv4, host.port, UdpMux.roomKey('ABCD2345', password));
    final h = await accepted.future;
    return (host, client, h, c);
  }

  test('túnel UDP: mensagens em ordem e mensagem grande', () async {
    final (hm, cm, h, c) = await pair();
    addTearDown(() async {
      await hm.close();
      await cm.close();
    });
    final got = <String>[];
    final done = Completer<void>();
    h.stream.listen((m) {
      got.add(m as String);
      if (got.length == 3) done.complete();
    });
    final big = 'x' * 600000;
    c.add('um');
    c.add(big);
    c.add('três');
    await done.future.timeout(const Duration(seconds: 20));
    expect(got[0], 'um');
    expect(got[1].length, big.length);
    expect(got[2], 'três');
    // E no sentido contrário.
    final back = c.stream.first;
    h.add('olá jogador');
    expect(await back.timeout(const Duration(seconds: 5)), 'olá jogador');
  });

  test('túnel UDP com 10% de perda de pacotes', () async {
    final (hm, cm, h, c) = await pair(drop: 0.1);
    addTearDown(() async {
      await hm.close();
      await cm.close();
    });
    final got = <String>[];
    final done = Completer<void>();
    h.stream.listen((m) {
      got.add(m as String);
      if (got.length == 50) done.complete();
    });
    for (var i = 0; i < 50; i++) {
      c.add('msg $i ${'y' * (i * 200)}');
    }
    await done.future.timeout(const Duration(seconds: 90));
    for (var i = 0; i < 50; i++) {
      expect(got[i].startsWith('msg $i '), isTrue);
    }
  });

  test('senha errada é recusada no aperto de mão', () async {
    await expectLater(pair(password: 'errada'), throwsA(isA<UdpRejected>()));
  });
}
