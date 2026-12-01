import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'settings.dart';

/// Música de fundo do menu ("Azazel - Can't Stop Coming"), em loop.
/// O volume segue Volume geral × Volume do menu.
class MenuMusic {
  MenuMusic(this.settings) {
    settings.addListener(_syncVolume);
    instance = this;
  }

  /// Instância atual (para o jogo silenciar a música do Hub).
  static MenuMusic? instance;

  /// Dentro de um jogo a música do Hub fica suspensa até voltar ao menu.
  bool _suspended = false;

  final AppSettings settings;
  final AudioPlayer _player = AudioPlayer(playerId: 'menu_music');
  bool _started = false;
  double _fade = 1;

  Future<void> play() async {
    if (_suspended) return;
    if (_started) {
      await _player.resume();
      return;
    }
    _started = true;
    try {
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(settings.effectiveMenuVolume);
      if (_suspended) {
        _started = false; // entrou num jogo enquanto preparava: não começa
        return;
      }
      await _player.play(AssetSource('audio/menu_theme.mp3'));
    } catch (e) {
      // Sem áudio disponível (ex.: Linux sem GStreamer): o app segue sem música.
      debugPrint('MenuMusic: não foi possível tocar a música: $e');
    }
  }

  /// Fade de entrada durante a introdução (0 a 1).
  set fade(double value) {
    _fade = value.clamp(0, 1);
    _syncVolume();
  }

  Future<void> pause() => _player.pause();

  /// Entrou num jogo: para a música do Hub (o jogo terá as próprias playlists).
  Future<void> suspend() async {
    _suspended = true;
    try {
      await _player.pause();
    } catch (_) {}
  }

  /// Voltou ao Hub: a música pode tocar de novo.
  Future<void> resumeHub() async {
    _suspended = false;
    await play();
  }

  void _syncVolume() {
    if (!_started) return;
    _player.setVolume(settings.effectiveMenuVolume * _fade).catchError((_) {});
  }

  void dispose() {
    settings.removeListener(_syncVolume);
    _player.dispose();
  }
}
