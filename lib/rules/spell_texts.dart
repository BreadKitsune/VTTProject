/// Descrição completa das magias (José, 31/12): o texto do Foundry de cada
/// magia do app, em `games/_shared/spell_text_<sistema>.json` (gerado por
/// tool/gen_spell_texts.js). Carrega na primeira vez que uma magia é aberta.
/// A tradução vem da memória dos catálogos (linha a linha).
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../games/catalog_translation.dart';
import '../games/foundry_text.dart';
import '../games/translations.dart';

class SpellTexts {
  static final Map<String, Future<Map<String, String>>> _load = {};

  /// Textos do sistema (vazio se ele não tiver o arquivo).
  static Future<Map<String, String>> of(String system) => _load[system] ??= rootBundle
      .loadString('games/_shared/spell_text_$system.json')
      .then((s) => (jsonDecode(s) as Map).map((k, v) => MapEntry('$k', '$v')))
      .catchError((Object _) => <String, String>{});

  /// Só nos testes.
  static void use(String system, Map<String, String> texts) => _load[system] = Future.value(texts);

  /// Texto completo da magia: {en, tr} quando houver tradução, senão o
  /// inglês. Null se a magia não tiver texto completo.
  static Future<Object?> full(String system, Object? spellId) async {
    final html = (await of(system))['$spellId'];
    if (html == null || html.isEmpty) return null;
    final text = foundryHtmlToText(html);
    return CatalogTranslation.localizeText(system, GameTranslations.dataLanguage, text);
  }
}
