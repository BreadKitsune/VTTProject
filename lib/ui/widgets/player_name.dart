import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/identity.dart';
import '../../core/l10n.dart';
import '../theme.dart';

/// Foto do jogador (PNG em base64) ou a inicial do nome na cor dele.
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({super.key, this.avatar, required this.name, this.color, this.radius = 14});

  final String? avatar;
  final String name;
  final int? color;
  final double radius;

  static final Map<String, Uint8List?> _decoded = {};

  static Uint8List? _bytes(String? b64) {
    if (b64 == null || b64.isEmpty) return null;
    if (_decoded.length > 64) _decoded.clear();
    return _decoded.putIfAbsent(b64, () {
      try {
        return base64Decode(b64);
      } catch (_) {
        return null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes(avatar);
    final c = Color(color ?? 0xFFFFD54F);
    return CircleAvatar(
      radius: radius,
      backgroundColor: c,
      backgroundImage: bytes == null ? null : MemoryImage(bytes),
      child: bytes != null
          ? null
          : Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: TextStyle(
                  color: c.computeLuminance() > 0.45 ? Colors.black : Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: radius * 0.95)),
    );
  }
}

/// Nome do dono de uma ficha/rolagem na cor dele; cinza com o ícone de
/// offline quando não está conectado à partida.
class PlayerNameText extends StatelessWidget {
  const PlayerNameText(this.owner, {super.key, this.style, this.showOffline = true});

  final String owner;
  final TextStyle? style;
  final bool showOffline;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
        valueListenable: PlayerNames.online,
        builder: (context, _, _) {
          final name = PlayerNames.of(owner);
          final online = PlayerNames.isOnline(owner);
          final color = PlayerNames.colorOf(owner);
          final base = style ?? const TextStyle(fontSize: 11);
          if (showOffline && !online) {
            return Tooltip(
              message: context.tr('player.offline'),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.cloud_off, size: (base.fontSize ?? 11) + 2, color: HubColors.textMuted),
                const SizedBox(width: 4),
                Flexible(child: Text(name, overflow: TextOverflow.ellipsis, style: base.copyWith(color: HubColors.textMuted))),
              ]),
            );
          }
          return Text(name,
              overflow: TextOverflow.ellipsis,
              style: base.copyWith(color: color == null ? base.color : Color(color), fontWeight: FontWeight.w600));
        },
      );
}
