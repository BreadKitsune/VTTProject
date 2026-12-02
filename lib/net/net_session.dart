import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;

import '../core/app_version.dart';
import 'dht.dart';
import 'link.dart';
import 'udp_link.dart';
import 'upnp.dart';
import 'package:path_provider/path_provider.dart';

/// Multiplayer em topologia estrela: o computador do mestre é o servidor
/// (WebSocket) e os jogadores se conectam a ele.
///
/// - Na rede local, o mestre anuncia a partida por UDP (código de 8
///   caracteres) e o jogador a encontra só com o código.
/// - Pela internet, o jogador digita `IP:porta` do mestre (com a porta
///   [NetConfig.defaultPort] encaminhada no roteador do mestre).
class NetConfig {
  static const defaultPort = 47600;
  static const discoveryPort = 47601;
  static const beaconPrefix = 'HUBAUGUSTO1';
}

String generateRoomCode() {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(8, (_) => alphabet[r.nextInt(alphabet.length)]).join();
}

class _Player {
  _Player(this.name, this.socket);
  final String name;
  final Link socket;

  /// O que este jogador já tem de cada parte da campanha (JSON por chave):
  /// só o que mudou é reenviado.
  final Map<String, String> sent = {};
}

/// Impressão digital (FNV-1a) de um texto: compara as regras do mestre com as
/// que o jogador já tem no app, sem mandar o arquivo inteiro.
String fingerprint(String text) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(text)) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return '${h.toRadixString(16)}-${text.length}';
}

/// Partes da campanha que mudaram em relação a [sent] (e atualiza [sent]).
({Map<String, dynamic> set, List<String> remove}) campaignPatch(
    Map<String, dynamic> campaign, Map<String, String> encoded, Map<String, String> sent) {
  final set = <String, dynamic>{};
  for (final e in encoded.entries) {
    if (sent[e.key] != e.value) {
      set[e.key] = campaign[e.key];
      sent[e.key] = e.value;
    }
  }
  final remove = sent.keys.where((k) => !encoded.containsKey(k)).toList();
  for (final k in remove) {
    sent.remove(k);
  }
  return (set: set, remove: remove);
}

/// Lado do mestre.
class HostSession {
  HostSession({
    required this.code,
    required this.password,
    required this.welcome,
    required this.onAction,
    this.openRouter = true,
    this.p2p = true,
  });

  /// Aceita jogadores pela internet sem abrir porta: anúncio na DHT pública
  /// pelo código da partida + túnel UDP direto. Desligado nos testes.
  final bool p2p;

  /// Conexão direta pela internet: starting, ready ou failed (sem DHT).
  final ValueNotifier<String> p2pStatus = ValueNotifier('starting');
  UdpMux? _mux;
  Timer? _dhtTimer;

  /// Porta do túnel UDP (a mesma da partida quando possível).
  int? get udpPort => _mux?.port;
  final Set<String> _punched = {};

  /// Tenta abrir a porta no roteador (UPnP). Desligado nos testes.
  final bool openRouter;

  final String code;
  final String password;

  /// Dados enviados a quem entra: `{system, campaign}`.
  final Map<String, dynamic> Function() welcome;

  /// Ação de um jogador (já autenticado).
  final void Function(String player, Map<String, dynamic> message) onAction;

  final ValueNotifier<List<String>> players = ValueNotifier(const []);
  final List<_Player> _clients = [];
  final Set<String> _sentAssets = {};
  HttpServer? _server;
  RawDatagramSocket? _udp;
  Timer? _beacon;
  int port = NetConfig.defaultPort;

  /// Porta no roteador (UPnP): trying, ok, failed (sem UPnP) ou cgnat (a
  /// operadora não dá IP público; só Hamachi/VPN resolve).
  final ValueNotifier<String> routerStatus = ValueNotifier('trying');

  /// IP público (do roteador, via UPnP) para os jogadores digitarem.
  final ValueNotifier<String?> publicIp = ValueNotifier(null);
  UpnpPortMapper? _upnp;
  bool _mapped = false;

  bool get running => _server != null;

  Future<void> start() async {
    _server = await _bind(NetConfig.defaultPort) ?? await _bind(0); // 0: porta ocupada, usa qualquer livre
    if (_server == null) throw const SocketException('bind');
    port = _server!.port;
    _server!.listen(_handleRequest, onError: (_) {});
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)..broadcastEnabled = true;
      await _loadBroadcasts();
      _beacon = Timer.periodic(const Duration(seconds: 1), (_) => _sendBeacon());
      _sendBeacon();
    } catch (_) {
      // Sem UDP: ainda dá para entrar digitando IP:porta.
    }
    if (openRouter) {
      unawaited(_openRouter());
    } else {
      routerStatus.value = 'failed';
    }
    unawaited(_startP2P());
  }

  /// Túnel direto: escuta UDP, anuncia na DHT e abre o caminho no roteador
  /// para cada jogador que aparece procurando a mesma partida.
  Future<void> _startP2P() async {
    try {
      final mux = await UdpMux.bind(port: port);
      _mux = mux
        ..hostKey = UdpMux.roomKey(code, password)
        ..onAccept = (link) => _handleLink(link);
      if (!p2p) {
        p2pStatus.value = 'failed';
        return;
      }
      final dht = DhtNode(mux);
      final room = DhtNode.roomHash(code);
      await dht.lookup(room);
      final ok = await dht.announce(room);
      if (_server == null) return;
      p2pStatus.value = ok > 0 ? 'ready' : 'failed';
      var ticks = 0;
      _dhtTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
        if (_server == null) return;
        ticks++;
        // Reanuncia a cada ~4 min (os nós esquecem anúncios antigos).
        if (ticks % 60 == 0) {
          await dht.lookup(room);
          final ok = await dht.announce(room);
          p2pStatus.value = ok > 0 ? 'ready' : 'failed';
        }
        for (final (addr, p) in await dht.refresh(room)) {
          final key = '${addr.address}:$p';
          if (!_punched.add(key)) continue;
          // Abre o caminho até o jogador por alguns segundos (ele faz o mesmo).
          for (var i = 0; i < 12; i++) {
            Future<void>.delayed(Duration(milliseconds: 250 * i), () => _mux?.punch(addr, p));
          }
          Future<void>.delayed(const Duration(seconds: 40), () => _punched.remove(key));
        }
      });
    } catch (_) {
      p2pStatus.value = 'failed';
    }
  }

  /// Pede ao roteador (UPnP) para encaminhar a porta da partida a este
  /// computador e descobre o IP público.
  Future<void> _openRouter() async {
    try {
      final upnp = await UpnpPortMapper.discover();
      if (upnp == null || _server == null) {
        routerStatus.value = 'failed';
        return;
      }
      _upnp = upnp;
      _mapped = await upnp.addPortMapping(port);
      final ip = await upnp.externalIp();
      publicIp.value = ip;
      if (ip != null && isPrivateIPv4(ip)) {
        routerStatus.value = 'cgnat';
      } else {
        routerStatus.value = _mapped ? 'ok' : 'failed';
      }
    } catch (_) {
      routerStatus.value = 'failed';
    }
  }

  /// Escuta em IPv4 e IPv6 ao mesmo tempo (IPv6 costuma chegar direto, sem
  /// o NAT do roteador). Sem IPv6 no sistema, fica só no IPv4.
  static Future<HttpServer?> _bind(int port) async {
    try {
      return await HttpServer.bind(InternetAddress.anyIPv6, port, v6Only: false);
    } catch (_) {}
    try {
      return await HttpServer.bind(InternetAddress.anyIPv4, port);
    } catch (_) {
      return null;
    }
  }

  void _sendBeacon() {
    final data = utf8.encode('${NetConfig.beaconPrefix}|$code|$port');
    for (final addr in [InternetAddress('255.255.255.255'), InternetAddress.loopbackIPv4, ..._subnetBroadcasts]) {
      try {
        _udp?.send(data, addr, NetConfig.discoveryPort);
      } catch (_) {}
    }
  }

  List<InternetAddress> _subnetBroadcasts = const [];

  Future<void> _loadBroadcasts() async {
    try {
      final out = <InternetAddress>[];
      for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in ni.addresses) {
          if (a.isLoopback) continue;
          final parts = a.address.split('.');
          out.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
        }
      }
      _subnetBroadcasts = out;
    } catch (_) {}
  }

  /// Endereços IPv4 desta máquina (para mostrar ao mestre).
  static Future<List<String>> localAddresses() async {
    final out = <String>[];
    for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in ni.addresses) {
        if (!a.isLoopback) out.add(a.address);
      }
    }
    return out;
  }

  /// IPv6 públicos desta máquina (sem link-local fe80:: e sem fc/fd::).
  static Future<List<String>> globalIPv6() async {
    final out = <String>[];
    try {
      for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv6)) {
        for (final a in ni.addresses) {
          final s = a.address.toLowerCase();
          if (a.isLoopback || a.isLinkLocal || s.startsWith('fc') || s.startsWith('fd')) continue;
          if (s.startsWith('2') || s.startsWith('3')) out.add(a.address.split('%').first);
        }
      }
    } catch (_) {}
    return out;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      req.response
        ..statusCode = HttpStatus.ok
        ..write('Hub bizarro de Tabuleiros Virtuais de Augusto!')
        ..close();
      return;
    }
    final ws = await WebSocketTransformer.upgrade(req);
    // Ping periódico: conexões mortas são detectadas e fechadas (sem sala fantasma).
    ws.pingInterval = const Duration(seconds: 5);
    _handleLink(WebSocketLink(ws, '${req.connectionInfo?.remoteAddress.address}'));
  }

  /// Um jogador conectado (WebSocket ou túnel UDP): mesmo protocolo.
  void _handleLink(Link socket) {
    _Player? me;
    socket.stream.listen((raw) {
      final Map<String, dynamic> msg;
      try {
        msg = jsonDecode(raw as String) as Map<String, dynamic>;
      } catch (_) {
        return;
      }
      if (me == null) {
        // Primeira mensagem: identificação.
        final name = '${msg['name'] ?? ''}'.trim();
        String? error;
        if (msg['type'] != 'hello') error = 'protocol';
        if (msg['code'] != code) error = 'code';
        if (msg['password'] != password) error = 'password';
        if (name.isEmpty || name.toUpperCase() == 'DM') error = 'name';
        if (_clients.any((c) => c.name.toLowerCase() == name.toLowerCase())) error = 'nameTaken';
        // Versões diferentes não entram: regras e formato da mesa podem mudar.
        if (error == null && '${msg['version'] ?? ''}' != appVersion) error = 'version';
        if (error != null) {
          socket.add(jsonEncode({'type': 'reject', 'reason': error, 'hostVersion': appVersion}));
          socket.close();
          return;
        }
        me = _Player(name, socket);
        _clients.add(me!);
        players.value = _clients.map((c) => c.name).toList();
        final w = Map<String, dynamic>.from(welcome());
        // Regras: o app do jogador (mesma versão) já traz os sistemas. Manda só
        // o id e a impressão digital; o arquivo inteiro só se ele pedir.
        final system = w.remove('system');
        if (system is Map) {
          w['systemRef'] = system['id'];
          w['systemHash'] = fingerprint(jsonEncode(system));
        }
        final camp = Map<String, dynamic>.from((w['campaign'] as Map?) ?? const {});
        for (final e in camp.entries) {
          me!.sent[e.key] = jsonEncode(e.value);
        }
        // Boas-vindas leves (sem arquivos): pela internet, mandar imagens e
        // músicas junto estourava o tempo de espera do jogador.
        socket.add(jsonEncode({'type': 'welcome', 'you': name, ...w}));
        unawaited(_sendAssets(socket, _assetsFor(Map<String, dynamic>.from((w['campaign'] as Map?) ?? const {}), all: true)));
        return;
      }
      if (msg['type'] == 'needSystem') {
        // As regras do jogador são diferentes das do mestre: manda completas.
        socket.add(jsonEncode({'type': 'system', 'system': welcome()['system']}));
        return;
      }
      onAction(me!.name, msg);
    }, onDone: () {
      if (me != null) {
        _clients.remove(me);
        players.value = _clients.map((c) => c.name).toList();
      }
    }, onError: (_) {});
  }

  /// Imagens de token que os jogadores ainda não receberam (base64).
  Map<String, String> _assetsFor(Map<String, dynamic> campaign, {bool all = false}) {
    final out = <String, String>{};
    final paths = <String?>[
      for (final m in ((campaign['maps'] as List?) ?? const []).whereType<Map>())
        for (final t in ((m['tokens'] as List?) ?? const []).whereType<Map>()) t['image'] as String?,
      for (final c in ((campaign['characters'] as List?) ?? const []).whereType<Map>()) ...[
        c['tokenImage'] as String?,
        c['portraitImage'] as String?,
      ],
      ...((campaign['assetPaths'] as List?) ?? const []).map((e) => e as String?),
    ];
    for (final path in paths) {
      if (path == null || (!all && _sentAssets.contains(path))) continue;
      final f = File(path);
      // Imagens e músicas (mp3) até 25 MB cada.
      if (!f.existsSync() || f.lengthSync() > 25 * 1024 * 1024) continue;
      out[path] = base64Encode(f.readAsBytesSync());
      _sentAssets.add(path);
    }
    return out;
  }

  /// Manda os arquivos um por mensagem, cedendo a vez entre eles.
  Future<void> _sendAssets(Link socket, Map<String, String> assets) async {
    for (final e in assets.entries) {
      if (socket.isClosed) return;
      // Túnel UDP: não empilha arquivos demais de uma vez.
      while (socket is UdpLink && socket.backlog > 4 * 1024 * 1024 && !socket.isClosed) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      try {
        socket.add(jsonEncode({'type': 'asset', 'path': e.key, 'data': e.value}));
      } catch (_) {
        return;
      }
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Envia o estado atual da campanha a todos os jogadores.
  void broadcastState(Map<String, dynamic> campaign) {
    if (_clients.isEmpty) return;
    final encoded = {for (final e in campaign.entries) e.key: jsonEncode(e.value)};
    final assets = _assetsFor(campaign);
    for (final c in List.of(_clients)) {
      try {
        final diff = campaignPatch(campaign, encoded, c.sent);
        if (diff.set.isNotEmpty || diff.remove.isNotEmpty) {
          c.socket.add(jsonEncode({'type': 'patch', 'set': diff.set, 'remove': diff.remove}));
        }
        if (assets.isNotEmpty) unawaited(_sendAssets(c.socket, assets));
      } catch (_) {}
    }
  }

  /// Remove um jogador da mesa.
  Future<void> kick(String name) async {
    for (final c in _clients.where((c) => c.name == name).toList()) {
      try {
        c.socket.add(jsonEncode({'type': 'kicked'}));
      } catch (_) {}
      await c.socket.close();
      _clients.remove(c);
    }
    players.value = _clients.map((c) => c.name).toList();
  }

  Future<void> stop() async {
    _beacon?.cancel();
    _udp?.close();
    _dhtTimer?.cancel();
    if (_mapped) {
      _mapped = false;
      unawaited(_upnp?.deletePortMapping(port));
    }
    for (final c in List.of(_clients)) {
      try {
        c.socket.add(jsonEncode({'type': 'closing'}));
      } catch (_) {}
      await c.socket.close();
    }
    _clients.clear();
    players.value = const [];
    await _server?.close(force: true);
    _server = null;
    await _mux?.close();
    _mux = null;
  }
}

/// Lado do jogador.
class ClientSession {
  ClientSession._(this._socket, this.name, this.welcome, this._assetDir);

  final Link _socket;
  UdpMux? _mux;
  final String name;

  /// Dados para tentar reconectar.
  late final String address;
  late final String code;
  late final String password;

  /// Por que a conexão terminou: kicked, closing (mestre encerrou) ou lost.
  String endReason = 'lost';
  bool _userClosed = false;

  /// Fechada pelo próprio jogador (saiu da partida), não por queda.
  bool get closedByUser => _userClosed;

  /// `{system, campaign, you}` recebido ao entrar.
  final Map<String, dynamic> welcome;
  final Directory _assetDir;
  final Map<String, String> _assetPaths = {};
  late final StreamController<Map<String, dynamic>> _states = StreamController.broadcast(onListen: () {
    final r = _replay;
    _replay = null;
    if (r != null) Timer.run(() => _states.add(r));
  });

  /// Último estado (cru, com os caminhos do mestre): reaplicado quando
  /// chegam arquivos novos, para as imagens e músicas aparecerem.
  String? _lastRaw;
  Map<String, dynamic>? _replay;
  Timer? _assetTimer;
  final Completer<void> _closed = Completer();

  /// Estados da campanha vindos do mestre (caminhos de imagem já trocados
  /// pelas cópias locais).
  Stream<Map<String, dynamic>> get states => _states.stream;
  Future<void> get closed => _closed.future;

  /// Procura a partida com [code] na rede local (anúncio UDP do mestre).
  static Future<String?> discover(String code, {Duration timeout = const Duration(seconds: 5)}) async {
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, NetConfig.discoveryPort, reuseAddress: true);
    } catch (_) {
      return null;
    }
    final found = Completer<String?>();
    final sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg == null) return;
      final parts = utf8.decode(dg.data, allowMalformed: true).split('|');
      if (parts.length == 3 && parts[0] == NetConfig.beaconPrefix && parts[1] == code && !found.isCompleted) {
        found.complete('${dg.address.address}:${parts[2]}');
      }
    });
    final result = await found.future.timeout(timeout, onTimeout: () => null);
    await sub.cancel();
    socket.close();
    return result;
  }

  /// Conecta ao mestre em [address] (`ip:porta`) e se identifica.
  static Future<ClientSession> connect({
    required String address,
    required String name,
    required String code,
    required String password,
  }) async {
    final host = normalizeAddress(address);
    final Link socket;
    try {
      final ws = await WebSocket.connect('ws://$host').timeout(const Duration(seconds: 12));
      ws.pingInterval = const Duration(seconds: 5);
      socket = WebSocketLink(ws, host);
    } on TimeoutException {
      throw ConnectFailed('timeout', host);
    } on SocketException catch (e) {
      final refused = (e.osError?.message ?? e.message).toLowerCase();
      throw ConnectFailed(
          refused.contains('refused') || refused.contains('recus') || e.osError?.errorCode == 10061 || e.osError?.errorCode == 111
              ? 'refused'
              : 'unreachable',
          host);
    } on WebSocketException {
      throw ConnectFailed('notHub', host);
    } on HttpException {
      throw ConnectFailed('notHub', host);
    }
    return _join(socket, host: host, name: name, code: code, password: password);
  }

  /// Entra pela internet sem endereço: acha o mestre na DHT pelo código e
  /// abre o túnel UDP direto (os dois roteadores abrem o caminho juntos).
  static Future<ClientSession> connectP2P({
    required String name,
    required String code,
    required String password,
    void Function(String step)? onStep,
  }) async {
    final mux = await UdpMux.bind();
    try {
      final dht = DhtNode(mux);
      final room = DhtNode.roomHash(code);
      final key = UdpMux.roomKey(code, password);
      onStep?.call('search');
      var peers = await dht.lookup(room);
      // Anuncia-se também: assim o mestre descobre este endereço e abre o caminho.
      await dht.announce(room);
      onStep?.call('punch');
      final tried = <String>{};
      final winner = Completer<UdpLink>();
      var rejected = false;
      void tryPeers(Set<(InternetAddress, int)> list) {
        for (final (addr, p) in list) {
          if (!tried.add('${addr.address}:$p')) continue;
          mux.connect(addr, p, key, timeout: const Duration(seconds: 35)).then((l) {
            if (!winner.isCompleted) winner.complete(l);
          }, onError: (Object e) {
            if (e is UdpRejected) rejected = true;
          });
        }
      }

      tryPeers(peers);
      final deadline = DateTime.now().add(const Duration(seconds: 40));
      while (!winner.isCompleted && DateTime.now().isBefore(deadline)) {
        await Future.any([winner.future, Future<void>.delayed(const Duration(seconds: 4))]);
        if (winner.isCompleted) break;
        if (rejected) throw JoinRejected('password');
        peers = await dht.refresh(room);
        tryPeers(peers);
      }
      if (!winner.isCompleted) {
        throw ConnectFailed(tried.isEmpty ? 'p2pNotFound' : 'p2pBlocked', code);
      }
      final link = await winner.future;
      mux.onOther = null; // a DHT não é mais necessária
      final session = await _join(link, host: link.remote, name: name, code: code, password: password);
      session._mux = mux;
      return session;
    } catch (_) {
      await mux.close();
      rethrow;
    }
  }

  /// Túnel UDP direto até um endereço conhecido (rede local ou testes).
  static Future<ClientSession> connectUdp({
    required InternetAddress address,
    required int port,
    required String name,
    required String code,
    required String password,
  }) async {
    final mux = await UdpMux.bind();
    try {
      final link = await mux.connect(address, port, UdpMux.roomKey(code, password), timeout: const Duration(seconds: 10));
      final session = await _join(link, host: link.remote, name: name, code: code, password: password);
      session._mux = mux;
      return session;
    } on UdpRejected {
      await mux.close();
      throw JoinRejected('password');
    } catch (_) {
      await mux.close();
      rethrow;
    }
  }

  static Future<ClientSession> _join(
    Link socket, {
    required String host,
    required String name,
    required String code,
    required String password,
  }) async {
    socket.add(jsonEncode({'type': 'hello', 'name': name, 'code': code, 'password': password, 'version': appVersion}));
    final first = Completer<Map<String, dynamic>>();
    final queue = <Map<String, dynamic>>[];
    late StreamSubscription sub;
    ClientSession? session;
    Completer<Map<String, dynamic>>? pendingSystem;
    sub = socket.stream.listen((raw) {
      final msg = jsonDecode(raw as String) as Map<String, dynamic>;
      if (!first.isCompleted) {
        first.complete(msg);
      } else if (msg['type'] == 'system' && pendingSystem != null && !pendingSystem.isCompleted) {
        pendingSystem.complete(msg);
      } else if (session != null) {
        session._handle(msg);
      } else {
        queue.add(msg);
      }
    }, onDone: () {
      if (!first.isCompleted) first.completeError(const SocketException('closed'));
      session?._finish();
    }, onError: (Object e) {
      if (!first.isCompleted) first.completeError(e);
    });
    final Map<String, dynamic> msg;
    try {
      msg = await first.future.timeout(const Duration(seconds: 30));
    } on TimeoutException {
      await sub.cancel();
      await socket.close();
      throw ConnectFailed('noWelcome', host);
    }
    if (msg['type'] == 'reject') {
      await sub.cancel();
      await socket.close();
      throw JoinRejected('${msg['reason']}', hostVersion: msg['hostVersion'] as String?);
    }
    if (msg['system'] == null && msg['systemRef'] != null) {
      msg['system'] = await _localSystem('${msg['systemRef']}', '${msg['systemHash']}');
      if (msg['system'] == null) {
        // Regras diferentes (sistema customizado do mestre): pede o arquivo.
        final got = Completer<Map<String, dynamic>>();
        queue.removeWhere((q) {
          if (q['type'] == 'system' && !got.isCompleted) got.complete(q);
          return q['type'] == 'system';
        });
        pendingSystem = got;
        socket.add(jsonEncode({'type': 'needSystem'}));
        try {
          msg['system'] = (await got.future.timeout(const Duration(seconds: 60)))['system'];
        } on TimeoutException {
          await sub.cancel();
          await socket.close();
          throw ConnectFailed('noWelcome', host);
        } finally {
          pendingSystem = null;
        }
      }
    }
    Directory tmp;
    try {
      tmp = await getTemporaryDirectory();
    } catch (_) {
      tmp = Directory.systemTemp; // testes / plataformas sem path_provider
    }
    final dir = Directory(p.join(tmp.path, 'HubAugusto', 'remote', code));
    await dir.create(recursive: true);
    session = ClientSession._(socket, name, msg, dir)
      ..address = host
      ..code = code
      ..password = password;
    session._saveAssets((msg['assets'] as Map?) ?? const {});
    session._parts.addAll({
      for (final e in (msg['campaign'] as Map<String, dynamic>).entries) e.key: jsonEncode(e.value),
    });
    session._lastRaw = jsonEncode(msg['campaign']);
    session._rewrite(msg['campaign'] as Map<String, dynamic>);
    for (final q in queue) {
      session._handle(q);
    }
    return session;
  }

  /// Regras que o app já traz, se forem iguais às do mestre.
  static Future<Map<String, dynamic>?> _localSystem(String id, String hash) async {
    try {
      final text = await rootBundle.loadString('games/$id/system.json');
      final raw = jsonDecode(text) as Map<String, dynamic>;
      try {
        final actions = jsonDecode(await rootBundle.loadString('games/$id/_actions.json')) as Map<String, dynamic>
          ..remove('id');
        raw.addAll(actions);
      } catch (_) {}
      return fingerprint(jsonEncode(raw)) == hash ? raw : null;
    } catch (_) {
      return null;
    }
  }

  /// Partes da campanha (JSON por chave), para aplicar os patches do mestre.
  final Map<String, String> _parts = {};

  void _handle(Map<String, dynamic> msg) {
    if (msg['type'] == 'patch') {
      final set = Map<String, dynamic>.from((msg['set'] as Map?) ?? const {});
      for (final e in set.entries) {
        _parts[e.key] = jsonEncode(e.value);
      }
      for (final k in ((msg['remove'] as List?) ?? const [])) {
        _parts.remove('$k');
      }
      final campaign = {for (final e in _parts.entries) e.key: jsonDecode(e.value)};
      _lastRaw = jsonEncode(campaign);
      _rewrite(campaign);
      _emit(campaign);
      return;
    }
    if (msg['type'] == 'kicked' || msg['type'] == 'closing') {
      endReason = '${msg['type']}';
      return;
    }
    if (msg['type'] == 'asset') {
      _saveAssets({msg['path']: msg['data']});
      // Vários arquivos seguidos: reaplica o estado uma vez só, no fim.
      _assetTimer?.cancel();
      _assetTimer = Timer(const Duration(milliseconds: 300), _reemit);
      return;
    }
    if (msg['type'] == 'state') {
      _saveAssets((msg['assets'] as Map?) ?? const {});
      final campaign = msg['campaign'] as Map<String, dynamic>;
      _parts
        ..clear()
        ..addAll({for (final e in campaign.entries) e.key: jsonEncode(e.value)});
      _lastRaw = jsonEncode(campaign);
      _rewrite(campaign);
      _emit(campaign);
    }
  }

  void _emit(Map<String, dynamic> campaign) {
    if (_states.isClosed) return;
    if (_states.hasListener) {
      _states.add(campaign);
    } else {
      _replay = campaign; // a tela da mesa ainda não começou a ouvir
    }
  }

  void _reemit() {
    final raw = _lastRaw;
    if (raw == null) return;
    final campaign = jsonDecode(raw) as Map<String, dynamic>;
    _rewrite(campaign);
    _emit(campaign);
  }

  void _saveAssets(Map assets) {
    assets.forEach((remote, data) {
      final local = p.join(_assetDir.path, '${remote.hashCode.abs()}${p.extension('$remote')}');
      try {
        File(local).writeAsBytesSync(base64Decode('$data'));
        _assetPaths['$remote'] = local;
      } catch (_) {}
    });
  }

  /// Troca os caminhos de imagem do mestre pelos arquivos locais.
  void _rewrite(Map<String, dynamic> campaign) {
    for (final m in ((campaign['maps'] as List?) ?? const []).whereType<Map>()) {
      for (final t in ((m['tokens'] as List?) ?? const []).whereType<Map>()) {
        final img = t['image'];
        if (img != null) t['image'] = _assetPaths[img];
      }
    }
    for (final c in ((campaign['characters'] as List?) ?? const []).whereType<Map>()) {
      for (final k in const ['tokenImage', 'portraitImage']) {
        final img = c[k];
        if (img != null) c[k] = _assetPaths[img] ?? (File('$img').existsSync() ? img : null);
      }
    }
    rewriteExtra?.call(campaign, (path) => _assetPaths[path]);
  }

  /// Gancho para trocar outros caminhos de imagem (mapa-mundi, músicas...).
  void Function(Map<String, dynamic> campaign, String? Function(String remote) local)? rewriteExtra;

  /// Caminho local de um arquivo enviado pelo mestre.
  String? localAsset(String remote) => _assetPaths[remote];

  /// Envia uma ação do jogador (fichas próprias, tokens próprios, rolagens).
  void send(Map<String, dynamic> action) {
    try {
      _socket.add(jsonEncode({'type': 'action', ...action}));
    } catch (_) {}
  }

  void _finish() {
    _assetTimer?.cancel();
    if (!_closed.isCompleted) _closed.complete();
    _states.close();
  }

  Future<void> close() async {
    _userClosed = true;
    await _socket.close();
    await _mux?.close();
    _finish();
  }
}

/// `ip:porta` pronto para a URL: completa a porta padrão e põe IPv6 entre
/// colchetes (ex.: `2804::1` → `[2804::1]:47600`).
String normalizeAddress(String address) {
  final a = address.trim();
  if (a.startsWith('[')) return a.contains(']:') ? a : '$a:${NetConfig.defaultPort}';
  final colons = ':'.allMatches(a).length;
  if (colons > 1) return '[$a]:${NetConfig.defaultPort}'; // IPv6 sem porta
  return colons == 1 ? a : '$a:${NetConfig.defaultPort}';
}

/// Não deu para falar com o mestre: timeout (sem resposta: roteador ou
/// firewall do mestre), refused (nada ouvindo nessa porta), unreachable,
/// notHub (respondeu, mas não é uma partida do Hub) ou noWelcome.
class ConnectFailed implements Exception {
  ConnectFailed(this.kind, this.address);
  final String kind;
  final String address;

  @override
  String toString() => 'ConnectFailed($kind, $address)';
}

class JoinRejected implements Exception {
  JoinRejected(this.reason, {this.hostVersion});

  /// code, password, name, nameTaken, protocol, version
  final String reason;

  /// Versão do app do mestre (para explicar o "versões diferentes").
  final String? hostVersion;
}
