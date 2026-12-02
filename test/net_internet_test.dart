import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/net/upnp.dart';

void main() {
  test('endereço: porta padrão e IPv6 entre colchetes', () {
    expect(normalizeAddress('192.168.0.5'), '192.168.0.5:47600');
    expect(normalizeAddress(' 25.1.2.3:5000 '), '25.1.2.3:5000');
    expect(normalizeAddress('2804:14c::1'), '[2804:14c::1]:47600');
    expect(normalizeAddress('[2804:14c::1]:47601'), '[2804:14c::1]:47601');
    expect(normalizeAddress('[::1]'), '[::1]:47600');
  });

  test('IP privado e CGNAT', () {
    expect(isPrivateIPv4('192.168.1.10'), isTrue);
    expect(isPrivateIPv4('100.70.1.2'), isTrue); // CGNAT
    expect(isPrivateIPv4('177.10.20.30'), isFalse);
  });

  test('porta sem ninguém: erro claro de conexão recusada', () async {
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    await expectLater(
      ClientSession.connect(address: '127.0.0.1:$port', name: 'Ana', code: 'X', password: 'y'),
      throwsA(isA<ConnectFailed>().having((e) => e.kind, 'kind', anyOf('refused', 'unreachable'))),
    );
  });

  test('imagens chegam depois das boas-vindas e entram no estado', () async {
    final img = File('${Directory.systemTemp.path}/hub_net_test_token.png')..writeAsBytesSync(List.filled(2048, 7));
    addTearDown(() => img.deleteSync());
    final campaign = <String, dynamic>{
      'characters': [
        {'id': 'c1', 'name': 'Tora', 'owner': 'Ana', 'tokenImage': img.path},
      ],
      'maps': [],
    };
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'dnd5e'}, 'campaign': campaign, 'campaignName': 'Teste'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    final client = await ClientSession.connect(
        address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(client.close);
    // A tela da mesa começa a ouvir depois: recebe o estado com a imagem local.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final state = await client.states.first.timeout(const Duration(seconds: 3));
    final local = ((state['characters'] as List).single as Map)['tokenImage'] as String?;
    expect(local, isNotNull);
    expect(File(local!).lengthSync(), 2048);
  });

  test('jogador entra por IPv6 quando o sistema tem IPv6', () async {
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'dnd5e'}, 'campaign': <String, dynamic>{'maps': []}, 'campaignName': 'T'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    try {
      final c = await ClientSession.connect(address: '[::1]:${host.port}', name: 'Bia', code: 'ABCD2345', password: 'segredo');
      await c.close();
    } on ConnectFailed catch (e) {
      markTestSkipped('sem IPv6 neste sistema (${e.kind})');
    }
  });

  test('só o que mudou vai pela rede, e as regras chegam quando o jogador não as tem', () async {
    final campaign = <String, dynamic>{
      'characters': [
        {'id': 'c1', 'name': 'Tora', 'owner': 'Ana'},
      ],
      'maps': [],
      'notes': 'x',
    };
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'meu-sistema', 'name': 'Custom'}, 'campaign': campaign, 'campaignName': 'T'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    final client = await ClientSession.connect(
        address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(client.close);
    // Sistema customizado: o jogador não tem, então pediu e recebeu.
    expect((client.welcome['system'] as Map)['name'], 'Custom');

    final c = Map<String, dynamic>.from(campaign)
      ..['tableMode'] = 'combat'
      ..remove('notes');
    expect(campaignPatch(c, {for (final e in c.entries) e.key: jsonEncode(e.value)},
            {for (final e in campaign.entries) e.key: jsonEncode(e.value)}).set.keys,
        ['tableMode']);
    final next = client.states.first;
    host.broadcastState(c);
    final state = await next.timeout(const Duration(seconds: 2));
    expect(state['tableMode'], 'combat');
    expect(state.containsKey('notes'), isFalse);
    expect(((state['characters'] as List).single as Map)['name'], 'Tora');
  });

  test('jogador entra pelo túnel UDP (mesmo protocolo do WebSocket)', () async {
    final campaign = <String, dynamic>{
      'characters': [
        {'id': 'c1', 'name': 'Tora', 'owner': 'Ana'},
      ],
      'maps': [],
    };
    final actions = <Map<String, dynamic>>[];
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'meu', 'name': 'X'}, 'campaign': campaign, 'campaignName': 'T'},
      onAction: (_, m) => actions.add(m),
    );
    await host.start();
    addTearDown(host.stop);
    for (var i = 0; i < 50 && host.udpPort == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await expectLater(
      ClientSession.connectUdp(
          address: InternetAddress.loopbackIPv4, port: host.udpPort!, name: 'Ana', code: 'ABCD2345', password: 'x'),
      throwsA(isA<JoinRejected>()),
    );
    final client = await ClientSession.connectUdp(
        address: InternetAddress.loopbackIPv4, port: host.udpPort!, name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(client.close);
    expect(client.welcome['campaignName'], 'T');
    client.send({'log': [{'total': 12}]});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(actions.single['log'], isNotNull);
    final next = client.states.first;
    host.broadcastState({...campaign, 'tableMode': 'combat'});
    expect((await next.timeout(const Duration(seconds: 3)))['tableMode'], 'combat');
  });
}
