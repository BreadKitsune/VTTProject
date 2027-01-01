import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';

/// Envio primário com confirmação do mestre e verificação secundária a
/// cada 2,5 s (José, 30/12).
void main() {
  test('comando sai na hora, o mestre confirma e a verificação corrige a mesa', () async {
    final actions = <Map<String, dynamic>>[];
    var campaign = <String, dynamic>{'tableMode': 'exploration', 'maps': []};
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ACKS2345',
      password: '1234',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign},
      onAction: (_, m) => actions.add(m),
    );
    await host.start();
    addTearDown(host.stop);
    final client = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ACKS2345', password: '1234');
    addTearDown(client.close);
    expect(client.welcome['acks'], true);

    // Primário: chega logo e o mestre confirma (nada fica pendente).
    client.send({'log': [{'total': 17}]});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(actions, hasLength(1));
    expect(actions.single['seq'], 0);
    expect(client.unconfirmed, 0);

    // Mestre -> jogador continua chegando com a verificação ligada (a
    // conferência das partes não pede nada quando tudo bate).
    campaign = {...campaign, 'tableMode': 'combat'};
    host.broadcastState(campaign);
    final got = client.states.firstWhere((s) => s['tableMode'] == 'combat');
    expect((await got.timeout(const Duration(seconds: 6)))['tableMode'], 'combat');
  });
}
