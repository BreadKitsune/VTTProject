/// Idiomas de cada sistema (José, 31/12): escolhidos numa lista na criação e
/// na ficha, em vez de digitados. `games/_shared/languages.json` (gerado por
/// tool/gen_languages.js): {pf2e: [ids], sf2e: [ids], names: {id: {en, pt}}}.
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'character.dart';
import 'rules_engine.dart';

class Languages {
  static Map<String, dynamic>? _data;
  static Future<void>? _loading;

  /// Carrega uma vez (vazio se faltar o arquivo).
  static Future<void> load() => _loading ??= rootBundle
      .loadString('games/_shared/languages.json')
      .then((s) => _data = Map<String, dynamic>.from(jsonDecode(s) as Map))
      .catchError((Object _) => _data = const {});

  /// Só nos testes.
  static void use(Map<String, dynamic> data) {
    _data = data;
    _loading = Future.value();
  }

  /// Ids dos idiomas do sistema, na ordem do nome em inglês.
  static List<String> of(String system) => [for (final x in ((_data?[system] as List?) ?? const [])) '$x'];

  /// Nome do idioma ({en, pt}); texto livre antigo (digitado) fica como está.
  static Object name(Object? id) {
    final n = (_data?['names'] as Map?)?['$id'];
    return n is Map ? n : '$id';
  }
}

/// Idiomas que o personagem fala: os da ancestralidade e os escolhidos na
/// criação (`build.languages`), sem repetir.
List<String> spokenLanguages(RulesEngine e, Character c) {
  final anc = e.ancestryOf(c);
  return {
    for (final l in ((anc?['languages'] as List?) ?? const [])) '$l',
    for (final l in ((c.build['languages'] as List?) ?? const [])) '$l',
  }.toList();
}

/// Idiomas extras que o personagem pode escolher: os adicionais da
/// ancestralidade mais o modificador de Inteligência (se positivo).
int extraLanguages(RulesEngine e, Character c) {
  final anc = e.ancestryOf(c);
  final count = ((((anc?['additionalLanguages'] as Map?) ?? const {})['count'] as num?) ?? 0).toInt();
  final intMod = e.modifier(c, 'int');
  return count + (intMod > 0 ? intMod : 0);
}
