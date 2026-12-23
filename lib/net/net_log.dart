import 'package:flutter/foundation.dart';

/// Um passo da conexão: chave de texto (`netlog.<key>`) e valores.
class NetLogEntry {
  NetLogEntry(this.key, this.args) : at = DateTime.now();
  final DateTime at;
  final String key;
  final Map<String, String> args;
}

/// Registro ao vivo do que a rede está fazendo ao entrar numa partida
/// (mostrado na tela de entrada e na de erro). Guarda só os últimos passos.
abstract final class NetLog {
  static const _max = 200;
  static final entries = ValueNotifier<List<NetLogEntry>>(const []);
  static DateTime? _start;

  /// Começa um registro novo (nova tentativa de entrar).
  static void clear() {
    _start = DateTime.now();
    entries.value = const [];
  }

  static void add(String key, [Map<String, Object?> args = const {}]) {
    _start ??= DateTime.now();
    final list = [...entries.value, NetLogEntry(key, {for (final e in args.entries) e.key: '${e.value}'})];
    entries.value = list.length > _max ? list.sublist(list.length - _max) : list;
  }

  /// Segundos desde o começo do registro (ex.: "+3.2s").
  static String elapsed(NetLogEntry e) {
    final ms = e.at.difference(_start ?? e.at).inMilliseconds;
    return '+${(ms / 1000).toStringAsFixed(1)}s';
  }
}
