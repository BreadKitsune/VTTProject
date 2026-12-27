// Reduz as imagens de ../Assets para os assets do app (ferramenta de
// desenvolvimento): redimensiona para o maior lado pedido e grava PNG com
// paleta de 256 cores (com transparência), bem mais leve que o original.
//
// Uso: dart run tool/shrink_assets.dart <origem> <destino> <maiorLado> [quantizar=1]
//  ou: dart run tool/shrink_assets.dart --list <arquivo> (linhas origem|destino|maiorLado)
import 'dart:io';

import 'package:image/image.dart' as img;

void main(List<String> args) {
  if (args.first == '--list') {
    for (final l in File(args[1]).readAsLinesSync().where((l) => l.trim().isNotEmpty)) {
      shrink(l.split('|'));
    }
    return;
  }
  shrink(args);
}

void shrink(List<String> args) {
  final src = File(args[0]), dst = File(args[1]);
  final side = int.parse(args[2]);
  final quant = args.length < 4 || args[3] != '0';
  final im = img.decodeImage(src.readAsBytesSync())!;
  var out = im;
  final big = im.width > im.height ? im.width : im.height;
  if (big > side) {
    out = im.width >= im.height
        ? img.copyResize(im, width: side, interpolation: img.Interpolation.average)
        : img.copyResize(im, height: side, interpolation: img.Interpolation.average);
  }
  if (quant) out = quantizeKeepingAlpha(out);
  dst.parent.createSync(recursive: true);
  dst.writeAsBytesSync(img.encodePng(out, level: 9));
  stdout.writeln('${dst.path} ${out.width}x${out.height} ${dst.lengthSync() ~/ 1024}KB (era ${src.lengthSync() ~/ 1024}KB)');
}

/// Paleta de 256 cores que mantém a transparência (o quantizador do pacote
/// só olha RGB e perdia o fundo transparente, que virava preto):
/// índice 0 = transparente; 220 cores para os pixels opacos; 16 cores × 2
/// níveis de transparência para a borda suave. Quase transparente (< 24)
/// vira transparente de vez (evita pontos soltos na borda).
img.Image quantizeKeepingAlpha(img.Image src) {
  final im = src.convert(numChannels: 4);
  // O iterador reaproveita o mesmo Pixel: guarda as cores, não o objeto.
  final opaque = <int>[], soft = <int>[];
  int rgb(img.Pixel p) => (p.r.toInt() << 16) | (p.g.toInt() << 8) | p.b.toInt();
  for (final p in im) {
    if (p.a >= 250) {
      opaque.add(rgb(p));
    } else if (p.a >= 24) {
      soft.add(rgb(p));
    }
  }
  if (soft.isEmpty && opaque.length == im.width * im.height) {
    return img.quantize(im, numberOfColors: 256, method: img.QuantizeMethod.octree, dither: img.DitherKernel.none);
  }
  img.OctreeQuantizer? q(List<int> px, int n) {
    if (px.isEmpty) return null;
    final strip = img.Image(width: px.length, height: 1);
    for (var i = 0; i < px.length; i++) {
      strip.setPixelRgb(i, 0, px[i] >> 16, (px[i] >> 8) & 255, px[i] & 255);
    }
    return img.OctreeQuantizer(strip, numberOfColors: n);
  }

  final qo = q(opaque, 220), qs = q(soft, 16);
  final no = qo?.palette.numColors ?? 0, ns = qs?.palette.numColors ?? 0;
  final pal = img.PaletteUint8(1 + no + ns * 2, 4)..setRgba(0, 0, 0, 0, 0);
  for (var i = 0; i < no; i++) {
    pal.setRgba(1 + i, qo!.palette.getRed(i), qo.palette.getGreen(i), qo.palette.getBlue(i), 255);
  }
  for (var i = 0; i < ns; i++) {
    final r = qs!.palette.getRed(i), g = qs.palette.getGreen(i), b = qs.palette.getBlue(i);
    pal.setRgba(1 + no + i * 2, r, g, b, 96);
    pal.setRgba(1 + no + i * 2 + 1, r, g, b, 184);
  }
  final out = img.Image(width: im.width, height: im.height, numChannels: 1, palette: pal);
  for (final p in im) {
    final int idx;
    if (p.a < 24) {
      idx = 0;
    } else if (p.a >= 250 || qs == null) {
      idx = qo == null ? 0 : 1 + qo.getColorIndexRgb(p.r.toInt(), p.g.toInt(), p.b.toInt());
    } else {
      idx = 1 + no + qs.getColorIndexRgb(p.r.toInt(), p.g.toInt(), p.b.toInt()) * 2 + (p.a < 140 ? 0 : 1);
    }
    out.setPixelIndex(p.x, p.y, idx);
  }
  return out;
}
