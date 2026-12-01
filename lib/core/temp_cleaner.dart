import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Arquivos temporários do app: cópias de partidas de outros mestres
/// (multiplayer), imagens recebidas e saves remotos. Nada da sua campanha
/// (saves e imagens próprias ficam em Documentos/HubAugusto) é apagado.
class TempCleaner {
  static Future<List<Directory>> _dirs() async {
    final out = <Directory>[];
    try {
      final tmp = await getTemporaryDirectory();
      out.add(Directory(p.join(tmp.path, 'HubAugusto')));
    } catch (_) {}
    out.add(Directory(p.join(Directory.systemTemp.path, 'HubAugusto')));
    return out;
  }

  /// Tamanho atual dos temporários, em bytes.
  static Future<int> size() async {
    var total = 0;
    for (final d in await _dirs()) {
      if (!await d.exists()) continue;
      await for (final e in d.list(recursive: true, followLinks: false)) {
        if (e is File) {
          try {
            total += await e.length();
          } catch (_) {}
        }
      }
    }
    return total;
  }

  /// Apaga os temporários e devolve quantos bytes foram liberados.
  static Future<int> clean() async {
    final before = await size();
    for (final d in await _dirs()) {
      try {
        if (await d.exists()) await d.delete(recursive: true);
      } catch (_) {
        // Arquivo em uso (ex.: partida aberta em outra janela): fica para a próxima.
      }
    }
    return before - await size();
  }

  static String format(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}
