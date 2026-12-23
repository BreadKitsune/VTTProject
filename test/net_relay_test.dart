import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/net/relay.dart';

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
