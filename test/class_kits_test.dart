import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/core/l10n.dart';
import 'package:hub_augusto_vtt/rules/ammo.dart';
import 'package:hub_augusto_vtt/rules/class_kits.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/items/item_compendium.dart';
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

  // Catálogo como o app usa (munição por família): toda arma que gasta
  // munição sai do kit com reserva (José, 31/12: patrulheiro sem flechas).
  for (final sys in ['pf2e', 'sf2e']) {
    test('$sys: kit com arma de munição já vem com munição compatível', () {
      AmmoBook.use(jsonDecode(File('games/_shared/ammo_effects.json').readAsStringSync()) as Map);
      final e = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json'), source: GameSource.bundled, origin: sys));
      final j = jsonDecode(File('games/$sys/_items.json').readAsStringSync()) as Map;
      final items = [for (final i in j['items'] as List) Map<String, dynamic>.from(i as Map)];
      adaptAmmoCatalog(sys, items, [], pt: true);
      final s = AppStrings(AppLanguage.pt);
      for (final cls in e.classes) {
        final r = shopResult(e, s, classKit(e, cls, items, e.startingMoney!), e.startingMoney!);
        final c = e.createCharacter(name: 'K', classId: '${cls['id']}');
        c.inventory.addAll(r.items);
        for (final w in c.inventory.where((i) => i['kind'] == 'weapon')) {
          if (!e.tracksAmmo(c, w) || e.normalAmmoFree(w)) continue;
          final ok = e.ammoReserve(c, w) > 0 || e.canReload(c, w);
          expect(ok, isTrue, reason: '${cls['id']}: ${w['name']} sem munição');
        }
      }
    });
  }
}
