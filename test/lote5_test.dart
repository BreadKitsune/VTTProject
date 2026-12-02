import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/bestiary.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/creature_creator.dart';

GameSystem loadSystem(String id) => GameSystem.fromJson(
      jsonDecode(File('games/$id/system.json').readAsStringSync()) as Map<String, dynamic>,
      source: GameSource.bundled,
      origin: id,
    );

Bestiary loadBestiary(String id) {
  final j = jsonDecode(File('games/$id/_bestiary.json').readAsStringSync()) as Map<String, dynamic>;
  return Bestiary('${j['model']}', (j['creatures'] as List).cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList());
}

void main() {
  test('dinheiro: moedas por sistema e dinheiro inicial', () {
    final pf = RulesEngine(loadSystem('pf2e'));
    expect(pf.currencyUnits.map((u) => u['id']), ['cp', 'sp', 'gp', 'pp']);
    expect(pf.startingMoney, 1500);
    final c = pf.createCharacter(name: 'Valeros');
    pf.setMoneyTotal(c, 1234);
    expect(c.money, {'gp': 12, 'sp': 3, 'cp': 4});
    expect(pf.moneyTotal(c), 1234);
    expect(pf.formatMoney(1234, (v) => '${(v as Map)['pt']}'), '12 po 3 pp 4 pc');

    final sf = RulesEngine(loadSystem('sf2e'));
    expect(sf.currencyUnits.single['id'], 'credits');
    expect(sf.startingMoney, 150);

    final dnd = RulesEngine(loadSystem('dnd5e'));
    expect(dnd.currencyUnits.length, 5);
    expect(dnd.startingMoney, isNull); // 5e usa kits iniciais
    expect(dnd.system.raw['startingEquipment'], isA<Map>());
  });

  test('compêndio de itens nos três sistemas', () {
    for (final id in ['sf2e', 'pf2e', 'dnd5e']) {
      final j = jsonDecode(File('games/$id/_items.json').readAsStringSync()) as Map;
      final items = (j['items'] as List).cast<Map>();
      expect(items.length, greaterThan(400), reason: id);
      expect(items.where((i) => i['price'] != null).length, greaterThan(200), reason: id);
      expect((j['categories'] as List).every((c) => (c['name'] as Map).containsKey('pt')), isTrue, reason: id);
    }
    final sf = jsonDecode(File('games/sf2e/_items.json').readAsStringSync()) as Map;
    final laser = (sf['items'] as List).cast<Map>().firstWhere((i) => (i['name'] as Map)['en'] == 'Laser Pistol');
    expect((laser['name'] as Map)['pt'], 'Pistola laser');
  });

  test('criação de criatura pelos valores de referência', () {
    final b = loadBestiary('sf2e');
    final brute = buildCreature(bestiary: b, name: 'Brutamontes', level: 5, role: 'brute', npc: false);
    final caster = buildCreature(bestiary: b, name: 'Maga', level: 5, role: 'spellcaster', npc: true);
    expect(brute['level'], 5);
    expect((brute['hp'] as num) > (caster['hp'] as num), isTrue);
    expect((caster['saves'] as Map)['will'], greaterThan((caster['saves'] as Map)['fortitude'] as num));
    expect((brute['attrs'] as Map)['str'], 6); // tabela: nível 5, extremo
    expect(caster['npc'], isTrue);
    expect((brute['strikes'] as List).single['bonus'], greaterThan(0));

    final dnd = buildCreature(bestiary: loadBestiary('dnd5e'), name: 'Bandido', level: 1, role: 'soldier', npc: true);
    expect(dnd['cr'], 1);
    expect(dnd['ac'], greaterThan(10));
  });

  test('glossário de habilidades de criaturas em português', () {
    final sf = loadSystem('sf2e');
    final g = sf.mapOf('creatureAbilityGlossary');
    expect((g['reactive strike'] as Map)['pt'], contains('Reação'));
    expect(g.length, greaterThan(40));
  });
}
