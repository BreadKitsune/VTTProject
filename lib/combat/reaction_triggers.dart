/// Gatilhos das reações (José, 27/12): toda reação tem um gatilho, e a mesa
/// oferece a reação quando ele acontece (perguntar, sempre usar ou nunca,
/// como o ataque de oportunidade).
///
/// O gatilho vem do texto em inglês da habilidade ("Trigger A Strike
/// targeting you fails.") ou do campo `trigger`. [reactionEventOf] lê esse
/// texto e devolve o evento da mesa; o que não dá para ligar a um evento
/// fica 'manual' (o jogador usa pela hotbar ou pela aba Ações).
library;

import '../games/translations.dart' show originalText;
import 'ability_actions.dart' show abilityId, grantedActionsOf;

/// Eventos da mesa que disparam reações.
///
/// - targeted: alguém mira você (ataque ou magia).
/// - strikeMissed: um ataque contra você falha.
/// - hit / crit: você é atingido / sofre um crítico.
/// - damaged: você sofre dano.
/// - allyHit: um aliado perto é atingido ou sofre dano.
/// - leaveReach: alguém sai do seu alcance (ataque de oportunidade).
/// - spellCast: alguém perto conjura uma magia.
/// - turnStart: começo do seu turno. initiative: rolar iniciativa.
/// - zeroHp: você cairia a 0 PV.
/// - ownHit / ownCrit: seu golpe acerta / é crítico. foeDowned: você derruba
///   um inimigo a 0 PV.
/// - saveAttempt / saveFail / saveSuccess: salvaguarda contra magia ou
///   habilidade (antes da rolagem / falha / sucesso).
/// - turnEnd: fim do seu turno.
const reactionEvents = [
  'targeted', 'strikeMissed', 'hit', 'crit', 'damaged', 'allyHit', 'leaveReach', 'spellCast', //
  'turnStart', 'turnEnd', 'initiative', 'zeroHp', 'ownHit', 'ownCrit', 'foeDowned', //
  'saveAttempt', 'saveFail', 'saveSuccess', 'manual',
];

/// Ataque de oportunidade / Golpe Reativo (tratados à parte: rolam o golpe).
const opportunityAbilityIds = {'reactive_strike', 'attack_of_opportunity', 'opportunity_attack'};

/// Distância (casas) para gatilhos de "aliado perto" e "conjura perto".
const reactionNearSquares = 6;

String _plain(Object? v) => originalText(v, '')
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll(RegExp(r'@\w+\[[^\]]*\](\{([^}]*)\})?'), r' $2 ')
    .replaceAll(RegExp(r'[ \t]+'), ' ');

/// Texto do gatilho (inglês) de uma habilidade; vazio se não tiver.
String reactionTriggerText(Map a) {
  final own = _plain(a['trigger']).trim();
  if (own.isNotEmpty) return own;
  for (final k in const ['description', 'text', 'details', 'summary']) {
    final m = RegExp(r'\bTrigger\b\s*:?\s*(.+?)(?:\.(?:\s|$)|;|\n|\bRequirements?\b|\bEffect\b|$)').firstMatch(_plain(a[k]));
    if (m != null && m[1]!.trim().length > 3) return m[1]!.trim();
  }
  return '';
}

/// Evento da mesa para o texto de um gatilho.
String reactionEventOf(String trigger) {
  final t = trigger.toLowerCase();
  if (t.isEmpty) return 'manual';
  bool has(String re) => RegExp(re).hasMatch(t);
  if (has(r'roll(s)? initiative')) return 'initiative';
  if (has(r'^(your turn (begins|starts)|start of your turn)')) return 'turnStart';
  if (has(r'^your turn ends|^you complete the last action on your turn')) return 'turnEnd';
  if (has(r'^you (reduce|bring) an? (enemy|foe|creature) to 0|reduces an enemy to 0|you destroy an? \w+ foe')) return 'foeDowned';
  if (has(r'^(an enemy |a creature )?(reduces? you|you would be reduced|you(.re| are) reduced) to 0|would die|would be knocked out|dying condition')) {
    return has(r'^(an?|your) (\w+ )?(all(y|ies)|living creature|creature)') ? 'manual' : 'zeroHp';
  }
  if (has(r'\b(ally|allies|companion|another creature)\b') &&
      has(r'\b(is|are|would be) (hit|damaged|critically hit|targeted)|takes? damage|would take damage|damages')) {
    return 'allyHit';
  }
  if (has(r'(within|in) your reach|adjacent (to )?(you|foe|enemy)|leaves? a square|leaves? your reach') &&
      has(r'uses a (manipulate action or a )?move action|leaves?|moves? away|move away') &&
      !has(r'^(an?|your) (\w+ )?all(y|ies)')) {
    return 'leaveReach';
  }
  if (has(r'cast(s|ing)? a spell|casts? a (cantrip|spell)|uses? a spell')) return 'spellCast';
  if (has(r'(strike|attack|attack roll)s? (targeting|against) you (fails|misses|critically fails)|miss(es|ed) you|fails? to hit you|'
      r'critically fails? (an attack|a strike|to strike you)|fails an attack roll against you|critically misses a strike')) {
    return 'strikeMissed';
  }
  if (has(r'you are critically hit|critically hits you|would be critically hit|critical hit against you|'
      r'(take|struck by) a critical hit|against you is a critical hit|critically succeeds on a strike against you')) {
    return 'crit';
  }
  if (has(r'you critically hit|your strike critically|critically succeed (on|at) (a strike|an attack roll)|you get a critical hit|'
      r'you roll a critical hit on a (melee |ranged )?strike')) {
    return 'ownCrit';
  }
  // Salvaguardas (antes de rolar, falha, sucesso).
  if (has(r'saving throw|\bsave\b|fortitude|reflex save|will save') && has(r'^(you|you.re)\b')) {
    if (has(r"haven.t rolled|not yet rolled|about to (attempt|roll)|you attempt a sav|you.re about to")) return 'saveAttempt';
    if (has(r'you (critically )?fail|you would (critically )?fail|you roll a critical failure|fail or critically fail')) return 'saveFail';
    if (has(r'you (critically )?succeed|you roll a (critical )?success')) return 'saveSuccess';
  }
  if (has(r'(your strike|your attack) hits|you hit (an?|the) (enemy|creature|target|foe)|you damage an? (enemy|creature)|you deal damage')) return 'ownHit';
  if (has(r'(hits|would hit) you|you are hit|you would be hit|are hit by|you.re hit by|succeeds at an attack against you')) return 'hit';
  if (has(r'^you (would )?take (\w+, )*(\w+ )?(or \w+ )?damage|damages you|deals? (\w+ )?damage to you|would deal (\w+ )?damage to you|'
      r'you are damaged|you.re damaged|about to (take damage|damage you)|you take damage|you would take (\w+ )?damage')) {
    return 'damaged';
  }
  if (has(r'targets? you|you are (the )?target|you.re (the )?target|you are targeted|you.re targeted|attempts? a (ranged |melee )?strike against you|'
      r'attacks? you|you are attacked|makes? an? (attack|strike) against you')) {
    return 'targeted';
  }
  return 'manual';
}

/// Evento de uma habilidade de reação (Golpe Reativo: sair do alcance).
String reactionEventOfAbility(Map a) =>
    opportunityAbilityIds.contains(abilityId(a)) ? 'leaveReach' : reactionEventOf(reactionTriggerText(a));

/// A habilidade é uma reação (custo "Reaction" ou ação concedida de reação).
bool isReactionAbility(Map a) {
  if (opportunityAbilityIds.contains(abilityId(a))) return true;
  final acts = originalText(a['actions'], '').toLowerCase();
  if (acts.startsWith('reaction') || a['cost'] == 'reaction' || a['actionType'] == 'reaction') return true;
  return grantedActionsOf(a).any((x) => x['cost'] == 'reaction');
}

/// Reação pronta para a mesa: habilidade, gatilho e evento.
class ReactionInfo {
  ReactionInfo(this.ability)
      : trigger = reactionTriggerText(ability),
        event = reactionEventOfAbility(ability);

  final Map<String, dynamic> ability;
  final String trigger;
  final String event;

  String get id => abilityId(ability);
  bool get opportunity => opportunityAbilityIds.contains(id);

  /// Chave da configuração (perguntar/sempre/nunca) no estado da hotbar.
  String get key => opportunity ? 'react:opportunity' : 'react:$id';

  /// "Você ou um aliado...": vale também quando o próprio é atingido.
  bool get selfToo => RegExp(r'\byou,? or (an?|one of your|your)\b[^.]*\ball(y|ies)', caseSensitive: false).hasMatch(trigger);

  /// O evento [tableEvent] dispara esta reação? [self]: o evento é no próprio
  /// reator; [ally]: num aliado dele; [near]: dentro de [reactionNearSquares].
  bool fires(String tableEvent, {required bool self, bool ally = false, bool near = true}) {
    if (tableEvent != event) return false;
    return switch (event) {
      'allyHit' => self ? selfToo : (ally && near),
      'spellCast' => !self && !ally && near,
      'leaveReach' => !self,
      _ => self,
    };
  }
}

/// Reações (com gatilho) de uma lista de habilidades.
List<ReactionInfo> reactionsOf(Iterable<Map<String, dynamic>> abilities) => [
      for (final a in abilities)
        if (isReactionAbility(a) && a['logic'] is! Map) ReactionInfo(a),
    ];
