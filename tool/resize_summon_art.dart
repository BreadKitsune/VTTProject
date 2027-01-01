// Reduz os ícones das invocações para 256 px em assets/creatures/<sis>/
// invocacoes__<nome>.png, pela lista de tool/data/summon_art.json
// (gerada por tool/gen_summon_art.js).
//   dart run tool/resize_summon_art.dart
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;

void main() {
  final list = jsonDecode(File('tool/data/summon_art.json').readAsStringSync()) as List;
  var n = 0;
  for (final o in list.cast<Map>()) {
    final src = img.decodePng(File('${o['src']}').readAsBytesSync())!;
    // Paleta de 256 cores: a arte fica igual no token e o pacote, bem menor.
    final small = img.copyResize(src, width: 256, height: 256, interpolation: img.Interpolation.average);
    final out = img.encodePng(img.quantize(small, numberOfColors: 256, method: img.QuantizeMethod.octree), level: 9);
    for (final sys in ['pf2e', if (o['sf'] != null) 'sf2e']) {
      File('assets/creatures/$sys/invocacoes__${o['file']}.png').writeAsBytesSync(out);
      n++;
    }
  }
  stdout.writeln('$n imagens');
}
