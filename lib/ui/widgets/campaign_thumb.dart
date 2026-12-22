import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/image_resize.dart';
import '../../games/game_system.dart';
import '../theme.dart';

/// Ícone do jogo: `icon.png` na pasta do sistema (os embutidos vêm no app;
/// sistemas da pasta do usuário podem ter o seu). Sem ícone, um dado.
class GameIcon extends StatelessWidget {
  const GameIcon({super.key, required this.systemId, this.system, this.size = 64});

  final String systemId;
  final GameSystem? system;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(Icons.casino, size: size * 0.6, color: HubColors.gold);
    final sys = system;
    if (sys != null && sys.source == GameSource.userFolder && !sys.origin.startsWith('save:')) {
      final f = File(p.join(p.dirname(sys.origin), 'icon.png'));
      if (f.existsSync()) {
        return Image.file(f, width: size, height: size, fit: BoxFit.contain, errorBuilder: (_, _, _) => fallback);
      }
    }
    return Image.asset('games/$systemId/icon.png',
        width: size, height: size, fit: BoxFit.contain, cacheWidth: (size * 2).round(), errorBuilder: (_, _, _) => fallback);
  }
}

/// Imagem da campanha: a escolhida pelo mestre ou, sem ela, o ícone do jogo.
class CampaignThumb extends StatelessWidget {
  const CampaignThumb({super.key, required this.systemId, this.file, this.bytes, this.system, this.size = 96});

  final String systemId;
  final File? file;
  final Uint8List? bytes;
  final GameSystem? system;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = GameIcon(systemId: systemId, system: system, size: size);
    Widget? img;
    if (bytes != null) {
      img = Image.memory(bytes!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => icon);
    } else if (file != null && file!.existsSync()) {
      img = Image.file(file!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => icon);
    }
    if (img == null) return SizedBox(width: size, height: size, child: icon);
    return ClipRRect(borderRadius: BorderRadius.circular(10), child: img);
  }
}

/// Escolhe uma imagem do computador/celular e devolve em PNG reduzido.
Future<Uint8List?> pickImagePng({int max = 512}) async {
  final picked = await FilePicker.pickFiles(type: FileType.image);
  final f = picked.firstOrNull;
  if (f == null) return null;
  final path = f.path;
  if (path == null) return null;
  final data = await File(path).readAsBytes();
  return resizeToPng(data, max: max);
}
