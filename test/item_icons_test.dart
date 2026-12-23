import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/ui/items/item_icons.dart';
import 'package:hub_augusto_vtt/ui/items/pf2e_item_icons.dart';
import 'package:hub_augusto_vtt/ui/items/sf2e_item_icons.dart';

void main() {
  test('ícones do SF2e: variações (reskins) reaproveitam o ícone, e só no SF2e', () {
    const uuid = 'Compendium.sf2e.equipment.Item.x';
    String? sf(Map i) => defaultItemIconPath(i, system: 'sf2e');
    const dir = 'assets/icons/items/sf2e';
    expect(defaultItemIconPath({'compendiumId': 'laser_pistol', 'kind': 'weapon', 'uuid': uuid}), '$dir/pistola-laser.png');
    // Graus e variações caem no mesmo ícone.
    expect(sf({'id': 'frag_grenade_tactical', 'kind': 'weapon'}), '$dir/granada.png');
    expect(sf({'id': 'smoke_grenade_commercial', 'kind': 'consumable'}), '$dir/granada.png');
    expect(sf({'baseId': 'doshko', 'kind': 'weapon'}), '$dir/doshko.png');
    expect(sf({'baseId': 'plasma_doshko', 'kind': 'weapon'}), '$dir/doshko.png');
    expect(sf({'id': 'battlement_doshkalani', 'kind': 'weapon'}), '$dir/escudo.png');
    expect(sf({'id': 'arc_pistol', 'kind': 'weapon'}), '$dir/rifle-arco.png');
    expect(sf({'id': 'hidden_soldier_armor', 'kind': 'armor'}), '$dir/furtiva.png');
    expect(sf({'id': 'kyokor_plating', 'kind': 'armor'}), '$dir/pesada.png');
    expect(sf({'id': 'medpatch', 'kind': 'consumable'}), '$dir/curativo.png');
    expect(sf({'id': 'camerabot', 'kind': 'gear'}), '$dir/drone.png');
    // Sem padrão: o ícone da categoria.
    expect(sf({'id': 'nada_disso', 'kind': 'weapon'}), '$dir/fuzil.png');
    expect(sf({'id': 'nada_disso', 'kind': 'gear'}), isNull);
    expect(defaultItemIconPath({'baseId': 'doshko', 'kind': 'weapon'}, system: 'pf2e'), isNot(contains('/sf2e/')));
    // Todo ícone das regras existe e todo item do catálogo tem ícone.
    for (final (_, file, _) in sf2eIconRules) {
      expect(File('$dir/$file.png').existsSync(), isTrue, reason: file);
    }
    for (final (_, file) in sf2eIconFallback) {
      expect(File('$dir/$file.png').existsSync(), isTrue, reason: file);
    }
    final items = (jsonDecode(File('games/sf2e/_items.json').readAsStringSync())['items'] as List).cast<Map>();
    for (final i in items) {
      expect(sf(i), isNotNull, reason: '${i['id']}');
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
