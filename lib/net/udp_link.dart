import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';

import 'link.dart';
import 'stun.dart' show isStunPacket;

/// Túnel direto entre o mestre e um jogador por UDP (P2P), sem servidor:
/// - um único socket UDP por app ([UdpMux]) atende a DHT e todos os túneis;
/// - aperto de mão autenticado com código + senha da partida;
/// - entrega confiável e em ordem (números de sequência, confirmação e
///   reenvio), com mensagens grandes em pedaços;
/// - tudo criptografado com ChaCha20-Poly1305 (chave do código + senha).
///
/// Formato de cada pacote: [0xA7][tipo][id da conexão: 8 bytes][...].
class UdpMux {
  UdpMux._(this.socket) {
    // Erro de envio (ex.: rede IPv6 inexistente) chega pelo fluxo: só ignora,
    // a tentativa falha pelo tempo e a sessão segue pelo outro caminho.
    socket.listen(_onEvent, onError: (_) {});
  }

  final RawDatagramSocket socket;

  /// Pacotes que não são do túnel (a DHT usa bencode, começa com 'd').
  void Function(Datagram dg)? onOther;

  /// Respostas STUN (descoberta do endereço público; ver stun.dart).
  void Function(Datagram dg)? onStun;

  /// Lado do mestre: chave da partida e quem aceitar.
  Uint8List? hostKey;
  void Function(UdpLink link)? onAccept;

  /// Só nos testes: descarta pacotes de propósito (0 a 1).
  double dropRate = 0;
  final _rng = Random();

  final Map<String, UdpLink> _links = {};
  final Map<String, Completer<UdpLink>> _connecting = {};
  bool _closed = false;

  int get port => socket.port;

  /// [v6]: socket IPv6 (sem NAT na maioria das operadoras; passa pelo CGNAT).
  static Future<UdpMux> bind({int port = 0, bool v6 = false}) async {
    final any = v6 ? InternetAddress.anyIPv6 : InternetAddress.anyIPv4;
    RawDatagramSocket s;
    try {
      s = await RawDatagramSocket.bind(any, port);
    } catch (_) {
      s = await RawDatagramSocket.bind(any, 0);
    }
    _bigBuffers(s);
    return UdpMux._(s);
  }

  /// Buffers de 2 MB: o padrão (64 KB no Windows) perde pacotes em rajadas.
  static void _bigBuffers(RawDatagramSocket s) {
    final (level, rcv, snd) = Platform.isLinux || Platform.isAndroid ? (1, 8, 7) : (0xffff, 0x1002, 0x1001);
    for (final opt in [rcv, snd]) {
      try {
        s.setRawOption(RawSocketOption.fromInt(level, opt, 2 * 1024 * 1024));
      } catch (_) {}
    }
  }

  static Uint8List roomKey(String code, String password) => Uint8List.fromList(
      hash.sha256.convert(utf8.encode('hubaugusto|v1|${code.toUpperCase()}|$password')).bytes);

  static Uint8List _mac(Uint8List key, String label, Uint8List connId) => Uint8List.fromList(
      hash.Hmac(hash.sha256, key).convert([...utf8.encode(label), ...connId]).bytes.sublist(0, 16));

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a[i] ^ b[i];
    }
    return d == 0;
  }

  /// Pacotes que o sistema não aceitou na hora (buffer de envio cheio):
  /// saem assim que o socket avisar que pode escrever.
  final ListQueue<(List<int>, InternetAddress, int)> _outbox = ListQueue();

  void send(List<int> data, InternetAddress address, int port) {
    if (_closed) return;
    if (dropRate > 0 && _rng.nextDouble() < dropRate) return;
    if (_outbox.isNotEmpty) {
      _outbox.add((data, address, port));
      return;
    }
    try {
      if (socket.send(data, address, port) == 0) {
        _outbox.add((data, address, port));
        socket.writeEventsEnabled = true;
      }
    } catch (_) {}
  }

  void _flush() {
    while (_outbox.isNotEmpty) {
      final (data, address, port) = _outbox.first;
      try {
        if (socket.send(data, address, port) == 0) {
          socket.writeEventsEnabled = true;
          return;
        }
      } catch (_) {}
      _outbox.removeFirst();
    }
  }

  static String _key(InternetAddress a, int port) => '${a.address}:$port';

  void _onEvent(RawSocketEvent e) {
    if (e == RawSocketEvent.write) {
      _flush();
      return;
    }
    if (e != RawSocketEvent.read) return;
    final dg = socket.receive();
    if (dg == null) return;
    final d = dg.data;
    if (d.length < 10 || d[0] != 0xA7) {
      if (onStun != null && isStunPacket(d)) {
        onStun!(dg);
      } else {
        onOther?.call(dg);
      }
      return;
    }
    final type = d[1];
    final connId = Uint8List.fromList(d.sublist(2, 10));
    final k = _key(dg.address, dg.port);
    switch (type) {
      case _T.hello:
        final key = hostKey;
        if (key == null || d.length < 26) return;
        if (!_same(Uint8List.fromList(d.sublist(10, 26)), _mac(key, 'hello', connId))) {
          send([0xA7, _T.reject, ...connId], dg.address, dg.port);
          return;
        }
        var link = _links[k];
        if (link == null || !_same(link.connId, connId)) {
          link?._finish();
          link = UdpLink._(this, dg.address, dg.port, connId, key, initiator: false);
          _links[k] = link;
          onAccept?.call(link);
        }
        send([0xA7, _T.helloAck, ...connId, ..._mac(key, 'ack', connId)], dg.address, dg.port);
      case _T.helloAck:
        final c = _connecting[k];
        final link = _links[k];
        if (c == null || link == null || d.length < 26) return;
        if (!_same(Uint8List.fromList(d.sublist(10, 26)), _mac(link._key, 'ack', connId))) return;
        _connecting.remove(k);
        if (!c.isCompleted) c.complete(link);
      case _T.reject:
        final c = _connecting.remove(k);
        if (c != null && !c.isCompleted) c.completeError(const UdpRejected());
      case _T.punch:
        break; // só abre o caminho no roteador
      default:
        final link = _links[k];
        if (link != null && _same(link.connId, connId)) link._onPacket(type, d);
    }
  }

  /// Abre o caminho no roteador até [address]:[port] (o outro lado também
  /// precisa mandar pacotes para cá ao mesmo tempo).
  void punch(InternetAddress address, int port) => send(const [0xA7, _T.punch, 0, 0, 0, 0, 0, 0, 0, 0], address, port);

  /// Jogador: aperto de mão com o mestre em [address]:[port].
  Future<UdpLink> connect(InternetAddress address, int port, Uint8List key,
      {Duration timeout = const Duration(seconds: 20)}) {
    final k = _key(address, port);
    final connId = Uint8List.fromList(List.generate(8, (_) => _rng.nextInt(256)));
    final link = UdpLink._(this, address, port, connId, key, initiator: true);
    _links[k]?._finish();
    _links[k] = link;
    final c = Completer<UdpLink>();
    _connecting[k] = c;
    final hello = [0xA7, _T.hello, ...connId, ..._mac(key, 'hello', connId)];
    final start = DateTime.now();
    Timer.periodic(const Duration(milliseconds: 250), (t) {
      if (c.isCompleted || _closed) {
        t.cancel();
        return;
      }
      if (DateTime.now().difference(start) > timeout) {
        t.cancel();
        _connecting.remove(k);
        if (_links[k] == link) _links.remove(k);
        c.completeError(TimeoutException('udp'));
        return;
      }
      send(hello, address, port);
    });
    send(hello, address, port);
    return c.future;
  }

  void _remove(UdpLink link) {
    final k = _key(link.address, link.port);
    if (_links[k] == link) _links.remove(k);
  }

  Future<void> close() async {
    for (final l in List.of(_links.values)) {
      await l.close();
    }
    _closed = true;
    socket.close();
  }
}

class UdpRejected implements Exception {
  const UdpRejected();
}

abstract class _T {
  static const hello = 1, helloAck = 2, reject = 3, data = 4, ack = 5, close = 6, punch = 7;
}

/// Canal confiável e criptografado sobre UDP.
class UdpLink implements Link {
  UdpLink._(this._mux, this.address, this.port, this.connId, this._key, {required bool initiator})
      : _sendDir = initiator ? 1 : 2,
        _recvDir = initiator ? 2 : 1 {
    _tick = Timer.periodic(const Duration(milliseconds: 40), (_) => _onTick());
  }

  final UdpMux _mux;
  final InternetAddress address;
  final int port;
  final Uint8List connId;
  final Uint8List _key;
  final int _sendDir, _recvDir;

  static const _segment = 1100; // bytes de dados por pacote (cabe em qualquer rede)
  static const _maxWindow = 512; // pacotes em voo, no máximo
  double _cwnd = 16; // janela atual (cresce enquanto não há perda)
  double _ssthresh = 256;

  static final _aead = Chacha20.poly1305Aead();
  late final SecretKey _secret = SecretKey(_key);
  int _nonceCounter = 0;

  // Envio.
  final ListQueue<Uint8List> _queue = ListQueue();
  int _queueBytes = 0;
  int _nextSeq = 0;
  int _ackedUpTo = 0; // próximo número que o outro lado ainda não confirmou
  final Map<int, _Seg> _inFlight = {};
  int _dupAcks = 0;
  double _srtt = 0.25;
  Duration get _rto => Duration(milliseconds: (_srtt * 2000 + 60).clamp(120, 1200).round());

  // Recebimento.
  int _expected = 0;
  final Map<int, Uint8List> _ooo = {};
  final ListQueue<Uint8List> _rx = ListQueue();
  int _rxLen = 0;
  int? _msgLen;

  DateTime _lastHeard = DateTime.now();
  DateTime _lastSent = DateTime.now();
  late final Timer _tick;
  bool _closed = false;
  final _messages = StreamController<dynamic>.broadcast();
  final List<dynamic> _early = [];

  @override
  String get remote => '${address.address}:$port';

  @override
  Stream<dynamic> get stream {
    // Mensagens que chegaram antes de alguém ouvir não se perdem.
    if (_early.isNotEmpty) {
      final early = List.of(_early);
      _early.clear();
      return Stream<dynamic>.multi((c) {
        for (final m in early) {
          c.add(m);
        }
        final sub = _messages.stream.listen(c.add, onDone: c.close, onError: c.addError);
        c.onCancel = sub.cancel;
      });
    }
    return _messages.stream;
  }

  @override
  bool get isClosed => _closed;

  @override
  void add(String message) {
    if (_closed) return;
    final body = utf8.encode(message);
    final framed = Uint8List(4 + body.length)
      ..buffer.asByteData().setUint32(0, body.length)
      ..setRange(4, 4 + body.length, body);
    for (var i = 0; i < framed.length; i += _segment) {
      _queue.add(Uint8List.sublistView(framed, i, min(i + _segment, framed.length)));
    }
    _queueBytes += framed.length;
    _pump();
  }

  void _pump() {
    while (_queue.isNotEmpty && _nextSeq - _ackedUpTo < min(_cwnd.floor(), _maxWindow)) {
      final data = _queue.removeFirst();
      _queueBytes -= data.length;
      final seg = _Seg(_nextSeq++, data);
      _inFlight[seg.seq] = seg;
      _transmit(seg);
    }
  }

  Future<void> _transmit(_Seg seg) async {
    seg.sentAt = DateTime.now();
    seg.tries++;
    final plain = Uint8List(4 + seg.data.length)
      ..buffer.asByteData().setUint32(0, seg.seq)
      ..setRange(4, 4 + seg.data.length, seg.data);
    await _sendSealed(_T.data, plain);
  }

  Future<void> _sendSealed(int type, Uint8List plain) async {
    if (_closed && type != _T.close) return;
    final nonce = Uint8List(12)
      ..[0] = _sendDir
      ..buffer.asByteData().setUint64(4, _nonceCounter++);
    final box = await _aead.encrypt(plain, secretKey: _secret, nonce: nonce);
    _mux.send([0xA7, type, ...connId, ...nonce, ...box.cipherText, ...box.mac.bytes], address, port);
    _lastSent = DateTime.now();
  }

  Future<Uint8List?> _open(Uint8List d) async {
    if (d.length < 10 + 12 + 16) return null;
    final nonce = d.sublist(10, 22);
    if (nonce[0] != _recvDir) return null;
    try {
      final clear = await _aead.decrypt(
        SecretBox(d.sublist(22, d.length - 16), nonce: nonce, mac: Mac(d.sublist(d.length - 16))),
        secretKey: _secret,
      );
      return Uint8List.fromList(clear);
    } catch (_) {
      return null; // pacote adulterado ou de outra partida
    }
  }

  Future<void> _onPacket(int type, Uint8List d) async {
    final plain = await _open(d);
    if (plain == null || _closed) return;
    _lastHeard = DateTime.now();
    final bd = plain.buffer.asByteData(plain.offsetInBytes);
    switch (type) {
      case _T.data:
        if (plain.length < 4) return;
        final seq = bd.getUint32(0);
        if (seq >= _expected && !_ooo.containsKey(seq)) {
          _ooo[seq] = Uint8List.sublistView(plain, 4);
          while (_ooo.containsKey(_expected)) {
            _deliver(_ooo.remove(_expected)!);
            _expected++;
          }
        }
        await _sendSealed(_T.ack, _ackBody());
      case _T.ack:
        if (plain.length < 4) return;
        final upTo = bd.getUint32(0);
        if (upTo > _ackedUpTo) {
          for (var s = _ackedUpTo; s < upTo; s++) {
            final seg = _inFlight.remove(s);
            if (seg != null && seg.tries == 1) {
              final rtt = DateTime.now().difference(seg.sentAt).inMicroseconds / 1e6;
              _srtt = _srtt * 0.875 + rtt * 0.125;
            }
          }
          final acked = upTo - _ackedUpTo;
          _ackedUpTo = upTo;
          _dupAcks = 0;
          for (var i = 0; i < acked; i++) {
            _cwnd += _cwnd < _ssthresh ? 1 : 1 / _cwnd;
          }
          _sack(bd, plain.length, upTo);
          _pump();
        } else if (upTo == _ackedUpTo && _inFlight.containsKey(upTo)) {
          _sack(bd, plain.length, upTo);
          // Confirmação repetida: o pacote [upTo] se perdeu, reenvia já.
          if (++_dupAcks == 3) {
            _ssthresh = max(8, _cwnd / 2);
            _cwnd = _ssthresh;
            _transmit(_inFlight[upTo]!);
          }
        }
      case _T.close:
        _finish();
    }
  }

  /// Confirmação: até onde chegou em ordem + quais dos 64 seguintes já chegaram.
  Uint8List _ackBody() {
    var bits = 0;
    for (var i = 0; i < 63; i++) {
      if (_ooo.containsKey(_expected + 1 + i)) bits |= 1 << i;
    }
    return Uint8List(12)
      ..buffer.asByteData().setUint32(0, _expected)
      ..buffer.asByteData().setUint64(4, bits);
  }

  void _deliver(Uint8List chunk) {
    _rx.add(chunk);
    _rxLen += chunk.length;
    while (true) {
      if (_msgLen == null) {
        if (_rxLen < 4) return;
        _msgLen = _take(4).buffer.asByteData().getUint32(0);
      }
      if (_rxLen < _msgLen!) return;
      final text = utf8.decode(_take(_msgLen!));
      _msgLen = null;
      if (_messages.hasListener) {
        _messages.add(text);
      } else {
        _early.add(text);
      }
    }
  }

  /// Tira [n] bytes do começo do que chegou (sem copiar tudo a cada pedaço).
  Uint8List _take(int n) {
    final out = Uint8List(n);
    var filled = 0;
    while (filled < n) {
      final head = _rx.removeFirst();
      final need = n - filled;
      if (head.length <= need) {
        out.setRange(filled, filled + head.length, head);
        filled += head.length;
      } else {
        out.setRange(filled, n, head);
        _rx.addFirst(Uint8List.sublistView(head, need));
        filled = n;
      }
    }
    _rxLen -= n;
    return out;
  }

  /// Pacotes que o outro lado já tem fora de ordem saem da fila de reenvio;
  /// os buracos antes deles são reenviados logo (sem esperar o tempo esgotar).
  void _sack(ByteData bd, int length, int upTo) {
    if (length < 12) return;
    final bits = bd.getUint64(4);
    if (bits == 0) return;
    var highest = -1;
    for (var i = 0; i < 63; i++) {
      if (bits & (1 << i) != 0) {
        _inFlight.remove(upTo + 1 + i);
        highest = i;
      }
    }
    final now = DateTime.now();
    final wait = Duration(milliseconds: (_srtt * 1200).clamp(20, 800).round());
    var resent = 0;
    for (var s = upTo; s <= upTo + highest && resent < 16; s++) {
      final seg = _inFlight[s];
      if (seg != null && now.difference(seg.sentAt) > wait) {
        _transmit(seg);
        resent++;
      }
    }
  }

  void _onTick() {
    if (_closed) return;
    final now = DateTime.now();
    // Tempo esgotado: reenvia o mais antigo não confirmado e reduz a janela.
    final oldest = _inFlight[_ackedUpTo];
    if (oldest != null && now.difference(oldest.sentAt) > _rto * min(oldest.tries, 3)) {
      _ssthresh = max(8, _cwnd / 2);
      _cwnd = 8;
      _transmit(oldest);
    }
    // Mantém o caminho aberto no roteador e detecta queda.
    if (now.difference(_lastSent) > const Duration(seconds: 4)) {
      _sendSealed(_T.ack, _ackBody());
    }
    if (now.difference(_lastHeard) > const Duration(seconds: 30)) _finish();
  }

  String get debugState => "next=$_nextSeq acked=$_ackedUpTo cwnd=$_cwnd inflight=${_inFlight.length} queue=${_queue.length} expected=$_expected ooo=${_ooo.length} rx=$_rxLen msg=$_msgLen";

  @override
  int get backlog => _queueBytes + _inFlight.length * _segment;

  void _finish() {
    if (_closed) return;
    _closed = true;
    _tick.cancel();
    _mux._remove(this);
    _messages.close();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    for (var i = 0; i < 3; i++) {
      await _sendSealed(_T.close, Uint8List(0));
    }
    _finish();
  }
}

class _Seg {
  _Seg(this.seq, this.data);
  final int seq;
  final Uint8List data;
  DateTime sentAt = DateTime.now();
  int tries = 0;
}
