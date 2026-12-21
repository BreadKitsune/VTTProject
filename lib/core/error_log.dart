import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Registro do app em memória: guarda as últimas linhas impressas
/// (debugPrint) e os erros não tratados. O indicador de erro
/// (`ErrorIndicator`) acende quando [pending] passa de zero e mostra as
/// últimas linhas daqui.
class ErrorLog {
  ErrorLog._();
  static final instance = ErrorLog._();

  /// Linhas guardadas no total (o aviso mostra só as últimas 100).
  static const maxLines = 1000;

  /// Quadros de pilha guardados por erro.
  static const maxFrames = 20;

  final _lines = ListQueue<String>();

  /// Erros desde a última vez que o usuário dispensou o aviso.
  final pending = ValueNotifier<int>(0);

  bool _installed = false;
  bool _muted = false;

  /// Liga a captura: debugPrint, erros do Flutter (desenho, layout, gestos) e
  /// erros assíncronos que ninguém tratou. Mantém os tratadores anteriores.
  void install() {
    if (_installed) return;
    _installed = true;
    final prevPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null && !_muted) add(message);
      prevPrint(message, wrapWidth: wrapWidth);
    };
    final prevFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      report(details.exception, details.stack, context: details.context?.toDescription());
      // O tratador padrão imprime o mesmo erro por extenso: não duplica no log.
      _muted = true;
      try {
        prevFlutter?.call(details);
      } finally {
        _muted = false;
      }
    };
    final prevPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      report(error, stack);
      return prevPlatform?.call(error, stack) ?? false;
    };
  }

  /// Guarda uma linha de texto (várias, se tiver quebras).
  void add(String message) {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
    for (final line in message.split('\n')) {
      _lines.addLast('[$stamp] $line');
    }
    while (_lines.length > maxLines) {
      _lines.removeFirst();
    }
  }

  /// Registra um erro e acende o aviso.
  void report(Object error, StackTrace? stack, {String? context}) {
    final frames = (stack?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(maxFrames);
    add([
      'ERRO${context == null || context.isEmpty ? '' : ' ($context)'}: $error',
      ...frames.map((f) => '    $f'),
    ].join('\n'));
    pending.value++;
  }

  /// As últimas [n] linhas, da mais antiga para a mais nova.
  List<String> tail([int n = 100]) => _lines.skip(_lines.length > n ? _lines.length - n : 0).toList();

  /// Apaga o aviso (o registro continua).
  void dismiss() => pending.value = 0;

  @visibleForTesting
  void clear() {
    _lines.clear();
    pending.value = 0;
  }
}
