import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';

import 'catalog_translation.dart';
import 'foundry_text.dart';

/// Dados dos itens importados do Foundry que não precisam estar sempre na
/// memória: descrições completas, tradução comunitária e `sistemaOriginal`
/// (`games/<id>/_items_detail.json`, carregado sob demanda e decodificado
/// fora da thread da interface), e as regras/traços compartilhados
/// (`games/_shared/item_rules.json`).
class ItemData {
  ItemData._();

  static final Map<String, Future<Map<String, dynamic>>> _details = {};
  static Future<Map<String, dynamic>>? _rules;

  /// Leitor de assets (os testes trocam por arquivos).
  static Future<String> Function(String path) loader = rootBundle.loadString;

  static void clearCache() {
    _details.clear();
    _memory.clear();
    _rules = null;
  }

  static Future<Map<String, dynamic>> _decode(String path) async {
    final text = await loader(path);
    // Arquivos grandes: decodifica em outro isolate (não trava a mesa).
    if (text.length > 200000) {
      return Isolate.run(() => (jsonDecode(text) as Map).cast<String, dynamic>());
    }
    return (jsonDecode(text) as Map).cast<String, dynamic>();
  }

  /// Detalhe do item por UUID (null se o sistema não tem o arquivo).
  static Future<Map<String, dynamic>?> detail(String systemId, String? uuid) async {
    if (uuid == null) return null;
    try {
      final all = await (_details[systemId] ??= _decode('games/$systemId/_items_detail.json'));
      final d = (all['items'] as Map?)?[uuid];
      return d is Map ? d.cast<String, dynamic>() : null;
    } catch (_) {
      _details.remove(systemId);
      return null;
    }
  }

  static final Map<String, Future<Map<String, String>>> _memory = {};

  /// Memória de tradução das descrições (hash da linha → PT): a dos itens
  /// (`translations/items/<idioma>.json`) e, por baixo, a dos catálogos.
  static Future<Map<String, String>> memory(String systemId, String lang) => _memory['$systemId|$lang'] ??= () async {
        final out = <String, String>{...?await CatalogTranslation.memory(systemId, lang)};
        try {
          final j = await _decode('games/$systemId/translations/items/$lang.json');
          for (final e in ((j['segments'] as Map?) ?? const {}).entries) {
            if (e.value is String) out['${e.key}'] = e.value as String;
          }
        } catch (_) {}
        return out;
      }();

  /// Regras e traços compartilhados (tipos, raridades, graus, tesouro,
  /// criação e fabricação).
  static Future<Map<String, dynamic>> rules() async {
    try {
      return await (_rules ??= _decode('games/_shared/item_rules.json'));
    } catch (_) {
      _rules = null;
      return const {};
    }
  }
}

/// Textos do item já carregados para a interface (nome, traços, descrição).
class ItemTexts {
  ItemTexts(this.rules, this.systemId);

  final Map<String, dynamic> rules;
  final String systemId;

  Map<String, dynamic> get _traits => ((rules['traits'] as Map?)?[systemId] as Map?)?.cast<String, dynamic>() ?? const {};

  /// Nome do traço (PT quando [pt]); traço desconhecido fica com o slug.
  String trait(String slug, {required bool pt}) {
    final t = _traits[slug] as Map?;
    if (t == null) return slug;
    return '${(pt ? t['nomePtBr'] : null) ?? t['nomeEn'] ?? slug}';
  }

  String? traitDescription(String slug, {required bool pt}) {
    final t = _traits[slug] as Map?;
    return t == null ? null : (pt ? t['descricaoPtBr'] : null) as String? ?? t['descricaoEn'] as String?;
  }

  /// Tipo do Foundry (weapon, equipment...) em PT ou EN.
  String type(String? tipo, {required bool pt}) {
    if (tipo == null) return '';
    if (!pt) return tipo[0].toUpperCase() + tipo.substring(1);
    return '${(rules['tipos'] as Map?)?[tipo] ?? tipo}';
  }

  String rarity(String? r, {required bool pt}) {
    if (r == null) return '';
    return pt ? '${(rules['raridades'] as Map?)?[r] ?? r}' : r;
  }
}

/// Descrição para exibir: original em inglês sempre; PT quando houver
/// (tradução comunitária completa ou linhas da memória de tradução).
class ItemDescription {
  ItemDescription(this.en, this.pt, this.ptState, this.coverage);

  /// Texto original completo (inglês), já convertido do HTML.
  final String en;

  /// Tradução (completa ou parcial), ou null.
  final String? pt;

  /// 'community' (tradução comunitária a revisar), 'memory' (memória de
  /// tradução por linha), ou null.
  final String? ptState;

  /// Linhas traduzidas / linhas elegíveis (1.0 = completa).
  final double coverage;

  static ItemDescription from(Map<String, dynamic>? detail, {Map<String, String>? memory}) {
    final en = foundryHtmlToText(detail?['descEn'] as String?);
    final community = detail?['descPt'] as String?;
    if (community != null && community.trim().isNotEmpty) {
      return ItemDescription(en, foundryHtmlToText(community), 'community', 1);
    }
    if (memory == null || memory.isEmpty || en.isEmpty) return ItemDescription(en, null, null, 0);
    var hit = 0, total = 0;
    final out = <String>[];
    for (final line in en.split('\n')) {
      if (!CatalogTranslation.eligible(line)) {
        out.add(line);
        continue;
      }
      total++;
      final t = memory[CatalogTranslation.hashOf(line.trim())];
      if (t != null) hit++;
      out.add(t ?? line);
    }
    if (hit == 0) return ItemDescription(en, null, null, 0);
    return ItemDescription(en, out.join('\n'), 'memory', total == 0 ? 0 : hit / total);
  }
}

/// Preço por lote em texto: "1 po" ou "1 pp por 10".
String lotPrice(String money, int? per, {required bool pt}) =>
    per == null || per <= 1 ? money : (pt ? '$money por $per' : '$money per $per');
