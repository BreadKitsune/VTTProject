/// Conjuração de NPCs (José, 24/12): o nível e a função definem o grau
/// máximo, quantos espaços há por grau, a CD e o ataque de magia (tabelas de
/// criação de criaturas). O mestre só escolhe quais magias entram; cada
/// magia vira uma ação da barra da criatura e gasta um espaço do grau.
///
/// `creature['spellcasting']` = {
///   "tradition": "arcane", "dc": 20, "attack": 12,
///   "slots": {"0": 5, "1": 3, "2": 3}, "spells": [{"id": "fireball", "rank": 3}]
/// }
/// Espaços gastos em `creature['slotsUsed']` = {"3": 1} (voltam no descanso).
library;

import 'dart:math';

import '../games/translations.dart' show originalText;
import 'ability_actions.dart' show paizoCostField;
import 'ability_logic.dart';
import 'spell_info.dart';

const npcTraditions = ['arcane', 'divine', 'occult', 'primal'];

class NpcSpellPlan {
  const NpcSpellPlan({required this.maxRank, required this.slots, required this.dc, required this.attack});

  /// Grau máximo de magia.
  final int maxRank;

  /// Quantas magias por grau (0 = truques).
  final Map<int, int> slots;
  final int dc, attack;

  int get total => slots.values.fold(0, (a, b) => a + b);
}

/// Plano pela função: conjurador tem todos os graus (3 por grau, 2 no
/// maior) e CD alta; atacante mágico só os 2 maiores graus; os outros
/// ganham poucas magias inatas um grau abaixo, com CD moderada.
NpcSpellPlan npcSpellPlan(num level, String role) {
  final l = level.round().clamp(-1, 24);
  final top = ((l + 1) ~/ 2).clamp(1, 10);
  switch (role) {
    case 'spellcaster':
      return NpcSpellPlan(
        maxRank: top,
        slots: {0: 5, for (var r = 1; r <= top; r++) r: r == top && top > 1 ? 2 : 3},
        dc: abilityDc(l),
        attack: abilityAttack(l),
      );
    case 'magical_striker':
      return NpcSpellPlan(
        maxRank: top,
        slots: {0: 3, for (var r = max(1, top - 1); r <= top; r++) r: 2},
        dc: abilityDc(l),
        attack: abilityAttack(l),
      );
    default:
      final r = max(1, top - 1);
      return NpcSpellPlan(maxRank: r, slots: {0: 2, r: 2}, dc: abilityDc(l, high: false), attack: abilityAttack(l, high: false));
  }
}

int npcSlotsTotal(Map cr, int rank) => ((((cr['spellcasting'] as Map?)?['slots'] as Map?)?['$rank'] as num?) ?? 0).toInt();

int npcSlotsLeft(Map cr, int rank) =>
    max(0, npcSlotsTotal(cr, rank) - (((cr['slotsUsed'] as Map?)?['$rank'] as num?) ?? 0).toInt());

/// Magias do NPC como habilidades com ação (barra da criatura).
List<Map<String, dynamic>> npcSpellAbilities(Map cr, List<Map<String, dynamic>> allSpells) {
  final sc = cr['spellcasting'];
  if (sc is! Map) return const [];
  final byId = {for (final s in allSpells) '${s['id']}': s};
  final dc = ((sc['dc'] as num?) ?? 15).toInt();
  final atk = ((sc['attack'] as num?) ?? 7).toInt();
  final out = <Map<String, dynamic>>[];
  for (final entry in ((sc['spells'] as List?) ?? const []).whereType<Map>()) {
    final sp = byId['${entry['id']}'];
    if (sp == null) continue;
    final rank = ((entry['rank'] ?? sp['level'] ?? 1) as num).toInt();
    final info = SpellInfo(Map<String, dynamic>.from(sp));
    final range = (info.rangeFeet / 5).round();
    final target = info.hasArea ? 'area' : (range == 0 ? 'self' : 'single');
    final check = info.isAttack ? 'attack' : (info.saveId != null ? 'save' : 'auto');
    final name = originalText(sp['name']);
    final left = rank == 0 ? null : npcSlotsLeft(cr, rank);
    out.add({
      'id': 'npcspell_${sp['id']}_$rank',
      'name': sp['name'],
      'text': sp['description'] ?? '',
      'spell': true,
      'grantedActions': [
        {
          'id': 'npcspell_${sp['id']}_$rank',
          'name': '$name ${rank == 0 ? '✧' : '⟨$rank⟩ $left/${npcSlotsTotal(cr, rank)}'}',
          'cost': paizoCostField(sp['actions'] ?? sp['castingTime']) ?? 2,
          'logic': true,
          'target': target,
          'check': check,
          if (check == 'save') 'saveAttribute': info.saveId,
          if (check == 'save') 'dc': dc,
          if (check == 'attack') 'attackBonus': atk,
          'shape': switch (info.areaType) { 'cone' => 'cone', 'line' => 'line', 'emanation' => 'aura', _ => target == 'area' ? 'sphere' : target },
          if (target == 'area') 'size': info.areaSquares,
          'range': range,
          if (!info.halfOnSave) 'halfOnSave': false,
          'effects': [
            if (info.damageDice != null) {'kind': 'damage', 'dice': info.damageDice, 'type': info.damageType ?? ''},
            if (info.healDice != null) {'kind': 'heal', 'dice': info.healDice},
          ],
          if (rank > 0) 'slotRank': rank,
        },
      ],
    });
  }
  return out;
}
