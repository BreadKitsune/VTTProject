import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

void main() {
  final e = RulesEngine(GameSystem.fromJson(
    jsonDecode(File('games/sf2e/system.json').readAsStringSync()) as Map<String, dynamic>,
    source: GameSource.bundled,
    origin: 'sf2e',
  ));

  test('consumíveis não podem ser equipados', () {
    final slot = e.equipmentSlots.firstWhere((s) => s['id'] == 'mainHand', orElse: () => e.equipmentSlots.first);
    final medpatch = {'name': 'Medpatch', 'kind': 'consumable', 'use': {'heal': '1d6'}};
    final ammo = {'name': 'Munição', 'kind': 'gear', 'tags': ['ammo']};
    final medkit = {'name': 'Medkit', 'kind': 'gear', 'use': {'treatWounds': true, 'heal': '2d8'}};
    expect(e.isConsumable(medpatch), isTrue);
    expect(e.isConsumable(ammo), isTrue);
    expect(e.isConsumable(medkit), isFalse); // ferramenta: usa, mas não acaba
    expect(e.canEquip(slot, medpatch), isFalse);
    expect(e.canEquip(slot, ammo), isFalse);
  });
}
