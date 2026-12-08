import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/ability_actions.dart';
import 'package:hub_augusto_vtt/combat/action_template.dart';
import 'package:hub_augusto_vtt/combat/combat.dart';
import 'package:hub_augusto_vtt/combat/spell_info.dart';
import 'package:hub_augusto_vtt/combat/targeting.dart';
import 'package:hub_augusto_vtt/core/dice.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

/// d20 sempre 10 (nextInt(20) = 9) e d6 sempre 4: resultados previsíveis.
class _FixedRandom implements Random {
  @override
  int nextInt(int max) => max == 20 ? 9 : (max == 6 ? 3 : 0);
  @override
  double nextDouble() => 0.5;
  @override
  bool nextBool() => false;
}

RulesEngine _engine(String id) =>
    RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));

void main() {
  group('habilidade x ação', () {
    test('só ações concedidas vão para a hotbar; passiva situacional fica na ficha', () {
      final e = _engine('dnd5e');
      final c = e.createCharacter(name: 'Thorin', classId: 'barbarian', ancestryId: 'dwarf')..level = 2;
      final keys = e.actionsOf(c).map((g) => g.key).toList();
      expect(keys, containsAll(['act:rage/rage', 'act:reckless_attack/reckless_attack']));
      // Sentido de Perigo e Resiliência Anã: só ficha (situacionais).
      expect(keys.where((k) => k.contains('danger_sense') || k.contains('dwarven_resilience')), isEmpty);
      final abilities = e.abilitiesOf(c).map((x) => abilityId(x.$1)).toList();
      expect(abilities, containsAll(['danger_sense', 'dwarven_resilience', 'rage']));
    });

    test('benefício situacional é oferecido só na rolagem certa e aplicado ao confirmar', () {
      final e = _engine('dnd5e');
      final c = e.createCharacter(name: 'Thorin', classId: 'barbarian', ancestryId: 'dwarf')..level = 2;
      Map<String, dynamic> save(String id) => e.saves.firstWhere((d) => d['id'] == id);
      final con = e.save(c, save('con'));
      expect(con.situational.map((x) => x['id']), contains('dwarven_resilience_1'));
      expect(con.mode, RollMode.normal);
      final chosen = con.withSituational(con.situational, prof: e.profBonus(c));
      expect(chosen.mode, RollMode.advantage);
      final dex = e.save(c, save('dex'));
      expect(dex.situational.map((x) => x['id']), contains('danger_sense_1'));
      expect(e.save(c, save('str')).situational.map((x) => x['id']), isNot(contains('danger_sense_1')));
      final athletics = e.skill(c, e.system.listOf('skills').firstWhere((d) => d['id'] == 'athletics'));
      expect(athletics.situational, isEmpty);
    });

    test('ativável "até o próximo teste": vale numa rolagem e acaba', () {
      final e = _engine('dnd5e');
      final c = e.createCharacter(name: 'Ana', classId: 'fighter');
      c.activeEffects.add({
        'id': 'fx1',
        'name': 'Foco',
        'abilityId': 'act:focus/focus',
        'until': 'nextRoll',
        'effects': {
          'rollMode': [
            {'mode': 'advantage', 'to': ['checks', 'saves']},
          ],
        },
      });
      final line = e.save(c, e.saves.firstWhere((d) => d['id'] == 'wis'));
      expect(line.mode, RollMode.advantage);
      expect(line.consumes, ['fx1']);
      e.consumeRoll(c, line);
      expect(c.activeEffects, isEmpty);
      expect(e.save(c, e.saves.firstWhere((d) => d['id'] == 'wis')).mode, RollMode.normal);
    });

    test('IDs estáveis: renomear/traduzir não muda a chave do atalho', () {
      final a = GrantedAction({'name': {'en': 'Rage', 'tr': 'Fúria'}}, {'cost': 'bonus'});
      final b = GrantedAction({'name': 'Rage'}, {'cost': 'bonus'});
      expect(a.key, b.key);
      expect(a.key, 'act:rage/rage');
      expect(withoutReplaced([
        GrantedAction({'id': 'bi'}, {'id': 'bi_d6'}),
        GrantedAction({'id': 'bi'}, {'id': 'bi_d8', 'replaces': 'bi_d6'}),
      ]).map((g) => g.actionId), ['bi_d8']);
    });

    test('ficha antiga só com descrição: nenhuma ação, mas continua na ficha', () {
      final old = {'name': 'Old Trick', 'description': 'You gain advantage on attack rolls and deal extra damage.'};
      expect(grantedActionsOf(old), isEmpty);
      expect(abilityId(old), 'old_trick');
    });
  });

  group('sopro de dragão', () {
    test('dados da ação: cone, CD, resistência, dano e recarga', () {
      final cr = (gameJson('dnd5e', '_bestiary.json')['creatures'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((x) => x['id'] == 'red_dragon_wyrmling');
      final ab = (cr['abilities'] as List).cast<Map<String, dynamic>>().firstWhere((a) => a['id'] == 'fire_breath');
      final ga = GrantedAction(ab, grantedActionsOf(ab).first, source: 'creature');
      expect(ga.targeted, isTrue);
      expect(ga.template.shape, ActionShape.cone);
      expect(ga.template.size, 3);
      expect(ga.template.check, ActionCheck.save);
      expect(ga.template.saveAttribute, 'dex');
      expect(ga.template.damage.single.dice, '7d6');
      expect(ga.action['dc'], 13);
      expect(ga.recharge, [5, 6]);
    });

    test('dois alvos: resistência individual, dano da área rolado uma vez', () {
      final resolver = CombatResolver(paizo: false, roller: DiceRoller(_FixedRandom()));
      final good = CreatureCombatant('a', {'name': 'Ágil', 'hp': 50, 'saves': {'dex': 5}}, paizo: false);
      final bad = CreatureCombatant('b', {'name': 'Lento', 'hp': 50, 'saves': {'dex': -2}}, paizo: false);
      const base = 24; // 7d6 rolado uma vez para a área
      final r1 = resolver.save(good, saveId: 'dex', dc: 13, apply: false); // 10+5 = 15
      final r2 = resolver.save(bad, saveId: 'dex', dc: 13, apply: false); // 10-2 = 8
      expect(r1.degree, Degree.success);
      expect(r2.degree, Degree.failure);
      expect(good.adjustDamage(saveDamage(base, r1.degree, paizo: false), 'fire'), 12);
      expect(bad.adjustDamage(saveDamage(base, r2.degree, paizo: false), 'fire'), 24);
      // Sem metade no sucesso e imunidade ao tipo.
      expect(saveDamage(base, Degree.success, paizo: false, halfOnSave: false), 0);
      final immune = CreatureCombatant('c', {'hp': 50, 'immunities': ['fire']}, paizo: false);
      expect(immune.adjustDamage(24, 'fire'), 0);
      // PF2e/SF2e: graus de sucesso.
      expect(saveDamage(base, Degree.criticalSuccess, paizo: true), 0);
      expect(saveDamage(base, Degree.criticalFailure, paizo: true), 48);
    });

    test('recarga: gasta ao usar, volta quando o d6 cai no valor', () {
      final ga = GrantedAction({'id': 'fire_breath'}, {'id': 'fire_breath', 'recharge': [5, 6]});
      final cr = <String, dynamic>{};
      markSpent(cr, ga);
      expect((cr['spent'] as Map).containsKey(ga.key), isTrue);
      rollRecharges(cr, () => 4);
      expect((cr['spent'] as Map).containsKey(ga.key), isTrue);
      expect((cr['rechargeRolls'] as Map)[ga.key], 4);
      rollRecharges(cr, () => 6);
      expect((cr['spent'] as Map), isEmpty);
    });

    test('cone de 3 casas a partir do token', () {
      const cell = 50.0;
      Offset c(int x, int y) => Offset(x * cell + cell / 2, y * cell + cell / 2);
      bool hit(int x, int y) => inAimedArea('cone', c(0, 0), c(3, 0), c(x, y), length: 3, cell: cell);
      expect(hit(1, 0), isTrue);
      expect(hit(3, 0), isTrue);
      expect(hit(3, 1), isTrue); // largura = distância
      expect(hit(1, 1), isFalse);
      expect(hit(4, 0), isFalse); // além do alcance
      expect(hit(-1, 0), isFalse); // atrás
      expect(hit(0, 0), isFalse); // quem sopra
      bool line(int x, int y) => inAimedArea('line', c(0, 0), c(0, 5), c(x, y), length: 6, cell: cell);
      expect(line(0, 6), isTrue);
      expect(line(1, 3), isFalse);
    });
  });

  test('magias de área: forma e tamanho na mesa', () {
    final spells = (gameJson('dnd5e', '_actions.json', lang: null)['spells'] as List).cast<Map<String, dynamic>>();
    final fireball = SpellInfo(spells.firstWhere((x) => x['name'] == 'Fireball'));
    expect(fireball.areaShape, 'burst');
    expect(fireball.areaSquares, 4); // 20 pés de raio
    expect(fireball.areaFromSelf, isFalse);
    expect((fireball.rangeFeet / 5).floor(), 30);
    expect(SpellInfo({'area': {'type': 'cone', 'feet': 15}}).areaShape, 'cone');
    expect(SpellInfo({'area': {'type': 'line', 'feet': 60}}).areaSquares, 12);
    expect(SpellInfo({'area': {'type': 'cube', 'feet': 20}}).areaShape, 'square');
    expect(SpellInfo({'area': {'type': 'emanation', 'feet': 10}}).areaFromSelf, isTrue);
  });

  group('carga', () {
    test('5e: peso do compêndio (libras) convertido para kg', () {
      final e = _engine('dnd5e');
      expect(e.itemWeight({'compendiumId': 'chain_mail', 'weight': 55}), closeTo(24.95, 0.01));
      expect(e.itemWeight({'compendiumId': 'chain_mail', 'weight': 24.95, 'wUnit': 'kg'}), 24.95);
      expect(e.itemWeight({'weight': 3}), 3); // item feito à mão: já na unidade da ficha
      final c = e.createCharacter(name: 'x', classId: 'fighter');
      c.inventory.add({'compendiumId': 'chain_mail', 'weight': 55, 'qty': 1});
      expect(e.fixCatalogWeights(c), isTrue);
      expect(c.inventory.first['weight'], closeTo(24.95, 0.01));
      expect(e.fixCatalogWeights(c), isFalse);
    });

    test('5e: equipamento inicial de cada classe cabe na carga de quem o usa', () {
      final e = _engine('dnd5e');
      final items = {
        for (final i in (gameJson('dnd5e', '_items.json', lang: null)['items'] as List).cast<Map<String, dynamic>>()) i['id']: i,
      };
      num weight(String id, num qty) {
        final it = items[id];
        if (it == null) return 0;
        final contents = ((it['contents'] as List?) ?? const []).cast<Map>();
        if (contents.isNotEmpty) {
          return contents.fold<num>(0, (a, x) => a + weight('${x['id']}', ((x['qty'] as num?) ?? 1) * qty));
        }
        // Mesmo caminho do compêndio: libras × fator → kg.
        return e.itemWeight({'compendiumId': id, 'weight': num.tryParse('${it['bulk'] ?? ''}') ?? 0}) * qty;
      }

      final start = e.system.raw['startingEquipment'] as Map;
      for (final MapEntry(key: cls, value: kit) in start.entries) {
        var kg = 0 as num;
        for (final x in ((kit['fixed'] as List?) ?? const []).cast<Map>()) {
          kg += weight('${x['id']}', (x['qty'] as num?) ?? 1);
        }
        for (final o in ((kit['options'] as List?) ?? const []).cast<Map>()) {
          final first = ((o['options'] as List?) ?? const []).cast<Map>().firstOrNull;
          for (final x in ((first?['items'] as List?) ?? const []).cast<Map>()) {
            kg += weight('${x['id']}', (x['qty'] as num?) ?? 1);
          }
        }
        final c = e.createCharacter(name: 'x', classId: '$cls')..scores['str'] = 15;
        expect(kg, lessThanOrEqualTo(e.capacity(c).$2!), reason: '$cls: $kg kg');
      }
    });

    test('PF2e/SF2e: capacidade acompanha a Força', () {
      for (final id in ['pf2e', 'sf2e']) {
        final e = _engine(id);
        final c = e.createCharacter(name: 'x', classId: e.classes.first['id'] as String);
        final before = e.capacity(c);
        c.scores['str'] = (c.scores['str'] ?? 0) + 4;
        expect(e.capacity(c), isNot(before), reason: id);
      }
    });
  });

  test('tradução antiga pelo índice continua valendo depois do id', () {
    final data = <String, dynamic>{
      'abilities': [
        <String, dynamic>{'id': 'fire_breath', 'name': 'Fire Breath'},
      ],
    };
    GameTranslations.apply(data, {'abilities/0/name': 'Sopro de Fogo'});
    expect((data['abilities']![0] as Map)['name'], {'en': 'Fire Breath', 'tr': 'Sopro de Fogo'});
  });
}
