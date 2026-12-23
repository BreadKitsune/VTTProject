import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:hub_augusto_vtt/net/net_log.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/core/l10n.dart';
import 'package:hub_augusto_vtt/ui/join_game_screen.dart';
import 'package:hub_augusto_vtt/ui/widgets/net_log_panel.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('entrada direta registra cada passo, até a mesa chegar', () async {
    NetLog.clear();
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': {'maps': []}, 'campaignName': 'T'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    final c = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(c.close);
    final keys = NetLog.entries.value.map((e) => e.key).toList();
    expect(keys, containsAllInOrder(['wsConnect', 'wsOpen', 'hello', 'firstReply', 'welcome']));
    expect(UserProfile.loaded, isFalse);
  });

  test('senha errada aparece no registro', () async {
    NetLog.clear();
    final host = HostSession(
        openRouter: false, p2p: false, code: 'ABCD2345', password: 'segredo', welcome: () => {}, onAction: (_, _) {});
    await host.start();
    addTearDown(host.stop);
    await expectLater(ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'x'),
        throwsA(isA<JoinRejected>()));
    final rej = NetLog.entries.value.firstWhere((e) => e.key == 'rejected');
    expect(rej.args['reason'], 'password');
  });

  testWidgets('painel mostra os passos traduzidos', (tester) async {
    NetLog.clear();
    NetLog.add('wsConnect', {'address': '1.2.3.4:47600'});
    NetLog.add('wsFail', {'reason': 'timeout'});
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await tester.runAsync(AppSettings.load);
    await tester.pumpWidget(AppSettingsScope(
        settings: settings!, child: const MaterialApp(home: Scaffold(body: NetLogPanel()))));
    await tester.pump();
    expect(find.textContaining('Conectando direto em 1.2.3.4:47600'), findsOneWidget);
    expect(find.textContaining('Conexão direta falhou: timeout'), findsOneWidget);
    // Chegam passos novos: aparecem sem reabrir.
    NetLog.add('wsOpen');
    await tester.pump();
    expect(find.textContaining('Conexão direta aberta'), findsOneWidget);
    // Todas as chaves usadas têm texto.
    for (final k in ['start', 'reconnect', 'lanSearch', 'lanNone', 'lanFound', 'internet', 'dhtSearch', 'dhtPeers', 'dhtTunnel',
      'dhtFail', 'brokerOk', 'brokerFail', 'relayAck', 'relayOpen', 'ipv6Ok', 'ipv6Fail', 'route', 'routeNone', 'udpConnect',
      'hello', 'firstReply', 'noWelcome', 'droppedBeforeWelcome', 'rejected', 'systemNeed', 'droppedSystem', 'welcome',
      'connected', 'opening', 'retry', 'error']) {
      expect(AppStrings(AppLanguage.pt).t('netlog.$k'), isNot('netlog.$k'), reason: k);
      expect(AppStrings(AppLanguage.en).t('netlog.$k'), isNot('netlog.$k'), reason: k);
    }
  });

  testWidgets('tela de erro com o registro cabe no celular deitado', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    NetLog.clear();
    for (var i = 0; i < 30; i++) {
      NetLog.add('brokerOk', {'broker': 'broker.emqx.io:8883'});
    }
    NetLog.add('error', {'msg': 'A conexão caiu'});
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await tester.runAsync(AppSettings.load);
    await tester.pumpWidget(AppSettingsScope(
        settings: settings!,
        child: const MaterialApp(
            home: ConnectionErrorScreen(reason: 'lost', detail: 'x', name: 'Ana', code: 'ABCD', password: 'p', address: ''))));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('net-log')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
