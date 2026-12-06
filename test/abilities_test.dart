import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/abilities.dart';
import 'package:hub_augusto_vtt/combat/action_template.dart';
import 'package:hub_augusto_vtt/combat/movement_modes.dart';

void main() {
  test('habilidade no formato Nome, Tipo, Condição, Efeito', () {
    final a = Ability.parse('Habilidade: Aura do Paladino, Passiva, Ao entrar em combate, +2 bonus to AC')!;
    expect(a.name, 'Aura do Paladino');
    expect(a.kind, AbilityKind.passive);
    expect(a.trigger, AbilityTrigger.combatStart);
    expect(a.rp, isFalse);
    final rp = Ability.parse('Faro, Passiva, sempre, advantage on Wisdom checks')!;
    expect(rp.rp, isTrue); // vantagem em teste específico = RP
    expect(Ability.parse('Golpe, Reação, inimigo sai do alcance, ataque')!.trigger, AbilityTrigger.leaveReach);
    expect(Ability.parse('sem tipo'), isNull);
  });

  test('padrão de ação vai e volta do JSON', () {
    final breath = ActionTemplate.presets.firstWhere((p) => p.id == 'breath');
    final back = ActionTemplate.fromJson(breath.toJson());
    expect(back.shape, ActionShape.cone);
    expect(back.check, ActionCheck.save);
    expect(back.damage.map((d) => '${d.dice} ${d.type}'), ['12d6 fire', '12d6 radiant']);
  });

  test('deslocamentos lidos do texto e troca de modo', () {
    expect(parseSpeeds('walk 30 ft., fly 60 ft., swim 30 ft.'), {'fly': 60, 'swim': 30, 'walk': 30});
    expect(parseSpeeds('You have a climbing speed equal to your walking speed.')['climb'], -1);
    // 5e: andou 2 de 6, voo 12 → sobram 10.
    expect(switchedMove(paizo: false, left: 4, fromSquares: 6, toSquares: 12), 10);
    // PF2e sem movimento: vira Caminhar (null).
    expect(switchedMove(paizo: true, left: 0, fromSquares: 5, toSquares: 8), isNull);
  });
}
