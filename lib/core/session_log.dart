/// Chat e histórico de rolagens da sessão (José, 31/12): ficam num arquivo
/// temporário (pasta HubAugusto dos temporários, a mesma que o limpador
/// apaga), nunca no save, e começam vazios toda vez que o jogo é aberto.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Máximo guardado de cada lista.
const sessionLogMax = 200;

/// Entrada que é rolagem de dados (vai ao histórico de rolagens); o resto
/// (ações, magias, avisos e mensagens) vai ao chat.
bool isDiceEntry(Map e) {
  final t = e['total'];
  return e['text'] == null &&
      (t is num || (t is String && RegExp(r'^\s*-?\d+\s*$').hasMatch(t)) || e['damage'] != null || e['onHit'] != null || e['crit'] != null);
}

class SessionLog {
  SessionLog(this.campaignId);
  final String campaignId;
  Timer? _timer;

  Future<File> _file() async {
    Directory base;
    try {
      base = await getTemporaryDirectory();
    } catch (_) {
      base = Directory.systemTemp;
    }
    final safe = campaignId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return File(p.join(base.path, 'HubAugusto', 'session', '$safe.json'));
  }

  /// Jogo aberto de novo: apaga o que ficou da vez anterior.
  Future<void> reset() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Grava (juntando as mudanças de 2 s numa escrita só).
  void save(List<dynamic> rolls, List<dynamic> chat) {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), () => unawaited(_write(rolls, chat)));
  }

  Future<void> _write(List<dynamic> rolls, List<dynamic> chat) async {
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({'rolls': rolls, 'chat': chat}));
      await tmp.rename(f.path);
    } catch (_) {}
  }

  void dispose() => _timer?.cancel();
}
