import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:hub_augusto_vtt/core/image_resize.dart';
import 'package:hub_augusto_vtt/core/image_store.dart';

Future<Uint8List> png(int w, int h) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFF884422));
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  testWidgets('imagem grande demais é reduzida ao limite do tipo; dentro do limite fica igual', (tester) async {
    await tester.runAsync(() async {
      final big = await png(3000, 1500);
      expect(await imageSize(big), (3000, 1500));
      // Retrato: até 1536 px.
      final shrunk = await ImageStore.fitImage(big, maxSide: ImageStore.maxSideFor('characters'), maxBytes: ImageStore.maxImageBytes);
      expect(shrunk, isNotNull);
      expect(await imageSize(shrunk!), (1536, 768));
      // Versão leve: opaca vira JPEG, reduzida e bem menor que o PNG.
      final light = compactImageSync(big, ImageStore.maxSideFor('tokens'));
      expect(light, isNotNull);
      expect(light!.$2, '.jpg');
      expect(await imageSize(light.$1), (1024, 512));
      // Com transparência continua PNG; já pequena e leve, fica a original.
      final tiny = await png(8, 8);
      expect(compactImageSync(tiny, 1024), isNull);
      // Importada com fundo transparente e grande: reduz e mantém o alfa
      // (PNG RGBA, cantos transparentes e borda semitransparente intacta).
      final t = im.Image(width: 2400, height: 2400, numChannels: 4);
      for (final p in t) {
        final d = ((p.x - 1200) * (p.x - 1200) + (p.y - 1200) * (p.y - 1200));
        p
          ..r = 30
          ..g = 140
          ..b = 40
          ..a = d < 900 * 900 ? 255 : (d < 1000 * 1000 ? 128 : 0);
      }
      final lt = compactImageSync(im.encodePng(t), 1024);
      expect(lt, isNotNull);
      expect(lt!.$2, '.png');
      final back = im.decodePng(lt.$1)!;
      expect(back.width, 1024);
      expect(back.getPixel(0, 0).a, 0);
      expect(back.getPixel(512, 512).a, 255);
      expect(back.getPixel(512, 512 - 405).a, inInclusiveRange(100, 160));
      // Mapa: 3000 px cabe (limite 8192), não mexe.
      expect(await ImageStore.fitImage(big, maxSide: ImageStore.maxSideFor('maps'), maxBytes: ImageStore.maxImageBytes), isNull);
      // Não é imagem: não mexe.
      expect(await ImageStore.fitImage(Uint8List.fromList([1, 2, 3]), maxSide: 100, maxBytes: 10), isNull);
    });
  });
}
