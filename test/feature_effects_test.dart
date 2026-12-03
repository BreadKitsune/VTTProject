import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/feature_effects.dart';

void main() {
  const rage = "On your turn, you can enter a rage as a bonus action. While raging: - You have advantage on "
      "Strength checks and Strength saving throws. - When you make a melee weapon Attack using Strength, "
      "you gain a +2 bonus to the damage roll.";

  test('Fúria: ação bônus, vantagem em FOR e +2 de dano', () {
    expect(featureCost({}, rage, paizo: false), 'bonus');
    final fx = featureEffects({}, rage)!;
    final modes = (fx['rollMode'] as List).cast<Map>();
    expect(modes.map((m) => (m['to'] as List).first), containsAll(['checks', 'saves']));
    expect(modes.every((m) => (m['attributes'] as List).contains('str')), isTrue);
    expect(fx['damageBonus'], 2);
  });

  test('reação e habilidade passiva', () {
    expect(featureCost({}, 'You can use your reaction to halve the damage.', paizo: false), 'reaction');
    expect(featureCost({}, 'Your speed increases by 10 feet.', paizo: false), isNull);
    expect(featureEffects({}, 'Your speed increases by 10 feet.'), isNull);
  });

  test('bônus na CA e campo forçado no JSON', () {
    final fx = featureEffects({}, 'You gain a +1 bonus to AC while wearing armor.')!;
    expect((fx['modifiers'] as List).first['to'], ['ac']);
    expect(featureCost({'cost': 2}, '', paizo: true), 2);
  });
}
