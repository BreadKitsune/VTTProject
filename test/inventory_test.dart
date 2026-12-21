import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/widgets/cost_icons.dart';

import 'game_data.dart';

GameSystem loadSystem(String id) => GameSystem.fromJson(
      gameJson(id, 'system.json'),
      source: GameSource.bundled,
      origin: id,
    );

void main() {
  test('duas mãos: ocupa as duas mãos e desequipar devolve um item só', () {
    final e = RulesEngine(loadSystem('pf2e'));
    final c = e.createCharacter(name: 'G', classId: 'fighter');
    c.inventory.addAll([
      {'id': 'gc', 'name': 'Clava grande', 'kind': 'weapon', 'baseId': 'greatclub'},
      {'id': 'rp', 'name': 'Rapieira', 'kind': 'weapon', 'baseId': 'rapier'},
    ]);
    e.equip(c, 'mainHand', 'gc');
    expect(c.equipped['mainHand'], 'gc');
    expect(c.equipped['offHand'], 'gc');
    expect(e.handsUsed(c), 2); // não conta duas vezes
    expect(e.equippedWeapons(c).length, 1);
    expect(c.equippedItems.length, 1);
    // Tirar de uma mão tira das duas.
    e.equip(c, 'offHand', null);
    expect(c.equipped.containsValue('gc'), isFalse);
    // Pôr uma arma de uma mão no lugar tira a de duas mãos inteira.
    e.equip(c, 'mainHand', 'gc');
    e.equip(c, 'offHand', 'rp');
    expect(c.equipped.containsValue('gc'), isFalse);
    expect(c.equipped['offHand'], 'rp');
    expect(c.inventory.length, 2);
  });

  test('equipáveis nunca empilham; consumíveis sim', () {
    final e = RulesEngine(loadSystem('pf2e'));
    final c = e.createCharacter(name: 'G', classId: 'fighter');
    c.inventory.addAll([
      {'id': 'dg', 'name': 'Adaga', 'kind': 'weapon', 'baseId': 'dagger', 'qty': 3, 'cell': 0},
      {'id': 'po', 'name': 'Poção', 'kind': 'consumable', 'use': {'heal': '2d4'}, 'qty': 4},
    ]);
    expect(e.splitEquippableStacks(c), isTrue);
    final daggers = c.inventory.where((i) => i['baseId'] == 'dagger').toList();
    expect(daggers.length, 3);
    expect(daggers.map((d) => d['id']).toSet().length, 3);
    expect(daggers.every((d) => ((d['qty'] as num?) ?? 1) == 1), isTrue);
    expect(c.item('po')!['qty'], 4);
    expect(e.splitEquippableStacks(c), isFalse);
  });

  test('arremessar: ataque com Força e dano do item', () {
    final e = RulesEngine(loadSystem('pf2e'));
    final c = e.createCharacter(name: 'G', classId: 'fighter');
    c.scores.addAll({'str': 3, 'dex': 4});
    final dagger = {'id': 'dg', 'kind': 'weapon', 'baseId': 'dagger'};
    final a = e.throwAttack(c, dagger);
    expect(a.line.total, 8); // FOR 3 + especialista 5 no 1º nível (não usa DES)
    expect(a.damage, '1d4+3');
    expect(a.base['ranged'], isTrue);
    final rock = e.throwAttack(c, {'id': 'r', 'kind': 'gear', 'name': 'Pedra'});
    expect(rock.line.total, 3); // improvisado: sem proficiência
    expect(rock.damage, '1d4+3');
    expect(rock.damageType, 'bludgeoning');
  });

  test('custo em ícones', () {
    expect(costKinds('1 action'), ['action']);
    expect(costKinds('1 bonus action'), ['bonus']);
    expect(costKinds('1 reaction'), ['reaction']);
    expect(costKinds('Two Actions'), ['two']);
    expect(costKinds('Single Action to Three Actions'), ['action', 'three']);
    expect(costKinds('Free Action'), ['free']);
    expect(costKinds('1 minute'), isEmpty);
    expect(costKinds(2), ['two']);
    expect(costKinds('bonus'), ['bonus']);
  });

  test('mochilas: espaço nas costas, bônus fixo, mágica infinita e peso só guardada', () {
    for (final id in ['pf2e', 'sf2e']) {
      final e = RulesEngine(loadSystem(id));
      final c = e.createCharacter(name: 'G', classId: e.classes.first['id'] as String);
      c.scores['str'] = 2;
      expect(e.capacity(c), (7, 12), reason: id); // 5 + FOR e 10 + FOR
      c.scores['str'] = -1;
      expect(e.capacity(c), (5, 10), reason: id); // FOR negativa não diminui
      c.inventory.addAll([
        {'id': 'mil', 'name': 'Mochila militar', 'kind': 'gear', 'tags': ['backpack'], 'capacityBonus': 10, 'weight': 2},
        {'id': 'mag', 'name': 'Mochila mágica', 'kind': 'gear', 'tags': ['backpack'], 'capacityInfinite': true, 'weight': 1},
        {'id': 'x', 'name': 'Pedra', 'kind': 'gear', 'weight': 1, 'qty': 3},
      ]);
      expect(e.carriedLoad(c), 6, reason: id); // guardadas, as mochilas pesam
      e.equip(c, 'back', 'mil');
      expect(c.equipped['back'], 'mil', reason: id);
      expect(e.carriedLoad(c), 4, reason: id); // a equipada não pesa
      expect(e.capacity(c), (15, 20), reason: id);
      e.equip(c, 'back', 'mag');
      expect(e.carriedLoad(c), 5, reason: id);
      expect(e.capacity(c).$2, double.infinity, reason: id);
      // Arma não vai para as costas.
      expect(e.canEquip(e.equipmentSlots.firstWhere((s) => s['id'] == 'back'), {'kind': 'weapon'}), isFalse);
    }
  });
}
