import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/ui/items/item_icons.dart';
import 'package:hub_augusto_vtt/ui/items/pf2e_item_icons.dart';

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

  test('ícones do PF2e: item, variação parecida e suprimentos por sistema', () {
    String? pf(Map i) => defaultItemIconPath(i, system: 'pf2e');
    expect(pf({'id': 'longsword', 'kind': 'weapon', 'name': 'Longsword'}), 'assets/icons/items/pf2e/espada-longa.png');
    // Variação (runas) cai no ícone da arma base.
    expect(pf({'id': 'x', 'baseId': 'katana', 'kind': 'weapon', 'name': '+1 Striking Katana'}), 'assets/icons/items/pf2e/katana.png');
    expect(pf({'name': 'Torch', 'kind': 'gear'}), 'assets/icons/items/pf2e/tocha.png');
    expect(pf({'id': 'healing_potion_minor', 'kind': 'consumable'}), 'assets/icons/items/pf2e/cura.png');
    expect(pf({'id': 'arcane_thing', 'kind': 'gear'}), isNull); // "cane" não bate dentro de "arcane"
    expect(pf({'id': 'strange_weapon', 'kind': 'weapon'}), 'assets/icons/items/pf2e/espada-longa.png');
    final sup = {'name': 'Suprimentos', 'tags': ['supplies']};
    expect(defaultItemIconPath(sup, system: 'pf2e'), 'assets/icons/items/supplies/medieval.png');
    expect(defaultItemIconPath(sup, system: 'sf2e'), 'assets/icons/items/supplies/scifi.png');
    for (final (_, file, _) in pf2eIconRules) {
      expect(File('assets/icons/items/pf2e/$file.png').existsSync(), isTrue, reason: file);
    }
  });
}
