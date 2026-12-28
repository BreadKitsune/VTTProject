import 'dart:convert';

import 'package:flutter/services.dart';

/// Traduções reutilizáveis das fichas de criaturas (José, 28/12), em
/// `games/_shared/creature_terms_pt.json`: tamanhos, traços, perícias,
/// idiomas, imunidades, tipos de dano, ataques e habilidades. Os dados
/// continuam em inglês (as regras leem o original); só a ficha mostra a
/// tradução. Um ataque traduz só o nome: as garras de um gato e as de um
/// dragão viram "garras", e cada uma mantém o próprio dano.
class CreatureTerms {
  CreatureTerms._();

  static Map<String, Map<String, String>> _pt = const {};

  static Future<void> load({AssetBundle? bundle}) async {
    try {
      use(jsonDecode(await (bundle ?? rootBundle).loadString('games/_shared/creature_terms_pt.json')) as Map);
    } catch (_) {}
  }

  /// Usa a tabela já lida (testes e carga).
  static void use(Map raw) {
    _pt = {
      for (final e in raw.entries)
        if (e.value is Map && e.key != 'meta')
          '${e.key}': {for (final x in (e.value as Map).entries) '${x.key}'.toLowerCase(): '${x.value}'},
    };
  }

  static bool get loaded => _pt.isNotEmpty;

  static String? _get(String section, String en) => _pt[section]?[en.trim().toLowerCase()];

  /// Mantém a maiúscula inicial do original.
  static String _case(String original, String tr) {
    if (original.isEmpty || tr.isEmpty) return tr;
    final up = original[0] != original[0].toLowerCase();
    return up ? tr[0].toUpperCase() + tr.substring(1) : tr;
  }

  static String _plain(String section, String en, bool pt) => !pt ? en : _case(en, _get(section, en) ?? en);

  static String size(String en, {required bool pt}) => _plain('sizes', en, pt);
  static String trait(String en, {required bool pt}) => _plain('traits', en, pt);
  static String skill(String en, {required bool pt}) => _plain('skills', en, pt);
  static String damage(String en, {required bool pt}) => !pt ? en : (_get('damage', en) ?? _get('damage', en.replaceAll('_', ' ')) ?? en);

  /// Texto de dano ("1d4+1 piercing plus 1d6 fire") com os tipos traduzidos.
  static String damageText(String text, {required bool pt}) => !pt
      ? text
      : text.replaceAllMapped(RegExp(r'[A-Za-z_]+(?: iron)?'), (m) => _get('damage', m[0]!) ?? _get('damage', m[0]!.replaceAll('_', ' ')) ?? m[0]!);

  static final _tags = RegExp(r'</?i>');
  static final _feet = RegExp(r'(\d+)\s*(?:feet|foot|ft\.?)', caseSensitive: false);

  /// Uma parte de idioma/imunidade, com o que vier entre parênteses.
  static String _phrase(String section, String part) {
    var t = part.replaceAll(_tags, '').trim();
    if (t.isEmpty) return t;
    final whole = _get(section, t);
    if (whole != null) return _case(t, whole);
    // "telepathy 100 feet (page 362)" → "telepatia 100 pés (página 362)".
    final paren = RegExp(r'^(.*?)\s*\((.*)\)\s*$').firstMatch(t);
    if (paren != null) {
      final head = paren[1]!.trim(), inside = paren[2]!.trim();
      final h = head.isEmpty ? '' : _phrase(section, head);
      return '${h.isEmpty ? '' : '$h '}(${_get(section, inside) ?? _get('languages', inside) ?? _phrase(section, inside)})';
    }
    final feet = _feet.firstMatch(t);
    if (feet != null) {
      final head = t.substring(0, feet.start).trim();
      final rest = t.substring(feet.end).trim();
      final hTr = head.isEmpty ? '' : (_get(section, head) ?? _telepathy(head) ?? head);
      return [if (hTr.isNotEmpty) hTr, '${feet[1]} pés', if (rest.isNotEmpty) _phrase(section, rest)].join(' ');
    }
    return _telepathy(t) ?? t;
  }

  static String? _telepathy(String t) => switch (t.toLowerCase()) {
        'telepathy' => 'telepatia',
        'fiendish telepathy' => 'telepatia ínfera',
        'digital telepathy' => 'telepatia digital',
        'shortwave' => 'ondas curtas',
        'carbuncle empathy' => 'empatia com carbúnculos',
        _ => null,
      };

  /// Idiomas ("Common, Draconic; telepathy 100 feet").
  static String languages(String text, {required bool pt}) {
    if (!pt) return text.replaceAll(_tags, '');
    return text.split(RegExp(r'\s*([,;])\s*')).map((p) => _phrase('languages', p)).where((p) => p.isNotEmpty).join(', ');
  }

  static String immunity(String en, {required bool pt}) => !pt ? en : _phrase('immunities', en);

  // Runas e propriedades de armas mágicas ("_keen returning hatchet_").
  static List<String> get _runes => [...(_pt['runes']?.keys ?? const <String>[])]..sort((a, b) => b.length - a.length);

  /// Nome de um ataque.
  static String strike(String en, {required bool pt}) {
    if (!pt) return en.replaceAll('_', '').replaceFirst(RegExp(r'^[;\]\s]+'), '');
    var t = en.replaceAll('_', ' ').replaceFirst(RegExp(r'^[;\]\s]+'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final whole = _get('strikes', t);
    if (whole != null) return _case(t, whole);
    // Tira as runas (no começo ou no meio) e põe entre parênteses no fim.
    final found = <(int, String)>[];
    final low = t.toLowerCase();
    var changed = true;
    while (changed) {
      changed = false;
      for (final r in _runes) {
        final re = RegExp('(^|\\s)${RegExp.escape(r)}(\\s|\$)', caseSensitive: false);
        if (re.hasMatch(t) && t.toLowerCase() != r) {
          t = t.replaceFirst(re, ' ').trim();
          found.add((low.indexOf(r), _pt['runes']![r]!));
          changed = true;
        }
      }
    }
    final base = _get('strikes', t);
    if (base == null) return en.replaceAll('_', '');
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return found.isEmpty ? _case(t, base) : '${_case(t, base)} (${found.map((f) => f.$2).join(', ')})';
  }

  /// O ataque tem tradução na tabela (mesmo que igual, como "kukri")?
  static bool knowsStrike(String en) {
    final t = en.replaceAll('_', ' ').replaceFirst(RegExp(r'^[;\]\s]+'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return _get('strikes', t) != null || strike(en, pt: true) != en.replaceAll('_', '');
  }

  static final _bonusTail = RegExp(r'^(.*?)\s*([+-]\d+)$');

  /// Nome de uma habilidade ("Frightful Presence", "fist +4").
  static String ability(String en, {required bool pt}) {
    if (!pt) return en;
    final own = _get('abilities', en);
    if (own != null) return _case(en, own);
    final m = _bonusTail.firstMatch(en.trim());
    if (m != null) {
      final s = strike(m[1]!, pt: true);
      if (s != m[1]!.replaceAll('_', '')) return '$s ${m[2]}';
    }
    final st = _get('strikes', en);
    return st == null ? en : _case(en, st);
  }
}
