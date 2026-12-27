import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

/// Largura e altura de uma imagem (null se não for imagem).
Future<(int, int)?> imageSize(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final desc = await ui.ImageDescriptor.encoded(buffer);
    final size = (desc.width, desc.height);
    desc.dispose();
    buffer.dispose();
    return size;
  } catch (_) {
    return null;
  }
}

/// Reduz uma imagem (PNG, JPG, WebP...) para caber em [max] px no lado
/// maior, sem distorcer, e devolve em PNG. Imagens menores ficam como estão
/// (só convertidas). Null se o arquivo não for uma imagem.
Future<Uint8List?> resizeToPng(Uint8List bytes, {int max = 512}) async {
  try {
    final probe = await ui.instantiateImageCodec(bytes);
    final first = (await probe.getNextFrame()).image;
    final w = first.width, h = first.height;
    first.dispose();
    probe.dispose();
    final scale = w >= h ? max / w : max / h;
    final codec = scale >= 1
        ? await ui.instantiateImageCodec(bytes)
        : await ui.instantiateImageCodec(
            bytes,
            targetWidth: w >= h ? max : null,
            targetHeight: w >= h ? null : max,
          );
    final img = (await codec.getNextFrame()).image;
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    codec.dispose();
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Versão leve de uma imagem (roda fora da tela, num isolate): reduz para
/// caber em [maxSide] px e reencoda. Sem transparência vira JPEG (qualidade
/// 85), muito menor que PNG em fotos, mapas e retratos; com transparência
/// fica PNG compactado. Devolve os bytes e a extensão, ou null quando a
/// original já é a menor (ou não é imagem).
(Uint8List, String)? compactImageSync(Uint8List bytes, int maxSide, {int maxBytes = 24 * 1024 * 1024}) {
  img.Image? im;
  try {
    im = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (im == null) return null;
  if (im.numFrames > 1) im = im.frames.first; // GIF animado: só o 1º quadro
  final side = math.max(im.width, im.height);
  final resized = side > maxSide;
  var target = math.min(side, maxSide);
  final opaque = !im.hasAlpha || _allOpaque(im);
  for (var i = 0; i < 5; i++) {
    final scaled = target < side
        ? (im.width >= im.height
            ? img.copyResize(im, width: target, interpolation: img.Interpolation.average)
            : img.copyResize(im, height: target, interpolation: img.Interpolation.average))
        : im;
    final out = opaque
        ? img.encodeJpg(scaled.hasAlpha ? scaled.convert(numChannels: 3) : scaled, quality: 85)
        : img.encodePng(scaled, level: 6);
    if (out.length <= maxBytes || target <= 1024) {
      if (!resized && out.length >= bytes.length) return null; // a original já é menor
      return (out, opaque ? '.jpg' : '.png');
    }
    target = (target * 0.75).round();
  }
  return null;
}

bool _allOpaque(img.Image im) {
  for (final p in im) {
    if (p.a < p.maxChannelValue) return false;
  }
  return true;
}
