/// Traços das magias com nome e descrição completa (José, 31/12), em
/// `games/_shared/spell_traits.json` (gerado por tool/gen_spell_traits.js).
/// Usados no compêndio de regras e no clique no traço da magia.
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

class SpellTraits {
  static Map<String, dynamic>? _data;
  static Future<void>? _loading;

  /// Carrega uma vez (vazio se faltar o arquivo).
  static Future<void> load() => _loading ??= rootBundle
      .loadString('games/_shared/spell_traits.json')
      .then((s) => _data = Map<String, dynamic>.from(jsonDecode(s) as Map))
      .catchError((Object _) => _data = const {});

  /// Só nos testes.
  static void use(Map<String, dynamic> data) {
    _data = data;
    _loading = Future.value();
  }

  static String slug(Object? trait) => '$trait'.trim().toLowerCase().replaceAll(RegExp(r"[ ']"), '-');

  /// Traço do sistema: {name: {en, pt}, text: {en, pt}}, ou null.
  static Map? of(String system, Object? trait) => (_data?[system] as Map?)?[slug(trait)] as Map?;

  /// Todos os traços do sistema, em ordem de nome em inglês.
  static List<Map> all(String system) => [...((_data?[system] as Map?)?.values ?? const []).whereType<Map>()];
}
