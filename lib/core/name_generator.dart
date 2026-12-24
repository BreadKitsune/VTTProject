import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Nomes aleatórios para a criação de personagem. A lista fica fora da pasta
/// de jogos, em `Documentos/HubAugusto/names.json` (criada na primeira vez a
/// partir da lista que vem no app), para o usuário adicionar ou remover nomes
/// primários ("first"), secundários ("last") e completos ("full", usados como
/// estão: homenagens a outras mídias).
class NameGenerator {
  static List<String> _first = const [];
  static List<String> _last = const [];
  static List<String> _full = const [];
  static final _rng = Random();

  /// Caminho da lista editável (null se não houver pasta de documentos).
  static String? filePath;

  static List<String> _list(Map j, String key) =>
      ((j[key] as List?) ?? const []).map((e) => '$e').where((e) => e.trim().isNotEmpty).toList();

  /// Junta os nomes novos da lista do app na lista do usuário quando a do app
  /// é de uma versão mais nova (sem apagar nem repetir os do usuário).
  /// Devolve null se não precisou mudar nada.
  static Map<String, dynamic>? mergeBundled(Map user, Map bundled) {
    final have = (user['version'] as num?) ?? 1, next = (bundled['version'] as num?) ?? 1;
    if (next <= have) return null;
    final out = Map<String, dynamic>.from(user);
    for (final k in const ['first', 'last', 'full']) {
      final mine = _list(user, k);
      out[k] = [...mine, ..._list(bundled, k).where((n) => !mine.contains(n))];
    }
    out['version'] = next;
    if (bundled['_info'] != null) out['_info'] = bundled['_info'];
    return out;
  }

  static Future<void> load() async {
    String text;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final file = File(p.join(docs.path, 'HubAugusto', 'names.json'));
      filePath = file.path;
      final bundled = await rootBundle.loadString('assets/names/names.json');
      if (!await file.exists()) {
        await file.parent.create(recursive: true);
        await file.writeAsString(bundled);
      }
      text = await file.readAsString();
      try {
        final merged = mergeBundled(jsonDecode(text) as Map, jsonDecode(bundled) as Map);
        if (merged != null) {
          text = const JsonEncoder.withIndent(' ').convert(merged);
          await file.writeAsString(text);
        }
      } catch (_) {} // lista do usuário com erro: fica como está
    } catch (_) {
      text = await rootBundle.loadString('assets/names/names.json');
    }
    try {
      final j = jsonDecode(text) as Map;
      _first = _list(j, 'first');
      _last = _list(j, 'last');
      _full = _list(j, 'full');
    } catch (_) {}
  }

  static Future<String> random() async {
    await load(); // relê sempre: o usuário pode ter editado a lista
    return pick(_rng);
  }

  /// Nome completo (chance pelo tamanho das listas) ou primário + secundário.
  static String pick(Random rng) {
    final pool = _full.length + _first.length;
    if (pool == 0) return '';
    if (rng.nextInt(pool) < _full.length) return _full[rng.nextInt(_full.length)];
    final f = _first[rng.nextInt(_first.length)];
    if (_last.isEmpty) return f;
    return '$f ${_last[rng.nextInt(_last.length)]}';
  }
}
