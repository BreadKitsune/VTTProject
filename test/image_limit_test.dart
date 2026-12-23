import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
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
      // Retrato/token: até 2048 px.
      final shrunk = await ImageStore.fitImage(big, maxSide: ImageStore.maxSideFor('characters'), maxBytes: ImageStore.maxImageBytes);
      expect(shrunk, isNotNull);
      expect(await imageSize(shrunk!), (2048, 1024));
      // Mapa: 3000 px cabe (limite 8192), não mexe.
      expect(await ImageStore.fitImage(big, maxSide: ImageStore.maxSideFor('maps'), maxBytes: ImageStore.maxImageBytes), isNull);
      // Não é imagem: não mexe.
      expect(await ImageStore.fitImage(Uint8List.fromList([1, 2, 3]), maxSide: 100, maxBytes: 10), isNull);
    });
  });
}
