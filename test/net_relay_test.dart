import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/net/relay.dart';
import 'package:hub_augusto_vtt/net/stun.dart';

/// Caminho reserva (servidor público): passa quando nada direto passa.
/// ID público de quem entra sem perfil carregado (testes): sai do nome.
String idOf(String name) => UserProfile.publicIdOf(UserProfile.anonymousToken(name));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  HostSession host0(MemoryBroker b, Map<String, dynamic> campaign, {List<String>? got}) => HostSession(
        openRouter: false,
        p2p: false,
        relayEndpoints: [b.endpoint],
        code: 'ABCD2345',
        password: 'segredo',
        welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign, 'campaignName': 'T'},
        onAction: (p, m) => got?.add('$p:${m['roll']}'),
      );

  test('jogador entra pelo servidor reserva, recebe a mesa e manda ações', () async {
    final broker = MemoryBroker();
    final got = <String>[];
    final campaign = <String, dynamic>{'maps': [], 'notes': 'x' * 70000}; // maior que um pedaço
    final host = host0(broker, campaign, got: got);
    await host.start();
    addTearDown(host.stop);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(host.relayStatus.value, 'ready');
    final client = await ClientSession.connectInternet(
        name: 'Ana', code: 'ABCD2345', password: 'segredo', relayEndpoints: [broker.endpoint], dht: false);
    addTearDown(client.close);
    expect(client.route, anyOf('relay', 'ipv6'));
    expect((client.welcome['campaign'] as Map)['notes'], 'x' * 70000);
    client.send({'roll': 17});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(got, ['${idOf('Ana')}:17']);
    expect(host.players.value, [idOf('Ana')]);
    // Atualização do mestre chega.
    campaign['notes'] = 'nova';
    host.broadcastState(campaign);
    final st = await client.states.first.timeout(const Duration(seconds: 3));
    expect(st['notes'], 'nova');
  });

  test('servidor que perde publicações: o que falta vai de novo e a mesa chega inteira', () async {
    final broker = MemoryBroker();
    final campaign = <String, dynamic>{'maps': [], 'notes': 'z' * 400000}; // 25 pedaços
    final host = host0(broker, campaign);
    await host.start();
    addTearDown(host.stop);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    broker.dropEvery = 5;
    final client = await ClientSession.connectInternet(
        name: 'Ana', code: 'ABCD2345', password: 'segredo', relayEndpoints: [broker.endpoint], dht: false, ipv6: false);
    addTearDown(client.close);
    expect((client.welcome['campaign'] as Map)['notes'], 'z' * 400000);
    campaign['notes'] = 'w' * 100000;
    host.broadcastState(campaign);
    final st = await client.states.first.timeout(const Duration(seconds: 15));
    expect(st['notes'], 'w' * 100000);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('dois servidores ao mesmo tempo: a queda de um não derruba a conexão (José, 31/12)', () async {
    final a = MemoryBroker(), b = MemoryBroker();
    final campaign = <String, dynamic>{'maps': [], 'notes': 'um'};
    final host = HostSession(
      openRouter: false,
      p2p: false,
      relayEndpoints: [a.endpoint, b.endpoint],
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign, 'campaignName': 'T'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final client = await ClientSession.connectInternet(
        name: 'Ana', code: 'ABCD2345', password: 'segredo', relayEndpoints: [a.endpoint, b.endpoint], dht: false, ipv6: false);
    addTearDown(client.close);
    expect(client.route, 'relay');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await a.dropAll();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    campaign['notes'] = 'dois';
    host.broadcastState(campaign);
    final st = await client.states.first.timeout(const Duration(seconds: 5));
    expect(st['notes'], 'dois');
    expect(host.players.value, [idOf('Ana')]);
  });

  test('STUN: lê o endereço público da resposta', () {
    final tid = Uint8List.fromList(List.generate(12, (i) => i + 1));
    final r = Uint8List(32);
    final bd = ByteData.sublistView(r)
      ..setUint16(0, 0x0101)
      ..setUint16(2, 12)
      ..setUint32(4, 0x2112A442)
      ..setUint16(20, 0x0020)
      ..setUint16(22, 8)
      ..setUint16(26, 50000 ^ 0x2112);
    r.setRange(8, 20, tid);
    r[25] = 0x01;
    final ip = [177, 71, 206, 233];
    final mask = [0x21, 0x12, 0xA4, 0x42];
    for (var k = 0; k < 4; k++) {
      bd.setUint8(28 + k, ip[k] ^ mask[k]);
    }
    expect(parseStunResponse(r, tid), ('177.71.206.233', 50000));
    expect(parseStunResponse(r, Uint8List(12)), isNull, reason: 'outra pergunta');
    expect(parseUdpCandidates(['177.71.206.233:50000', 'lixo', '::1:3']).single.$2, 50000);
  });

  test('senha errada não entra (o mestre nem responde)', () async {
    final broker = MemoryBroker();
    final host = host0(broker, {'maps': []});
    await host.start();
    addTearDown(host.stop);
    await expectLater(
      ClientSession.connectInternet(
          name: 'Ana', code: 'ABCD2345', password: 'errada', relayEndpoints: [broker.endpoint], dht: false),
      throwsA(isA<ConnectFailed>().having((e) => e.kind, 'kind', 'p2pNotFound')),
    );
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('sem servidor nenhum: erro claro', () async {
    final broker = MemoryBroker()..online = false;
    await expectLater(
      ClientSession.connectInternet(
          name: 'Ana', code: 'ABCD2345', password: 'segredo', relayEndpoints: [broker.endpoint], dht: false),
      throwsA(isA<ConnectFailed>().having((e) => e.kind, 'kind', 'relayOffline')),
    );
  });

  test('voltando depois de uma queda com o mesmo nome: substitui a conexão antiga', () async {
    final broker = MemoryBroker();
    final host = host0(broker, {'maps': []});
    await host.start();
    addTearDown(host.stop);
    final a = await ClientSession.connectInternet(
        name: 'Ana', code: 'ABCD2345', password: 'segredo', relayEndpoints: [broker.endpoint], dht: false);
    final b = await ClientSession.connectInternet(
        name: 'Ana', code: 'ABCD2345', password: 'segredo', relayEndpoints: [broker.endpoint], dht: false);
    addTearDown(b.close);
    await a.closed.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(host.players.value, [idOf('Ana')]);
  });

  // Servidores públicos de verdade (rede): só com HUB_RELAY_LIVE=1.
  test('servidores públicos reais', () async {
    for (final b in publicBrokers) {
      final t = DateTime.now();
      final ps = await MqttPubSub.connect(b);
      // ignore: avoid_print
      print('${b.host}: ${ps == null ? 'falhou' : 'ok ${ps.name}'} em ${DateTime.now().difference(t).inMilliseconds} ms');
      await ps?.close();
    }
    final host = HostSession(
      openRouter: false,
      p2p: false,
      relayEndpoints: defaultRelayEndpoints,
      code: 'TSTR${DateTime.now().millisecond}XQ',
      password: 'segredo-longo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': {'maps': [], 'big': 'y' * 300000}, 'campaignName': 'T'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    while (host.relayStatus.value != 'ready') {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final t = DateTime.now();
    final c = await ClientSession.connectInternet(name: 'Ana', code: host.code, password: 'segredo-longo', dht: false);
    // ignore: avoid_print
    print('entrou por ${c.route} em ${DateTime.now().difference(t).inMilliseconds} ms');
    expect((c.welcome['campaign'] as Map)['big'], 'y' * 300000);
    await c.close();
    await Future<void>.delayed(const Duration(seconds: 1));
    final t2 = DateTime.now();
    final r = await ClientSession.connectInternet(name: 'Bia', code: host.code, password: 'segredo-longo', dht: false, ipv6: false);
    // ignore: avoid_print
    print('só reserva: entrou por ${r.route} (${r.welcome['campaign'] is Map ? 'mesa ok' : '?'}) em ${DateTime.now().difference(t2).inMilliseconds} ms');
    expect(r.route, 'relay');
    expect((r.welcome['campaign'] as Map)['big'], 'y' * 300000);
    await r.close();
  }, skip: Platform.environment['HUB_RELAY_LIVE'] == '1' ? false : 'rede', timeout: const Timeout(Duration(minutes: 2)));
}
