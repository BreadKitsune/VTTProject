import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Diagnóstico de tela (Linux, HUB_DEBUG_METRICS=1): imprime o tamanho e a
/// escala que o Flutter recebe e, depois de alguns segundos, salva na pasta
/// pessoal `hub_diag.png` (a imagem que o Flutter montou, antes de ir para a
/// janela) e `hub_diag.txt` (os números).
class ScreenDiag {
  static final _lines = <String>[];

  static void _log(String s) {
    debugPrint('HUB metrics: $s');
    _lines.add(s);
  }

  static String _size(ui.Size s) => '${s.width.toStringAsFixed(0)}x${s.height.toStringAsFixed(0)}';

  static void report(String when) {
    final b = WidgetsBinding.instance;
    for (final v in b.platformDispatcher.views) {
      _log('[$when] view ${v.viewId}: physical=${_size(v.physicalSize)} dpr=${v.devicePixelRatio} '
          'padding=${v.padding.left},${v.padding.top},${v.padding.right},${v.padding.bottom} '
          'display=${_size(v.display.size)} displayDpr=${v.display.devicePixelRatio}');
    }
    for (final r in b.renderViews) {
      final c = r.configuration;
      _log('[$when] renderView: size=${_size(r.size)} configDpr=${c.devicePixelRatio} '
          'constraints=${c.logicalConstraints} physicalConstraints=${c.physicalConstraints}');
    }
  }

  static void start(double uiScale) {
    _log('uiScale=$uiScale os=${Platform.operatingSystemVersion}');
    _log('env GDK_BACKEND=${Platform.environment['GDK_BACKEND']} XDG_SESSION_TYPE=${Platform.environment['XDG_SESSION_TYPE']} '
        'GDK_SCALE=${Platform.environment['GDK_SCALE']} QT_SCALE=${Platform.environment['QT_SCALE_FACTOR']}');
    final b = WidgetsBinding.instance;
    b.platformDispatcher.onMetricsChanged = () {
      report('metrics');
      b.handleMetricsChanged();
    };
    b.endOfFrame.then((_) => report('first frame'));
    Timer(const Duration(seconds: 5), _capture);
  }

  static Future<void> _capture() async {
    report('capture');
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    try {
      final r = WidgetsBinding.instance.renderViews.first;
      // ignore: invalid_use_of_protected_member
      final layer = r.layer as OffsetLayer;
      final dpr = r.configuration.devicePixelRatio;
      final img = await layer.toImage(Offset.zero & r.size, pixelRatio: dpr);
      _log('captured image ${img.width}x${img.height}');
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (data != null) {
        await File('$home/hub_diag.png').writeAsBytes(data.buffer.asUint8List());
      }
    } catch (e) {
      _log('capture failed: $e');
    }
    try {
      await File('$home/hub_diag.txt').writeAsString('${_lines.join('\n')}\n');
      debugPrint('HUB metrics: saved $home/hub_diag.txt and $home/hub_diag.png');
    } catch (_) {}
  }
}
