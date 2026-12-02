import 'dart:convert';
import 'dart:io';

/// Dados de login do último servidor (nome, código, senha e endereço), num
/// arquivo temporário que só vale enquanto o app está aberto: é apagado ao
/// fechar o app e, por garantia, ao abrir (caso o app tenha sido encerrado à força).
class LastServer {
  static File get _file => File('${Directory.systemTemp.path}${Platform.pathSeparator}HubAugusto${Platform.pathSeparator}last_server.json');

  static Map<String, String>? load() {
    try {
      final f = _file;
      if (!f.existsSync()) return null;
      final m = jsonDecode(f.readAsStringSync()) as Map;
      return {for (final e in m.entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return null;
    }
  }

  static void save({required String name, required String code, required String password, required String address}) {
    try {
      final f = _file;
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(jsonEncode({'name': name, 'code': code, 'password': password, 'address': address}));
    } catch (_) {}
  }

  static void clear() {
    try {
      final f = _file;
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}
