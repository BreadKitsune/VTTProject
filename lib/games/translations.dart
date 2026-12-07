import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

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
  /// Idioma das traduções escolhido pelo usuário (vale para todos os
  /// sistemas que tiverem esse idioma). Null = original.
  static String? language;

  static final Map<String, Map<String, dynamic>?> _cache = {};

  /// Pastas extras (sistemas do usuário): id → pasta do sistema.
  static final Map<String, String> userFolders = {};

  static void clearCache() => _cache.clear();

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
        if (a.startsWith(prefix) && a.endsWith('.json')) {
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
    Map<String, dynamic>? t;
    final folder = userFolders[systemId];
    final userFile = folder == null ? null : File('$folder${Platform.pathSeparator}translations${Platform.pathSeparator}$code.json');
    try {
      if (userFile != null && userFile.existsSync()) {
        t = jsonDecode(userFile.readAsStringSync()) as Map<String, dynamic>;
      } else {
        t = jsonDecode(await (bundle ?? rootBundle).loadString('games/$systemId/translations/$code.json'))
            as Map<String, dynamic>;
      }
    } catch (_) {
      t = null;
    }
    return _cache[key] = t;
  }

  /// Aplica a seção [section] da tradução em [data] (no lugar).
  static Future<T> localize<T>(String systemId, String section, T data, {String? lang, AssetBundle? bundle}) async {
    final t = await table(systemId, lang: lang, bundle: bundle);
    final s = t?[section];
    if (s is Map && s.isNotEmpty) apply(data, Map<String, dynamic>.from(s));
    return data;
  }

  static String _seg(Object? item, int index) {
    if (item is Map) {
      final id = item['id'];
      if (id is String || id is int) return '$id';
    }
    return '$index';
  }

  /// Troca cada texto cujo caminho está em [table] por {en, tr}.
  static void apply(Object? node, Map<String, dynamic> table, [String path = '']) {
    if (node is Map) {
      for (final k in node.keys.toList()) {
        final v = node[k];
        final p = path.isEmpty ? '$k' : '$path/$k';
        if (v is String) {
          final t = table[p];
          if (t is String) node[k] = {'en': v, 'tr': t};
        } else {
          apply(v, table, p);
        }
      }
    } else if (node is List) {
      for (var i = 0; i < node.length; i++) {
        final item = node[i];
        if (item is String) {
          final t = table['$path/$i'];
          if (t is String) node[i] = {'en': item, 'tr': t};
        } else {
          final seg = _seg(item, i);
          apply(item, table, '$path/$seg');
          // Item que ganhou "id" depois: as traduções antigas pelo índice
          // continuam valendo (só troca o que ainda não foi traduzido).
          if (seg != '$i') apply(item, table, '$path/$i');
        }
      }
    }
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
