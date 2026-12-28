import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/rules/house_rules.dart';
import 'package:hub_augusto_vtt/rules/item_rules.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/rules/shared_stash.dart';

import 'shared_stash_test.dart' show Table;

/// Testes de aceitação do PDF "Inventário e equipamentos" (José, 25/12).
void main() {
  test('05 bateria: saldo 5, gasto 2 → dois tiros deixam 1; trocar e reinstalar conserva', () {
    final t = Table('sf2e');
    final e = t.e, c = t.a;
    final rifle = {'id': 'w7', 'name': 'Rifle', 'kind': 'weapon', 'baseId': 'laser_pistol', 'usage': 2, 'grade': 'tactical'};
    final a = {'id': 'b3', 'name': 'Battery (Commercial)', 'kind': 'consumable', 'baseId': 'battery', 'compendiumId': 'battery_commercial', 'charges': 5, 'max': 10};
    final b = {'id': 'b4', 'name': 'Battery (Tactical)', 'kind': 'consumable', 'baseId': 'battery', 'compendiumId': 'battery_tactical', 'charges': 8, 'max': 10};
    final elite = {'id': 'b5', 'name': 'Battery (Elite)', 'kind': 'consumable', 'baseId': 'battery', 'compendiumId': 'battery_elite'};
    c.inventory.addAll([rifle, a, b, elite]);
    expect(e.feedOf(rifle), 'battery');
    expect(e.sourceFits(rifle, elite), isFalse, reason: 'grau acima do da arma');
    e.installSource(c, rifle, a);
    expect(e.shotsLeft(c, rifle), 2);
    expect(e.spendAmmo(c, rifle), isTrue);
    expect(e.spendAmmo(c, rifle), isTrue);
    expect(a['charges'], 1);
    expect(e.shotsLeft(c, rifle), 0);
    expect(e.spendAmmo(c, rifle), isFalse);
    e.installSource(c, rifle, b);
    expect(e.shotsLeft(c, rifle), 4);
    expect(a['installedIn'], isNull);
    e.installSource(c, rifle, a);
    expect(e.sourceCharges(a), 1);
    // Hotbar (1.13.2.0): sem disparos mas com reserva, o ataque continua
    // disponível (o clique recarrega) e aparece "Recarregar".
    final caps = ActionManager(e).forCharacter(c..equipped['mainHand'] = 'w7', const HotbarContext(mode: TableMode.combat));
    expect(caps.firstWhere((x) => x.id == 'attack:main').blocked, isFalse);
    expect(caps.any((x) => x.id == 'reload:w7'), isTrue);
  });

  test('munição infinita (regra de casa) não gasta', () {
    final t = Table('sf2e');
    final e = t.e;
    final rifle = {'id': 'w1', 'name': 'Laser', 'kind': 'weapon', 'baseId': 'laser_pistol'};
    t.a.inventory.add(rifle);
    e.houseOf = () => HouseRules.none;
    expect(e.shotsLeft(t.a, rifle), isNull, reason: 'sem fonte nenhuma: controle manual');
    final bat = {'id': 'bb', 'name': 'Battery', 'kind': 'consumable', 'baseId': 'battery', 'charges': 0, 'max': 10};
    t.a.inventory.add(bat);
    expect(e.shotsLeft(t.a, rifle), 0, reason: 'tem reserva: precisa recarregar');
    e.installSource(t.a, rifle, bat);
    expect(e.shotsLeft(t.a, rifle), 0);
    e.houseOf = () => const HouseRules({'infiniteAmmo': {'on': true}});
    expect(e.shotsLeft(t.a, rifle), isNull);
  });

  test('03 investimento: com 10 usados, tirar um deixa 9 ativos e o dia esgotado', () {
    final t = Table('pf2e');
    final e = t.e, c = t.a;
    final items = [for (var i = 0; i < 11; i++) <String, dynamic>{'id': 'i$i', 'name': 'Anel $i', 'kind': 'gear'}];
    c.inventory.addAll(items);
    for (var i = 0; i < 10; i++) {
      expect(e.setInvested(c, items[i], true), isTrue);
    }
    expect(e.setInvested(c, items[10], true), isFalse);
    e.setInvested(c, items[0], false);
    expect(e.investedCount(c), 9);
    expect(e.investsToday(c), 10);
    expect(e.canInvest(c), isFalse);
    e.rest(c, long: true);
    expect(e.canInvest(c), isTrue);
  });

  test('04 runas: adaga +1 striking = 2d4, uma propriedade; a segunda não cabe', () {
    final t = Table('pf2e');
    final e = t.e;
    final dagger = {'id': 'd', 'name': 'Adaga', 'kind': 'weapon', 'baseId': 'dagger', 'potency': 1, 'striking': 1, 'propertyRunes': ['flaming', 'frost']};
    t.a.inventory.add(dagger);
    expect(e.strikingPreview(dagger), '1d4 → 2d4');
    expect(e.propertySlots(dagger), 1);
    expect(e.runesOverflow(dagger, 1), ['frost']);
    final atk = e.attack(t.a, dagger);
    expect(atk.damage, startsWith('2d4'));
    expect(atk.extraDamage.map((x) => x['type']), ['fire']);
  });

  test('transferir desfaz investimento e bateria instalada, e mantém as cargas', () {
    final t = Table('sf2e');
    final bat = {'id': 'bt', 'name': 'Battery (Commercial)', 'kind': 'consumable', 'baseId': 'battery', 'charges': 3, 'max': 10, 'installedIn': 'w9', 'invested': true};
    t.d.inventory.add(bat);
    final op = buildOp(opId: 'x1', kind: StashOpKind.give, by: 'DM', from: StashPlace.character(t.d.id), itemId: 'bt',
        moves: [(StashPlace.character(t.a.id), 1)], revs: currentRevs(t.ctx(), StashPlace.character(t.d.id)), mode: 'exploration');
    expect(t.run(op).ok, isTrue);
    final got = t.a.inventory.firstWhere((i) => i['name'] == 'Battery (Commercial)');
    expect(got['installedIn'], isNull);
    expect(got['invested'], isNull);
    expect(got['charges'], 3);
  });
}
