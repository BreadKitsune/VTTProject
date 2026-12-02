import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Cliente UPnP mínimo (IGD): pede ao roteador para encaminhar uma porta TCP
/// para este computador e descobre o IP público. Assim o mestre não precisa
/// configurar "port forwarding" à mão nem usar Hamachi, quando o roteador
/// tem UPnP ligado.
class UpnpPortMapper {
  UpnpPortMapper._(this._controlUrl, this._serviceType, this.localIp);

  final Uri _controlUrl;
  final String _serviceType;

  /// IP deste computador na rede do roteador.
  final String localIp;

  static const _searchTargets = [
    'urn:schemas-upnp-org:device:InternetGatewayDevice:1',
    'urn:schemas-upnp-org:device:InternetGatewayDevice:2',
    'urn:schemas-upnp-org:service:WANIPConnection:1',
    'urn:schemas-upnp-org:service:WANPPPConnection:1',
  ];

  /// Procura o roteador na rede local (SSDP). Null se nenhum responder.
  static Future<UpnpPortMapper?> discover({Duration timeout = const Duration(seconds: 3)}) async {
    final locations = <String>{};
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    } catch (_) {
      return null;
    }
    final group = InternetAddress('239.255.255.250');
    final sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg == null) return;
      final text = utf8.decode(dg.data, allowMalformed: true);
      final m = RegExp(r'^location:\s*(\S+)', caseSensitive: false, multiLine: true).firstMatch(text);
      if (m != null) locations.add(m.group(1)!.trim());
    });
    for (var round = 0; round < 2; round++) {
      for (final st in _searchTargets) {
        final msg = 'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: $st\r\n\r\n';
        try {
          socket.send(utf8.encode(msg), group, 1900);
        } catch (_) {}
      }
      await Future<void>.delayed(Duration(milliseconds: timeout.inMilliseconds ~/ 2));
    }
    await sub.cancel();
    socket.close();

    for (final loc in locations) {
      final mapper = await _fromDescription(loc);
      if (mapper != null) return mapper;
    }
    return null;
  }

  static Future<UpnpPortMapper?> _fromDescription(String location) async {
    try {
      final uri = Uri.parse(location);
      final xml = await _get(uri);
      if (xml == null) return null;
      // Procura o serviço de conexão WAN (IP ou PPP) e a URL de controle dele.
      final services = RegExp(r'<service>(.*?)</service>', dotAll: true).allMatches(xml);
      for (final s in services) {
        final body = s.group(1)!;
        final type = RegExp(r'<serviceType>\s*(.*?)\s*</serviceType>').firstMatch(body)?.group(1) ?? '';
        if (!type.contains('WANIPConnection') && !type.contains('WANPPPConnection')) continue;
        final control = RegExp(r'<controlURL>\s*(.*?)\s*</controlURL>').firstMatch(body)?.group(1);
        if (control == null) continue;
        final base = RegExp(r'<URLBase>\s*(.*?)\s*</URLBase>').firstMatch(xml)?.group(1);
        final controlUrl = Uri.parse(base?.isNotEmpty == true ? base! : location).resolve(control);
        // IP local: o endereço que este computador usa para falar com o roteador.
        final probe = await Socket.connect(uri.host, uri.port, timeout: const Duration(seconds: 2));
        final local = probe.address.address;
        probe.destroy();
        return UpnpPortMapper._(controlUrl, type, local);
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> _get(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 3));
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return null;
      return await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 3));
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _soap(String action, Map<String, String> args) async {
    final params = args.entries.map((e) => '<${e.key}>${_escape(e.value)}</${e.key}>').join();
    final body = '<?xml version="1.0"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body><u:$action xmlns:u="$_serviceType">$params</u:$action></s:Body></s:Envelope>';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.postUrl(_controlUrl).timeout(const Duration(seconds: 3));
      req.headers.set('Content-Type', 'text/xml; charset="utf-8"');
      req.headers.set('SOAPAction', '"$_serviceType#$action"');
      req.add(utf8.encode(body));
      final res = await req.close().timeout(const Duration(seconds: 4));
      final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 4));
      return res.statusCode == 200 ? text : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static String _escape(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

  /// Encaminha [port] (TCP) do roteador para este computador.
  Future<bool> addPortMapping(int port, {String description = 'Hub Augusto VTT'}) async {
    // Alguns roteadores recusam concessão infinita (0); tenta 0 e depois 2 horas.
    for (final lease in const ['0', '7200']) {
      final r = await _soap('AddPortMapping', {
        'NewRemoteHost': '',
        'NewExternalPort': '$port',
        'NewProtocol': 'TCP',
        'NewInternalPort': '$port',
        'NewInternalClient': localIp,
        'NewEnabled': '1',
        'NewPortMappingDescription': description,
        'NewLeaseDuration': lease,
      });
      if (r != null) return true;
    }
    return false;
  }

  Future<void> deletePortMapping(int port) async {
    await _soap('DeletePortMapping', {'NewRemoteHost': '', 'NewExternalPort': '$port', 'NewProtocol': 'TCP'});
  }

  /// IP público informado pelo roteador.
  Future<String?> externalIp() async {
    final r = await _soap('GetExternalIPAddress', const {});
    if (r == null) return null;
    final ip = RegExp(r'<NewExternalIPAddress>\s*(.*?)\s*</NewExternalIPAddress>').firstMatch(r)?.group(1);
    return ip == null || ip.isEmpty ? null : ip;
  }
}

/// IP privado (rede local/CGNAT): o roteador não está ligado direto na internet.
bool isPrivateIPv4(String ip) {
  final p = ip.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.any((x) => x == null)) return false;
  final a = p[0]!, b = p[1]!;
  return a == 10 ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168) ||
      (a == 100 && b >= 64 && b <= 127) || // CGNAT da operadora
      a == 127 ||
      (a == 169 && b == 254);
}
