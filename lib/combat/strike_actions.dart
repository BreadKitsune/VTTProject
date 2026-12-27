/// Ações que são um Golpe com algo a mais (José, 27/12): Mirar do operativo,
/// Ataque Poderoso, Golpe Repentino... Ao usar, a mesa simula um ataque
/// comum com a arma equipada (a distância ou corpo a corpo, como a ação
/// pede) e soma o dano extra da ação ao acertar.
///
/// Vem de uma tabela das ações conhecidas e, para as outras, do texto em
/// inglês ("Make a ranged Strike... deals an additional 1d6 precision
/// damage"). Ações com dois ou mais Golpes ficam como antes (só o texto).
library;

import '../games/translations.dart' show originalText;
import 'ability_actions.dart' show abilityId;

class StrikeAction {
  const StrikeAction({this.ranged, this.extra, this.extraType, this.weaponDice = 0});

  /// true: só arma a distância; false: só corpo a corpo; null: qualquer.
  final bool? ranged;

  /// Dano extra em dados fixos ("2d4"), ou null.
  final String? extra;

  /// Tipo do dano extra (precision, fire...), ou null (o da arma).
  final String? extraType;

  /// Dados extras do próprio dado da arma (Ataque Poderoso: 1 a 3).
  final int weaponDice;

  /// Dano extra para a arma de dano [weaponDamage] ("1d8+4" → dado d8).
  String? extraFor(String weaponDamage) {
    final parts = <String>[?extra];
    if (weaponDice > 0) {
      final die = RegExp(r'd(\d+)').firstMatch(weaponDamage)?[1] ?? '6';
      parts.add('${weaponDice}d$die');
    }
    return parts.isEmpty ? null : parts.join('+');
  }
}

/// Nível em que o número de dados sobe (1, 5, 11, 17 → 1 a 4).
int _byLevel(int level, List<int> steps) => steps.where((s) => level >= s).length;

String _plain(Object? v) => originalText(v, '').replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'@\w+\[[^\]]*\](\{([^}]*)\})?'), r' $2 ');

const _words = {'one': 1, 'two': 2, 'three': 3, 'four': 4, 'an': 1, 'a': 1};

/// A ação [action] da habilidade [ability] é um Golpe com extra? [level]:
/// nível do personagem (os dados sobem com ele).
StrikeAction? strikeActionOf(Map ability, Map action, int level) {
  final ids = {abilityId(ability), '${action['id'] ?? ''}'};
  // Tabela das conhecidas (o texto delas não traz o número de dados).
  if (ids.contains('sharpshooter') || ids.contains('aim')) {
    return StrikeAction(ranged: true, extra: '${_byLevel(level, const [1, 5, 11, 17])}d4', extraType: 'precision');
  }
  if (ids.contains('power_attack') || ids.contains('vicious_swing')) {
    return StrikeAction(ranged: false, weaponDice: _byLevel(level, const [1, 10, 18]));
  }
  // Finalizações do espadachim: o dano de Golpe Preciso (2d6 a 6d6).
  final traits = [for (final t in (ability['traits'] as List?) ?? const []) '$t'.toLowerCase()];
  if (traits.contains('finisher') && RegExp(r'\bstrike\b', caseSensitive: false).hasMatch(_plain(ability['text'] ?? ability['description']))) {
    return StrikeAction(extra: '${2 + _byLevel(level, const [5, 9, 13, 17])}d6', extraType: 'precision');
  }
  final strike = action['strike'];
  if (strike is Map) {
    return StrikeAction(
      ranged: strike['ranged'] as bool?,
      extra: strike['extra'] as String?,
      extraType: strike['extraType'] as String?,
      weaponDice: ((strike['weaponDice'] as num?) ?? 0).toInt(),
    );
  }
  final text = '${_plain(action['description'])} ${_plain(ability['description'] ?? ability['text'] ?? ability['summary'])}';
  return strikeFromText(text);
}

/// Lê o Golpe e o dano extra do texto (inglês); null se não é um Golpe só.
StrikeAction? strikeFromText(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  final low = t.toLowerCase();
  final m = RegExp(r'\b(make|makes|attempt|attempts) (a|one|an) (melee |ranged )?strike\b').firstMatch(low);
  if (m == null) return null;
  // Dois Golpes ou mais: fica como estava.
  if (RegExp(r'\b(two|three|second|another|additional) (melee |ranged )?strikes?\b|strike twice|flurry').hasMatch(low)) return null;
  final kind = m[3]?.trim();
  final ranged = kind == 'ranged' ? true : (kind == 'melee' ? false : null);
  String? extra;
  String? type;
  var weaponDice = 0;
  final dice = RegExp(r'(?:additional|extra) (\d+d\d+)(?: (\w+))? damage').firstMatch(low);
  if (dice != null) {
    extra = dice[1];
    final w = dice[2];
    if (w != null && !const {'weapon', 'points'}.contains(w)) type = w;
  } else {
    // "one additional weapon die of damage", "an extra weapon damage die".
    final die = RegExp(r'\b(\w+) (?:additional|extra) (?:weapon )?(?:damage )?di(?:e|ce) of (?:weapon )?damage|'
            r'\b(\w+) (?:additional|extra) weapon damage di(?:e|ce)\b')
        .firstMatch(low);
    if (die != null) {
      final w = die[1] ?? die[2]!;
      weaponDice = _words[w] ?? int.tryParse(w) ?? 1;
    }
  }
  return StrikeAction(ranged: ranged, extra: extra, extraType: type, weaponDice: weaponDice);
}
