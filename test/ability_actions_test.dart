import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/ability_actions.dart';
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

    test('ativável "até o próximo teste": vale numa rolagem e acaba', () {
      final e = _engine('pf2e');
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
      final line = e.save(c, e.saves.firstWhere((d) => d['id'] == 'will'));
      expect(line.mode, RollMode.advantage);
      expect(line.consumes, ['fx1']);
      e.consumeRoll(c, line);
      expect(c.activeEffects, isEmpty);
      expect(e.save(c, e.saves.firstWhere((d) => d['id'] == 'will')).mode, RollMode.normal);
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

    test('dois alvos: resistência individual, dano da área rolado uma vez', () {
      final resolver = CombatResolver(roller: DiceRoller(_FixedRandom()));
      final good = CreatureCombatant('a', {'name': 'Ágil', 'hp': 50, 'saves': {'dex': 5}});
      final bad = CreatureCombatant('b', {'name': 'Lento', 'hp': 50, 'saves': {'dex': -2}});
      const base = 24; // 7d6 rolado uma vez para a área
      final r1 = resolver.save(good, saveId: 'dex', dc: 13, apply: false); // 10+5 = 15
      final r2 = resolver.save(bad, saveId: 'dex', dc: 13, apply: false); // 10-2 = 8
      expect(r1.degree, Degree.success);
      expect(r2.degree, Degree.failure);
      expect(good.adjustDamage(saveDamage(base, r1.degree), 'fire'), 12);
      expect(bad.adjustDamage(saveDamage(base, r2.degree), 'fire'), 24);
      // Sem metade no sucesso e imunidade ao tipo.
      expect(saveDamage(base, Degree.success, halfOnSave: false), 0);
      final immune = CreatureCombatant('c', {'hp': 50, 'immunities': ['fire']});
      expect(immune.adjustDamage(24, 'fire'), 0);
      // Graus de sucesso: crítico anula, falha crítica dobra.
      expect(saveDamage(base, Degree.criticalSuccess), 0);
      expect(saveDamage(base, Degree.criticalFailure), 48);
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
    final spells = (gameJson('pf2e', '_actions.json', lang: null)['spells'] as List).cast<Map<String, dynamic>>();
    final fireball = SpellInfo(spells.firstWhere((x) => x['name'] == 'Fireball'));
    expect(fireball.areaShape, 'burst');
    expect(fireball.areaSquares, 4); // 20 pés de raio
    expect(fireball.areaFromSelf, isFalse);
    expect((fireball.rangeFeet / 5).floor(), 100);
    expect(SpellInfo({'area': {'type': 'cone', 'feet': 15}}).areaShape, 'cone');
    expect(SpellInfo({'area': {'type': 'line', 'feet': 60}}).areaSquares, 12);
    expect(SpellInfo({'area': {'type': 'cube', 'feet': 20}}).areaShape, 'square');
    expect(SpellInfo({'area': {'type': 'emanation', 'feet': 10}}).areaFromSelf, isTrue);
  });

  group('carga', () {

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
