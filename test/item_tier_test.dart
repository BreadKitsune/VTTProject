import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/rules/item_tier.dart';

void main() {
  test('tier automático: raridade, nível mágico do PF2e e grau do SF2e', () {
    expect(itemTier({'name': 'Corda'}), 0);
    expect(itemTier({'rarity': 'uncommon'}), 1);
    expect(itemTier({'rarity': 'rare'}), 2);
    expect(itemTier({'rarity': 'unique'}), 3);
    expect(itemTier({'traitIds': ['magical'], 'level': 3}), 1);
    expect(itemTier({'traitIds': ['invested'], 'level': 10}), 3);
    expect(itemTier({'potency': 1, 'level': 16}), 4);
    expect(itemTier({'traitIds': ['magical'], 'level': 20}), 5);
    expect(itemTier({'grade': 'commercial'}), 0);
    expect(itemTier({'grade': 'superior'}), 3);
    expect(itemTier({'grade': 'paragon'}), 5);
    // Vale o maior entre raridade e nível.
    expect(itemTier({'rarity': 'rare', 'traitIds': ['magical'], 'level': 2}), 2);
    expect(itemTier({'traitIds': ['cursed', 'magical'], 'level': 12}), tierCursed);
  });

  test('o mestre troca o tier e volta ao automático', () {
    final item = <String, dynamic>{'rarity': 'rare'};
    setItemTier(item, 5);
    expect(itemTier(item), 5);
    setItemTier(item, 9);
    expect(itemTier(item), tierMax);
    setItemTier(item, null);
    expect(itemTier(item), 2);
  });

  test('mágicos chegam não identificados; o mestre revela ou esconde', () {
    final sword = <String, dynamic>{'name': 'Espada +1', 'potency': 1};
    final rope = <String, dynamic>{'name': 'Corda'};
    expect(isUnidentified(sword), isTrue);
    expect(isUnidentified(rope), isFalse);
    expect(hiddenFor(sword, isDm: true), isFalse);
    expect(hiddenFor(sword, isDm: false), isTrue);
    setIdentified(sword, true);
    expect(hiddenFor(sword, isDm: false), isFalse);
    setIdentified(rope, false);
    expect(hiddenFor(rope, isDm: false), isTrue);
  });
}
