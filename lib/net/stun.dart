/// Descoberta do endereço público (IPv4:porta) pelo STUN (RFC 5389), em
/// vários servidores gratuitos ao mesmo tempo (José, 31/12). O endereço vai
/// ao outro lado pelo servidor reserva e os dois abrem o caminho UDP direto
/// juntos, sem depender da DHT.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'udp_link.dart';

/// Servidores STUN públicos e gratuitos (sem conta).
const stunServers = [
  ('stun.l.google.com', 19302),
  ('stun1.l.google.com', 19302),
  ('stun.cloudflare.com', 3478),
  ('global.stun.twilio.com', 3478),
  ('stun.nextcloud.com', 3478),
];

const _cookie = 0x2112A442;

/// É uma resposta STUN (o UdpMux entrega a [UdpMux.onStun]).
bool isStunPacket(Uint8List d) =>
    d.length >= 20 && d[0] == 0x01 && d[1] == 0x01 && ByteData.sublistView(d).getUint32(4) == _cookie;

/// Pede o endereço público a todos os servidores; devolve o primeiro que
/// responder (null em [timeout]).
Future<(String, int)?> stunMapped(UdpMux mux, {Duration timeout = const Duration(seconds: 3), List<(String, int)> servers = stunServers}) async {
  final rng = Random.secure();
  final tid = Uint8List.fromList(List.generate(12, (_) => rng.nextInt(256)));
  final req = Uint8List(20);
  ByteData.sublistView(req)
    ..setUint16(0, 0x0001)
    ..setUint16(2, 0)
    ..setUint32(4, _cookie);
  req.setRange(8, 20, tid);
  final done = Completer<(String, int)?>();
  mux.onStun = (dg) {
    final got = parseStunResponse(dg.data, tid);
    if (got != null && !done.isCompleted) done.complete(got);
  };
  for (final (host, port) in servers) {
    unawaited(() async {
      try {
        final addrs = await InternetAddress.lookup(host, type: InternetAddressType.IPv4).timeout(timeout);
        // Duas vezes: o primeiro pacote pode se perder.
        for (var i = 0; i < 2 && !done.isCompleted && addrs.isNotEmpty; i++) {
          mux.send(req, addrs.first, port);
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
      } catch (_) {}
    }());
  }
  final r = await done.future.timeout(timeout, onTimeout: () => null);
  mux.onStun = null;
  return r;
}

/// Lê o XOR-MAPPED-ADDRESS (ou MAPPED-ADDRESS) de uma resposta com [tid].
(String, int)? parseStunResponse(Uint8List d, Uint8List tid) {
  if (!isStunPacket(d)) return null;
  for (var i = 0; i < 12; i++) {
    if (d[8 + i] != tid[i]) return null;
  }
  final b = ByteData.sublistView(d);
  final len = b.getUint16(2);
  var p = 20;
  while (p + 4 <= 20 + len && p + 4 <= d.length) {
    final type = b.getUint16(p);
    final alen = b.getUint16(p + 2);
    final v = p + 4;
    if (v + alen > d.length) break;
    if ((type == 0x0020 || type == 0x0001) && alen >= 8 && d[v + 1] == 0x01) {
      final xor = type == 0x0020;
      final port = b.getUint16(v + 2) ^ (xor ? _cookie >> 16 : 0);
      final ip = [for (var i = 0; i < 4; i++) d[v + 4 + i] ^ (xor ? (_cookie >> (24 - 8 * i)) & 0xff : 0)].join('.');
      return (ip, port);
    }
    p = v + ((alen + 3) & ~3);
  }
  return null;
}

/// Candidatos "ip:porta" (IPv4) que o outro lado mandou (no máximo 3).
List<(InternetAddress, int)> parseUdpCandidates(Object? raw) => [
      if (raw is List)
        for (final c in raw.take(3))
          if ('$c'.split(':') case [final ip, final port])
            if ((InternetAddress.tryParse(ip), int.tryParse(port)) case (final InternetAddress a, final int p)
                when a.type == InternetAddressType.IPv4 && p > 0 && p < 65536)
              (a, p),
    ];
