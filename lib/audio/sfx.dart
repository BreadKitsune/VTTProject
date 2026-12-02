import 'dart:io';

import 'package:audioplayers/audioplayers.dart';

/// Efeitos sonoros curtos (rolagem de dado, crítico...).
class Sfx {
  static AudioPlayer? _dice;
  static AudioPlayer? _crit;

  static bool get _testing => Platform.environment.containsKey('FLUTTER_TEST');

  /// Som de rolagem do d20. [volume] já com o volume geral aplicado.
  static Future<void> diceRoll(double volume) async {
    if (_testing || volume <= 0) return;
    try {
      final p = _dice ??= AudioPlayer(playerId: 'sfx_dice');
      await p.stop();
      await p.setReleaseMode(ReleaseMode.stop);
      await p.setVolume(volume.clamp(0.0, 1.0));
      await p.play(AssetSource('audio/dice_roll.mp3'));
    } catch (_) {
      // Sem áudio no aparelho: segue sem som.
    }
  }

  /// Som do 20 natural (toca junto com a rolagem, num player próprio).
  static Future<void> criticalHit(double volume) async {
    if (_testing || volume <= 0) return;
    try {
      final p = _crit ??= AudioPlayer(playerId: 'sfx_crit');
      await p.stop();
      await p.setReleaseMode(ReleaseMode.stop);
      await p.setVolume(volume.clamp(0.0, 1.0));
      await p.play(AssetSource('audio/crit_hit.mp3'));
    } catch (_) {}
  }
}
