import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'catalog_translation.dart';

/// Traduções dos sistemas de jogo. Cada sistema guarda as regras no original
/// (inglês) e as traduções à parte, em `games/<id>/translations/<idioma>.json`,
/// que só trocam nomes e descrições.
///
/// A chave de cada texto é o caminho dele no JSON: chaves de objeto e, em
/// listas, o "id" do item (ou o índice). Ex.: `classes/fighter/name`.
/// Seções: system, actions, bestiary, items, feats.
///
/// Ao carregar, cada texto traduzido vira `{"en": original, "tr": tradução}`;
/// a interface mostra a tradução e mantém o original (AppStrings.pick).
class GameTranslations {
  /// Idioma em que os textos dos sistemas aparecem: segue o idioma do app
  /// (José, 31/12: uma opção só, dentro e fora do jogo). Null = original.
  static String? language;

  /// Tradução que fica carregada nos dados (mesmo com o app em inglês): a
  /// troca de idioma dentro do jogo só muda o que aparece, sem recarregar.
  static String get dataLanguage => language ?? 'pt';

  static final Map<String, Map<String, dynamic>?> _cache = {};

  /// Pastas extras (sistemas do usuário): id → pasta do sistema.
  static final Map<String, String> userFolders = {};

  static void clearCache() {
    _cache.clear();
    CatalogTranslation.clearCache();
  }

  /// Idiomas disponíveis para o sistema [systemId] (ex.: ['pt']).
  static Future<List<({String code, String name})>> available(String systemId, {AssetBundle? bundle}) async {
    final out = <({String code, String name})>[];
    final seen = <String>{};
    Future<void> addFrom(String code, String text) async {
      if (!seen.add(code)) return;
      try {
        final meta = (jsonDecode(text) as Map)['meta'] as Map?;
        out.add((code: code, name: '${meta?['name'] ?? code}'));
      } catch (_) {
        out.add((code: code, name: code));
      }
    }

    try {
      final manifest = await AssetManifest.loadFromAssetBundle(bundle ?? rootBundle);
      for (final a in manifest.listAssets()) {
        final prefix = 'games/$systemId/translations/';
        // Subpastas (catalog/, imported/) são camadas do mesmo idioma.
        if (a.startsWith(prefix) && a.endsWith('.json') && !a.substring(prefix.length).contains('/')) {
          await addFrom(a.substring(prefix.length, a.length - 5), await (bundle ?? rootBundle).loadString(a));
        }
      }
    } catch (_) {}
    final folder = userFolders[systemId];
    if (folder != null) {
      final dir = Directory('$folder${Platform.pathSeparator}translations');
      if (dir.existsSync()) {
        for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
          final name = f.uri.pathSegments.last;
          await addFrom(name.substring(0, name.length - 5), f.readAsStringSync());
        }
      }
    }
    return out;
  }

  /// Tabela de tradução do sistema no idioma escolhido (null sem tradução).
  static Future<Map<String, dynamic>?> table(String systemId, {String? lang, AssetBundle? bundle}) async {
    final code = lang ?? language;
    if (code == null) return null;
    final key = '$systemId|$code';
    if (_cache.containsKey(key)) return _cache[key];
    final (manual, imported) = await layerTexts(systemId, code, bundle: bundle);
    return _cache[key] = tableFrom(manual, imported);
  }

  /// Textos das duas camadas do idioma [code]: a manual (`<code>.json`) e a
  /// importada (`imported/<code>.json`). A pasta do usuário vence a empacotada.
  static Future<(String?, String?)> layerTexts(String systemId, String code, {AssetBundle? bundle}) async {
    final folder = userFolders[systemId];
    final sep = Platform.pathSeparator;
    Future<String?> read(String rel) async {
      final f = folder == null ? null : File('$folder${sep}translations$sep${rel.replaceAll('/', sep)}');
      try {
        if (f != null && f.existsSync()) return f.readAsStringSync();
        return await (bundle ?? rootBundle).loadString('games/$systemId/translations/$rel');
      } catch (_) {
        return null;
      }
    }

    return (await read('$code.json'), await read('imported/$code.json'));
  }

  /// Tabela pronta a partir dos textos das camadas (Dart puro: roda num
  /// isolate). A camada importada só completa o que a manual não tem.
  static Map<String, dynamic>? tableFrom(String? manual, String? imported) {
    Map<String, dynamic>? t;
    try {
      if (manual != null) t = jsonDecode(manual) as Map<String, dynamic>;
    } catch (_) {
      t = null;
    }
    try {
      if (imported != null) t = mergeLayers(t, jsonDecode(imported) as Map<String, dynamic>);
    } catch (_) {}
    return t;
  }

  /// Guarda uma tabela já montada (ex.: no isolate da lista de jogos).
  static void seed(String systemId, String code, Map<String, dynamic>? table) => _cache['$systemId|$code'] = table;

  /// Junta a tradução manual [manual] com a camada [imported]: por seção, as
  /// chaves manuais vencem; metadados da camada (meta, catalogImport) ficam de fora.
  static Map<String, dynamic> mergeLayers(Map<String, dynamic>? manual, Map<String, dynamic> imported) {
    final out = <String, dynamic>{...?manual};
    for (final MapEntry(:key, :value) in imported.entries) {
      if (key == 'meta' || key == 'catalogImport' || value is! Map) continue;
      final m = out[key];
      out[key] = <String, dynamic>{...value.cast<String, dynamic>(), if (m is Map) ...m.cast<String, dynamic>()};
    }
    return out;
  }

  /// Aplica a seção [section] da tradução em [data] (no lugar).
  static Future<T> localize<T>(String systemId, String section, T data, {String? lang, AssetBundle? bundle}) async {
    final t = await table(systemId, lang: lang, bundle: bundle);
    final s = t?[section];
    if (s is Map && s.isNotEmpty) apply(data, Map<String, dynamic>.from(s));
    return data;
  }

  /// Traduz um sistema inteiro: regras, ações e os talentos dos catálogos
  /// (que usam a mesma tabela de `_feats.json`, por ID).
  static Future<void> localizeSystem(String systemId, Map<String, dynamic> data, {AssetBundle? bundle}) async {
    final code = dataLanguage;
    final hasCatalogs = CatalogTranslation.sections.any((s) => data[s] is List && (data[s] as List).isNotEmpty);
    localizeSystemWith(data, await table(systemId, bundle: bundle),
        hasCatalogs ? await CatalogTranslation.memory(systemId, code, bundle: bundle, userFolder: userFolders[systemId]) : null);
  }

  /// [localizeSystem] com a tabela e a memória dos catálogos já carregadas
  /// (Dart puro: roda num isolate).
  static void localizeSystemWith(Map<String, dynamic> data, Map<String, dynamic>? table, Map<String, String>? memory) {
    void section(String name, Object node) {
      final s = table?[name];
      if (s is Map && s.isNotEmpty) apply(node, Map<String, dynamic>.from(s));
    }

    section('system', data);
    section('actions', data);
    if (data['catalogFeats'] is List) section('feats', {'feats': data['catalogFeats']});
    // Catálogos (_ancestries/_classes/_backgrounds): memória por linha, depois
    // das traduções por caminho (o que já virou {en, tr} fica como está).
    if (memory != null && memory.isNotEmpty && CatalogTranslation.sections.any((s) => data[s] is List && (data[s] as List).isNotEmpty)) {
      CatalogTranslation.apply(data, memory);
    }
  }

  static String _seg(Object? item, int index) {
    if (item is Map) {
      final id = item['id'];
      if (id is String || id is int) return '$id';
    }
    return '$index';
  }

  /// Troca cada texto cujo caminho está em [table] por {en, tr}.
  static void apply(Object? node, Map<String, dynamic> table, [String path = '']) => _apply(node, table, path);

  /// Devolve o nó, ou uma cópia não tipada quando ele não aceita {en, tr}
  /// (ex.: `{'text': '...'}` montado em código vira `Map<String, String>`).
  static Object? _apply(Object? node, Map<String, dynamic> table, String path) {
    if (node is Map) {
      var m = node;
      for (final k in node.keys.toList()) {
        final v = m[k];
        final p = path.isEmpty ? '$k' : '$path/$k';
        final t = v is String ? table[p] : null;
        final nv = v is String ? (t is String ? {'en': v, 'tr': t} : null) : _apply(v, table, p);
        if (nv == null || identical(nv, v)) continue;
        try {
          m[k] = nv;
        } on TypeError {
          m = Map<String, dynamic>.from(m)..[k] = nv;
        }
      }
      return m;
    } else if (node is List) {
      var l = node;
      for (var i = 0; i < node.length; i++) {
        final item = l[i];
        Object? nv;
        if (item is String) {
          final t = table['$path/$i'];
          if (t is String) nv = {'en': item, 'tr': t};
        } else {
          final seg = _seg(item, i);
          nv = _apply(item, table, '$path/$seg');
          // Item que ganhou "id" depois: as traduções antigas pelo índice
          // continuam valendo (só troca o que ainda não foi traduzido).
          if (seg != '$i') nv = _apply(nv, table, '$path/$i');
        }
        if (nv == null || identical(nv, item)) continue;
        try {
          l[i] = nv;
        } on TypeError {
          l = List<dynamic>.from(l)..[i] = nv;
        }
      }
      return l;
    }
    return node;
  }

  /// Cópia profunda de JSON (o original fica intacto para o multiplayer).
  static Map<String, dynamic> deepCopy(Map<String, dynamic> m) => jsonDecode(jsonEncode(m)) as Map<String, dynamic>;
}

/// Texto original (inglês) de um campo que pode estar traduzido ({en, tr}).
String originalText(Object? v, [String fallback = '']) {
  if (v is Map) return '${v['en'] ?? v['pt'] ?? (v.isEmpty ? fallback : v.values.first)}';
  return v == null ? fallback : '$v';
}

/// Tradução de um campo, se houver.
String? translatedText(Object? v) => v is Map ? (v['tr'] ?? v['pt'])?.toString() : null;

/// Texto de um campo no idioma escolhido (inglês: o original).
String shownText(Object? v, [String fallback = '']) =>
    GameTranslations.language == null ? originalText(v, fallback) : translatedText(v) ?? originalText(v, fallback);
