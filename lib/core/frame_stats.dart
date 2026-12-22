import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Limite das animações do app (névoa do menu, relógios e tudo que anda pela
/// batida comum). 0 = sem limite: acompanha a taxa do monitor (VSync, que o
/// Flutter sempre usa). As regras do jogo não dependem disso: andam pelo
/// relógio do sistema.
class FrameCap {
  FrameCap._();
  static int fps = 0;

  /// Intervalo mínimo entre quadros das animações (zero = cada quadro do monitor).
  static Duration get interval => fps <= 0 ? Duration.zero : Duration(microseconds: 1000000 ~/ fps);

  /// Batida das animações por relógio: o limite ou a taxa do monitor.
  static Duration get beat {
    if (fps > 0) return interval;
    var hz = 60.0;
    try {
      final d = PlatformDispatcher.instance.displays;
      if (d.isNotEmpty && d.first.refreshRate >= 30) hz = d.first.refreshRate;
    } catch (_) {}
    return Duration(microseconds: (1000000 / hz).round());
  }
}

/// Quadros por segundo de verdade (os que o motor desenhou), medidos pelos
/// tempos de quadro do Flutter. Alimenta o contador de FPS das
/// configurações e o diagnóstico `HUB_FPS_LOG=<arquivo>`.
class FrameStats extends ChangeNotifier {
  FrameStats._();
  static final instance = FrameStats._();

  bool _on = false;
  int _frames = 0;
  int _buildUs = 0;
  int _rasterUs = 0;
  DateTime _since = DateTime.now();
  String? _log;

  /// Quadros desenhados no último segundo.
  int fps = 0;

  /// Tempo médio de montagem e de desenho (ms) no último segundo.
  double buildMs = 0, rasterMs = 0;

  int _users = 0;

  /// Liga a medição (cada chamada de [start] precisa de um [stop]).
  void start() {
    if (_users++ > 0) return;
    _on = true;
    _since = DateTime.now();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (--_users > 0) return;
    _users = 0;
    _on = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  /// Diagnóstico: grava FPS e tempos por segundo num arquivo.
  void logTo(String path) {
    _log = path;
    start();
  }

  void _onTimings(List<FrameTiming> timings) {
    if (!_on) return;
    for (final t in timings) {
      _frames++;
      _buildUs += t.buildDuration.inMicroseconds;
      _rasterUs += t.rasterDuration.inMicroseconds;
    }
    final now = DateTime.now();
    final ms = now.difference(_since).inMilliseconds;
    if (ms < 1000) return;
    fps = (_frames * 1000 / ms).round();
    buildMs = _frames == 0 ? 0 : _buildUs / _frames / 1000;
    rasterMs = _frames == 0 ? 0 : _rasterUs / _frames / 1000;
    _frames = _buildUs = _rasterUs = 0;
    _since = now;
    final v = SchedulerBinding.instance.platformDispatcher.views.firstOrNull;
    if (_log != null) {
      File(_log!).writeAsStringSync(mode: FileMode.append, '${now.toIso8601String()} fps=$fps build=${buildMs.toStringAsFixed(1)} '
        'raster=${rasterMs.toStringAsFixed(1)} size=${v?.physicalSize.width.round()}x${v?.physicalSize.height.round()}\n');
    }
    notifyListeners();
  }
}

/// Contador de FPS no canto da tela (opção das configurações).
class FpsCounter extends StatefulWidget {
  const FpsCounter({super.key});

  @override
  State<FpsCounter> createState() => _FpsCounterState();
}

class _FpsCounterState extends State<FpsCounter> {
  @override
  void initState() {
    super.initState();
    FrameStats.instance.start();
  }

  @override
  void dispose() {
    FrameStats.instance.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ListenableBuilder(
          listenable: FrameStats.instance,
          builder: (_, _) {
            final s = FrameStats.instance;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              color: const Color(0xAA000000),
              child: Text(
                '${s.fps} FPS · ${s.rasterMs.toStringAsFixed(1)} ms',
                style: const TextStyle(fontSize: 11, color: Color(0xFF9CFF9C), fontFeatures: [FontFeature.tabularFigures()]),
              ),
            );
          },
        ),
      );
}
