import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/class_kits.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';

/// Kit inicial da classe (José, 27/12): pacotes do Player Core no PF2e e
/// kit montado no SF2e, sempre dentro do dinheiro inicial.
void main() {
  for (final sys in ['pf2e', 'sf2e']) {
    final e = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json'), source: GameSource.bundled, origin: sys));
    final items = [
      for (final i in (jsonDecode(File('games/$sys/_items.json').readAsStringSync())['items'] as List)) Map<String, dynamic>.from(i as Map),
    ];
    test('$sys: todo kit cabe no dinheiro, tem armadura ou roupa e arma que a classe usa', () {
      final budget = e.startingMoney!;
      for (final cls in e.system.listOf('classes')) {
        final kit = classKit(e, cls, items, budget);
        final cost = kit.fold(0, (a, i) => a + ((i['price'] as num?) ?? 0).toInt());
        expect(cost, lessThanOrEqualTo(budget), reason: '${cls['id']}');
        expect(kit.any((i) => i['kind'] == 'armor'), isTrue, reason: '${cls['id']} sem armadura');
        expect(kit.any((i) => i['kind'] == 'weapon'), isTrue, reason: '${cls['id']} sem arma');
        expect(kit.every((i) => e.classCanUse(cls, i)), isTrue, reason: '${cls['id']}');
      }
    });
  }

  test('PF2e guerreiro: cota de escamas, espada longa e escudo de aço', () {
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final items = [
      for (final i in (jsonDecode(File('games/pf2e/_items.json').readAsStringSync())['items'] as List)) Map<String, dynamic>.from(i as Map),
    ];
    final cls = e.system.listOf('classes').firstWhere((c) => c['id'] == 'fighter');
    final ids = classKit(e, cls, items, e.startingMoney!).map((i) => i['id']).toSet();
    expect(ids, containsAll(['scale_mail', 'longsword', 'steel_shield', 'dagger', 'vtt_backpack_adventurer']));
  });
}
