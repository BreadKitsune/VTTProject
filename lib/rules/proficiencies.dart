/// Proficiências atuais do personagem (José, 31/12): graus em cada categoria
/// de armadura e de arma, magia e CD de classe, como o PF2e e o SF2e contam.
/// O grau parte da classe e sobe com as concessões `rank` até o nível atual
/// (as mesmas que [AncestryRules.syncRanks] aplica); o que o mestre ajustou à
/// mão (os campos de grau da ficha) também vale, valendo o maior.
library;

import 'ancestry_rules.dart';
import 'character.dart';
import 'rules_engine.dart';

const armorCategories = ['unarmored', 'light', 'medium', 'heavy'];
const weaponCategories = ['unarmed', 'simple', 'martial', 'advanced'];

/// Proficiências de um personagem.
class CurrentProficiencies {
  CurrentProficiencies({
    required this.armor,
    required this.weapons,
    required this.specificWeapons,
    required this.spell,
    required this.classDc,
    required this.worn,
  });

  /// Grau por categoria de armadura ([armorCategories]).
  final Map<String, int> armor;

  /// Grau por categoria de arma ([weaponCategories]).
  final Map<String, int> weapons;

  /// Armas avulsas da classe (ids), no grau das armas simples.
  final List<String> specificWeapons;

  /// Grau em magia (0 = não conjura).
  final int spell;

  /// Grau da CD de classe (0 = sem CD de classe).
  final int classDc;

  /// Categoria da armadura vestida ('unarmored' sem armadura).
  final String worn;
}

/// O sistema conta proficiência por categoria (PF2e/SF2e).
bool hasCategoryProficiencies(RulesEngine e) => e.inputs.any((i) => i['id'] == 'simpleRank');

CurrentProficiencies currentProficiencies(RulesEngine e, Character c) {
  final cls = e.classOf(c);
  int input(String id) => ((c.inputs[id] ?? e.inputs.where((i) => i['id'] == id).firstOrNull?['default'] ?? 0) as num).toInt();

  // Base da classe.
  final armor = <String, int>{
    for (final k in armorCategories)
      k: ((cls?['defenseRanks'] as Map?)?[k] as num?)?.toInt() ?? (((cls?['armorProficiencies'] as List?)?.contains(k) ?? false) ? 1 : 0),
  };
  final weaponList = [for (final w in ((cls?['weaponProficiencies'] as List?) ?? const [])) '$w'];
  final weapons = <String, int>{
    for (final k in weaponCategories) k: weaponList.contains(k) ? (((cls?['proficiencyRanks'] as Map?)?[k] as num?)?.toInt() ?? 1).clamp(1, 4) : 0,
  };
  var spell = ((cls?['inputDefaults'] as Map?)?['spellRank'] as num?)?.toInt() ?? 0;
  var classDc = cls == null ? 0 : ((cls['classDcRank'] as num?)?.toInt() ?? 1);

  // Concessões até o nível atual (classe, talentos, ancestralidade).
  void up(Map<String, int> m, String k, int r) {
    if ((m[k] ?? 0) < r) m[k] = r;
  }

  for (final (_, g) in e.grants(c, 'rank')) {
    var r = ((g['rank'] as num?) ?? 1).toInt();
    ((g['ranks'] as Map?) ?? const {}).forEach((lvl, v) {
      if ((int.tryParse('$lvl') ?? 99) <= c.level && (v as num) > r) r = v.toInt();
    });
    final t = '${g['target']}';
    if (armorCategories.contains(t)) up(armor, t, r);
    if (weaponCategories.contains(t)) up(weapons, t, r);
    if (t == 'spell' && r > spell) spell = r;
    if (t == 'classDC' && r > classDc) classDc = r;
  }

  // Ajustes da ficha (o que o cálculo usa de fato).
  for (final k in weaponCategories) {
    up(weapons, k, input('${k}Rank'));
  }
  if (cls != null && input('spellRank') > spell) spell = input('spellRank');
  final worn = '${e.armorOf(c)?['category'] ?? 'unarmored'}';
  if (armor.containsKey(worn)) up(armor, worn, input('armorRank'));

  return CurrentProficiencies(
    armor: armor,
    weapons: weapons,
    specificWeapons: [for (final w in weaponList) if (!weaponCategories.contains(w)) w],
    spell: spell,
    classDc: classDc,
    worn: worn,
  );
}
