import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';

/// ID público de quem entra sem perfil carregado (testes): sai do nome.
String idOf(String name) => UserProfile.publicIdOf(UserProfile.anonymousToken(name));

void main() {
  test('mestre hospeda, jogador entra, troca ações e estados', () async {
    final actions = <(String, Map<String, dynamic>)>[];
    final campaign = <String, dynamic>{
      'characters': [
        {'id': 'c1', 'name': 'Tora', 'owner': 'Ana'},
      ],
      'maps': [],
    };
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign, 'campaignName': 'Teste'},
      onAction: (p, m) => actions.add((p, m)),
    );
    await host.start();
    addTearDown(host.stop);

    // Senha errada é recusada.
    await expectLater(
      ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'x'),
      throwsA(isA<JoinRejected>().having((e) => e.reason, 'reason', 'password')),
    );
    // "DM" é reservado.
    await expectLater(
      ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'dm', code: 'ABCD2345', password: 'segredo'),
      throwsA(isA<JoinRejected>()),
    );

    final client = await ClientSession.connect(
        address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(client.close);
    expect(client.welcome['campaignName'], 'Teste');
    expect(((client.welcome['campaign'] as Map)['characters'] as List).single['name'], 'Tora');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(host.players.value, [idOf('Ana')]);

    // Jogador -> mestre.
    client.send({'log': [{'label': 'Ana · d20', 'total': 17}]});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(actions.single.$1, idOf('Ana'));
    expect((actions.single.$2['log'] as List).single['total'], 17);

    // Mestre -> jogador.
    final next = client.states.first;
    host.broadcastState({...campaign, 'tableMode': 'combat'});
    final state = await next.timeout(const Duration(seconds: 2));
    expect(state['tableMode'], 'combat');
  });

  test('descoberta na rede local pelo código', () async {
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ZZZZ9999',
      password: '1234',
      welcome: () => {'system': {}, 'campaign': {}},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    final address = await ClientSession.discover('ZZZZ9999', timeout: const Duration(seconds: 4));
    expect(address, endsWith(':${host.port}'));
  });

  test('mestre remove jogador e encerra a sala', () async {
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'KICK2345',
      password: '1234',
      welcome: () => {'system': {}, 'campaign': {}},
      onAction: (_, _) {},
    );
    await host.start();
    final a = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'KICK2345', password: '1234');
    final b = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Beto', code: 'KICK2345', password: '1234');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await host.kick(idOf('Ana'));
    await a.closed.timeout(const Duration(seconds: 3));
    expect(a.endReason, 'kicked');
    expect(a.closedByUser, isFalse);
    expect(host.players.value, [idOf('Beto')]);
    await host.stop();
    await b.closed.timeout(const Duration(seconds: 3));
    expect(b.endReason, 'closing');
  });
}
