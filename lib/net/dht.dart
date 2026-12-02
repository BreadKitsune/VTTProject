import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;

import 'udp_link.dart';

/// Cliente mínimo da DHT pública do BitTorrent (BEP 5), usada só como "lista
/// telefônica": o mestre se anuncia com uma chave derivada do código da
/// partida e os jogadores encontram o endereço externo dele (e vice-versa).
/// Nenhum dado da partida passa pela DHT.
///
/// Usa o mesmo socket UDP do túnel ([UdpMux]): assim o endereço anunciado é
/// exatamente a porta que o roteador abriu para o túnel.
class DhtNode {
  DhtNode(this.mux) {
    mux.onOther = _onDatagram;
  }

  final UdpMux mux;
  final Uint8List id = Uint8List.fromList(List.generate(20, (_) => Random.secure().nextInt(256)));
  final _pending = <String, Completer<Map<String, dynamic>>>{};
  int _tid = Random().nextInt(65535);

  static const bootstrap = [
    ('router.bittorrent.com', 6881),
    ('dht.transmissionbt.com', 6881),
    ('router.utorrent.com', 6881),
    ('dht.libtorrent.org', 25401),
    ('dht.aelitis.com', 6881),
  ];

  /// Chave da partida na DHT (20 bytes).
  static Uint8List roomHash(String code) =>
      Uint8List.fromList(hash.sha1.convert(utf8.encode('hubaugusto-room|v1|${code.toUpperCase()}')).bytes);

  // ---------------------------------------------------------------- bencode

  static List<int> encode(Object? v) {
    final out = BytesBuilder();
    void w(Object? x) {
      if (x is int) {
        out.add(utf8.encode('i${x}e'));
      } else if (x is String) {
        final b = utf8.encode(x);
        out.add(utf8.encode('${b.length}:'));
        out.add(b);
      } else if (x is Uint8List) {
        out.add(utf8.encode('${x.length}:'));
        out.add(x);
      } else if (x is List) {
        out.addByte(0x6c);
        x.forEach(w);
        out.addByte(0x65);
      } else if (x is Map) {
        out.addByte(0x64);
        final keys = x.keys.map((k) => '$k').toList()..sort();
        for (final k in keys) {
          w(k);
          w(x[k]);
        }
        out.addByte(0x65);
      }
    }

    w(v);
    return out.takeBytes();
  }

  /// Decodifica bencode; textos ficam como Uint8List (podem ser binários).
  static Object? decode(Uint8List data) {
    var i = 0;
    Object? r() {
      final c = data[i];
      if (c == 0x69) {
        // i<n>e
        final end = data.indexOf(0x65, i);
        final n = int.parse(ascii.decode(data.sublist(i + 1, end)));
        i = end + 1;
        return n;
      }
      if (c == 0x6c) {
        i++;
        final l = <Object?>[];
        while (data[i] != 0x65) {
          l.add(r());
        }
        i++;
        return l;
      }
      if (c == 0x64) {
        i++;
        final m = <String, Object?>{};
        while (data[i] != 0x65) {
          final k = r() as Uint8List;
          m[latin1.decode(k)] = r();
        }
        i++;
        return m;
      }
      final colon = data.indexOf(0x3a, i);
      final len = int.parse(ascii.decode(data.sublist(i, colon)));
      final s = Uint8List.sublistView(data, colon + 1, colon + 1 + len);
      i = colon + 1 + len;
      return s;
    }

    return r();
  }

  // ---------------------------------------------------------------- KRPC

  void _onDatagram(Datagram dg) {
    if (dg.data.isEmpty || dg.data[0] != 0x64) return;
    Map<String, Object?> m;
    try {
      m = decode(dg.data) as Map<String, Object?>;
    } catch (_) {
      return;
    }
    final y = m['y'] is Uint8List ? latin1.decode(m['y'] as Uint8List) : '';
    final t = m['t'] is Uint8List ? latin1.decode(m['t'] as Uint8List) : '';
    if (y == 'r' || y == 'e') {
      final c = _pending.remove(t);
      if (c != null && !c.isCompleted) {
        c.complete({'r': m['r'], 'e': m['e'], 'from': dg.address, 'port': dg.port});
      }
    } else if (y == 'q') {
      // Responde o básico para ser um nó educado (ping/find_node/get_peers).
      final q = m['q'] is Uint8List ? latin1.decode(m['q'] as Uint8List) : '';
      final reply = <String, Object?>{'id': id};
      if (q == 'find_node' || q == 'get_peers') {
        reply['nodes'] = Uint8List(0);
        if (q == 'get_peers') reply['token'] = Uint8List.fromList([1, 2, 3, 4]);
      }
      mux.send(encode({'t': m['t'], 'y': 'r', 'r': reply}), dg.address, dg.port);
    }
  }

  Future<Map<String, dynamic>?> _query(InternetAddress addr, int port, String q, Map<String, Object?> args,
      {Duration timeout = const Duration(milliseconds: 1500)}) async {
    _tid = (_tid + 1) & 0xffff;
    final t = String.fromCharCodes([_tid >> 8, _tid & 0xff]);
    final c = Completer<Map<String, dynamic>>();
    _pending[t] = c;
    mux.send(encode({'t': latin1.encode(t), 'y': 'q', 'q': q, 'a': {'id': id, ...args}}), addr, port);
    try {
      final res = await c.future.timeout(timeout);
      return res['r'] is Map ? res : null;
    } catch (_) {
      _pending.remove(t);
      return null;
    }
  }

  static List<_Node> _nodes(Object? compact) {
    if (compact is! Uint8List) return const [];
    final out = <_Node>[];
    for (var i = 0; i + 26 <= compact.length; i += 26) {
      final ip = InternetAddress.fromRawAddress(Uint8List.fromList(compact.sublist(i + 20, i + 24)));
      final port = (compact[i + 24] << 8) | compact[i + 25];
      if (port == 0) continue;
      out.add(_Node(Uint8List.fromList(compact.sublist(i, i + 20)), ip, port));
    }
    return out;
  }

  static List<(InternetAddress, int)> _peers(Object? values) {
    if (values is! List) return const [];
    final out = <(InternetAddress, int)>[];
    for (final v in values) {
      if (v is Uint8List && v.length == 6) {
        final port = (v[4] << 8) | v[5];
        // Portas baixas são lixo de nós quebrados (o app nunca usa < 1024).
        if (port >= 1024) out.add((InternetAddress.fromRawAddress(Uint8List.fromList(v.sublist(0, 4))), port));
      }
    }
    return out;
  }

  static int _cmp(Uint8List a, Uint8List b, Uint8List target) {
    for (var i = 0; i < 20; i++) {
      final da = a[i] ^ target[i], db = b[i] ^ target[i];
      if (da != db) return da - db;
    }
    return 0;
  }

  final List<_Node> _seeds = [];

  Future<List<_Node>> _bootstrapNodes() async {
    if (_seeds.isNotEmpty) return _seeds;
    for (final (host, port) in bootstrap) {
      try {
        final addrs = await InternetAddress.lookup(host, type: InternetAddressType.IPv4).timeout(const Duration(seconds: 3));
        for (final a in addrs.take(2)) {
          _seeds.add(_Node(null, a, port));
        }
      } catch (_) {}
    }
    return _seeds;
  }

  /// Nós mais próximos da chave que responderam (com o token para anunciar).
  final Map<String, _Node> _closest = {};

  /// Busca iterativa: devolve os endereços anunciados na chave [infoHash].
  Future<Set<(InternetAddress, int)>> lookup(Uint8List infoHash, {Duration budget = const Duration(seconds: 8)}) async {
    final found = <(InternetAddress, int)>{};
    final queried = <String>{};
    final candidates = <_Node>[...await _bootstrapNodes()];
    final responded = <_Node>[];
    final deadline = DateTime.now().add(budget);
    while (DateTime.now().isBefore(deadline)) {
      candidates.sort((a, b) => a.id == null ? -1 : (b.id == null ? 1 : _cmp(a.id!, b.id!, infoHash)));
      final batch = candidates.where((n) => !queried.contains(n.key)).take(8).toList();
      if (batch.isEmpty) break;
      for (final n in batch) {
        queried.add(n.key);
      }
      final results = await Future.wait(batch.map((n) async {
        final r = await _query(n.address, n.port, 'get_peers', {'info_hash': infoHash});
        return (n, r);
      }));
      for (final (n, r) in results) {
        if (r == null) continue;
        final body = r['r'] as Map;
        final nid = body['id'];
        final node = _Node(nid is Uint8List && nid.length == 20 ? Uint8List.fromList(nid) : n.id, n.address, n.port)
          ..token = body['token'] is Uint8List ? Uint8List.fromList(body['token'] as Uint8List) : null;
        if (node.id != null) responded.add(node);
        found.addAll(_peers(body['values']));
        for (final c in _nodes(body['nodes'])) {
          if (!queried.contains(c.key)) candidates.add(c);
        }
      }
      // Convergiu: os 8 mais próximos que responderam já foram consultados e
      // não apareceu ninguém mais perto.
      if (responded.length >= 8) {
        responded.sort((a, b) => _cmp(a.id!, b.id!, infoHash));
        final best = responded.take(8).map((n) => n.key).toSet();
        final closerPending = candidates.any((c) =>
            c.id != null && !queried.contains(c.key) && _cmp(c.id!, responded[min(7, responded.length - 1)].id!, infoHash) < 0);
        if (best.every(queried.contains) && !closerPending) break;
      }
    }
    responded.sort((a, b) => _cmp(a.id!, b.id!, infoHash));
    _closest
      ..clear()
      ..addEntries(responded.take(12).map((n) => MapEntry(n.key, n)));
    return found;
  }

  /// Anuncia este computador na chave (porta implícita: a que o roteador abriu).
  Future<int> announce(Uint8List infoHash) async {
    if (_closest.isEmpty) await lookup(infoHash);
    final r = await Future.wait(_closest.values.where((n) => n.token != null).map((n) => _query(n.address, n.port, 'announce_peer', {
          'info_hash': infoHash,
          'port': mux.port,
          'implied_port': 1,
          'token': n.token,
        })));
    return r.whereType<Map>().length;
  }

  /// Pergunta de novo só aos nós mais próximos (barato, para ver quem chegou).
  Future<Set<(InternetAddress, int)>> refresh(Uint8List infoHash) async {
    if (_closest.isEmpty) return lookup(infoHash);
    final found = <(InternetAddress, int)>{};
    final results = await Future.wait(
        _closest.values.map((n) => _query(n.address, n.port, 'get_peers', {'info_hash': infoHash})));
    for (final r in results) {
      if (r == null) continue;
      final body = r['r'] as Map;
      found.addAll(_peers(body['values']));
    }
    return found;
  }
}

class _Node {
  _Node(this.id, this.address, this.port);
  final Uint8List? id;
  final InternetAddress address;
  final int port;
  Uint8List? token;
  String get key => '${address.address}:$port';
}
