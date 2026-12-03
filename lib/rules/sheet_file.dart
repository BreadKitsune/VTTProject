import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'character.dart';

/// Arquivo de ficha (.hubsheet.json): a ficha inteira, o sistema dela e as
/// imagens (token e retrato) embutidas, para abrir em outro computador.
class SheetFile {
  static const format = 'hub-augusto-sheet';
  static const version = 1;

  static String encode(Character c, String systemId) {
    String? image(String? path) {
      if (path == null) return null;
      final f = File(path);
      if (!f.existsSync()) return null;
      return base64Encode(f.readAsBytesSync());
    }

    return jsonEncode({
      'format': format,
      'version': version,
      'systemId': systemId,
      'character': c.toJson(),
      'images': {
        if (image(c.tokenImage) case final t?) 'token': {'ext': p.extension(c.tokenImage!), 'data': t},
        if (image(c.portraitImage) case final t?) 'portrait': {'ext': p.extension(c.portraitImage!), 'data': t},
      },
    });
  }

  /// Lê um arquivo de ficha. [saveImage] grava os bytes de uma imagem e
  /// devolve o caminho local. A ficha recebe um id novo.
  static Future<({Character character, String systemId})> decode(
    String text,
    Future<String> Function(List<int> bytes, String ext) saveImage,
  ) async {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (j['format'] != format) throw const FormatException('not a sheet');
    final data = Map<String, dynamic>.from(j['character'] as Map)..['id'] = Character.newId();
    final c = Character.fromJson(data);
    final images = (j['images'] as Map?) ?? const {};
    Future<String?> img(String key) async {
      final m = images[key];
      if (m is! Map) return null;
      return saveImage(base64Decode('${m['data']}'), '${m['ext'] ?? '.png'}');
    }

    c.tokenImage = await img('token');
    c.portraitImage = await img('portrait');
    return (character: c, systemId: '${j['systemId'] ?? ''}');
  }
}
