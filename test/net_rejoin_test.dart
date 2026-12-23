import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/net/relay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reconectar sem sair da mesa: mesmo ID, conexão antiga trocada', () async {
    final camp = <String, dynamic>{'maps': [], 'notes': 'oi'};
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': camp, 'campaignName': 'T', 'campaignId': 'rj'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    final a = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo')
      ..joinAddress = '127.0.0.1:${host.port}';
    final b = await ClientSession.rejoin(a);
    addTearDown(b.close);
    expect(b.id, a.id);
    expect((b.welcome['campaign'] as Map)['notes'], 'oi');
    await a.closed.timeout(const Duration(seconds: 5)); // o mestre largou a antiga
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(host.players.value, [b.id]);
  });

  test('do servidor reserva para a conexão direta (IPv6/WebSocket) durante a partida', () async {
    final broker = MemoryBroker();
    final camp = <String, dynamic>{'maps': [], 'notes': 'oi'};
    final host = HostSession(
      openRouter: false,
      p2p: false,
      relayEndpoints: [broker.endpoint],
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': camp, 'campaignName': 'T'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final a = await ClientSession.connectInternet(
        name: 'Ana', code: 'ABCD2345', password: 'segredo', relayEndpoints: [broker.endpoint], dht: false, ipv6: false);
    expect(a.route, 'relay');
    expect(a.hostCandidates, isNotNull);
    // O mestre contou a porta; aqui o "endereço direto" é o local.
    a.hostCandidates = {'v6': ['::1'], 'ws': host.port};
    final b = await ClientSession.tryDirect(a, limit: const Duration(seconds: 15));
    expect(b, isNotNull);
    addTearDown(b!.close);
    expect(b.route, isNot('relay'));
    expect(b.id, a.id);
    await a.closed.timeout(const Duration(seconds: 5));
  }, timeout: const Timeout(Duration(minutes: 1)));
}
