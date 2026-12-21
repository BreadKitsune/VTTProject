import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/ui/items/item_icons.dart';

void main() {
  test('ícones do SF2e: pelo id do catálogo, sem o grau, e só no SF2e', () {
    const uuid = 'Compendium.sf2e.equipment.Item.x';
    expect(defaultItemIconPath({'compendiumId': 'laser_pistol', 'uuid': uuid}), 'assets/icons/items/sf2e/laser-pistol.png');
    expect(defaultItemIconPath({'compendiumId': 'frag_grenade_tactical', 'uuid': uuid}), 'assets/icons/items/sf2e/frag-grenade.png');
    expect(defaultItemIconPath({'baseId': 'doshko'}, system: 'sf2e'), 'assets/icons/items/sf2e/doshko.png');
    expect(defaultItemIconPath({'baseId': 'doshko'}, system: 'pf2e'), isNull);
    expect(defaultItemIconPath({'compendiumId': 'nada_disso', 'uuid': uuid}), isNull);
    // Todo ícone listado existe nos assets.
    for (final id in sf2eItemIcons) {
      expect(File('assets/icons/items/sf2e/${id.replaceAll('_', '-')}.png').existsSync(), isTrue, reason: id);
    }
  });
}
