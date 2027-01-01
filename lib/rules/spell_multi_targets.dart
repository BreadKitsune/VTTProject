/// Magias com mais de um alvo (José, 31/12), lidas do campo `target` e dos
/// textos de "Heightened" das magias (gerado de games/(sistema)/_actions.json e
/// games/_shared/spell_text_(sistema).json). `t`: alvos no grau base; `h`: grau
/// → alvos ao elevar; `r`: o mesmo alvo pode ser escolhido mais de uma vez
/// (Rajada de Força: um fragmento por ação, dano somado no mesmo alvo).
library;

const spellMultiTargets = <String, Map<String, ({int t, Map<int, int> h, bool r})>>{
  'pf2e': {
    'discern_secrets': (t: 1, h: {5: 2}, r: false),
    'electric_arc': (t: 2, h: {}, r: false),
    'charm': (t: 1, h: {8: 10}, r: false),
    'command': (t: 1, h: {5: 10}, r: false),
    'fear': (t: 1, h: {3: 5}, r: false),
    'force_barrage': (t: 1, h: {}, r: true),
    'illusory_disguise': (t: 1, h: {4: 10}, r: false),
    'infuse_vitality': (t: 3, h: {}, r: false),
    'paranoia': (t: 1, h: {6: 5}, r: false),
    'resist_energy': (t: 1, h: {4: 2, 7: 5}, r: false),
    'shrink': (t: 1, h: {6: 10}, r: false),
    'status': (t: 1, h: {4: 10}, r: false),
    'translate': (t: 1, h: {4: 10}, r: false),
    'water_breathing': (t: 5, h: {}, r: false),
    'water_walk': (t: 1, h: {4: 10}, r: false),
    'dream_message': (t: 1, h: {4: 10}, r: false),
    'haste': (t: 1, h: {7: 6}, r: false),
    'paralyze': (t: 1, h: {7: 10}, r: false),
    'shared_invisibility': (t: 5, h: {}, r: false),
    'slow': (t: 1, h: {6: 10}, r: false),
    'confusion': (t: 1, h: {8: 10}, r: false),
    'suggestion': (t: 1, h: {8: 10}, r: false),
    'banishment': (t: 1, h: {9: 10}, r: false),
    'chameleon_coat': (t: 8, h: {}, r: false),
    'hallucination': (t: 1, h: {6: 10}, r: false),
    'moon_frenzy': (t: 5, h: {}, r: false),
    'subconscious_suggestion': (t: 1, h: {9: 10}, r: false),
    'synesthesia': (t: 1, h: {9: 5}, r: false),
    'umbral_journey': (t: 10, h: {}, r: false),
    'collective_transposition': (t: 2, h: {}, r: false),
    'scintillating_safeguard': (t: 5, h: {}, r: false),
    'teleport': (t: 4, h: {}, r: false),
    'zealous_conviction': (t: 10, h: {}, r: false),
    'interplanar_teleport': (t: 8, h: {}, r: false),
    'mask_of_terror': (t: 1, h: {8: 5}, r: false),
    'true_target': (t: 4, h: {}, r: false),
    'unfettered_pack': (t: 10, h: {}, r: false),
    'dream_council': (t: 12, h: {}, r: false),
    'migration': (t: 5, h: {}, r: false),
    'moment_of_renewal': (t: 6, h: {}, r: false),
    'nature’s_enmity': (t: 5, h: {}, r: false),
    'unfathomable_song': (t: 5, h: {}, r: false),
    'fabricated_truth': (t: 5, h: {}, r: false),
    'primal_herd': (t: 5, h: {}, r: false),
    'focus_soothing_ballad': (t: 9, h: {}, r: false),
    'focus_symphony_of_the_unfettered_heart': (t: 1, h: {9: 4}, r: false),
    'focus_face_in_the_crowd': (t: 1, h: {3: 10}, r: false),
    'focus_life_link': (t: 1, h: {3: 2, 6: 3, 9: 4}, r: false),
    'focus_dread_secret': (t: 6, h: {}, r: false),
    'focus_flurry_of_claws': (t: 2, h: {}, r: false),
    'focus_fey_glamour': (t: 10, h: {}, r: false),
  },
  'sf2e': {
    'analyze_target': (t: 1, h: {3: 10}, r: false),
    'electric_arc': (t: 2, h: {}, r: false),
    'ricochet': (t: 2, h: {}, r: false),
    'cellular_stimulant': (t: 1, h: {6: 6}, r: false),
    'charm': (t: 1, h: {8: 10}, r: false),
    'command': (t: 1, h: {5: 10}, r: false),
    'fear': (t: 1, h: {3: 5}, r: false),
    'force_barrage': (t: 1, h: {}, r: true),
    'illusory_disguise': (t: 1, h: {4: 10}, r: false),
    'infuse_vitality': (t: 3, h: {}, r: false),
    'paranoia': (t: 1, h: {6: 5}, r: false),
    'resist_energy': (t: 1, h: {4: 2, 7: 5}, r: false),
    'shrink': (t: 1, h: {6: 10}, r: false),
    'status': (t: 1, h: {4: 10}, r: false),
    'translate': (t: 1, h: {4: 10}, r: false),
    'void_seed': (t: 1, h: {5: 6}, r: false),
    'water_breathing': (t: 5, h: {}, r: false),
    'water_walk': (t: 1, h: {4: 10}, r: false),
    'electrotether': (t: 2, h: {}, r: false),
    'haste': (t: 1, h: {7: 6}, r: false),
    'life_seal': (t: 1, h: {7: 5, 10: 10}, r: false),
    'paralyze': (t: 1, h: {7: 10}, r: false),
    'slow': (t: 1, h: {6: 10}, r: false),
    'confusion': (t: 1, h: {8: 10}, r: false),
    'suggestion': (t: 1, h: {8: 10}, r: false),
    'banishment': (t: 1, h: {9: 10}, r: false),
    'hallucination': (t: 1, h: {6: 10}, r: false),
    'subconscious_suggestion': (t: 1, h: {9: 10}, r: false),
    'teleport': (t: 4, h: {}, r: false),
    'interplanar_teleport': (t: 8, h: {}, r: false),
    'mask_of_terror': (t: 1, h: {8: 5}, r: false),
    'true_target': (t: 4, h: {}, r: false),
    'unfettered_pack': (t: 10, h: {}, r: false),
    'moment_of_renewal': (t: 6, h: {}, r: false),
    'void_vessel': (t: 10, h: {}, r: false),
    'fabricated_truth': (t: 5, h: {}, r: false),
    'focus_remix': (t: 1, h: {7: 6}, r: false),
    'focus_vitality_web': (t: 2, h: {}, r: false),
    'focus_time_loop': (t: 5, h: {}, r: false),
    'focus_repair_protocols': (t: 2, h: {}, r: false),
  },
};

/// Quantos alvos a magia [id] aceita no grau [rank] (1 = alvo único).
/// Magia de fragmentos ([r]): um por ação gasta ([actions]), mais um por ação
/// a cada 2 graus acima do 1º.
int spellTargetCount(String system, String id, int rank, {int actions = 1}) {
  final e = spellMultiTargets[system]?[id];
  if (e == null) return 1;
  if (e.r) return actions.clamp(1, 3) * (1 + (rank - 1).clamp(0, 9) ~/ 2);
  var n = e.t;
  for (final MapEntry(:key, :value) in e.h.entries) {
    if (rank >= key && value > n) n = value;
  }
  return n;
}

/// O mesmo alvo pode receber mais de um efeito (fragmentos).
bool spellRepeatsTarget(String system, String id) => spellMultiTargets[system]?[id]?.r ?? false;
