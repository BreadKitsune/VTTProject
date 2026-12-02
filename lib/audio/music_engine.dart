import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Categorias da playlist da mesa.
const musicCategories = ['calm', 'exploration', 'combat_normal', 'combat_advantage', 'combat_disadvantage', 'extra'];

/// Toca a música atual da mesa com troca suave (crossfade) entre faixas.
/// Cada aparelho tem o seu motor; o mestre decide o que está tocando.
class MusicEngine {
  MusicEngine({this.onComplete, this.onNearEnd});

  /// Fim natural da faixa (usado pelo mestre para escolher a próxima).
  final VoidCallback? onComplete;

  /// A faixa está a [nearEndLead] do fim: dá para começar a próxima com
  /// crossfade, sem silêncio entre as duas.
  final VoidCallback? onNearEnd;
  static const nearEndLead = Duration(seconds: 3);
  Timer? _nearEnd;

  /// Os dois players são compartilhados por todas as campanhas e nunca são
  /// descartados: recriar um player com o mesmo id (ao entrar de novo numa
  /// campanha) ou descartá-lo enquanto o áudio ainda manda eventos
  /// derrubava o app no Windows.
  static final List<AudioPlayer> _shared = [AudioPlayer(playerId: 'table_a'), AudioPlayer(playerId: 'table_b')];
  List<AudioPlayer> get _players => _shared;
  bool _disposed = false;
  /// Pedido de troca mais recente (descarta trocas antigas que ainda carregam).
  int _request = 0;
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
        if (!_disposed && i == _active && _fade == null) onComplete?.call();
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
    if (_disposed || key == _currentKey) return;
    _currentKey = key;
    final request = ++_request;
    _nearEnd?.cancel();
    _nearEnd = null;
    _fade?.cancel();
    _fade = null;
    final next = 1 - _active;
    final from = _players[_active];
    final to = _players[next];
    try {
      await to.stop();
      await to.setReleaseMode(ReleaseMode.release);
      await to.setVolume(0);
      if (request != _request || _disposed) return;
      await to.play(isFile ? DeviceFileSource(source) : UrlSource(source), position: offset);
    } catch (e) {
      debugPrint('MusicEngine: não foi possível tocar $source: $e');
      if (request == _request) _currentKey = null;
      return;
    }
    if (request != _request || _disposed) {
      to.stop().catchError((_) {});
      return;
    }
    // Garante que o outro player (de uma troca interrompida) não continua.
    from.setVolume(_muted ? 0 : _volume).catchError((_) {});
    _active = next;
    _crossfade(from, to);
    try {
      final total = await to.getDuration();
      if (total != null && request == _request && !_disposed) {
        final wait = total - offset - nearEndLead;
        if (wait > Duration.zero) {
          _nearEnd = Timer(wait, () {
            if (!_disposed && request == _request) onNearEnd?.call();
          });
        }
      }
    } catch (_) {}
  }

  void _crossfade(AudioPlayer from, AudioPlayer to) {
    _fade?.cancel();
    var step = 0;
    const steps = 25; // ~2,5 s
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
    _request++;
    _nearEnd?.cancel();
    _nearEnd = null;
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
    _disposed = true;
    _request++;
    _nearEnd?.cancel();
    _nearEnd = null;
    _fade?.cancel();
    _fade = null;
    _currentKey = null;
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    for (final p in _players) {
      try {
        await p.setVolume(0);
        await p.stop();
      } catch (_) {}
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
