import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart';

/// Importa imagens escolhidas pelo usuário para a pasta do app
/// (Documentos/HubAugusto/assets/[folder]), para não depender do arquivo
/// original continuar no lugar.
class ImageStore {
  static Future<String?> pickAndImport(String folder) async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    final path = files.firstOrNull?.path;
    if (path == null) return null;
    return import(path, folder);
  }

  static Future<String> import(String source, String folder) async {
    Directory base;
    try {
      base = await getApplicationDocumentsDirectory();
    } catch (_) {
      base = Directory.systemTemp;
    }
    final dir = Directory(p.join(base.path, 'HubAugusto', 'assets', folder));
    await dir.create(recursive: true);
    final name = '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
        '${Random().nextInt(1 << 16).toRadixString(36)}${p.extension(source)}';
    final dest = p.join(dir.path, name);
    await File(source).copy(dest);
    return dest;
  }

  /// Grava bytes com o SHA-256 no nome (o mesmo arquivo não duplica).
  static Future<String> saveHashed(List<int> bytes, String folder, String extension) async {
    Directory base;
    try {
      base = await getApplicationDocumentsDirectory();
    } catch (_) {
      base = Directory.systemTemp;
    }
    final dir = Directory(p.join(base.path, 'HubAugusto', 'assets', folder));
    await dir.create(recursive: true);
    final dest = p.join(dir.path, '${sha256.convert(bytes)}${extension.toLowerCase()}');
    final f = File(dest);
    if (!f.existsSync() || f.lengthSync() != bytes.length) await f.writeAsBytes(bytes);
    return dest;
  }

  /// Grava bytes recebidos (ex.: imagem enviada por um jogador).
  static Future<String> saveBytes(List<int> bytes, String folder, String extension) async {
    Directory base;
    try {
      base = await getApplicationDocumentsDirectory();
    } catch (_) {
      base = Directory.systemTemp;
    }
    final dir = Directory(p.join(base.path, 'HubAugusto', 'assets', folder));
    await dir.create(recursive: true);
    final dest = p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}$extension');
    await File(dest).writeAsBytes(bytes);
    return dest;
  }
}
