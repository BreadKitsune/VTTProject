// Gera os ícones do app (Windows, Android, Linux) a partir de uma imagem
// quadrada: dart run tool/make_icons.dart <imagem.png>
import 'dart:io';

import 'package:image/image.dart' as img;

void main(List<String> args) {
  final src = img.decodePng(File(args.first).readAsBytesSync())!;
  img.Image sized(int s) => img.copyResize(src, width: s, height: s, interpolation: img.Interpolation.average);

  // Linux (janela) e o próprio app.
  File('assets/icon/app_icon.png').writeAsBytesSync(img.encodePng(sized(256)));

  // Windows: .ico com vários tamanhos.
  final ico = img.IcoEncoder().encodeImages([for (final s in [16, 24, 32, 48, 64, 128, 256]) sized(s)]);
  File('windows/runner/resources/app_icon.ico').writeAsBytesSync(ico);

  // Android: ic_launcher por densidade.
  const dens = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192};
  dens.forEach((d, s) => File('android/app/src/main/res/mipmap-$d/ic_launcher.png').writeAsBytesSync(img.encodePng(sized(s))));
  stdout.writeln('ok');
}
