import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:path/path.dart' as p;

import '../core/app_version.dart';
import '../core/identity.dart';
import '../core/integrity.dart';
import '../games/game_repository.dart';
import 'client_cache.dart';
import 'dht.dart';
import 'link.dart';
import 'json_patch.dart';
import 'net_log.dart';
import 'relay.dart';
import 'stun.dart';
import 'udp_link.dart';
import 'upnp.dart';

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
  _Player(this.id, this.name, this.socket);

  /// ID público (dono das fichas e anotações) e nome para mostrar.
  final String id;
  final String name;
  final Link socket;

  /// O que este jogador já tem de cada parte da campanha (JSON por chave):
  /// só o que mudou é reenviado.
  final Map<String, String> sent = {};

  /// O mesmo, decodificado: base para mandar só o item que mudou.
  final Map<String, dynamic> sentVal = {};

  /// Impressão de cada parte de [sent] (guardada até a parte mudar).
  final Map<String, (String, String)> _sentFp = {};
  String sentFingerprint(String key) {
    final enc = sent[key]!;
    final c = _sentFp[key];
    if (c != null && identical(c.$1, enc)) return c.$2;
    final fp = fingerprint(enc);
    _sentFp[key] = (enc, fp);
    return fp;
  }

  /// Comandos numerados já recebidos (o reenvio não aplica duas vezes) e o
  /// maior número visto: um comando atrasado não desfaz um mais novo.
  final Set<int> seenSeq = {};
  int maxSeq = -1;

  /// Arquivos pedidos e ainda não enviados, em ordem (um de cada vez).
  final List<String> assetQueue = [];
  bool assetLoop = false;
  int assetsInFlight = 0;
  Completer<void>? assetAck;

  /// Arquivos já oferecidos a este jogador ("caminho|sha256").
  final Set<String> offered = {};

  /// Ping (ida e volta, ms) medido pelo mestre.
  int? ping;
}

/// Impressão digital (FNV-1a) de um texto: compara as regras do mestre com as
/// que o jogador já tem no app, sem mandar o arquivo inteiro.
/// SHA-256 de um arquivo lido em pedaços (PDFs grandes não vão inteiros
/// para a memória).
String fileSha256(File f) {
  final out = _DigestSink();
  final input = sha256.startChunkedConversion(out);
  final raf = f.openSync();
  try {
    while (true) {
      final chunk = raf.readSync(1024 * 1024);
      if (chunk.isEmpty) break;
      input.add(chunk);
    }
  } finally {
    raf.closeSync();
  }
  input.close();
  return out.value.toString();
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

String fingerprint(String text) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(text)) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return '${h.toRadixString(16)}-${text.length}';
}

/// Verificação secundária (José, 30/12: 1 s): a cada segundo o mestre manda
/// a impressão de cada parte da mesa (o jogador pede de novo o que não
/// bate) e o jogador reenvia os comandos que o mestre ainda não confirmou.
const netSyncInterval = Duration(seconds: 1);

/// Envio primário (José, 30/12): fez um comando, o pacote sai na hora. Só
/// junta o que acontece no mesmo instante (um arrasto, vários avisos).
const netSendDelay = Duration(milliseconds: 60);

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
    this.relayEndpoints,
  });

  /// Servidores do caminho reserva (null: os públicos, se [p2p]).
  final List<RelayEndpoint>? relayEndpoints;

  /// Caminho reserva por servidor público: off, starting, ready ou failed.
  final ValueNotifier<String> relayStatus = ValueNotifier('off');
  RelayHost? _relay;

  /// Túnel direto por IPv6 (passa pelo CGNAT do IPv4).
  UdpMux? _mux6;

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

  /// Endereço público IPv4 do túnel UDP ([_mux]), descoberto pelo STUN.
  (String, int)? _public4;

  /// Tenta abrir a porta no roteador (UPnP). Desligado nos testes.
  final bool openRouter;

  final String code;
  final String password;

  /// Dados enviados a quem entra: `{system, campaign}`.
  final Map<String, dynamic> Function() welcome;

  /// O que cada jogador pode receber da campanha (tira o que é só do
  /// mestre). Sem filtro, todos recebem a campanha inteira.
  Map<String, dynamic> Function(Map<String, dynamic> campaign, String player)? viewFor;

  Map<String, dynamic> _viewOf(Map<String, dynamic> campaign, String player) =>
      viewFor == null ? campaign : viewFor!(campaign, player);

  /// Ação de um jogador (já autenticado), pelo ID público dele.
  final void Function(String player, Map<String, dynamic> message) onAction;

  /// Quem entrou (ID público + perfil `{name, color, avatar?}`), antes das
  /// boas-vindas: o mestre registra e migra os dados do nome antigo.
  void Function(String id, Map<String, dynamic> profile)? onJoin;

  /// IDs públicos de quem está na sala.
  final ValueNotifier<List<String>> players = ValueNotifier(const []);

  /// Nome de quem está na sala (null: não está).
  String? nameOf(String id) => _clients.where((c) => c.id == id).firstOrNull?.name;
  final List<_Player> _clients = [];

  /// Ping de cada jogador (ms), atualizado a cada 3 s.
  final ValueNotifier<Map<String, int>> pings = ValueNotifier(const {});
  Timer? _pingTimer;
  Timer? _checkTimer;

  /// Sala fechada: quem já está continua, ninguém novo entra.
  bool locked = false;

  /// SHA-256 dos arquivos da campanha (refeito só se o arquivo mudar).
  final Map<String, ({int size, int modified, String hash})> _hashes = {};
  final Map<String, String> _byHash = {};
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
    _pingTimer = Timer.periodic(const Duration(seconds: 3), (_) => _pingAll());
    _checkTimer = Timer.periodic(netSyncInterval, (_) => _sendChecks());
    if (openRouter) {
      unawaited(_openRouter());
    } else {
      routerStatus.value = 'failed';
    }
    unawaited(_startP2P());
    if (p2p || relayEndpoints != null) unawaited(_startRelay());
  }

  /// Caminho reserva (servidores MQTT públicos) + túnel IPv6 direto: o
  /// jogador entra mesmo com CGNAT, firewall ou roteador fechado.
  Future<void> _startRelay() async {
    relayStatus.value = 'starting';
    try {
      _mux6 = await UdpMux.bind(port: port, v6: true)
        ..hostKey = UdpMux.roomKey(code, password)
        ..onAccept = _handleLink;
    } catch (_) {}
    if (_server == null) return;
    final relay = RelayHost(code: code, password: password, endpoints: relayEndpoints, onAccept: _handleLink)
      ..candidates = (() async => {
            'v6': await globalIPv6(),
            'ws': port,
            if (_mux6 != null) 'u6': _mux6!.port,
            if (_public4 != null) 'u4': ['${_public4!.$1}:${_public4!.$2}'],
          })
      ..onPlayerCandidates = (pc) {
        // Abre o caminho do IPv6 até o jogador (ele faz o mesmo).
        final p = (pc['u6'] as num?)?.toInt();
        if (p != null && _mux6 != null) {
          for (final a in ((pc['v6'] as List?) ?? const []).take(4)) {
            final addr = InternetAddress.tryParse('$a');
            if (addr == null) continue;
            for (var i = 0; i < 16; i++) {
              Future<void>.delayed(Duration(milliseconds: 300 * i), () => _mux6?.punch(addr, p));
            }
          }
        }
        // E o do IPv4 público que o STUN do jogador achou.
        for (final (addr, p4) in parseUdpCandidates(pc['u4'])) {
          NetLog.add('stunPunch', {'address': '${addr.address}:$p4'});
          for (var i = 0; i < 20; i++) {
            Future<void>.delayed(Duration(milliseconds: 300 * i), () => _mux?.punch(addr, p4));
          }
        }
      };
    relay.status.addListener(() => relayStatus.value = relay.status.value);
    _relay = relay..start();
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
      // Endereço público pelo STUN: vai ao jogador pelo servidor reserva.
      unawaited(stunMapped(mux).then((m) {
        _public4 = m;
        NetLog.add(m == null ? 'stunFail' : 'stunOk', {'address': m == null ? null : '${m.$1}:${m.$2}'});
      }));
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
    ws.pingInterval = wsPing;
    _handleLink(WebSocketLink(ws, '${req.connectionInfo?.remoteAddress.address}'));
  }

  /// Um jogador conectado (WebSocket ou túnel UDP): mesmo protocolo.
  void _handleLink(Link socket) {
    _Player? me;
    socket.stream.listen((raw) {
      Map<String, dynamic> msg;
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
        if (name.isEmpty || name.length > 40 || name.toUpperCase() == 'DM') error = 'name';
        if (error == null && locked) error = 'locked';
        // Versões diferentes não entram: regras e formato da mesa podem mudar.
        if (error == null && '${msg['version'] ?? ''}' != appVersion) error = 'version';
        if (error != null) {
          socket.add(jsonEncode({'type': 'reject', 'reason': error, 'hostVersion': appVersion}));
          socket.close();
          return;
        }
        // ID público pelo resumo do ID secreto do aparelho. Sem resumo válido
        // (falha do perfil), o ID sai do nome, como antes.
        final token = msg['token'];
        final id = UserProfile.validToken(token) ? UserProfile.publicIdOf(token as String) : UserProfile.legacyIdOf(name);
        // Mesmo ID (com o código e a senha certos): é o jogador voltando
        // depois de uma queda que o mestre ainda não percebeu. A conexão
        // antiga sai e a nova entra.
        for (final old in _clients.where((c) => c.id == id).toList()) {
          _clients.remove(old);
          unawaited(old.socket.close());
        }
        try {
          onJoin?.call(id, {
            'name': name,
            if (msg['color'] is num) 'color': msg['color'],
            if (msg['avatar'] is String) 'avatar': msg['avatar'],
          });
        } catch (_) {} // registrar o perfil não pode impedir a entrada
        me = _Player(id, name, socket);
        _clients.add(me!);
        players.value = _clients.map((c) => c.id).toList();
        final w = Map<String, dynamic>.from(welcome());
        // Regras: o app do jogador (mesma versão) já traz os sistemas. Manda só
        // o id e a impressão digital; o arquivo inteiro só se ele pedir.
        final system = w.remove('system');
        if (system is Map) {
          w['systemRef'] = system['id'];
          w['systemHash'] = fingerprint(jsonEncode(system));
        }
        final camp = _viewOf(Map<String, dynamic>.from((w['campaign'] as Map?) ?? const {}), id);
        // Cache do jogador: as partes da campanha que ele já tem iguais
        // (itens, mapas, fichas...) não vão de novo, só a lista delas.
        final known = ((msg['cache'] as Map?)?['${w['campaignId'] ?? ''}'] as Map?) ?? const {};
        final slim = <String, dynamic>{};
        final cached = <String>[];
        for (final e in camp.entries) {
          final enc = jsonEncode(e.value);
          me!.sent[e.key] = enc;
          me!.sentVal[e.key] = jsonDecode(enc);
          if (known[e.key] == fingerprint(enc)) {
            cached.add(e.key);
          } else {
            slim[e.key] = e.value;
          }
        }
        w['campaign'] = slim;
        if (cached.isNotEmpty) w['cachedParts'] = cached;
        // Boas-vindas leves (sem arquivos): pela internet, mandar imagens e
        // músicas junto estourava o tempo de espera do jogador. Os arquivos
        // vão numa oferta (caminho + SHA-256): o jogador só pede o que não tem.
        // acks: este mestre confirma cada comando (o jogador só numera e
        // reenvia quando o mestre sabe confirmar).
        socket.add(jsonEncode({'type': 'welcome', 'you': id, 'youName': name, 'acks': true, ...w}));
        _offerAssets(me!, camp);
        return;
      }
      if (msg['type'] == 'pong') {
        final t = (msg['t'] as num?)?.toInt();
        if (t != null) {
          me!.ping = DateTime.now().millisecondsSinceEpoch - t;
          pings.value = {for (final c in _clients) if (c.ping != null) c.id: c.ping!};
        }
        return;
      }
      if (msg['type'] == 'needAssets') {
        _queueAssets(me!, ((msg['hashes'] as List?) ?? const []).map((h) => '$h'));
        return;
      }
      if (msg['type'] == 'assetAck') {
        final p = me!;
        p.assetsInFlight = max(0, p.assetsInFlight - 1);
        final w = p.assetAck;
        if (w != null && !w.isCompleted) w.complete();
        return;
      }
      if (msg['type'] == 'needParts') {
        // Cache do jogador incompleto: manda as partes que faltaram.
        final camp = _viewOf(Map<String, dynamic>.from((welcome()['campaign'] as Map?) ?? const {}), me!.id);
        final keys = ((msg['keys'] as List?) ?? const []).map((k) => '$k').where(camp.containsKey);
        socket.add(jsonEncode({'type': 'patch', 'set': {for (final k in keys) k: camp[k]}, 'remove': const []}));
        return;
      }
      if (msg['type'] == 'needSystem') {
        // As regras do jogador são diferentes das do mestre: manda completas.
        socket.add(jsonEncode({'type': 'system', 'system': welcome()['system']}));
        return;
      }
      final seq = (msg['seq'] as num?)?.toInt();
      if (seq != null) {
        final p = me!;
        // Repetido (reenvio de algo que já chegou): só confirma de novo.
        if (!p.seenSeq.add(seq)) {
          _ack(socket, seq);
          return;
        }
        if (p.seenSeq.length > 400) p.seenSeq.removeWhere((s) => s < seq - 300);
        if (seq < p.maxSeq) {
          // Chegou depois de um mais novo: fichas, tokens e anotações dele já
          // estão velhos; o resto (rolagens, combate, portas...) vale.
          msg = Map.of(msg)
            ..remove('characters')
            ..remove('tokens')
            ..remove('notebook');
        } else {
          p.maxSeq = seq;
        }
        onAction(p.id, msg);
        _ack(socket, seq);
        return;
      }
      onAction(me!.id, msg);
    }, onDone: () {
      if (me != null) {
        _clients.remove(me);
        players.value = _clients.map((c) => c.id).toList();
        pings.value = {for (final c in _clients) if (c.ping != null) c.id: c.ping!};
      }
    }, onError: (_) {});
  }

  /// Arquivos da campanha que vão para os jogadores (imagens e músicas).
  /// Em ordem de necessidade: o mapa aberto (fundo e tokens), as fichas, os
  /// outros mapas e por fim o resto (músicas, PDFs, mapa-mundi).
  static List<String> assetPathsOf(Map<String, dynamic> campaign) {
    final maps = ((campaign['maps'] as List?) ?? const []).whereType<Map>().toList();
    final active = campaign['activeMap'];
    maps.sort((a, b) => (a['id'] == active ? 0 : 1).compareTo(b['id'] == active ? 0 : 1));
    Iterable<String?> mapFiles(Map m) => [
          (m['bg'] as Map?)?['path'] as String?,
          for (final t in ((m['tokens'] as List?) ?? const []).whereType<Map>()) t['image'] as String?,
        ];
    final paths = <String?>[
      if (maps.isNotEmpty) ...mapFiles(maps.first),
      for (final c in ((campaign['characters'] as List?) ?? const []).whereType<Map>()) ...[
        c['tokenImage'] as String?,
        c['portraitImage'] as String?,
        ...((c['formImages'] as Map?) ?? const {}).values.map((v) => v as String?),
      ],
      for (final m in maps.skip(1)) ...mapFiles(m),
      ...((campaign['assetPaths'] as List?) ?? const []).map((e) => e as String?),
    ];
    return {for (final p in paths) if (p != null && p.isNotEmpty) p}.toList();
  }

  /// Maior arquivo enviado aos jogadores (livros em PDF cabem).
  static const maxAssetBytes = 400 * 1024 * 1024;

  /// Acima disto o arquivo vai em partes (sem carregar tudo na memória).
  static const assetChunk = 1024 * 1024;

  /// SHA-256 de um arquivo (imagens, músicas, PDFs até 400 MB), com cache.
  String? _hashOf(String path) {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final st = f.statSync();
      if (st.size > maxAssetBytes) return null;
      final modified = st.modified.millisecondsSinceEpoch;
      final c = _hashes[path];
      if (c != null && c.size == st.size && c.modified == modified) return c.hash;
      final hash = fileSha256(f);
      _hashes[path] = (size: st.size, modified: modified, hash: hash);
      _byHash[hash] = path;
      return hash;
    } catch (_) {
      return null;
    }
  }

  /// Oferece ao jogador os arquivos que ele ainda não viu (caminho + hash).
  void _offerAssets(_Player c, Map<String, dynamic> campaign) {
    final offer = <String, String>{};
    for (final path in assetPathsOf(campaign)) {
      final hash = _hashOf(path);
      if (hash == null || !c.offered.add('$path|$hash')) continue;
      offer[path] = hash;
    }
    if (offer.isEmpty) return;
    try {
      c.socket.add(jsonEncode({'type': 'assetOffer', 'assets': offer}));
    } catch (_) {}
  }

  /// Arquivos em fila, na ordem pedida, no máximo [_assetWindow] sem
  /// confirmação do jogador: a mesa não trava baixando tudo de uma vez.
  static const _assetWindow = 2;

  void _queueAssets(_Player p, Iterable<String> hashes) {
    for (final h in hashes) {
      if (!p.assetQueue.contains(h)) p.assetQueue.add(h);
    }
    if (p.assetLoop) return;
    p.assetLoop = true;
    unawaited(() async {
      try {
        while (p.assetQueue.isNotEmpty && !p.socket.isClosed) {
          while (p.assetsInFlight >= _assetWindow && !p.socket.isClosed) {
            p.assetAck = Completer<void>();
            // Jogador de versão sem confirmação ou confirmação perdida: segue.
            await p.assetAck!.future.timeout(const Duration(seconds: 20), onTimeout: () => p.assetsInFlight = 0);
          }
          final hash = p.assetQueue.removeAt(0);
          p.assetsInFlight++;
          await _sendAsset(p.socket, hash);
        }
      } finally {
        p.assetLoop = false;
      }
    }());
  }

  /// Manda um arquivo (inteiro ou em partes de 1 MB), cedendo a vez.
  Future<void> _sendAsset(Link socket, String hash) async {
    {
      final path = _byHash[hash];
      if (path == null) return;
      // Túnel UDP/servidor reserva: não empilha arquivos demais de uma vez.
      while (socket.backlog > 4 * 1024 * 1024 && !socket.isClosed) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      try {
        final f = File(path);
        final size = await f.length();
        if (size <= 4 * assetChunk) {
          final data = base64Encode(await f.readAsBytes());
          socket.add(jsonEncode({'type': 'asset', 'path': path, 'hash': hash, 'data': data}));
        } else {
          // Arquivo grande (PDF): partes de 1 MB, em ordem, cedendo a vez.
          final n = (size + assetChunk - 1) ~/ assetChunk;
          final raf = await f.open();
          try {
            for (var i = 0; i < n; i++) {
              if (socket.isClosed) return;
              while (socket.backlog > 4 * 1024 * 1024 && !socket.isClosed) {
                await Future<void>.delayed(const Duration(milliseconds: 100));
              }
              final bytes = await raf.read(assetChunk);
              socket.add(jsonEncode({'type': 'assetPart', 'path': path, 'hash': hash, 'i': i, 'n': n, 'data': base64Encode(bytes)}));
              await Future<void>.delayed(Duration.zero);
            }
          } finally {
            await raf.close();
          }
        }
      } catch (_) {
        if (socket.isClosed) return;
      }
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Envia o estado atual da campanha a todos os jogadores.
  void broadcastState(Map<String, dynamic> campaign) {
    if (_clients.isEmpty) return;
    final encoded = {for (final e in campaign.entries) e.key: jsonEncode(e.value)};
    for (final c in List.of(_clients)) {
      try {
        // Visão do jogador: só as partes trocadas pelo filtro são codificadas de novo.
        final view = _viewOf(campaign, c.id);
        final enc = identical(view, campaign)
            ? encoded
            : {for (final e in view.entries) e.key: identical(e.value, campaign[e.key]) ? encoded[e.key]! : jsonEncode(e.value)};
        final diff = campaignPatch(view, enc, c.sent);
        // Parte que o jogador já tem: só as diferenças (o token que andou),
        // a não ser que fiquem quase do tamanho da parte inteira.
        final set = <String, dynamic>{};
        final ops = <Map<String, dynamic>>[];
        for (final e in diff.set.entries) {
          final before = c.sentVal[e.key];
          final full = enc[e.key]!;
          c.sentVal[e.key] = jsonDecode(full);
          if (before != null) {
            final d = jsonDiff(before, e.value, path: [e.key]);
            if (d.isNotEmpty && jsonEncode(d).length < full.length * 0.7) {
              ops.addAll(d);
              continue;
            }
          }
          set[e.key] = e.value;
        }
        for (final k in diff.remove) {
          c.sentVal.remove(k);
        }
        if (set.isNotEmpty || ops.isNotEmpty || diff.remove.isNotEmpty) {
          c.socket.add(jsonEncode({'type': 'patch', 'set': set, 'remove': diff.remove, if (ops.isNotEmpty) 'ops': ops}));
        }
        _offerAssets(c, campaign);
      } catch (_) {}
    }
  }

  /// O mestre recebeu e aplicou o comando [seq] do jogador.
  static void _ack(Link socket, int seq) {
    try {
      socket.add(jsonEncode({'type': 'ack', 'seq': seq}));
    } catch (_) {}
  }

  /// Verificação secundária: a impressão de cada parte que cada jogador
  /// deveria ter. O que não bater, o jogador pede de novo (needParts).
  void _sendChecks() {
    for (final c in List.of(_clients)) {
      if (c.sent.isEmpty) continue;
      try {
        c.socket.add(jsonEncode({'type': 'check', 'sums': {for (final k in c.sent.keys) k: c.sentFingerprint(k)}}));
      } catch (_) {}
    }
  }

  /// Mede o ping de todos e conta a todos quem está na sala (com o ping).
  void _pingAll() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final roster = jsonEncode({
      'type': 'roster',
      'players': [for (final c in _clients) {'id': c.id, 'name': c.name, 'ping': c.ping}],
    });
    for (final c in List.of(_clients)) {
      try {
        c.socket.add(jsonEncode({'type': 'ping', 't': now}));
        c.socket.add(roster);
      } catch (_) {}
    }
  }

  /// Remove um jogador da mesa (pelo ID público).
  Future<void> kick(String id) async {
    for (final c in _clients.where((c) => c.id == id).toList()) {
      try {
        c.socket.add(jsonEncode({'type': 'kicked'}));
      } catch (_) {}
      await c.socket.close();
      _clients.remove(c);
    }
    players.value = _clients.map((c) => c.id).toList();
  }

  Future<void> stop() async {
    _beacon?.cancel();
    _pingTimer?.cancel();
    _checkTimer?.cancel();
    _udp?.close();
    _dhtTimer?.cancel();
    await _relay?.close();
    _relay = null;
    await _mux6?.close();
    _mux6 = null;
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

  /// Nome com que entrou (para mostrar).
  final String name;

  /// ID público dado pelo mestre (dono das fichas e anotações).
  String get id => '${welcome['you'] ?? name}';

  /// Como chegou ao mestre: lan, direct, ipv6 ou relay (servidor reserva).
  String route = 'lan';

  /// Dados para tentar reconectar.
  late final String address;
  late final String code;
  late final String password;

  /// Por que a conexão terminou: kicked, closing (mestre encerrou) ou lost.
  String endReason = 'lost';

  /// Endereço digitado ao entrar (null: rede local / internet pelo código),
  /// para reconectar sozinho se a conexão cair.
  String? joinAddress;

  /// Endereços diretos que o mestre contou pelo servidor reserva (IPv6),
  /// para tentar a conexão direta durante a partida.
  Map<String, dynamic>? hostCandidates;

  /// Entra de novo na mesma partida (queda de conexão), pelo mesmo caminho
  /// da primeira vez: endereço digitado, rede local ou código e senha. O
  /// cache faz a mesa e os arquivos não virem de novo.
  static Future<ClientSession> rejoin(ClientSession old) async {
    NetLog.add('reconnect', {'code': old.code, 'version': appVersion, 'how': old.joinAddress ?? old.route});
    ClientSession s;
    final address = old.joinAddress ?? await discover(old.code, timeout: const Duration(seconds: 2));
    if (address != null) {
      try {
        s = await connect(address: address, name: old.name, code: old.code, password: old.password);
      } on ConnectFailed catch (e) {
        if (e.kind == 'notHub') rethrow;
        s = await connectInternet(name: old.name, code: old.code, password: old.password);
      }
    } else {
      s = await connectInternet(name: old.name, code: old.code, password: old.password);
    }
    s.joinAddress = old.joinAddress;
    return s;
  }

  /// Entrou pelo servidor reserva: tenta abrir a conexão direta (túnel UDP
  /// pela DHT ou IPv6) sem largar a atual. Null se não abriu.
  static Future<ClientSession?> tryDirect(ClientSession old, {Duration limit = const Duration(seconds: 40)}) async {
    if (old.route != 'relay') return null;
    final key = UdpMux.roomKey(old.code, old.password);
    final cancel = Completer<void>();
    UdpMux? mux6;
    try {
      // Sem IPv6 global no aparelho (comum no 4G), nem tenta: só daria erro.
      if ((await HostSession.globalIPv6()).isNotEmpty) mux6 = await UdpMux.bind(v6: true);
    } catch (_) {}
    UdpMux? keepMux;
    Link? link;
    String route = 'direct';
    try {
      final tries = <Future<Link?>>[
        _dhtTunnel(old.code, key, cancel.future).then<Link?>((v) {
          if (v == null) return null;
          keepMux = v.$2;
          return v.$1;
        }, onError: (_) => null),
        if (old.hostCandidates != null)
          _tryIPv6(old.hostCandidates!, key, mux6).then<Link?>((l) {
            if (l != null) route = 'ipv6';
            return l;
          }, onError: (_) => null),
      ];
      final winner = Completer<Link?>();
      var left = tries.length;
      for (final t in tries) {
        unawaited(t.then((l) {
          if (l != null && !winner.isCompleted) {
            winner.complete(l);
          } else if (l != null) {
            unawaited(l.close());
          }
          if (--left == 0 && !winner.isCompleted) winner.complete(null);
        }));
      }
      link = await winner.future.timeout(limit, onTimeout: () => null);
    } finally {
      if (!cancel.isCompleted) cancel.complete();
    }
    if (link == null) {
      await mux6?.close();
      await keepMux?.close();
      return null;
    }
    if (route == 'ipv6') {
      await keepMux?.close();
      keepMux = link is UdpLink ? mux6 : null;
      if (keepMux == null) await mux6?.close();
    } else {
      await mux6?.close();
    }
    try {
      final s = await _join(link, host: link.remote, name: old.name, code: old.code, password: old.password);
      s._mux = keepMux;
      s.route = route;
      s.joinAddress = old.joinAddress;
      NetLog.add('route', {'route': route, 'address': link.remote});
      return s;
    } catch (_) {
      await _closeQuietly(link);
      await keepMux?.close();
      return null;
    }
  }

  /// Quem está na sala, com o ping de cada um: `[{name, ping}]`.
  final ValueNotifier<List<Map<String, dynamic>>> roster = ValueNotifier(const []);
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
    NetLog.add('lanSearch', {'s': timeout.inSeconds});
    final result = await found.future.timeout(timeout, onTimeout: () => null);
    NetLog.add(result == null ? 'lanNone' : 'lanFound', {'address': result});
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
    NetLog.add('wsConnect', {'address': host});
    try {
      final ws = await WebSocket.connect('ws://$host').timeout(const Duration(seconds: 12));
      ws.pingInterval = wsPing;
      socket = WebSocketLink(ws, host);
      NetLog.add('wsOpen');
    } on TimeoutException {
      NetLog.add('wsFail', {'reason': 'timeout'});
      throw ConnectFailed('timeout', host);
    } on SocketException catch (e) {
      NetLog.add('wsFail', {'reason': e.osError?.message ?? e.message});
      final refused = (e.osError?.message ?? e.message).toLowerCase();
      throw ConnectFailed(
          refused.contains('refused') || refused.contains('recus') || e.osError?.errorCode == 10061 || e.osError?.errorCode == 111
              ? 'refused'
              : 'unreachable',
          host);
    } on WebSocketException {
      NetLog.add('wsFail', {'reason': 'notHub'});
      throw ConnectFailed('notHub', host);
    } on HttpException {
      NetLog.add('wsFail', {'reason': 'notHub'});
      throw ConnectFailed('notHub', host);
    }
    return _join(socket, host: host, name: name, code: code, password: password);
  }

  /// Entra pela internet só com o código e a senha. Tenta ao mesmo tempo:
  /// - túnel UDP direto achado pela DHT pública (ping baixo);
  /// - IPv6 direto (UDP ou WebSocket), que passa pelo CGNAT;
  /// - caminho reserva por servidores públicos ([RelayClient]), que passa
  ///   por qualquer NAT ou firewall, com ping maior.
  /// Fica com o direto se ele abrir em até [directGrace]; senão, o reserva.
  static Future<ClientSession> connectInternet({
    required String name,
    required String code,
    required String password,
    void Function(String step)? onStep,
    List<RelayEndpoint>? relayEndpoints,
    bool dht = true,
    bool ipv6 = true,
    Duration directGrace = const Duration(seconds: 15),
  }) async {
    final key = UdpMux.roomKey(code, password);
    final started = DateTime.now();
    final cancel = Completer<void>();
    UdpMux? mux6;
    UdpMux? mux4;
    final v6 = ipv6 ? await HostSession.globalIPv6() : const <String>[];
    try {
      if (v6.isNotEmpty) mux6 = await UdpMux.bind(v6: true);
    } catch (_) {}
    NetLog.add('internet', {'v6': v6.length});
    onStep?.call('search');
    // IPv4 público pelo STUN (vários servidores): o mestre abre o caminho
    // até ele assim que o pedido chega pelo servidor reserva.
    final stunF = dht
        ? UdpMux.bind().then((m) async {
            mux4 = m;
            final r = await stunMapped(m, timeout: const Duration(milliseconds: 2500));
            NetLog.add(r == null ? 'stunFail' : 'stunOk', {'address': r == null ? null : '${r.$1}:${r.$2}'});
            return r;
          }, onError: (_) => null)
        : Future<(String, int)?>.value(null);
    var rejected = false;
    String? directError;
    (UdpLink, UdpMux)? d;
    (RelayLink, Map<String, dynamic>)? r;
    var dDone = false, rDone = false, reached = false;
    final dF = (dht ? _dhtTunnel(code, key, cancel.future, onStep: onStep) : Future<(UdpLink, UdpMux)?>.value(null))
        .then<void>((v) => d = v, onError: (Object e) {
      if (e is JoinRejected) rejected = true;
      if (e is ConnectFailed) directError = e.kind;
      NetLog.add('dhtFail', {'reason': e is ConnectFailed ? e.kind : e});
    }).whenComplete(() => dDone = true);
    final mine4 = await stunF;
    final rF = RelayClient.open(
      code: code,
      password: password,
      endpoints: relayEndpoints,
      candidates: {
        'v6': v6,
        if (mux6 != null) 'u6': mux6.port,
        if (mine4 != null) 'u4': ['${mine4.$1}:${mine4.$2}'],
      },
      cancel: cancel.future,
      reachedBroker: () => reached = true,
    ).then<void>((v) => r = v, onError: (_) {}).whenComplete(() => rDone = true);

    Link? link;
    UdpMux? keepMux;
    String route = 'relay';
    await Future.any([dF, rF]);
    if (d == null && !rDone) await rF;
    if (d == null && r != null) {
      // Caminho reserva aberto: antes de usar, tenta o IPv6 direto que o mestre contou.
      onStep?.call('punch');
      NetLog.add('relayOpen', {'n': ((r!.$2['v6'] as List?) ?? const []).length});
      // IPv6 e IPv4 (STUN) ao mesmo tempo; o primeiro que abrir fica.
      final v4F = mine4 == null || mux4 == null ? Future<Link?>.value(null) : _tryIPv4(r!.$2, key, mux4!);
      final viaV6 = ipv6 ? await _tryIPv6(r!.$2, key, mux6) : null;
      NetLog.add(viaV6 == null ? 'ipv6Fail' : 'ipv6Ok', {'address': viaV6?.remote});
      final viaV4 = viaV6 == null ? await v4F : null;
      if (viaV6 == null) NetLog.add(viaV4 == null ? 'stunDirectFail' : 'stunDirectOk', {'address': viaV4?.remote});
      if (viaV6 != null) {
        link = viaV6;
        route = 'ipv6';
        if (viaV6 is UdpLink) keepMux = mux6;
        unawaited(v4F.then((l) => l?.close()));
      } else if (viaV4 != null) {
        link = viaV4;
        route = 'direct';
        keepMux = mux4;
      } else if (!dDone) {
        final left = directGrace - DateTime.now().difference(started);
        if (left > Duration.zero) await dF.timeout(left, onTimeout: () {});
      }
    } else if (d == null && !dDone) {
      await dF;
    }
    if (link == null && d != null) {
      link = d!.$1;
      keepMux = d!.$2;
      route = 'direct';
    }
    if (link == null && r != null) link = r!.$1;
    // Fecha o que sobrou.
    if (!cancel.isCompleted) cancel.complete();
    if (r != null && r!.$1 != link) unawaited(r!.$1.close());
    unawaited(dF.then((_) {
      final got = d;
      if (got != null && got.$2 != keepMux) unawaited(got.$2.close());
    }));
    if (mux6 != null && mux6 != keepMux) unawaited(mux6.close());
    final m4 = mux4;
    if (m4 != null && m4 != keepMux) unawaited(m4.close());
    NetLog.add(link == null ? 'routeNone' : 'route', {'route': route, 'address': link?.remote});
    if (link == null) {
      if (rejected) throw JoinRejected('password');
      throw ConnectFailed(reached || directError == 'p2pBlocked' ? 'p2pNotFound' : 'relayOffline', code);
    }
    try {
      final session = await _join(link, host: link.remote, name: name, code: code, password: password);
      session._mux = keepMux;
      session.route = route;
      session.hostCandidates = r?.$2;
      return session;
    } catch (_) {
      await link.close();
      await keepMux?.close();
      rethrow;
    }
  }

  /// IPv4 direto pelo endereço público do mestre (STUN), em até 7 s: o mestre
  /// abre o caminho do lado dele ao receber o pedido pelo servidor reserva.
  static Future<Link?> _tryIPv4(Map<String, dynamic> host, Uint8List key, UdpMux mux4) async {
    final cands = parseUdpCandidates(host['u4']);
    if (cands.isEmpty) return null;
    final winner = Completer<Link?>();
    final tries = <Future<void>>[
      for (final (a, port) in cands)
        mux4.connect(a, port, key, timeout: const Duration(seconds: 7)).then((l) {
          if (!winner.isCompleted) {
            winner.complete(l);
          } else {
            unawaited(l.close());
          }
        }, onError: (_) {}),
    ];
    unawaited(Future.wait(tries).then((_) {
      if (!winner.isCompleted) winner.complete(null);
    }));
    return winner.future;
  }

  /// IPv6 direto até o mestre (UDP com os dois lados abrindo o caminho, ou
  /// WebSocket na porta da partida), em até 6 s.
  static Future<Link?> _tryIPv6(Map<String, dynamic> host, Uint8List key, UdpMux? mux6) async {
    final addrs = [for (final a in ((host['v6'] as List?) ?? const []).take(4)) InternetAddress.tryParse('$a')].whereType<InternetAddress>();
    if (addrs.isEmpty) return null;
    final u6 = (host['u6'] as num?)?.toInt();
    final ws = (host['ws'] as num?)?.toInt();
    final winner = Completer<Link?>();
    final tries = <Future<void>>[];
    for (final a in addrs) {
      if (mux6 != null && u6 != null) {
        tries.add(mux6.connect(a, u6, key, timeout: const Duration(seconds: 6)).then((l) {
          if (!winner.isCompleted) {
            winner.complete(l);
          } else {
            unawaited(l.close());
          }
        }, onError: (_) {}));
      }
      if (ws != null) {
        tries.add(WebSocket.connect('ws://[${a.address}]:$ws').timeout(const Duration(seconds: 5)).then((s) {
          s.pingInterval = wsPing;
          if (!winner.isCompleted) {
            winner.complete(WebSocketLink(s, '[${a.address}]:$ws'));
          } else {
            unawaited(s.close());
          }
        }, onError: (_) {}));
      }
    }
    unawaited(Future.wait(tries).then((_) {
      if (!winner.isCompleted) winner.complete(null);
    }));
    return winner.future;
  }

  /// Túnel UDP direto achado pela DHT pública (os dois roteadores abrem o
  /// caminho juntos). Para quando [cancel] terminar.
  static Future<(UdpLink, UdpMux)?> _dhtTunnel(String code, Uint8List key, Future<void> cancel,
      {void Function(String step)? onStep}) async {
    final mux = await UdpMux.bind();
    var cancelled = false;
    unawaited(cancel.then((_) => cancelled = true));
    try {
      final dht = DhtNode(mux);
      final room = DhtNode.roomHash(code);
      NetLog.add('dhtSearch');
      var peers = await dht.lookup(room);
      NetLog.add('dhtPeers', {'n': peers.length});
      if (cancelled) throw ConnectFailed('cancelled', code);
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
      while (!winner.isCompleted && !cancelled && DateTime.now().isBefore(deadline)) {
        await Future.any([winner.future, cancel, Future<void>.delayed(const Duration(seconds: 4))]);
        if (winner.isCompleted || cancelled) break;
        if (rejected) throw JoinRejected('password');
        peers = await dht.refresh(room);
        tryPeers(peers);
      }
      if (!winner.isCompleted) {
        throw ConnectFailed(tried.isEmpty ? 'p2pNotFound' : 'p2pBlocked', code);
      }
      mux.onOther = null; // a DHT não é mais necessária
      final won = await winner.future;
      NetLog.add('dhtTunnel', {'address': won.remote});
      return (won, mux);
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
      NetLog.add('udpConnect', {'address': '${address.address}:$port'});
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

  /// Fecha sem esperar para sempre o outro lado (que pode já ter caído).
  static Future<void> _closeQuietly(Link socket) async {
    try {
      await socket.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  static Future<ClientSession> _join(
    Link socket, {
    required String host,
    required String name,
    required String code,
    required String password,
  }) async {
    // Cache: o que o jogador já tem das últimas campanhas (impressões digitais).
    final cache = await ClientCache.knownParts();
    // Identidade: só o resumo do ID secreto (nunca o secreto), cor e foto.
    final profile = UserProfile.loaded ? UserProfile.instance : null;
    socket.add(jsonEncode({
      'type': 'hello',
      'name': name,
      'token': profile?.token ?? UserProfile.anonymousToken(name),
      if (profile != null) 'color': profile.color,
      if (profile?.avatar != null) 'avatar': profile!.avatar,
      'code': code,
      'password': password,
      'version': appVersion,
      if (cache.isNotEmpty) 'cache': cache,
    }));
    final first = Completer<Map<String, dynamic>>();
    final queue = <Map<String, dynamic>>[];
    late StreamSubscription sub;
    ClientSession? session;
    Completer<Map<String, dynamic>>? pendingSystem;
    sub = socket.stream.listen((raw) {
      final Map<String, dynamic> msg;
      try {
        msg = jsonDecode(raw as String) as Map<String, dynamic>;
      } catch (_) {
        return; // mensagem quebrada: ignora em vez de derrubar a conexão
      }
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
      final ps = pendingSystem;
      if (ps != null && !ps.isCompleted) ps.completeError(const SocketException('closed'));
      session?._finish();
    }, onError: (Object e) {
      if (!first.isCompleted) first.completeError(e);
    });
    final Map<String, dynamic> msg;
    try {
      NetLog.add('hello', {'via': socket.remote});
      msg = await first.future.timeout(const Duration(seconds: 30));
      NetLog.add('firstReply', {'type': msg['type']});
    } on TimeoutException {
      NetLog.add('noWelcome');
      await sub.cancel();
      await _closeQuietly(socket);
      throw ConnectFailed('noWelcome', host);
    } on SocketException {
      NetLog.add('droppedBeforeWelcome');
      // A conexão caiu antes das boas-vindas (servidor reserva instável).
      await sub.cancel();
      await _closeQuietly(socket);
      throw ConnectFailed('dropped', host);
    }
    if (msg['type'] == 'reject') {
      NetLog.add('rejected', {'reason': msg['reason'], 'host': msg['hostVersion']});
      await sub.cancel();
      await _closeQuietly(socket);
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
        NetLog.add('systemNeed');
        socket.add(jsonEncode({'type': 'needSystem'}));
        try {
          msg['system'] = (await got.future.timeout(const Duration(seconds: 60)))['system'];
        } on TimeoutException {
          await sub.cancel();
          await _closeQuietly(socket);
          throw ConnectFailed('noWelcome', host);
        } on SocketException {
          NetLog.add('droppedSystem');
          await sub.cancel();
          await _closeQuietly(socket);
          throw ConnectFailed('dropped', host);
        } finally {
          pendingSystem = null;
        }
      }
    }
    // Pasta de cache desta campanha (arquivos por SHA-256 + partes da campanha).
    final campaignKey = '${msg['campaignId'] ?? 'room-$code'}';
    final dir = await ClientCache.campaignDir(campaignKey);
    final campaignMap = Map<String, dynamic>.from((msg['campaign'] as Map?) ?? const {});
    final missing = <String>[];
    final cachedParts = ((msg['cachedParts'] as List?) ?? const []).map((k) => '$k').toList();
    if (cachedParts.isNotEmpty) {
      final stored = await ClientCache.loadParts(campaignKey);
      for (final k in cachedParts) {
        final enc = stored[k];
        if (enc == null) {
          missing.add(k);
          continue;
        }
        try {
          campaignMap[k] = jsonDecode(enc);
        } catch (_) {
          missing.add(k);
        }
      }
    }
    msg['campaign'] = campaignMap;
    NetLog.add('welcome', {'parts': campaignMap.length, 'cached': cachedParts.length - missing.length, 'missing': missing.length});
    session = ClientSession._(socket, name, msg, dir)
      ..address = host
      ..code = code
      ..password = password
      .._campaignKey = campaignKey;
    if (missing.isNotEmpty) socket.add(jsonEncode({'type': 'needParts', 'keys': missing}));
    session._parts.addAll({
      for (final e in (msg['campaign'] as Map<String, dynamic>).entries) e.key: jsonEncode(e.value),
    });
    session._lastRaw = jsonEncode(msg['campaign']);
    session._rewrite(msg['campaign'] as Map<String, dynamic>);
    session._savePartsSoon();
    for (final q in queue) {
      session._handle(q);
    }
    return session;
  }

  /// Regras que o app já traz, se forem iguais às do mestre.
  static Future<Map<String, dynamic>?> _localSystem(String id, String hash) async {
    // Resumo da verificação (core/integrity.dart): se a impressão guardada
    // já é outra, nem monta; se é a mesma, monta sem recalcular.
    final known = Integrity.composed(id);
    if (known != null && known != hash) return null;
    try {
      final text = await rootBundle.loadString('games/$id/system.json');
      final raw = jsonDecode(text) as Map<String, dynamic>;
      // Mesma montagem do carregador (ações, ancestralidades, catálogos).
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      await GameRepository.composeSystem(raw, sibling: (name) async {
        try {
          return await rootBundle.loadString('games/$id/$name');
        } catch (_) {
          return null;
        }
      }, ancestryFiles: () async => [
            for (final a in manifest.listAssets().where((a) => a.startsWith('games/$id/ancestries/') && a.endsWith('.json')).toList()..sort())
              await rootBundle.loadString(a),
          ]);
      if (known == hash) return raw;
      final mine = fingerprint(jsonEncode(raw));
      Integrity.rememberComposed(id, mine);
      return mine == hash ? raw : null;
    } catch (_) {
      return null;
    }
  }

  /// Partes da campanha (JSON por chave), para aplicar os patches do mestre.
  final Map<String, String> _parts = {};

  /// Pasta/identificador do cache desta campanha.
  String _campaignKey = '';
  String get cacheKey => _campaignKey;
  Timer? _partsTimer;

  /// Guarda as partes da campanha no cache (para a próxima conexão).
  void _savePartsSoon() {
    _partsTimer?.cancel();
    _partsTimer = Timer(const Duration(seconds: 2), () => ClientCache.saveParts(_campaignKey, Map.of(_parts)));
  }

  /// Arquivo local → caminho no mestre (para mandar de volta sem reenviar).
  final Map<String, String> _remoteOf = {};

  /// Último caminho de imagem que o mestre mandou para cada ficha
  /// ("id|tokenImage"), mesmo que o arquivo ainda não tenha chegado.
  final Map<String, String> _lastRemote = {};

  /// Arquivos oferecidos e ainda não recebidos: hash → caminhos no mestre.
  final Map<String, Set<String>> _waiting = {};

  /// Caminho no mestre de um arquivo local recebido dele (ou null).
  String? remoteOf(String local) => _remoteOf[local];

  /// Imagem da ficha no mestre (a última que ele mandou), ou null.
  String? remoteImage(String characterId, String key) => _lastRemote['$characterId|$key'];

  String _cacheFile(String hash, String remote) => p.join(_assetDir.path, '$hash${p.extension(remote).toLowerCase()}');

  void _mapAsset(String remote, String local) {
    _assetPaths[remote] = local;
    _remoteOf[local] = remote;
  }

  void _handle(Map<String, dynamic> msg) {
    if (msg['type'] == 'patch') {
      final set = Map<String, dynamic>.from((msg['set'] as Map?) ?? const {});
      for (final e in set.entries) {
        _parts[e.key] = jsonEncode(e.value);
      }
      for (final k in ((msg['remove'] as List?) ?? const [])) {
        _parts.remove('$k');
      }
      // Diferenças pequenas: aplica em cada parte tocada.
      final ops = (msg['ops'] as List?) ?? const [];
      if (ops.isNotEmpty) {
        final byKey = <String, List<Map<String, dynamic>>>{};
        for (final o in ops.whereType<Map>()) {
          final path = (o['p'] as List?) ?? const [];
          if (path.isEmpty || path.first is! String) continue;
          (byKey[path.first as String] ??= []).add({...Map<String, dynamic>.from(o), 'p': path.sublist(1)});
        }
        byKey.forEach((key, list) {
          final cur = _parts[key];
          try {
            final value = applyJsonOps(cur == null ? null : jsonDecode(cur), list);
            _parts[key] = jsonEncode(value);
          } catch (_) {
            // Parte local estragada: pede a parte inteira de novo.
            try {
              _socket.add(jsonEncode({'type': 'needParts', 'keys': [key]}));
            } catch (_) {}
          }
        });
      }
      final campaign = {for (final e in _parts.entries) e.key: jsonDecode(e.value)};
      _lastRaw = jsonEncode(campaign);
      _rewrite(campaign);
      _emit(campaign);
      _savePartsSoon();
      return;
    }
    if (msg['type'] == 'assetOffer') {
      // O que já está no cache é usado na hora; o resto é pedido ao mestre.
      final need = <String>{};
      var mapped = false;
      ((msg['assets'] as Map?) ?? const {}).forEach((remote, hash) {
        final local = _cacheFile('$hash', '$remote');
        if (File(local).existsSync()) {
          _mapAsset('$remote', local);
          mapped = true;
        } else {
          (_waiting['$hash'] ??= {}).add('$remote');
          need.add('$hash');
        }
      });
      if (need.isNotEmpty) {
        try {
          _socket.add(jsonEncode({'type': 'needAssets', 'hashes': need.toList()}));
        } catch (_) {}
      }
      if (mapped) {
        _assetTimer?.cancel();
        _assetTimer = Timer(const Duration(milliseconds: 300), _reemit);
      }
      return;
    }
    if (msg['type'] == 'ping') {
      try {
        _socket.add(jsonEncode({'type': 'pong', 't': msg['t']}));
      } catch (_) {}
      return;
    }
    if (msg['type'] == 'ack') {
      _unacked.remove((msg['seq'] as num?)?.toInt());
      return;
    }
    if (msg['type'] == 'check') {
      // Verificação secundária: pede de novo as partes que não batem.
      final need = <String>[];
      ((msg['sums'] as Map?) ?? const {}).forEach((k, v) {
        final key = '$k';
        if (!_parts.containsKey(key) || _partFingerprint(key) != v) need.add(key);
      });
      if (need.isNotEmpty) {
        NetLog.add('resync', {'parts': need.length});
        try {
          _socket.add(jsonEncode({'type': 'needParts', 'keys': need}));
        } catch (_) {}
      }
      return;
    }
    if (msg['type'] == 'roster') {
      roster.value = ((msg['players'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      return;
    }
    if (msg['type'] == 'kicked' || msg['type'] == 'closing') {
      endReason = '${msg['type']}';
      return;
    }
    if (msg['type'] == 'assetPart') {
      final last = (msg['i'] as num?)?.toInt() == ((msg['n'] as num?)?.toInt() ?? 1) - 1;
      final done = _saveAssetPart(msg);
      if (last) _ackAsset(msg['hash']);
      if (!done) return;
      _assetTimer?.cancel();
      _assetTimer = Timer(const Duration(milliseconds: 300), _reemit);
      return;
    }
    if (msg['type'] == 'asset') {
      _saveAsset('${msg['path']}', msg['hash'] as String?, '${msg['data']}');
      _ackAsset(msg['hash']);
      // Vários arquivos seguidos: reaplica o estado uma vez só, no fim.
      _assetTimer?.cancel();
      _assetTimer = Timer(const Duration(milliseconds: 300), _reemit);
      return;
    }
    if (msg['type'] == 'state') {
      final campaign = msg['campaign'] as Map<String, dynamic>;
      _parts
        ..clear()
        ..addAll({for (final e in campaign.entries) e.key: jsonEncode(e.value)});
      _lastRaw = jsonEncode(campaign);
      _rewrite(campaign);
      _emit(campaign);
    }
  }

  /// Avisa o mestre que o arquivo chegou: ele manda o próximo da fila.
  void _ackAsset(Object? hash) {
    try {
      _socket.add(jsonEncode({'type': 'assetAck', 'hash': '$hash'}));
    } catch (_) {}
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

  /// Parte de um arquivo grande: vai para `<hash>.part`; na última, confere o
  /// SHA-256 e vira o arquivo do cache. Devolve true quando terminou.
  bool _saveAssetPart(Map<String, dynamic> msg) {
    final remote = '${msg['path']}', hash = '${msg['hash']}';
    final i = (msg['i'] as num?)?.toInt() ?? 0, n = (msg['n'] as num?)?.toInt() ?? 1;
    final part = File(p.join(_assetDir.path, '$hash.part'));
    try {
      if (i == 0) {
        part.writeAsBytesSync(base64Decode('${msg['data']}'));
      } else {
        if (!part.existsSync()) return false; // perdeu o começo: espera a próxima oferta
        part.writeAsBytesSync(base64Decode('${msg['data']}'), mode: FileMode.append);
      }
      if (i < n - 1) return false;
      if (fileSha256(part) != hash) {
        part.deleteSync();
        return false; // chegou corrompido
      }
      final local = _cacheFile(hash, remote);
      part.renameSync(local);
      _mapAsset(remote, local);
      for (final other in _waiting.remove(hash) ?? const <String>{}) {
        _mapAsset(other, local);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Grava no cache um arquivo recebido (nome = SHA-256 do conteúdo).
  void _saveAsset(String remote, String? hash, String data) {
    try {
      final bytes = base64Decode(data);
      final h = hash ?? sha256.convert(bytes).toString();
      if (hash != null && sha256.convert(bytes).toString() != hash) return; // chegou corrompido
      final local = _cacheFile(h, remote);
      File(local).writeAsBytesSync(bytes);
      _mapAsset(remote, local);
      for (final other in _waiting.remove(h) ?? const <String>{}) {
        _mapAsset(other, local);
      }
    } catch (_) {}
  }

  /// Troca os caminhos de imagem do mestre pelos arquivos locais.
  void _rewrite(Map<String, dynamic> campaign) {
    for (final m in ((campaign['maps'] as List?) ?? const []).whereType<Map>()) {
      for (final t in ((m['tokens'] as List?) ?? const []).whereType<Map>()) {
        final img = t['image'];
        if (img != null) t['image'] = _assetPaths[img];
      }
      // Imagem de fundo do mapa: sem o arquivo ainda, o mapa fica sem ela.
      final bg = m['bg'];
      if (bg is Map && bg['path'] != null) {
        final local = _assetPaths[bg['path']];
        if (local == null) {
          m.remove('bg');
        } else {
          bg['path'] = local;
        }
      }
    }
    for (final c in ((campaign['characters'] as List?) ?? const []).whereType<Map>()) {
      for (final k in const ['tokenImage', 'portraitImage']) {
        final img = c[k];
        if (img == null) {
          _lastRemote.remove('${c['id']}|$k');
          continue;
        }
        _lastRemote['${c['id']}|$k'] = '$img';
        c[k] = _assetPaths[img] ?? (File('$img').existsSync() ? img : null);
      }
      // Formas alternativas: arquivo que ainda não chegou fica com o caminho
      // do mestre (o token mostra a arte padrão até ele chegar).
      if (c['formImages'] case final Map forms) {
        for (final e in forms.entries.toList()) {
          forms[e.key] = _assetPaths[e.value] ?? e.value;
        }
      }
    }
    rewriteExtra?.call(campaign, (path) => _assetPaths[path]);
  }

  /// Gancho para trocar outros caminhos de imagem (mapa-mundi, músicas...).
  void Function(Map<String, dynamic> campaign, String? Function(String remote) local)? rewriteExtra;

  /// Caminho local de um arquivo enviado pelo mestre.
  String? localAsset(String remote) => _assetPaths[remote];

  /// Envia uma ação do jogador (fichas próprias, tokens próprios, rolagens).
  /// Sai na hora; com mestre que confirma, vai numerada e fica guardada até
  /// a confirmação (reenviada a cada [netSyncInterval] se não vier).
  void send(Map<String, dynamic> action) {
    if (welcome['acks'] != true) {
      try {
        _socket.add(jsonEncode({'type': 'action', ...action}));
      } catch (_) {}
      return;
    }
    final seq = _seq++;
    final enc = jsonEncode({'type': 'action', 'seq': seq, ...action});
    _unacked[seq] = (enc, DateTime.now());
    // Failsafe: mestre que não responde não acumula comandos sem fim.
    while (_unacked.length > 200) {
      _unacked.remove(_unacked.keys.first);
    }
    _resendTimer ??= Timer.periodic(netSyncInterval, (_) => _resend());
    try {
      _socket.add(enc);
    } catch (_) {}
  }

  int _seq = 0;
  final _unacked = <int, (String, DateTime)>{};
  Timer? _resendTimer;

  /// Comandos sem confirmação do mestre: quantos (para a interface).
  int get unconfirmed => _unacked.length;

  void _resend() {
    final old = DateTime.now().subtract(netSyncInterval);
    for (final e in _unacked.entries.toList()) {
      if (e.value.$2.isAfter(old)) continue;
      _unacked[e.key] = (e.value.$1, DateTime.now());
      try {
        _socket.add(e.value.$1);
      } catch (_) {}
    }
  }

  /// Impressão de cada parte local (guardada até a parte mudar).
  final Map<String, (String, String)> _partFp = {};
  String _partFingerprint(String key) {
    final enc = _parts[key]!;
    final c = _partFp[key];
    if (c != null && identical(c.$1, enc)) return c.$2;
    final fp = fingerprint(enc);
    _partFp[key] = (enc, fp);
    return fp;
  }

  void _finish() {
    _resendTimer?.cancel();
    _assetTimer?.cancel();
    if (_partsTimer?.isActive ?? false) {
      _partsTimer!.cancel();
      unawaited(ClientCache.saveParts(_campaignKey, Map.of(_parts)));
    }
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
/// Intervalo do ping do WebSocket. Sem resposta nesse tempo, a conexão é
/// dada como morta; 5 s derrubava o jogador quando o mestre travava alguns
/// segundos montando a mesa (campanha grande, computador lento).
const wsPing = Duration(seconds: 15);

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
