import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart';

import 'image_resize.dart';

/// Importa imagens escolhidas pelo usuário para a pasta do app
/// (Documentos/HubAugusto/assets/[folder]), para não depender do arquivo
/// original continuar no lugar.
class ImageStore {
  static Future<String?> pickAndImport(String folder) async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    final path = files.firstOrNull?.path;
    if (path == null) return null;
    return importImage(path, folder);
  }

  /// Maior lado aceito, por tipo de imagem (José, 23/12): mapas e mapa-mundi
  /// grandes cabem; retratos e tokens não precisam de mais que isso.
  static int maxSideFor(String folder) => switch (folder) {
        'maps' || 'world' => 8192,
        'characters' => 1536,
        'tokens' => 1024,
        _ => 4096,
      };

  /// Maior arquivo de imagem guardado (o multiplayer manda para todos).
  static const maxImageBytes = 24 * 1024 * 1024;

  /// Importa uma imagem no tamanho máximo do tipo e já leve: reencodada
  /// (JPEG sem transparência, PNG compactado com ela). Se a original for
  /// menor, ela é copiada como está.
  static Future<String> importImage(String source, String folder) async {
    try {
      final out = await compact(await File(source).readAsBytes(), maxSide: maxSideFor(folder));
      if (out != null) return await saveBytes(out.$1, folder, out.$2);
    } catch (_) {}
    return import(source, folder);
  }

  /// Versão leve (fora da tela); null = manter a original.
  static Future<(Uint8List, String)?> compact(Uint8List bytes, {required int maxSide}) async {
    try {
      return await Isolate.run(() => compactImageSync(bytes, maxSide, maxBytes: maxImageBytes));
    } catch (_) {
      return null;
    }
  }

  /// Null: a imagem já cabe (ou não é imagem); senão, a versão reduzida em PNG.
  static Future<Uint8List?> fitImage(Uint8List bytes, {required int maxSide, required int maxBytes}) async {
    final size = await imageSize(bytes);
    if (size == null) return null;
    final side = max(size.$1, size.$2);
    if (side <= maxSide && bytes.length <= maxBytes) return null;
    var target = min(side, maxSide);
    for (var i = 0; i < 4; i++) {
      final out = await resizeToPng(bytes, max: target);
      if (out == null) return null;
      if (out.length <= maxBytes || target <= 1024) return out;
      target = (target * 0.75).round();
    }
    return null;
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
