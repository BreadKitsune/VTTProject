import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/net/client_cache.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('hub_cache_test');
    ClientCache.rootOverride = root;
  });
  tearDown(() {
    ClientCache.rootOverride = null;
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('últimos 5 nomes, sem repetir, o mais recente primeiro', () async {
    for (final n in ['Ana', 'Bia', 'Caio', 'Duda', 'Edu', 'Fê', 'ana']) {
      await ClientCache.rememberName(n);
    }
    expect(await ClientCache.recentNames(), ['ana', 'Fê', 'Edu', 'Duda', 'Caio']);
  });

  test('segunda conexão usa o cache: não baixa de novo arquivos nem partes iguais', () async {
    final img = File(p.join(root.path, 'token.png'))..writeAsBytesSync(List.generate(5000, (i) => i % 256));
    final items = [for (var i = 0; i < 50; i++) {'id': 'i$i', 'name': 'Item $i'}];
    final campaign = <String, dynamic>{
      'characters': [
        {'id': 'c1', 'name': 'Tora', 'owner': 'Ana', 'tokenImage': img.path},
      ],
      'items': items,
      'maps': [],
    };
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign, 'campaignName': 'Teste', 'campaignId': 'camp1'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);

    Future<ClientSession> join() =>
        ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');

    // 1ª vez: recebe tudo e o arquivo.
    final a = await join();
    expect(a.welcome['cachedParts'], isNull);
    for (var i = 0; i < 30 && a.localAsset(img.path) == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final local = a.localAsset(img.path);
    expect(local, isNotNull);
    expect(File(local!).readAsBytesSync(), img.readAsBytesSync());
    expect(a.remoteOf(local), img.path);
    await Future<void>.delayed(const Duration(milliseconds: 2300)); // grava as partes
    await a.close();
    await Future<void>.delayed(const Duration(milliseconds: 300));

    // 2ª vez: as partes iguais vêm do cache e o arquivo já está aqui.
    final b = await join();
    addTearDown(b.close);
    expect((b.welcome['cachedParts'] as List), containsAll(['characters', 'items', 'maps']));
    expect(((b.welcome['campaign'] as Map)['items'] as List).length, 50);
    for (var i = 0; i < 20 && b.localAsset(img.path) == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(b.localAsset(img.path), local);

    // Ping e lista da sala chegam ao jogador.
    for (var i = 0; i < 40 && b.roster.value.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(b.roster.value.single['name'], 'Ana');

    // Sala fechada: ninguém novo entra.
    host.locked = true;
    await expectLater(
      ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Bia', code: 'ABCD2345', password: 'segredo'),
      throwsA(isA<JoinRejected>().having((e) => e.reason, 'reason', 'locked')),
    );
  });
  test('imagem que o jogador importa vai ao mestre e volta para o jogador', () async {
    final campaign = <String, dynamic>{
      'characters': [
        {'id': 'c1', 'name': 'Tora', 'owner': 'Ana'},
      ],
      'maps': [],
    };
    late HostSession host;
    host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign, 'campaignName': 'Teste', 'campaignId': 'camp2'},
      onAction: (player, msg) {
        // Igual à mesa do mestre: grava o envio e põe o caminho dele na ficha.
        final up = (msg['uploads'] as Map?) ?? const {};
        for (final e in up.entries) {
          final dest = File(p.join(root.path, 'dm_${e.key.hashCode}.png'))..writeAsBytesSync(base64Decode('${e.value}'));
          ((campaign['characters'] as List).first as Map)['tokenImage'] = dest.path;
        }
        host.broadcastState(campaign);
      },
    );
    await host.start();
    addTearDown(host.stop);
    final a = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(a.close);
    final bytes = List.generate(9000, (i) => (i * 7) % 256);
    a.send({
      'uploads': {'C:/meu/retrato.png': base64Encode(bytes)},
    });
    String? dmPath;
    for (var i = 0; i < 40 && dmPath == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      dmPath = ((campaign['characters'] as List).first as Map)['tokenImage'] as String?;
    }
    expect(dmPath, isNotNull);
    expect(File(dmPath!).readAsBytesSync(), bytes);
    String? local;
    for (var i = 0; i < 40 && local == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      local = a.localAsset(dmPath);
    }
    expect(local, isNotNull);
    expect(File(local!).readAsBytesSync(), bytes);
    expect(a.remoteOf(local), dmPath); // ao mandar a ficha de novo, vai o caminho do mestre
  });
  test('PDF grande vai em partes e chega igual (documentos da campanha)', () async {
    // 6,5 MB: acima de 4 MB vai em partes de 1 MB.
    final bytes = List<int>.generate(6500 * 1024, (i) => (i * 31 + (i >> 10)) % 256);
    final pdf = File(p.join(root.path, 'livro.pdf'))..writeAsBytesSync(bytes);
    final campaign = <String, dynamic>{
      'maps': [],
      'documents': [
        {'id': 'd1', 'title': 'Livro', 'path': pdf.path},
      ],
      'assetPaths': [pdf.path],
    };
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign, 'campaignName': 'Teste', 'campaignId': 'camp2'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    final a = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(a.close);
    for (var i = 0; i < 100 && a.localAsset(pdf.path) == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final local = a.localAsset(pdf.path);
    expect(local, isNotNull);
    expect(fileSha256(File(local!)), fileSha256(pdf));
    expect(File(local).lengthSync(), bytes.length);
    expect(File('$local.part').existsSync(), isFalse);
  });


  test('arquivos chegam em ordem: o mapa aberto primeiro, um de cada vez', () async {
    File mk(String n, int size) => File(p.join(root.path, n))..writeAsBytesSync(List.generate(size, (i) => (i * 7 + n.length) % 256));
    final other = mk('outro_mapa.png', 3000);
    final open = mk('mapa_aberto.png', 3000);
    final music = mk('musica.mp3', 9000);
    final tokens = [for (var i = 0; i < 6; i++) mk('token$i.png', 2000 + i)];
    final campaign = <String, dynamic>{
      'activeMap': 'm2',
      'maps': [
        {'id': 'm1', 'bg': {'path': other.path}, 'tokens': []},
        {'id': 'm2', 'bg': {'path': open.path}, 'tokens': [for (final t in tokens) {'id': t.path, 'image': t.path}]},
      ],
      'assetPaths': [music.path],
    };
    final order = HostSession.assetPathsOf(campaign);
    expect(order.first, open.path);
    expect(order.indexOf(other.path), greaterThan(order.indexOf(tokens.last.path)));
    expect(order.last, music.path);
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign, 'campaignName': 'T', 'campaignId': 'ordem'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    final c = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(c.close);
    final arrived = <String>[];
    for (var i = 0; i < 100 && arrived.length < order.length; i++) {
      for (final path in order) {
        if (!arrived.contains(path) && c.localAsset(path) != null) arrived.add(path);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(arrived.toSet(), order.toSet());
    expect(arrived.first, open.path);
  });
}
