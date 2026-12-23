import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Entrada direta (WebSocket como LAN/Hamachi, túnel UDP) com perfil de
/// verdade (foto) e uma mesa de tamanho real, incluindo as regras inteiras.
Map<String, dynamic> bigCampaign() {
  final r = Random(1);
  String avatar() => base64Encode(List.generate(20000, (_) => r.nextInt(256)));
  return {
    'maps': [
      for (var m = 0; m < 4; m++)
        {
          'id': 'm$m',
          'w': 120,
          'h': 120,
          'tiles': List.generate(120 * 120, (i) => r.nextInt(12)),
          'tokens': [for (var t = 0; t < 40; t++) {'id': 't$m$t', 'x': r.nextInt(120), 'y': r.nextInt(120), 'name': 'Goblin $t'}],
        }
    ],
    'characters': [
      for (var c = 0; c < 12; c++)
        {'id': 'c$c', 'name': 'Herói $c', 'owner': c < 3 ? 'Ana' : 'DM', 'notes': 'x' * 20000, 'inventory': List.generate(60, (i) => {'id': 'item$i', 'qty': 1})}
    ],
    'players': {for (var p = 0; p < 4; p++) 'p_$p': {'name': 'J$p', 'color': 0xFF00FF00, 'avatar': avatar()}},
    'rollLog': [for (var i = 0; i < 300; i++) {'label': 'd20', 'total': r.nextInt(20) + 1}],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> system;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('hubprof');
    final u = await UserProfile.load(folder: dir, prefs: await SharedPreferences.getInstance());
    final r = Random(2);
    await u.update(name: 'Ana', color: 0xFFFF0000, avatar: base64Encode(List.generate(40000, (_) => r.nextInt(256))));
    expect(UserProfile.loaded, isTrue);
    // Regras grandes e diferentes das embutidas: força o envio completo.
    system = jsonDecode(await File('games/pf2e/system.json').readAsString()) as Map<String, dynamic>;
    system['custom'] = 'mestre';
  });

  for (final big in [false, true]) {
    test('WebSocket direto, mesa ${big ? 'grande + regras inteiras' : 'normal'}', () async {
      final camp = big ? bigCampaign() : {'maps': [], 'characters': []};
      final joined = <String>[];
      final host = HostSession(
        openRouter: false,
        p2p: false,
        code: 'ABCD2345',
        password: 'segredo',
        welcome: () => {'system': big ? system : {'id': 'pf2e'}, 'campaign': camp, 'campaignName': 'T'},
        onAction: (_, _) {},
      )..onJoin = (id, prof) {
          joined.add(id);
          (camp['players'] as Map? ?? (camp['players'] = <String, dynamic>{}))[id] = prof;
        };
      await host.start();
      addTearDown(host.stop);
      final sw = Stopwatch()..start();
      final c = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
      // ignore: avoid_print
      print('ws big=$big: ${sw.elapsedMilliseconds} ms, mesa ${jsonEncode(c.welcome['campaign']).length ~/ 1024} KB');
      expect(c.id, UserProfile.instance.publicId);
      expect(joined, [c.id]);
      var dropped = false;
      unawaited(c.closed.then((_) => dropped = true));
      await Future<void>.delayed(const Duration(seconds: 12));
      expect(dropped, isFalse);
      // Segunda entrada (volta depois de sair) com o mesmo ID.
      await c.close();
      final c2 = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana2', code: 'ABCD2345', password: 'segredo');
      expect(c2.id, c.id);
      await c2.close();
    }, timeout: const Timeout(Duration(minutes: 2)));
  }

  test('mestre travado alguns segundos montando a mesa (campanha grande): a entrada não cai', () async {
    // Mestre em outro isolate (como em outro computador): só ele trava.
    final port = ReceivePort();
    final iso = await Isolate.spawn(_stallingHost, port.sendPort, onError: port.sendPort);
    addTearDown(iso.kill);
    final first = await port.first.timeout(const Duration(seconds: 20));
    // ignore: avoid_print
    print('host: $first');
    final hostPort = first as int;
    final sw = Stopwatch()..start();
    try {
      final c = await ClientSession.connect(address: '127.0.0.1:$hostPort', name: 'Ana', code: 'ABCD2345', password: 'segredo');
      // ignore: avoid_print
      print('entrou em ${sw.elapsedMilliseconds} ms');
      expect(c.welcome['campaignName'], 'T');
      await c.close();
    } catch (e) {
      // ignore: avoid_print
      print('falhou em ${sw.elapsedMilliseconds} ms: $e');
      rethrow;
    }
    return;
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('túnel UDP direto, mesa grande', () async {
    final camp = bigCampaign();
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': system, 'campaign': camp, 'campaignName': 'T'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    for (var i = 0; i < 50 && host.udpPort == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final c = await ClientSession.connectUdp(
        address: InternetAddress.loopbackIPv4, port: host.udpPort!, name: 'Ana', code: 'ABCD2345', password: 'segredo');
    expect(c.welcome['campaign'], isA<Map>());
    var dropped = false;
      unawaited(c.closed.then((_) => dropped = true));
      await Future<void>.delayed(const Duration(seconds: 12));
      expect(dropped, isFalse);
    await c.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<void> _stallingHost(SendPort out) async {
  final host = HostSession(
    openRouter: false,
    p2p: false,
    code: 'ABCD2345',
    password: 'segredo',
    welcome: () {
      final sw = Stopwatch()..start();
      while (sw.elapsedMilliseconds < 8000) {} // mestre ocupado (com 5 s de ping a entrada caía)
      return {'system': {'id': 'pf2e'}, 'campaign': {'maps': []}, 'campaignName': 'T'};
    },
    onAction: (_, _) {},
  );
  await host.start();
  out.send(host.port);
}
