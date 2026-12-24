import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/ability_actions.dart';
import 'package:hub_augusto_vtt/combat/ability_logic.dart';
import 'package:hub_augusto_vtt/combat/npc_spells.dart';

/// Habilidades por perguntas, matilha, cargas, conhecidas e magias de NPC
/// (José, 24/12).
void main() {
  test('completar automaticamente preenche só as lacunas, sempre coerente', () {
    for (var seed = 0; seed < 60; seed++) {
      final out = autoCompleteLogic({'mode': 'active', 'target': 'area'}, level: 5, rng: Random(seed));
      expect(out['mode'], 'active');
      expect(out['target'], 'area');
      expect(out['shape'], isNotNull);
      expect(out['check'], isNotNull);
      if (out['check'] == 'save') expect(abilitySaves, contains(out['save']));
      expect(logicEffects(out), isNotEmpty);
      expect((out['auto'] as List?) ?? const [], isNot(contains('target')));
    }
    // Passiva sem tipo ganha um tipo e efeitos.
    final p = autoCompleteLogic({'mode': 'passive'}, level: 2, rng: Random(3));
    expect(['aura', 'trigger', 'pack', 'charges', 'always'], contains(p['passive']));
    // Ação construída a partir da lógica.
    final a = logicAction({'name': 'Sopro', 'id': 'sopro'}, autoCompleteLogic({'mode': 'active', 'target': 'area', 'shape': 'cone', 'check': 'save', 'save': 'reflex'}, level: 5, rng: Random(1)));
    expect(a['logic'], isTrue);
    expect(a['shape'], 'cone');
    expect(a['dc'], abilityDc(5));
  });

  test('matilha: aliados perto do alvo, mesma criatura, condição do alvo', () {
    final logic = {
      'mode': 'passive',
      'passive': 'pack',
      'pack': {'count': 1, 'radius': 1, 'same': 'type', 'near': 'target'},
    };
    const self = LogicActor(id: 'a', x: 0, y: 0, type: 'Lobo');
    const target = LogicActor(id: 't', x: 1, y: 0, enemy: true);
    const ally = LogicActor(id: 'b', x: 2, y: 1, type: 'Lobo');
    const other = LogicActor(id: 'c', x: 2, y: 1, type: 'Goblin');
    const far = LogicActor(id: 'd', x: 9, y: 9, type: 'Lobo');
    expect(packSatisfied(logic, self: self, target: target, others: [self, target, ally]), isTrue);
    expect(packSatisfied(logic, self: self, target: target, others: [other, far]), isFalse);
    final sneak = {
      'mode': 'passive',
      'passive': 'pack',
      'pack': {'count': 0, 'targetCondition': 'off_guard'},
    };
    expect(packSatisfied(sneak, self: self, target: target, others: const []), isFalse);
    expect(packSatisfied(sneak, self: self, target: target, others: const [], targetConditions: {'off_guard'}), isTrue);
  });

  test('cargas completam e zeram; bônus sempre ativo soma', () {
    final cr = <String, dynamic>{};
    final logic = {'charges': {'max': 3, 'gain': 'hit'}};
    expect(gainCharge(cr, 'k', logic), isFalse);
    expect(gainCharge(cr, 'k', logic), isFalse);
    expect(chargesOf(cr, 'k'), 2);
    expect(gainCharge(cr, 'k', logic), isTrue);
    expect(chargesOf(cr, 'k'), 0);
    expect(alwaysBonus([
      {'logic': {'mode': 'passive', 'passive': 'always', 'effects': [{'kind': 'bonus', 'stat': 'ac', 'value': 2}]}},
      {'logic': {'mode': 'passive', 'passive': 'aura', 'effects': [{'kind': 'bonus', 'stat': 'ac', 'value': 5}]}},
    ], 'ac'), 2);
  });

  test('habilidades conhecidas do compêndio ganham lógica', () {
    final pack = knownAbilityLogic('Pack Attack', 2)!;
    expect(pack['passive'], 'pack');
    final breath = knownAbilityLogic('Breath Weapon', 8)!;
    expect(breath['shape'], 'cone');
    expect(breath['recharge'], isTrue);
    expect(knownAbilityLogic('Frightful Presence', 10)!['passive'], 'aura');
    expect(knownAbilityLogic('Ferocity', 3)!['trigger'], 'zeroHp');
    expect(knownAbilityLogic('Sneak Attack', 3), isNotNull);
    expect(knownAbilityLogic('Darkvision', 3), isNull);
    // Nome traduzido em mapa também acha.
    expect(logicOf({'name': {'en': 'Pack Attack', 'pt': 'Ataque em Bando'}}, 2), isNotNull);
    // Lógica própria vence a conhecida.
    expect(logicOf({'name': 'Pack Attack', 'logic': {'mode': 'active'}}, 2)!['mode'], 'active');
    // Habilidade com lógica ativa vira ação na mesa.
    final acts = grantedActionsOf({'name': 'Raio', 'logic': autoCompleteLogic({'mode': 'active', 'cost': 2, 'target': 'single', 'check': 'attack'}, level: 3, rng: Random(2))});
    expect(acts.single['logic'], isTrue);
  });

  test('categorias do seletor', () {
    expect(abilityCategoryOf('Darkvision'), 'sense');
    expect(abilityCategoryOf('Swim'), isNotNull);
    expect(abilityCategoryOf('X', logic: {'mode': 'active', 'cost': 'reaction'}), 'reaction');
    expect(abilityCategoryOf('X', logic: {'mode': 'passive', 'passive': 'aura'}), 'passive');
  });

  test('magias de NPC: plano pelo nível e função, espaços gastos', () {
    final caster = npcSpellPlan(7, 'spellcaster');
    final brute = npcSpellPlan(7, 'brute');
    expect(caster.maxRank, 4);
    expect(caster.slots[0], 5);
    expect(caster.total, greaterThan(brute.total));
    expect(caster.dc, greaterThan(brute.dc));
    final cr = {
      'spellcasting': {'slots': {'0': 5, '2': 3}, 'spells': []},
      'slotsUsed': {'2': 1},
    };
    expect(npcSlotsLeft(cr, 2), 2);
    expect(npcSlotsTotal(cr, 2), 3);
    final abilities = npcSpellAbilities({
      'level': 3,
      'spellcasting': {'tradition': 'arcane', 'dc': 20, 'attack': 12, 'slots': {'0': 5, '1': 3}, 'spells': [{'id': 'fb', 'rank': 1}]},
    }, [
      {'id': 'fb', 'name': 'Fireball', 'level': 1, 'traditions': ['arcane'], 'area': {'type': 'burst', 'value': 20}, 'save': {'basic': true, 'defense': 'reflex'}, 'damage': {'dice': '2d6', 'type': 'fire'}},
    ]);
    expect(abilities, hasLength(1));
    expect(((abilities.single['grantedActions'] as List).single as Map)['slotRank'], 1);
  });
}
