import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Categorias da playlist da mesa.
const musicCategories = ['calm', 'exploration', 'combat_normal', 'combat_advantage', 'combat_disadvantage', 'extra'];

/// Toca a música atual da mesa com troca suave (crossfade) entre faixas.
/// Cada aparelho tem o seu motor; o mestre decide o que está tocando.
class MusicEngine {
  MusicEngine({this.onComplete});

  /// Fim natural da faixa (usado pelo mestre para escolher a próxima).
  final VoidCallback? onComplete;

  final List<AudioPlayer> _players = [AudioPlayer(playerId: 'table_a'), AudioPlayer(playerId: 'table_b')];
  int _active = 0;
  String? _currentKey;
  double _volume = 0.8;
  bool _muted = false;
  Timer? _fade;
  final List<StreamSubscription> _subs = [];

  String? get currentKey => _currentKey;

  void init() {
    for (var i = 0; i < 2; i++) {
      _subs.add(_players[i].onPlayerComplete.listen((_) {
        if (i == _active) onComplete?.call();
      }));
    }
  }

  /// Volume final (geral × músicas do jogador × volume do mestre).
  set volume(double v) {
    _volume = v.clamp(0, 1);
    if (_fade == null) _players[_active].setVolume(_muted ? 0 : _volume).catchError((_) {});
  }

  /// Silencia sem parar (ex.: jogador que ainda não aceitou ouvir).
  set muted(bool v) {
    _muted = v;
    _players[_active].setVolume(v ? 0 : _volume).catchError((_) {});
  }

  bool get muted => _muted;

  /// Troca para [source] (arquivo local ou URL de áudio). [key] identifica a
  /// faixa para não reiniciar a mesma; [offset] começa do meio (quem entra depois).
  Future<void> play(String key, String source, {bool isFile = true, Duration offset = Duration.zero}) async {
    if (key == _currentKey) return;
    _currentKey = key;
    final next = 1 - _active;
    final from = _players[_active];
    final to = _players[next];
    try {
      await to.stop();
      await to.setReleaseMode(ReleaseMode.release);
      await to.setVolume(0);
      await to.play(isFile ? DeviceFileSource(source) : UrlSource(source), position: offset);
    } catch (e) {
      debugPrint('MusicEngine: não foi possível tocar $source: $e');
      return;
    }
    _active = next;
    _crossfade(from, to);
  }

  void _crossfade(AudioPlayer from, AudioPlayer to) {
    _fade?.cancel();
    var step = 0;
    const steps = 15; // ~1,5 s
    _fade = Timer.periodic(const Duration(milliseconds: 100), (t) {
      step++;
      final k = step / steps;
      final target = _muted ? 0.0 : _volume;
      to.setVolume(target * k).catchError((_) {});
      from.setVolume(target * (1 - k)).catchError((_) {});
      if (step >= steps) {
        t.cancel();
        _fade = null;
        from.stop().catchError((_) {});
      }
    });
  }

  Future<void> stop() async {
    _currentKey = null;
    _fade?.cancel();
    _fade = null;
    for (final p in _players) {
      try {
        await p.stop();
      } catch (_) {}
    }
  }

  /// Para tudo e libera os players (ao sair do VTT a música não pode continuar).
  Future<void> dispose() async {
    _fade?.cancel();
    _fade = null;
    _currentKey = null;
    for (final s in _subs) {
      s.cancel();
    }
    for (final p in _players) {
      try {
        await p.setVolume(0);
        await p.stop();
        await p.release();
      } catch (_) {}
      p.dispose();
    }
  }
}

/// Link de áudio que dá para tocar direto (mp3, ogg...). Links de YouTube,
/// Spotify e SoundCloud abrem no navegador do mestre.
bool isDirectAudioUrl(String url) {
  final u = url.toLowerCase().split('?').first;
  return u.endsWith('.mp3') || u.endsWith('.ogg') || u.endsWith('.wav') || u.endsWith('.m4a') || u.endsWith('.aac') ||
      u.endsWith('.flac') || u.endsWith('.opus');
}
