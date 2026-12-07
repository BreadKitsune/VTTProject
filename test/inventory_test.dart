import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/widgets/cost_icons.dart';

import 'game_data.dart';

GameSystem loadSystem(String id) => GameSystem.fromJson(
      gameJson(id, 'system.json') as Map<String, dynamic>,
      source: GameSource.bundled,
      origin: id,
    );

void main() {
  test('duas mãos: ocupa as duas mãos e desequipar devolve um item só', () {
    final e = RulesEngine(loadSystem('dnd5e'));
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
    final e = RulesEngine(loadSystem('dnd5e'));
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
    final e = RulesEngine(loadSystem('dnd5e'));
    final c = e.createCharacter(name: 'G', classId: 'fighter');
    c.scores.addAll({'str': 16, 'dex': 18});
    final dagger = {'id': 'dg', 'kind': 'weapon', 'baseId': 'dagger'};
    final a = e.throwAttack(c, dagger);
    expect(a.line.total, 5); // FOR 3 + prof 2 (não usa DES)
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
}
