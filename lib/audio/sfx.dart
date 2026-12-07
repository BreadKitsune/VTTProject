import 'dart:io';

import 'package:audioplayers/audioplayers.dart';

/// Efeitos sonoros curtos escolhidos pelo usuário (arquivos dele).
/// O app não traz sons próprios: cada um escolhe nas configurações.
class Sfx {
  static AudioPlayer? _dice;
  static AudioPlayer? _crit;

  static bool get _testing => Platform.environment.containsKey('FLUTTER_TEST');

  static Future<void> _play(AudioPlayer p, String? path, double volume) async {
    if (_testing || path == null || volume <= 0 || !File(path).existsSync()) return;
    try {
      await p.stop();
      await p.setReleaseMode(ReleaseMode.stop);
      await p.setVolume(volume.clamp(0.0, 1.0));
      await p.play(DeviceFileSource(path));
    } catch (_) {
      // Sem áudio no aparelho ou arquivo inválido: segue sem som.
    }
  }

  /// Som da rolagem (toca quando o dado começa a girar).
  static Future<void> diceRoll(String? path, double volume) async {
    if (_testing || path == null) return; // sem som: nem cria o player
    await _play(_dice ??= AudioPlayer(playerId: 'sfx_dice'), path, volume);
  }

  /// Som do 20 natural (toca depois que o valor aparece no dado).
  static Future<void> criticalHit(String? path, double volume) async {
    if (_testing || path == null) return;
    await _play(_crit ??= AudioPlayer(playerId: 'sfx_crit'), path, volume);
  }
}
