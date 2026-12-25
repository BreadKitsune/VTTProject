import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';

/// Granadas e bombas (José, 25/12): nunca são "bebidas".
void main() {
  final e = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));
  final frag = {'id': 'g1', 'name': 'Frag Grenade', 'kind': 'weapon', 'baseId': 'grenade', 'qty': 2, 'consumable': true,
    'traitIds': ['consumable', 'grenade'], 'damage': '2d6', 'damageType': 'piercing'};
  final smoke = {'id': 'g2', 'name': 'Smoke Grenade', 'kind': 'consumable', 'qty': 1, 'consumable': true, 'traitIds': ['consumable', 'grenade']};
  final potion = {'id': 'p1', 'name': 'Potion', 'kind': 'consumable', 'qty': 1, 'use': {'heal': '1d8'}};

  test('granada com dano é golpe com o dado e o tipo dela', () {
    final c = e.createCharacter(name: 'T', classId: 'soldier');
    expect(e.canConsume(frag), isFalse);
    final a = e.itemAttack(c, frag);
    expect(a.damage, startsWith('2d6'));
    expect(a.damageType, 'piercing');
  });

  test('granada sem dano só arremessa e não fere; poção continua consumível', () {
    final c = e.createCharacter(name: 'T', classId: 'soldier');
    expect(e.isThrownItem(smoke), isTrue);
    expect(e.canConsume(smoke), isFalse);
    expect(e.throwAttack(c, smoke).damage, '0');
    expect(e.canConsume(potion), isTrue);
    c.inventory.addAll([frag, smoke, potion]);
    final caps = ActionManager(e).forCharacter(c, const HotbarContext(mode: TableMode.combat)).where((x) => x.kind == 'item').toList();
    List<String> opts(String id) => [for (final o in caps.firstWhere((x) => x.id == 'item:$id').steps.first.options) o.id];
    expect(opts('g1'), ['strike']);
    expect(opts('g2'), ['throw']);
    expect(opts('p1'), contains('consume'));
  });
}
