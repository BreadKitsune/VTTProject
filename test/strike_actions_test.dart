import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/ability_actions.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/combat/strike_actions.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';

/// Ações que são um Golpe com extra (José, 27/12): ataque comum com a arma
/// equipada e o dano extra da ação.
void main() {
  test('Mirar do operativo: a distância, 1d4 de precisão que sobe com o nível', () {
    const f = {'id': 'sharpshooter', 'name': 'Sharpshooter'};
    const a = {'id': 'sharpshooter', 'cost': 1};
    expect(strikeActionOf(f, a, 1)!.ranged, isTrue);
    expect(strikeActionOf(f, a, 1)!.extraFor('1d10'), '1d4');
    expect(strikeActionOf(f, a, 5)!.extraFor('1d10'), '2d4');
    expect(strikeActionOf(f, a, 17)!.extraFor('1d10'), '4d4');
    expect(strikeActionOf(f, a, 1)!.extraType, 'precision');
  });

  test('texto: dado extra da arma, dano fixo extra e Golpe sem extra', () {
    final brutal = strikeFromText('Make a melee Strike. This Strike deals one additional weapon die of damage.')!;
    expect(brutal.ranged, isFalse);
    expect(brutal.extraFor('1d12+4'), '1d12');
    final fire = strikeFromText('Make a ranged Strike. On a hit, it deals an additional 1d6 fire damage.')!;
    expect(fire.ranged, isTrue);
    expect(fire.extra, '1d6');
    expect(fire.extraType, 'fire');
    final plain = strikeFromText('Stride twice. If you end within melee reach, you can make a melee Strike.')!;
    expect(plain.extraFor('1d8'), isNull);
    expect(strikeFromText('Make two Strikes against the same target.'), isNull);
    expect(strikeFromText('You gain a +1 bonus to Perception.'), isNull);
  });

  test('custo numérico do catálogo ("2") vira ação na hotbar', () {
    expect(paizoCostField('2'), 2);
    expect(paizoCostField('Reaction'), isNull);
  });

  test('SF2e: operativo tem a ação Atirador de precisão na hotbar', () {
    final e = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));
    final c = e.createCharacter(name: 'Op', classId: 'operative');
    final caps = ActionManager(e).forCharacter(c, const HotbarContext(mode: TableMode.combat));
    final cap = caps.firstWhere((x) => x.kind == 'ability' && (x.data['granted'] as GrantedAction).abilityKey == 'sharpshooter');
    final ga = cap.data['granted'] as GrantedAction;
    expect(strikeActionOf(ga.ability, ga.action, c.level), isNotNull);
  });
}
