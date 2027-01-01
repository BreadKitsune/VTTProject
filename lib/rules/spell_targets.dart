/// Alvos válidos e cura das magias do PF2e/SF2e (José, 31/12).
///
/// - [spellTargetKinds]: quem a magia pode ter como alvo, pelo id. Cada
///   item é uma alternativa ("living+animal" = vivo E animal); vale se o
///   alvo cumprir qualquer uma. Sem entrada = qualquer alvo.
/// - [spellHeals]: cura das magias de alvo único (fórmula do Foundry,
///   system.damage com kind "healing"). [SpellHeal.harms] = tipo de energia
///   que fere em vez de curar: vitalidade fere mortos-vivos, vazio fere vivos
///   (salvaguarda básica de Fortitude).
library;

const spellTargetKinds = <String, List<String>>{
  'vitality_lash': ['undead'],
  'void_warp': ['living'],
  'laughing_fit': ['living'],
  'phantasmal_treasure': ['living'],
  'vampiric_feast': ['living'],
  'harm': ['living', 'undead'],
  'heal': ['living', 'undead'],
  'focus_soothing_mist': ['living', 'undead'],
  'focus_lay_on_hands': ['living', 'undead'],
  'focus_touch_of_the_void': ['living', 'undead'],
  'status': ['living'],
  'regenerate': ['living'],
  'focus_healer_s_blessing': ['living'],
  'focus_diabolic_edict': ['living'],
  'cellular_stimulant': ['living'],
  'desiccate': ['living'],
  'focus_rebuke_death': ['living'],
  'animal_vision': ['animal'],
  'bind_undead': ['undead'],
  'focus_malignant_sustenance': ['undead'],
  'focus_claim_undead': ['undead'],
  'curse_of_lost_time': ['living', 'construct'],
  'bestial_curse': ['living+humanoid'],
  'focus_heal_animal': ['living+animal'],
  'focus_heal_companion': ['animal'],
  'focus_magic_hide': ['animal'],
  'focus_enlarge_companion': ['animal'],
  'instant_virus': ['tech'],
  'upgrade_construct': ['tech'],
  'kill_dash_nine': ['tech'],
  'discharge': ['tech'],
  'control_machine': ['tech'],
  'divine_machine': ['tech'],
  'junkify': ['construct', 'tech'],
};

class SpellHeal {
  const SpellHeal(this.dice, {this.harms});
  final String dice;
  final String? harms;
}

const spellHeals = <String, SpellHeal>{
  'heal': SpellHeal('1d8', harms: 'vitality'),
  'harm': SpellHeal('1d8', harms: 'void'),
  'focus_soothing_mist': SpellHeal('2d8', harms: 'vitality'),
  'soothe': SpellHeal('1d10+4'),
  'breath_of_life': SpellHeal('5d8'),
  'focus_heal_animal': SpellHeal('1d8'),
  'focus_heal_companion': SpellHeal('1d10'),
  'focus_infusion': SpellHeal('1d6'),
};

/// Traços conhecidos do alvo (minúsculos); vazio = não se sabe (aceita).
/// Fichas de jogador contam como humanoides vivos.
Set<String> targetTraits(Map? creature, {bool isCharacter = false}) {
  final out = {for (final t in ((creature?['traits'] as List?) ?? const [])) '$t'.toLowerCase().trim()};
  final type = creature?['creatureType'];
  if (type is String && type.isNotEmpty) out.add(type.toLowerCase());
  if (out.isEmpty && isCharacter) out.add('humanoid');
  return out;
}

/// Morto-vivo (traço do PF2e/SF2e ou o nome em português).
bool isUndeadTraits(Set<String> traits) => traits.contains('undead') || traits.contains('morto-vivo');

bool _has(Set<String> traits, String need) => switch (need) {
      'living' => !isUndeadTraits(traits) && !traits.contains('construct') && !traits.contains('constructo'),
      'undead' => isUndeadTraits(traits),
      _ => traits.contains(need),
    };

/// O alvo serve para a magia [spellId]? Sem restrição ou sem traços
/// conhecidos do alvo: serve.
bool spellTargetAllowed(String spellId, Set<String> traits) {
  final alts = spellTargetKinds[spellId];
  if (alts == null || traits.isEmpty) return true;
  return alts.any((a) => a.split('+').every((n) => _has(traits, n)));
}
