import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import 'link.dart';
import 'net_log.dart';

/// Caminho reserva pela internet: quando nenhuma conexão direta passa (CGNAT
/// dos dois lados, firewall, roteador sem UPnP), o mestre e o jogador trocam
/// as mensagens por servidores MQTT públicos e gratuitos (vários, um serve
/// se os outros caírem). Os dois lados só fazem conexões de saída (TLS na
/// porta 8883 ou WebSocket seguro), então nada precisa ser aberto.
///
/// O servidor público vê só pacotes cifrados (ChaCha20-Poly1305 com chave do
/// código + senha) num tópico que é um hash do código: ele não consegue ler a
/// mesa nem entrar na partida. O ping fica maior que na conexão direta.

/// Canal de publicação/assinatura (um servidor MQTT, ou a memória nos testes).
abstract class PubSub {
  /// Mensagens dos tópicos assinados: (tópico, dados).
  Stream<(String, Uint8List)> get messages;
  Future<bool> subscribe(String topic);
  void publish(String topic, List<int> data);

  /// Bytes esperando para sair.
  int get backlog;
  Future<void> get done;
  bool get isClosed;
  String get name;
  Future<void> close();
}

/// Um servidor MQTT público: TLS direto e, se a porta estiver barrada,
/// WebSocket seguro.
class MqttBroker {
  const MqttBroker(this.host, this.tlsPort, this.wssPort, [this.path = '/mqtt']);
  final String host;
  final int tlsPort;
  final int wssPort;
  final String path;
}

/// Servidores usados como reserva (gratuitos, sem conta).
const publicBrokers = [
  MqttBroker('broker.emqx.io', 8883, 8084),
  MqttBroker('broker.hivemq.com', 8883, 8884),
  MqttBroker('test.mosquitto.org', 8886, 8081),
  MqttBroker('broker-cn.emqx.io', 8883, 8084),
];

typedef RelayEndpoint = Future<PubSub?> Function();

List<RelayEndpoint> get defaultRelayEndpoints => [for (final b in publicBrokers) () => MqttPubSub.connect(b)];

// ------------------------------------------------------------------ MQTT 3.1.1

/// Cliente MQTT 3.1.1 mínimo (CONNECT, SUBSCRIBE, PUBLISH QoS 1, PING).
class MqttPubSub implements PubSub {
  MqttPubSub._(this.name, this._write, Stream<List<int>> input, this._closeRaw) {
    _sub = input.listen(_onBytes, onDone: _finish, onError: (_) => _finish(), cancelOnError: true);
  }

  @override
  final String name;
  final void Function(List<int>) _write;
  final Future<void> Function() _closeRaw;
  late final StreamSubscription<List<int>> _sub;
  final _messages = StreamController<(String, Uint8List)>.broadcast();
  final _done = Completer<void>();
  final _connack = Completer<int>();
  final Map<int, Completer<bool>> _subacks = {};
  final BytesBuilder _buf = BytesBuilder(copy: false);
  Uint8List _pending = Uint8List(0);
  int _packetId = 0;
  Timer? _ping;
  DateTime _lastIn = DateTime.now();
  bool _closed = false;

  /// QoS 1: no máximo [_maxInflight] publicações sem confirmação; o resto espera.
  static const _maxInflight = 24;
  int _inflight = 0;
  final ListQueue<List<int>> _queue = ListQueue();
  int _queueBytes = 0;

  @override
  Stream<(String, Uint8List)> get messages => _messages.stream;
  @override
  Future<void> get done => _done.future;
  @override
  bool get isClosed => _closed;
  @override
  int get backlog => _queueBytes;

  static Future<MqttPubSub?> connect(MqttBroker b, {Duration timeout = const Duration(seconds: 7)}) async {
    MqttPubSub? c;
    try {
      final s = await SecureSocket.connect(b.host, b.tlsPort, timeout: timeout);
      s.setOption(SocketOption.tcpNoDelay, true);
      // Erro de escrita (conexão anulada pelo servidor) chega pelo done:
      // sem isto vira erro solto; a queda já é tratada pelo fim do fluxo.
      unawaited(s.done.catchError((_) {}));
      c = MqttPubSub._('${b.host}:${b.tlsPort}', s.add, s, () async => s.destroy());
    } catch (_) {
      try {
        final ws = await WebSocket.connect('wss://${b.host}:${b.wssPort}${b.path}', protocols: const ['mqtt']).timeout(timeout);
        ws.pingInterval = const Duration(seconds: 20);
        unawaited(ws.done.catchError((_) {}));
        c = MqttPubSub._('${b.host}:${b.wssPort}', ws.add,
            ws.where((m) => m is List<int>).map((m) => m as List<int>), () => ws.close());
      } catch (_) {
        return null;
      }
    }
    try {
      if (await c._handshake(timeout)) return c;
    } catch (_) {}
    await c.close();
    return null;
  }

  Future<bool> _handshake(Duration timeout) async {
    final r = Random.secure();
    final clientId = 'hub-${List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join()}';
    _send(0x10, [..._str('MQTT'), 4, 0x02, 0, 60, ..._str(clientId)]);
    final rc = await _connack.future.timeout(timeout);
    if (rc != 0) return false;
    _ping = Timer.periodic(const Duration(seconds: 20), (_) {
      if (DateTime.now().difference(_lastIn) > const Duration(seconds: 75)) {
        close();
        return;
      }
      _send(0xC0, const []);
    });
    return true;
  }

  static List<int> _str(String s) {
    final b = utf8.encode(s);
    return [b.length >> 8, b.length & 0xff, ...b];
  }

  void _send(int header, List<int> body) {
    if (_closed) return;
    final len = <int>[];
    var n = body.length;
    do {
      var d = n % 128;
      n ~/= 128;
      if (n > 0) d |= 0x80;
      len.add(d);
    } while (n > 0);
    final out = Uint8List(1 + len.length + body.length)
      ..[0] = header
      ..setRange(1, 1 + len.length, len)
      ..setRange(1 + len.length, 1 + len.length + body.length, body);
    try {
      _write(out);
    } catch (_) {
      _finish();
    }
  }

  int _nextId() => _packetId = _packetId % 65535 + 1;

  @override
  Future<bool> subscribe(String topic) {
    final id = _nextId();
    final c = Completer<bool>();
    _subacks[id] = c;
    _send(0x82, [id >> 8, id & 0xff, ..._str(topic), 1]);
    return c.future.timeout(const Duration(seconds: 8), onTimeout: () => false);
  }

  @override
  void publish(String topic, List<int> data) {
    if (_closed) return;
    final t = _str(topic);
    if (_inflight >= _maxInflight) {
      _queue.add([...t, ...data]);
      _queueBytes += data.length;
      return;
    }
    _publishRaw([...t, ...data], t.length);
  }

  void _publishRaw(List<int> topicAndData, int topicLen) {
    final id = _nextId();
    _inflight++;
    _send(0x32, [...topicAndData.sublist(0, topicLen), id >> 8, id & 0xff, ...topicAndData.sublist(topicLen)]);
  }

  void _onBytes(List<int> data) {
    _lastIn = DateTime.now();
    _buf.add(data);
    final all = _pending.isEmpty ? _buf.takeBytes() : (BytesBuilder(copy: false)..add(_pending)..add(_buf.takeBytes())).takeBytes();
    var i = 0;
    while (true) {
      if (all.length - i < 2) break;
      var mult = 1, len = 0, j = i + 1;
      var ok = false;
      while (j < all.length && j < i + 5) {
        final d = all[j++];
        len += (d & 0x7f) * mult;
        mult *= 128;
        if (d & 0x80 == 0) {
          ok = true;
          break;
        }
      }
      if (!ok || all.length - j < len) break;
      _packet(all[i], Uint8List.sublistView(all, j, j + len));
      i = j + len;
    }
    _pending = i == 0 ? all : Uint8List.fromList(Uint8List.sublistView(all, i));
  }

  void _packet(int header, Uint8List body) {
    switch (header >> 4) {
      case 2: // CONNACK
        if (!_connack.isCompleted && body.length >= 2) _connack.complete(body[1]);
      case 3: // PUBLISH
        final qos = (header >> 1) & 3;
        final tl = (body[0] << 8) | body[1];
        final topic = utf8.decode(body.sublist(2, 2 + tl), allowMalformed: true);
        var k = 2 + tl;
        if (qos > 0) {
          final id = [body[k], body[k + 1]];
          k += 2;
          if (qos == 1) _send(0x40, id);
        }
        if (!_messages.isClosed) _messages.add((topic, Uint8List.fromList(body.sublist(k))));
      case 4: // PUBACK
        _inflight = max(0, _inflight - 1);
        while (_inflight < _maxInflight && _queue.isNotEmpty) {
          final q = _queue.removeFirst();
          final tl = ((q[0] << 8) | q[1]) + 2;
          _queueBytes -= q.length - tl;
          _publishRaw(q, tl);
        }
      case 9: // SUBACK
        if (body.length >= 3) {
          final c = _subacks.remove((body[0] << 8) | body[1]);
          c?.complete(body[2] != 0x80);
        }
    }
  }

  void _finish() {
    if (_closed) return;
    _closed = true;
    _ping?.cancel();
    if (!_connack.isCompleted) _connack.completeError(const SocketException('closed'));
    for (final c in _subacks.values) {
      if (!c.isCompleted) c.complete(false);
    }
    _messages.close();
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> close() async {
    if (!_closed) _send(0xE0, const []);
    _finish();
    try {
      await _sub.cancel();
      await _closeRaw();
    } catch (_) {}
  }
}

// ------------------------------------------------------------------ memória (testes)

/// Servidor em memória para os testes ([online] false: fora do ar).
class MemoryBroker {
  final Map<String, Set<MemoryPubSub>> _subs = {};
  bool online = true;

  /// Perde uma publicação a cada [dropEvery] (0 = nenhuma), para testar a reentrega.
  int dropEvery = 0;
  int _count = 0;

  RelayEndpoint get endpoint => () async {
        if (!online) return null;
        final ps = MemoryPubSub._(this);
        _all.add(ps);
        return ps;
      };
  final List<MemoryPubSub> _all = [];

  /// Derruba todas as conexões deste servidor (para testar a queda).
  Future<void> dropAll() async {
    for (final ps in List.of(_all)) {
      await ps.close();
    }
    _all.clear();
  }
}

class MemoryPubSub implements PubSub {
  MemoryPubSub._(this._broker);
  final MemoryBroker _broker;
  final _messages = StreamController<(String, Uint8List)>.broadcast();
  final _done = Completer<void>();
  @override
  String get name => 'memory';
  @override
  Stream<(String, Uint8List)> get messages => _messages.stream;
  @override
  Future<bool> subscribe(String topic) async {
    (_broker._subs[topic] ??= {}).add(this);
    return true;
  }

  @override
  void publish(String topic, List<int> data) {
    if (_broker.dropEvery > 0 && ++_broker._count % _broker.dropEvery == 0) return;
    final copy = Uint8List.fromList(data);
    for (final s in List.of(_broker._subs[topic] ?? const <MemoryPubSub>{})) {
      scheduleMicrotask(() {
        if (!s._messages.isClosed) s._messages.add((topic, copy));
      });
    }
  }

  @override
  int get backlog => 0;
  @override
  Future<void> get done => _done.future;
  @override
  bool get isClosed => _messages.isClosed;
  @override
  Future<void> close() async {
    for (final s in _broker._subs.values) {
      s.remove(this);
    }
    if (!_messages.isClosed) await _messages.close();
    if (!_done.isCompleted) _done.complete();
  }
}

// ------------------------------------------------------------------ túnel cifrado

abstract class _K {
  static const open = 1, openAck = 2, part = 3, last = 4, keep = 5, close = 6, ack = 7;
}

/// Tópicos e chave da partida no servidor público.
class RelayRoom {
  RelayRoom(String code, String password)
      : topic = 'hubaugusto/v1/${hash.sha256.convert(utf8.encode('room|${code.toUpperCase()}')).toString().substring(0, 24)}',
        key = SecretKey(hash.sha256.convert(utf8.encode('hubaugusto|relay|v1|${code.toUpperCase()}|$password')).bytes);
  final String topic;
  final SecretKey key;
  String get hostInbox => '$topic/h';
  String playerInbox(String sid) => '$topic/p/$sid';
}

/// Uma conexão mestre↔jogador por servidores públicos: mensagens cifradas,
/// em ordem, divididas em pedaços de 16 KB. Vai por até [maxPaths]
/// servidores ao mesmo tempo (José, 31/12): cada pedaço sai por todos, o
/// repetido é descartado na chegada e a queda de um servidor não derruba a
/// conexão enquanto outro estiver de pé.
class RelayLink implements Link {
  RelayLink._(PubSub ps, this._room, this.sid, {required bool initiator, this.ownsPubSub = false})
      : _dir = initiator ? 1 : 2 {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    addPath(ps);
  }

  static const maxPaths = 2;
  final List<PubSub> _paths = [];
  int get pathCount => _paths.length;
  bool hasPath(PubSub ps) => _paths.contains(ps);

  /// Mais um servidor para esta conexão (false: já tem, cheia ou fechada).
  bool addPath(PubSub ps) {
    if (_closed || ps.isClosed || _paths.contains(ps) || _paths.length >= maxPaths) return false;
    _paths.add(ps);
    unawaited(ps.done.then((_) {
      _paths.remove(ps);
      if (_paths.isEmpty) _finish();
    }));
    return true;
  }

  final RelayRoom _room;
  final String sid;
  final int _dir;
  final bool ownsPubSub;
  late final Timer _timer;
  static final _aead = Chacha20.poly1305Aead();
  static const _chunk = 16 * 1024;
  static final _rng = Random.secure();

  String get _outTopic => _dir == 1 ? _room.hostInbox : _room.playerInbox(sid);

  int _nextSeq = 1;
  int _expected = 1;

  // Entrega garantida por cima do servidor público: os servidores gratuitos
  // às vezes perdem uma publicação (limite de taxa, troca de nó). Cada pedaço
  // fica guardado até o outro lado confirmar; o que faltar vai de novo.
  static const _window = 48; // pedaços sem confirmação, no máximo (~768 KB)
  final Map<int, (int, Uint8List)> _unacked = {};
  final Map<int, DateTime> _sentAt = {};
  final ListQueue<(int, Uint8List)> _outQ = ListQueue();
  int _outBytes = 0;
  int _ackedUpTo = 0;
  DateTime _lastProgress = DateTime.now();
  int _sinceAck = 0;
  bool _ackDue = false;
  final Map<int, (int, Uint8List)> _ooo = {};
  DateTime? _gapSince;
  final BytesBuilder _msg = BytesBuilder(copy: false);
  Future<void> _sendChain = Future.value();
  Future<void> _recvChain = Future.value();
  DateTime _lastHeard = DateTime.now();
  DateTime _lastSent = DateTime.now();
  bool _closed = false;
  final _messages = StreamController<dynamic>.broadcast();
  final List<String> _early = [];
  final _ack = Completer<Map<String, dynamic>>();

  @override
  String get remote => 'relay ${_paths.map((p) => p.name).join(' + ')}';
  @override
  bool get isClosed => _closed;

  @override
  int get backlog => (_paths.isEmpty ? 0 : _paths.map((p) => p.backlog).reduce(min)) + _outBytes + _unacked.length * _chunk;

  @override
  Stream<dynamic> get stream {
    if (_early.isEmpty) return _messages.stream;
    final early = List.of(_early);
    _early.clear();
    return Stream<dynamic>.multi((c) {
      early.forEach(c.add);
      final sub = _messages.stream.listen(c.add, onDone: c.close, onError: c.addError);
      c.onCancel = sub.cancel;
    });
  }

  Uint8List get _sidBytes => Uint8List.fromList(utf8.encode(sid));

  void _sendKind(int kind, List<int> body) => _sendSeq(kind, 0, body);

  void _sendSeq(int kind, int seq, List<int> body) {
    if (_closed && kind != _K.close) return;
    _sendChain = _sendChain.then((_) async {
      final plain = Uint8List(5 + body.length)
        ..[0] = kind
        ..buffer.asByteData().setUint32(1, seq)
        ..setRange(5, 5 + body.length, body);
      final nonce = Uint8List(12)..[0] = _dir;
      for (var i = 1; i < 12; i++) {
        nonce[i] = _rng.nextInt(256);
      }
      final box = await _aead.encrypt(plain, secretKey: _room.key, nonce: nonce, aad: _sidBytes);
      final packet = [0xB7, 1, ..._sidBytes, ...nonce, ...box.cipherText, ...box.mac.bytes];
      for (final ps in List.of(_paths)) {
        ps.publish(_outTopic, packet);
      }
      _lastSent = DateTime.now();
    }).catchError((_) {});
  }

  @override
  void add(String message) {
    if (_closed) return;
    final body = utf8.encode(message);
    if (body.isEmpty) {
      _outQ.add((_K.last, Uint8List(0)));
    }
    for (var i = 0; i < body.length; i += _chunk) {
      final end = min(i + _chunk, body.length);
      _outQ.add((end == body.length ? _K.last : _K.part, Uint8List.sublistView(body, i, end)));
      _outBytes += end - i;
    }
    _pump();
  }

  /// Manda o que cabe na janela de pedaços sem confirmação.
  void _pump() {
    while (_outQ.isNotEmpty && _unacked.length < _window && !_closed) {
      final (kind, body) = _outQ.removeFirst();
      _outBytes -= body.length;
      if (_unacked.isEmpty) _lastProgress = DateTime.now();
      final seq = _nextSeq++;
      _unacked[seq] = (kind, body);
      _transmit(seq);
    }
  }

  void _transmit(int seq) {
    final p = _unacked[seq];
    if (p == null) return;
    _sentAt[seq] = DateTime.now();
    _sendSeq(p.$1, seq, p.$2);
  }

  /// Confirmação: até onde chegou tudo em ordem + o que falta depois disso.
  void _sendAck() {
    _ackDue = false;
    _sinceAck = 0;
    final missing = <int>[];
    if (_ooo.isNotEmpty) {
      final top = _ooo.keys.reduce(max);
      for (var s = _expected; s < top && missing.length < 64; s++) {
        if (!_ooo.containsKey(s)) missing.add(s);
      }
    }
    final b = ByteData(4 + 4 * missing.length)..setUint32(0, _expected - 1);
    for (var i = 0; i < missing.length; i++) {
      b.setUint32(4 + 4 * i, missing[i]);
    }
    _sendKind(_K.ack, b.buffer.asUint8List());
  }

  void _onAck(Uint8List body) {
    if (body.length < 4) return;
    final b = ByteData.sublistView(body);
    final upTo = b.getUint32(0);
    if (upTo > _ackedUpTo) {
      for (var s = _ackedUpTo + 1; s <= upTo; s++) {
        _unacked.remove(s);
        _sentAt.remove(s);
      }
      _ackedUpTo = upTo;
      _lastProgress = DateTime.now();
    }
    // O que o outro lado diz que falta vai de novo (no máximo 1x por segundo).
    final now = DateTime.now();
    for (var i = 4; i + 4 <= body.length; i += 4) {
      final s = b.getUint32(i);
      final at = _sentAt[s];
      if (at != null && now.difference(at) > const Duration(milliseconds: 900)) _transmit(s);
    }
    _pump();
  }

  /// Abre o pacote do servidor (null: de outra partida, adulterado ou senha errada).
  static Future<(String, int, int, Uint8List)?> unseal(RelayRoom room, Uint8List raw) async {
    if (raw.length < 2 + 16 + 12 + 5 + 16 || raw[0] != 0xB7 || raw[1] != 1) return null;
    final sidBytes = raw.sublist(2, 18);
    final nonce = raw.sublist(18, 30);
    try {
      final clear = await _aead.decrypt(
        SecretBox(raw.sublist(30, raw.length - 16), nonce: nonce, mac: Mac(raw.sublist(raw.length - 16))),
        secretKey: room.key,
        aad: sidBytes,
      );
      final c = Uint8List.fromList(clear);
      return (latin1.decode(sidBytes), nonce[0], c[0], c);
    } catch (_) {
      return null;
    }
  }

  void _onRaw(Uint8List raw) {
    _recvChain = _recvChain.then((_) async {
      final open = await unseal(_room, raw);
      if (open == null || _closed) return;
      final (s, dir, kind, plain) = open;
      if (s != sid || dir == _dir) return;
      _onPlain(kind, plain);
    }).catchError((_) {});
  }

  void _onPlain(int kind, Uint8List plain) {
    _lastHeard = DateTime.now();
    final seq = plain.buffer.asByteData(plain.offsetInBytes).getUint32(1);
    final body = Uint8List.sublistView(plain, 5);
    switch (kind) {
      case _K.open:
        // O jogador repetiu o pedido: a resposta anterior se perdeu.
        if (_dir == 2) onOpenAgain?.call();
      case _K.openAck:
        if (!_ack.isCompleted) {
          try {
            _ack.complete(Map<String, dynamic>.from(jsonDecode(utf8.decode(body)) as Map));
          } catch (_) {
            _ack.complete(const {});
          }
        }
      case _K.close:
        _finish();
      case _K.ack:
        _onAck(body);
      case _K.part || _K.last:
        if (seq < _expected || _ooo.containsKey(seq)) {
          _ackDue = true; // repetido: a confirmação anterior se perdeu
          return;
        }
        final gapBefore = _ooo.isNotEmpty;
        _ooo[seq] = (kind, body);
        while (_ooo.containsKey(_expected)) {
          final (k, b) = _ooo.remove(_expected)!;
          _expected++;
          _msg.add(b);
          if (k == _K.last) _deliver(utf8.decode(_msg.takeBytes(), allowMalformed: true));
        }
        _gapSince = _ooo.isEmpty ? null : (_gapSince ?? DateTime.now());
        // Confirma a cada 8 pedaços, no fim de uma mensagem e logo que
        // aparece um buraco (o outro lado reenvia o que falta).
        if (++_sinceAck >= 8 || kind == _K.last || (_ooo.isNotEmpty && !gapBefore)) {
          _sendAck();
        } else {
          _ackDue = true;
        }
    }
  }

  void _deliver(String text) {
    if (_messages.hasListener) {
      _messages.add(text);
    } else {
      _early.add(text);
    }
  }

  void _onTick() {
    if (_closed) return;
    final now = DateTime.now();
    if (_ackDue || _ooo.isNotEmpty) _sendAck();
    // Sem confirmação há 2 s: reenvia os mais antigos ainda pendentes.
    if (_unacked.isNotEmpty && now.difference(_lastProgress) > const Duration(seconds: 2)) {
      final old = _unacked.keys.toList()..sort();
      for (final s in old.take(8)) {
        final at = _sentAt[s];
        if (at == null || now.difference(at) > const Duration(seconds: 2)) _transmit(s);
      }
    }
    if (now.difference(_lastSent) > const Duration(seconds: 5)) _sendKind(_K.keep, const []);
    // Sem notícias ou um pedaço perdido há muito tempo: a conexão caiu.
    if (now.difference(_lastHeard) > const Duration(seconds: 35) ||
        (_gapSince != null && now.difference(_gapSince!) > const Duration(seconds: 40)) ||
        (_unacked.isNotEmpty && now.difference(_lastProgress) > const Duration(seconds: 40))) {
      _finish();
    }
  }

  void _finish() {
    if (_closed) return;
    _closed = true;
    _timer.cancel();
    _messages.close();
    onFinish?.call();
    if (ownsPubSub) {
      for (final ps in List.of(_paths)) {
        unawaited(ps.close());
      }
    }
  }

  VoidCallback? onFinish;

  /// Lado do mestre: o jogador mandou o pedido de novo.
  VoidCallback? onOpenAgain;

  @override
  Future<void> close() async {
    if (_closed) return;
    _sendKind(_K.close, const []);
    try {
      await _sendChain.timeout(const Duration(seconds: 2));
    } catch (_) {}
    _finish();
  }
}

/// Lado do mestre: ouve a caixa de entrada da partida em todos os servidores
/// e aceita quem chega com a chave certa.
class RelayHost {
  RelayHost({required this.code, required this.password, required this.onAccept, List<RelayEndpoint>? endpoints})
      : endpoints = endpoints ?? defaultRelayEndpoints,
        room = RelayRoom(code, password);

  final String code;
  final String password;
  final RelayRoom room;
  final List<RelayEndpoint> endpoints;
  final void Function(RelayLink link) onAccept;

  /// O que o mestre conta ao jogador para tentar o caminho direto (IPv6).
  Future<Map<String, dynamic>> Function()? candidates;

  /// O jogador contou os endereços dele (para abrir o caminho do IPv6).
  void Function(Map<String, dynamic> player)? onPlayerCandidates;

  /// starting, ready (ao menos um servidor) ou failed.
  final ValueNotifier<String> status = ValueNotifier('starting');
  final Set<PubSub> _live = {};
  final Map<String, RelayLink> _links = {};
  bool _closed = false;

  void start() {
    for (final e in endpoints) {
      unawaited(_keep(e));
    }
    // Nenhum servidor em 20 s: avisa (continua tentando).
    Timer(const Duration(seconds: 20), () {
      if (!_closed && _live.isEmpty) status.value = 'failed';
    });
  }

  /// Mantém a conexão com um servidor; caiu, tenta de novo com espera crescente.
  Future<void> _keep(RelayEndpoint endpoint) async {
    var wait = 2;
    while (!_closed) {
      final ps = await endpoint();
      if (ps != null && !_closed) {
        if (await ps.subscribe(room.hostInbox)) {
          _live.add(ps);
          status.value = 'ready';
          wait = 2;
          final sub = ps.messages.listen((m) => _onMessage(ps, m.$2));
          await ps.done;
          await sub.cancel();
          _live.remove(ps);
          if (_live.isEmpty && !_closed) status.value = 'starting';
        } else {
          await ps.close();
        }
      }
      if (_closed) return;
      await Future<void>.delayed(Duration(seconds: wait));
      wait = min(wait * 2, 60);
    }
  }

  void _onMessage(PubSub ps, Uint8List raw) {
    if (raw.length < 18 || raw[0] != 0xB7) return;
    final sid = latin1.decode(raw.sublist(2, 18));
    final link = _links[sid];
    if (link != null && link.hasPath(ps)) {
      link._onRaw(raw);
      return;
    }
    unawaited(() async {
      final open = await RelayLink.unseal(room, raw);
      if (open == null || _closed) return;
      final (s, dir, kind, plain) = open;
      if (s != sid || dir != 1) return;
      // O mesmo jogador por outro servidor: vira mais um caminho da conexão.
      final known = _links[sid];
      if (known != null) {
        known.addPath(ps);
        known._onRaw(raw);
        return;
      }
      if (kind != _K.open || _links.length > 64) return; // proteção contra enxurrada
      try {
        onPlayerCandidates?.call(Map<String, dynamic>.from(jsonDecode(utf8.decode(Uint8List.sublistView(plain, 5))) as Map));
      } catch (_) {}
      final l = RelayLink._(ps, room, sid, initiator: false);
      _links[sid] = l;
      Future<void> answer() async {
        final info = candidates == null ? const <String, dynamic>{} : await candidates!();
        l._sendKind(_K.openAck, utf8.encode(jsonEncode(info)));
      }

      l
        ..onFinish = (() => _links.remove(sid))
        ..onOpenAgain = (() => unawaited(answer()));
      onAccept(l);
      await answer();
    }());
  }

  Future<void> close() async {
    _closed = true;
    for (final l in List.of(_links.values)) {
      await l.close();
    }
    for (final ps in List.of(_live)) {
      await ps.close();
    }
    _live.clear();
  }
}

/// Lado do jogador: entra pelo servidor público que responder primeiro e
/// mantém um segundo servidor de reserva na mesma conexão (refaz o que cair).
class RelayClient {
  /// Abre a conexão reserva. Devolve o canal e os endereços diretos que o
  /// mestre informou; null se nenhum servidor respondeu ou o mestre não está lá.
  /// [reachedBroker] fica true se ao menos um servidor público atendeu.
  static Future<(RelayLink, Map<String, dynamic>)?> open({
    required String code,
    required String password,
    List<RelayEndpoint>? endpoints,
    Map<String, dynamic> candidates = const {},
    Duration timeout = const Duration(seconds: 18),
    Future<void>? cancel,
    void Function()? reachedBroker,
  }) async {
    final room = RelayRoom(code, password);
    final r = Random.secure();
    final sid = List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
    final winner = Completer<(RelayLink, Map<String, dynamic>)?>();
    RelayLink? link;
    var stop = false;
    void done((RelayLink, Map<String, dynamic>)? v) {
      if (!winner.isCompleted) winner.complete(v);
    }

    final body = utf8.encode(jsonEncode(candidates));

    /// Usa o servidor [ps] na conexão; volta quando ele cair (ou não servir).
    Future<void> use(PubSub ps) async {
      if (stop || !await ps.subscribe(room.playerInbox(sid))) {
        await ps.close();
        return;
      }
      reachedBroker?.call();
      final l = link ??= RelayLink._(ps, room, sid, initiator: true, ownsPubSub: true);
      if (!l.hasPath(ps) && !l.addPath(ps)) {
        await ps.close();
        return;
      }
      ps.messages.listen((m) => l._onRaw(m.$2));
      if (l._ack.isCompleted) {
        l._sendKind(_K.keep, const []); // o mestre passa a usar este caminho também
      } else {
        // Repete o pedido até o mestre responder (o primeiro pode se perder).
        while (!stop && !l._ack.isCompleted && !l.isClosed && !ps.isClosed) {
          l._sendKind(_K.open, body);
          await Future.any([l._ack.future, Future<void>.delayed(const Duration(milliseconds: 1500))]);
        }
        if (l._ack.isCompleted && !stop) {
          NetLog.add('relayAck', {'broker': ps.name});
          done((l, await l._ack.future));
        }
      }
      await ps.done;
    }

    /// Depois de entrar: refaz o caminho deste servidor sempre que a conexão
    /// ficar com menos de [RelayLink.maxPaths].
    Future<void> maintain(RelayEndpoint e) async {
      var wait = 3;
      while (true) {
        await Future<void>.delayed(Duration(seconds: wait));
        final l = link;
        if (l == null || l.isClosed || stop) return;
        if (l.pathCount >= RelayLink.maxPaths) {
          wait = 5;
          continue;
        }
        final ps = await e();
        if (ps == null) {
          wait = min(wait * 2, 60);
          continue;
        }
        NetLog.add('brokerOk', {'broker': ps.name});
        wait = 3;
        await use(ps);
      }
    }

    final eps = endpoints ?? defaultRelayEndpoints;
    var firstPhase = 0;
    Future<void> attempt(RelayEndpoint e) async {
      final ps = await e();
      Future<void>? f;
      if (ps == null) {
        NetLog.add('brokerFail');
      } else {
        NetLog.add('brokerOk', {'broker': ps.name});
        f = use(ps);
        // Primeira fase: até a resposta do mestre ou o fim deste servidor.
        await Future.any([f, winner.future]);
      }
      if (++firstPhase == eps.length) done(null);
      if (f != null) await f;
      if (await winner.future != null) await maintain(e);
    }

    for (final e in eps) {
      unawaited(attempt(e).catchError((_) {}));
    }
    final timer = Timer(timeout, () => done(null));
    unawaited(cancel?.then((_) => done(null)));
    final result = await winner.future;
    timer.cancel();
    if (result == null) {
      stop = true;
      await link?.close();
    }
    return result;
  }
}
