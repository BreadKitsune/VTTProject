import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../../table/map_layers.dart';

/// Texturas dos tiles (assets/tiles), carregadas sob demanda. Avisa quem
/// estiver ouvindo quando uma textura termina de carregar (a mesa redesenha).
class TileTextures extends ChangeNotifier {
  TileTextures._();
  static final instance = TileTextures._();

  final Map<String, ui.Image> _images = {};
  final Set<String> _loading = {};

  /// Quantas texturas já carregaram (muda a imagem em cache da mesa).
  int get loaded => _images.length;

  ui.Image? image(String id) {
    final img = _images[id];
    if (img != null) return img;
    if (id == spaceTile) return null;
    if (_loading.add(id)) _load(id);
    return null;
  }

  Future<void> _load(String id) async {
    final def = tileDef(id);
    if (def == null) return;
    try {
      final data = await rootBundle.load(def.asset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      _images[id] = frame.image;
      notifyListeners();
    } catch (_) {
      // Sem a textura: fica a cor média do tile.
    }
  }

  /// Pincel com a textura repetida. [world] = tamanho (px do mapa) que uma
  /// cópia da textura ocupa. Sem textura carregada: cor média.
  Paint paint(String id, {double world = 96, double opacity = 1}) {
    final p = Paint()..isAntiAlias = true;
    final img = image(id);
    final def = tileDef(id);
    if (img == null) {
      p.color = Color(def?.color ?? 0xFF777777).withValues(alpha: opacity);
      return p;
    }
    final s = world / img.width;
    p.shader = ImageShader(img, TileMode.repeated, TileMode.repeated,
        Matrix4.diagonal3Values(s, s, 1).storage, filterQuality: FilterQuality.medium);
    if (opacity < 1) p.color = Colors.white.withValues(alpha: opacity);
    return p;
  }
}

/// Miniatura de um tile (lista do editor).
class TileSwatch extends StatelessWidget {
  const TileSwatch(this.id, {super.key, this.size = 34});
  final String id;
  final double size;

  @override
  Widget build(BuildContext context) {
    final def = tileDef(id);
    if (id == spaceTile) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(width: size, height: size, child: CustomPaint(painter: _StarsSwatch())),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: size,
        height: size,
        child: def == null
            ? const ColoredBox(color: Color(0xFF14111A))
            : Image.asset(def.asset, fit: BoxFit.cover, filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => ColoredBox(color: Color(def.color))),
      ),
    );
  }
}

class _StarsSwatch extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF070814));
    final rnd = Random(7);
    for (var i = 0; i < 14; i++) {
      canvas.drawCircle(Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
          0.5 + rnd.nextDouble() * 1.1, Paint()..color = Colors.white.withValues(alpha: 0.4 + rnd.nextDouble() * 0.6));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
