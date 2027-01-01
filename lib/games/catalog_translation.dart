import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

/// Camada de tradução dos catálogos (ancestralidades, antecedentes, classes,
/// talentos e divindades vindos dos arquivos `_*.json`).
///
/// Os catálogos ficam no original (inglês). A tradução é uma memória em
/// `games/<id>/translations/catalog/<idioma>.json`:
/// `{"meta": {...}, "segments": {"<hash>": "tradução"}}`, onde o hash são os
/// 16 primeiros dígitos hexadecimais do SHA-1 de uma linha do texto em
/// inglês. Cada texto exibido é traduzido linha a linha; linha sem tradução
/// fica no original. O resultado vira `{"en": original, "tr": tradução}`,
/// como nas outras traduções (o original continua disponível).
///
/// Mesmas regras de campo de `tools/catalog_tr/inventory.py`.
class CatalogTranslation {
  CatalogTranslation._();

  // 'spells' (José, 31/12): descrição curta, alvos e intensificação das
  // magias pela memória, quando não houver tradução por caminho.
  static const sections = ['ancestries', 'backgrounds', 'classes', 'catalogFeats', 'deities', 'spells'];

  static const displayKeys = {
    'name', 'summary', 'text', 'description', 'label', 'prompt', 'title', 'heritageLabel', 'subclassLabel', 'progression', 'note', 'trigger',
    'requirements', 'frequency', 'rows', 'manual', 'target', 'higher', //
  };

  static const skipKeys = {
    'grants', 'prereqs', 'traits', 'key', 'id', 'source', 'aliases', 'creatureTraits', 'languages', 'additionalLanguages', 'boostSlots', 'flawSlots',
    'boosts', 'flaws', 'featIds', 'classFeatIds', 'ancestryIds', 'classIds', 'heritageIds', 'when', 'condition', 'values', 'slug', 'groups', 'rarity',
    'category', 'kind', 'actions', 'vision', 'size', 'fields', 'keyAttributes', 'keyAttribute', 'saveRanks', 'otherRanks', 'proficiencyRanks',
    'defenseRanks', 'inputDefaults', 'skillChoices', 'trainedSkills', 'featLevels', 'grantedActions', 'situational', 'abilities', 'naturalAttacks',
    'traitsGranted', 'armorProficiencies', 'weaponProficiencies', 'prereq', 'autoManifestations', 'legacySubclasses', 'features', 'spellcasting',
    'startingSpells', 'focus', //
  };

  static final _letters = RegExp(r'[A-Za-z]{2,}');
  static final _identifier = RegExp(r'^[a-z0-9_\-.:]+$');

  /// Linha que entra na tradução (texto, não identificador técnico).
  static bool eligible(String line) {
    final s = line.trim();
    return s.isNotEmpty && _letters.hasMatch(s) && !_identifier.hasMatch(s);
  }

  static String hashOf(String line) => sha1.convert(utf8.encode(line)).toString().substring(0, 16);

  static final Map<String, Map<String, String>?> _cache = {};

  static void clearCache() {
    _cache.clear();
    _textCache.clear();
  }

  /// Memória de tradução do sistema no idioma [lang] (null se não houver).
  static Future<Map<String, String>?> memory(String systemId, String lang, {AssetBundle? bundle, String? userFolder}) async {
    final key = '$systemId|$lang|${userFolder ?? ''}';
    if (_cache.containsKey(key)) return _cache[key];
    return _cache[key] = memoryFrom(await memoryText(systemId, lang, bundle: bundle, userFolder: userFolder));
  }

  /// Texto da memória do idioma (pasta do usuário primeiro).
  static Future<String?> memoryText(String systemId, String lang, {AssetBundle? bundle, String? userFolder}) async {
    final sep = Platform.pathSeparator;
    final file = userFolder == null ? null : File('$userFolder${sep}translations${sep}catalog$sep$lang.json');
    try {
      return file != null && file.existsSync() ? file.readAsStringSync() : await (bundle ?? rootBundle).loadString('games/$systemId/translations/catalog/$lang.json');
    } catch (_) {
      return null;
    }
  }

  /// Memória a partir do texto do arquivo (Dart puro: roda num isolate).
  static Map<String, String>? memoryFrom(String? text) {
    if (text == null) return null;
    try {
      final segs = (jsonDecode(text) as Map)['segments'] as Map?;
      return segs == null ? null : {for (final e in segs.entries) if (e.value is String) '${e.key}': e.value as String};
    } catch (_) {
      return null;
    }
  }

  /// Linha a linha pela memória: {en, tr} se alguma linha foi traduzida.
  static Object? _translate(String s, Map<String, String> memory, Map<String, String> hashes, {void Function()? hit, void Function()? miss}) {
    final lines = s.split('\n');
    var changed = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!eligible(line)) continue;
      final t = line.trim();
      final pt = memory[hashes[t] ??= hashOf(t)];
      if (pt == null) {
        miss?.call();
        continue;
      }
      hit?.call();
      changed = true;
      final lead = line.substring(0, line.indexOf(t));
      lines[i] = '$lead$pt';
    }
    return changed ? {'en': s, 'tr': lines.join('\n')} : null;
  }

  static final Map<String, String> _hashes = {};
  static final Map<String, Object?> _textCache = {};

  /// Traduz na hora um texto montado depois da carga do sistema (ex.:
  /// habilidades e ações concedidas da ancestralidade; José, 30/12, as Asas
  /// do strix). Usa a memória já carregada do sistema; sem ela, fica igual.
  static Object? localizeText(String systemId, String? lang, Object? s) {
    if (s is! String || lang == null || lang == 'en') return s;
    final prefix = '$systemId|$lang|';
    final memory = _cache.entries.where((e) => e.key.startsWith(prefix) && e.value != null).firstOrNull?.value;
    if (memory == null) return s;
    final key = '$prefix$s';
    return _textCache.containsKey(key) ? _textCache[key] ?? s : (_textCache[key] = _translate(s, memory, _hashes)) ?? s;
  }

  /// Guarda uma memória já montada (ex.: no isolate da lista de jogos).
  static void seed(String systemId, String lang, String? userFolder, Map<String, String>? memory) {
    _cache['$systemId|$lang|${userFolder ?? ''}'] = memory;
    _textCache.clear();
  }

  /// Traduz as seções de catálogo de [data] (no lugar). Retorna as contagens
  /// de linhas: traduzidas e sem tradução.
  static ({int translated, int missing}) apply(Map<String, dynamic> data, Map<String, String> memory) {
    final hashes = <String, String>{};
    var translated = 0, missing = 0;
    Object? tr(String s) => _translate(s, memory, hashes, hit: () => translated++, miss: () => missing++);

    // Devolve o nó (ou uma cópia não tipada, se ele não aceitar {en, tr}:
    // ex. Map<String, String> vindo dos arquivos antigos).
    // Objetos compartilhados (o mesmo talento em várias listas) são
    // traduzidos uma vez só; {en, tr} já pronto não é tocado de novo.
    final seen = Set<Object>.identity();
    Object? walk(Object? node, bool display) {
      if (node == null || node is String || node is num || node is bool) return node;
      if (!seen.add(node)) return node;
      // Já localizado ({en, tr} ou {en, pt} dos arquivos antigos): fica como está.
      if (node is Map && node.containsKey('en') && (node.containsKey('tr') || node.containsKey('pt'))) return node;
      if (node is Map) {
        var m = node;
        for (final k in node.keys.toList()) {
          if (skipKeys.contains(k)) continue;
          final v = m[k];
          final d = display || displayKeys.contains(k);
          final nv = v is String ? (d ? tr(v) : null) : walk(v, d);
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
          final v = l[i];
          final nv = v is String ? (display ? tr(v) : null) : walk(v, display);
          if (nv == null || identical(nv, v)) continue;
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

    for (final s in sections) {
      final v = data[s];
      final nv = walk(v, false);
      if (!identical(nv, v)) data[s] = nv;
    }
    return (translated: translated, missing: missing);
  }

  /// Aplica a memória do idioma [lang] em [data], se existir.
  static Future<void> localize(String systemId, Map<String, dynamic> data, String lang, {AssetBundle? bundle, String? userFolder}) async {
    if (!sections.any((s) => data[s] is List && (data[s] as List).isNotEmpty)) return;
    final m = await memory(systemId, lang, bundle: bundle, userFolder: userFolder);
    if (m != null && m.isNotEmpty) apply(data, m);
  }
}
