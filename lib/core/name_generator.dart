import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Nomes aleatórios para a criação de personagem. A lista fica fora da pasta
/// de jogos, em `Documentos/HubAugusto/names.json` (criada na primeira vez a
/// partir da lista que vem no app), para o usuário adicionar ou remover nomes
/// primários ("first") e secundários ("last").
class NameGenerator {
  static List<String> _first = const [];
  static List<String> _last = const [];
  static final _rng = Random();

  /// Caminho da lista editável (null se não houver pasta de documentos).
  static String? filePath;

  static Future<void> load() async {
    String text;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final file = File(p.join(docs.path, 'HubAugusto', 'names.json'));
      filePath = file.path;
      if (!await file.exists()) {
        await file.parent.create(recursive: true);
        await file.writeAsString(await rootBundle.loadString('assets/names/names.json'));
      }
      text = await file.readAsString();
    } catch (_) {
      text = await rootBundle.loadString('assets/names/names.json');
    }
    try {
      final j = jsonDecode(text) as Map;
      _first = ((j['first'] as List?) ?? const []).map((e) => '$e').where((e) => e.trim().isNotEmpty).toList();
      _last = ((j['last'] as List?) ?? const []).map((e) => '$e').where((e) => e.trim().isNotEmpty).toList();
    } catch (_) {}
  }

  static Future<String> random() async {
    await load(); // relê sempre: o usuário pode ter editado a lista
    if (_first.isEmpty) return '';
    final f = _first[_rng.nextInt(_first.length)];
    if (_last.isEmpty) return f;
    return '$f ${_last[_rng.nextInt(_last.length)]}';
  }
}
