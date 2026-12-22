import 'dart:typed_data';
import 'dart:ui' as ui;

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
