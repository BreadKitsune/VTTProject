import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/combat.dart';
import 'package:hub_augusto_vtt/core/dice.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/catalog_build.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/house_rules.dart';
import 'package:hub_augusto_vtt/rules/rest_rules.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/ui/house_rules_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

/// Regras de Casa do PF2e/SF2e (José, 24/12).
void main() {
  late RulesEngine e;
  late Map<String, dynamic> campaign;
  late Character c;

  setUp(() {
    e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    campaign = {};
    e.houseOf = () => HouseRules.of(campaign);
    c = e.createCharacter(name: 'Valeros', owner: 'Ana', classId: 'fighter', ancestryId: e.ancestries.first['id'] as String)..level = 3;
    c.hp = e.maxHp(c);
  });

  void armor(String baseId) {
    c.inventory.add({'id': 'arm', 'kind': 'armor', 'baseId': baseId, 'name': baseId});
    c.equipped['armor'] = 'arm';
  }

  test('regra de início fica travada; intermitente liga e desliga', () {
    setHouseRule(campaign, 'limbs', on: true);
    setHouseRule(campaign, 'limbs', on: false);
    expect(e.house.limbs, isTrue);
    setHouseRule(campaign, 'freeMove', on: true, config: {'pct': 50});
    expect(e.house.freeSquares(5), 2); // 2,5 casas → 2 (múltiplo do grid)
    setHouseRule(campaign, 'freeMove', on: false);
    expect(e.house.freeSquares(5), 0);
    setHouseRule(campaign, 'freeMove', on: true, config: {'creatures': false});
    expect(e.house.freeSquares(6, creature: true), 0);
    setHouseRule(campaign, 'infiniteAmmo', on: true);
    expect(e.house.consumesAmmo({'ranged': true}), isFalse);
    expect(e.house.consumesAmmo({'ranged': false}), isTrue);
  });

  test('armadura com PV: sem PV de classe, armadura segura o dano e quebra', () {
    final normal = e.maxHp(c);
    setHouseRule(campaign, 'armorHp', on: true);
    expect(e.maxHp(c), lessThan(normal));
    c.hp = e.maxHp(c);
    armor('leather'); // leve: 2 por nível → 6
    expect(armorHpMax(e, c), 6);
    final hp = c.hp;
    var ev = houseDamage(e, c, 4, rng: Random(1));
    expect(c.hp, hp);
    expect(armorHpNow(e, c), 2);
    ev = houseDamage(e, c, 5, rng: Random(1));
    expect(ev.map((x) => x.key), contains('house.ev.armorBroke'));
    expect(c.hp, hp - 3);
    expect(e.armorOf(c), isNull); // quebrada não protege
    refillArmorHp(e, c, repair: true);
    expect(armorHpNow(e, c), 6);
  });

  test('membros: membro a 0 dá ferido, quebra/decepa e a cura devolve', () {
    setHouseRule(campaign, 'limbs', on: true, config: {'head': 1, 'torso': 1, 'armL': 1, 'armR': 1, 'legL': 96, 'legR': 0, 'threshold': 0, 'dodge': 0});
    final speed = e.derived(c)['speed']!;
    // Quase sempre a perna esquerda; dano grande para zerar o membro.
    late List<HouseEvent> ev;
    var tries = 0;
    do {
      c.house.clear();
      c.conditions.clear();
      c.hp = e.maxHp(c);
      ev = houseDamage(e, c, limbMax(e, c, 'legL'), rng: Random(tries++));
    } while (limbStatus(c, 'legL') != 'broken' && tries < 50);
    expect(limbStatus(c, 'legL'), 'broken');
    expect(e.conditionValue(c, 'wounded'), 1);
    expect(e.derived(c)['speed'], lessThan(speed));
    houseHeal(e, c, 3);
    expect(limbStatus(c, 'legL'), isNull);
    expect(e.conditionValue(c, 'wounded'), 0);
    expect(ev, isNotEmpty);
  });

  test('membro mortal decepado mata; braço solta a arma', () {
    setHouseRule(campaign, 'limbs', on: true, config: {'head': 100, 'torso': 0, 'armL': 0, 'armR': 0, 'legL': 0, 'legR': 0, 'threshold': 0, 'dodge': 0});
    for (var seed = 0; seed < 200; seed++) {
      c.house.clear();
      c.conditions.clear();
      c.hp = e.maxHp(c);
      final ev = houseDamage(e, c, limbMax(e, c, 'head'), rng: Random(seed));
      final st = limbStatus(c, 'head');
      if (st == 'severed') {
        expect(e.isDead(c), isTrue);
        expect(ev.map((x) => x.key), contains('house.ev.dead'));
        return;
      }
      if (st == 'broken') {
        expect(c.hp, 0);
        expect(e.conditionValue(c, 'dying'), greaterThan(0));
        expect(e.attack(c, {'id': 'x', 'kind': 'weapon', 'baseId': 'longsword'}).line.parts.any((p) => p.label == 'house:head'), isTrue);
      }
    }
    fail('nenhum decepado em 200 sorteios');
  });

  test('braço fora: solta a mão e não equipa nela', () {
    setHouseRule(campaign, 'limbs', on: true, config: {'head': 0, 'torso': 0, 'armL': 0, 'armR': 100, 'legL': 0, 'legR': 0, 'threshold': 0, 'dodge': 0});
    c.inventory.add({'id': 'w', 'kind': 'weapon', 'baseId': 'longsword'});
    c.equipped['mainHand'] = 'w';
    for (var seed = 0; seed < 50; seed++) {
      c.house.clear();
      c.hp = e.maxHp(c);
      c.equipped['mainHand'] = 'w';
      houseDamage(e, c, limbMax(e, c, 'armR'), rng: Random(seed));
      if (limbDisabled(c, 'armR')) break;
    }
    expect(c.equipped['mainHand'], isNull);
    final slot = e.equipmentSlots.firstWhere((s) => s['id'] == 'mainHand');
    expect(e.canEquip(slot, c.item('w')!, c), isFalse);
  });

  test('cicatrizes: somem com a cura; ao cair Morrendo são permanentes', () {
    setHouseRule(campaign, 'scars', on: true);
    houseDamage(e, c, c.hp + 5, by: 'Lobo', source: 'Mordida');
    final scars = (c.house['scars'] as List).cast<Map>();
    expect(scars.single['permanent'], isTrue);
    expect(scars.single['by'], 'Lobo');
    houseHeal(e, c, 999);
    expect((c.house['scars'] as List), hasLength(1));
    // Com membros: membro a 0 sem cair = cicatriz que a cura apaga.
    setHouseRule(campaign, 'limbs', on: true, config: {'head': 0, 'torso': 0, 'armL': 50, 'armR': 0, 'legL': 0, 'legR': 50, 'threshold': 0, 'dodge': 0});
    c.house.clear();
    c.hp = e.maxHp(c);
    for (var seed = 0; seed < 50 && ((c.house['scars'] as List?) ?? const []).isEmpty; seed++) {
      c.house.remove('limbs');
      houseDamage(e, c, limbMax(e, c, 'armL'), rng: Random(seed));
    }
    final s = (c.house['scars'] as List).cast<Map>().single;
    expect(s['permanent'], isFalse);
    houseHeal(e, c, (s['damage'] as int));
    expect(c.house['scars'], isEmpty);
  });

  test('descanso cura os membros e recarrega a armadura', () {
    setHouseRule(campaign, 'armorHp', on: true);
    setHouseRule(campaign, 'limbs', on: true);
    c.hp = e.maxHp(c);
    armor('leather');
    c.inventory.add({'id': 'sup', 'name': 'Suprimentos', 'tags': ['supplies'], 'qty': 2});
    houseDamage(e, c, 10, rng: Random(3));
    performRest(e, [c], RestKind.supplies);
    expect(armorHpNow(e, c), armorHpMax(e, c));
  });

  group('trapaças', () {
    final pc = _Dummy(ac: 30);
    final foe = _Dummy(ac: 60);
    test('jogador sempre acerta, criatura sempre erra', () {
      final r = CombatResolver(roller: DiceRoller(Random(5)));
      for (var i = 0; i < 30; i++) {
        expect(r.attack(foe, bonus: 0, damage: '1d6', cheat: CheatSide.pcAttacks).hit, isTrue);
        expect(r.attack(pc, bonus: 40, damage: '1d6', cheat: CheatSide.pcDefends).hit, isFalse);
      }
    });
    test('mascarado: tira menos que a CA; impossível = dano mínimo', () {
      final r = CombatResolver(roller: DiceRoller(Random(9)));
      for (var i = 0; i < 30; i++) {
        final a = r.attack(pc, bonus: 10, damage: '2d6+1', cheat: CheatSide.pcDefends, mask: true);
        expect(a.hit, isFalse);
        expect(a.total, lessThan(30));
      }
      final sure = r.attack(pc, bonus: 40, damage: '2d6+1', cheat: CheatSide.pcDefends, mask: true);
      expect(sure.hit, isTrue);
      expect(sure.damage, 3);
      expect(minDice('2d6+1d8kh1+3'), '2+1+3');
    });
    test('salvaguardas: jogador passa, criatura falha', () {
      final r = CombatResolver(roller: DiceRoller(Random(2)));
      for (var i = 0; i < 20; i++) {
        expect(r.save(pc, saveId: 'fort', dc: 60, damage: '4d6', cheat: CheatSide.pcDefends).degree.index, greaterThanOrEqualTo(Degree.success.index));
        expect(r.save(foe, saveId: 'fort', dc: 0, damage: '4d6', cheat: CheatSide.pcAttacks).degree.index, lessThanOrEqualTo(Degree.failure.index));
      }
    });
  });

  test('membros: limiar no nível baixo, some no alto; esquiva; crítico sempre acerta', () {
    setHouseRule(campaign, 'limbs', on: true, config: {'head': 0, 'torso': 0, 'armL': 100, 'armR': 0, 'legL': 0, 'legR': 0, 'threshold': 15, 'fade': 6, 'dodge': 0});
    c.level = 1;
    c.hp = e.maxHp(c);
    final th = limbThreshold(e, c);
    expect(th, (e.maxHp(c) * 0.15).round());
    // Dano até o limiar não chega ao membro; o que passa, chega.
    houseDamage(e, c, th, rng: Random(1));
    expect(limbHp(e, c, 'armL'), limbMax(e, c, 'armL'));
    c.hp = e.maxHp(c);
    houseDamage(e, c, th + 1, rng: Random(1));
    expect(limbHp(e, c, 'armL'), limbMax(e, c, 'armL') - 1);
    // Crítico ignora o limiar.
    c.house.remove('limbs');
    c.hp = e.maxHp(c);
    final ev = houseDamage(e, c, 2, rng: Random(1), critical: true);
    expect(limbHp(e, c, 'armL'), limbMax(e, c, 'armL') - 2);
    expect(ev.map((x) => x.key), contains('house.ev.limbCrit'));
    // No nível do "fade" o limiar some.
    c.level = 6;
    expect(limbThreshold(e, c), 0);
    // Esquiva 90%: quase sempre escapa (nunca no crítico).
    setHouseRule(campaign, 'limbs', on: true, config: {'head': 0, 'torso': 0, 'armL': 100, 'armR': 0, 'legL': 0, 'legR': 0, 'threshold': 0, 'dodge': 90});
    var dodged = 0;
    for (var seed = 0; seed < 40; seed++) {
      c.house.remove('limbs');
      c.hp = e.maxHp(c);
      if (houseDamage(e, c, 3, rng: Random(seed)).any((x) => x.key == 'house.ev.limbDodge')) dodged++;
      c.house.remove('limbs');
      c.hp = e.maxHp(c);
      expect(houseDamage(e, c, 3, rng: Random(seed), critical: true).any((x) => x.key == 'house.ev.limbDodge'), isFalse);
    }
    expect(dodged, greaterThan(25));
  });
  test('ancestralidades raras até o limite e banimento por filtros e à mão', () {
    final goblin = e.ancestries.firstWhere((a) => a['id'] == 'goblin');
    final rare = e.ancestries.firstWhere((a) => a['rarity'] == 'rare');
    final uncommon = e.ancestries.firstWhere((a) => a['rarity'] == 'uncommon');
    expect(rarityAllowed(e.house, goblin), isTrue);
    expect(rarityAllowed(e.house, rare), isFalse);
    setHouseRule(campaign, 'rareAncestries', on: true, config: {'max': 'uncommon'});
    expect(rarityAllowed(e.house, uncommon), isTrue);
    expect(rarityAllowed(e.house, rare), isFalse);
    setHouseRule(campaign, 'rareAncestries', config: {'max': 'rare'});
    expect(rarityAllowed(e.house, rare), isTrue);
    // Banimento: filtro Monstros pega goblin; exceção do mestre abre.
    expect(ancestryBanned(e.house, goblin), isFalse);
    setHouseRule(campaign, 'banAncestries', on: true, config: {'presets': ['monsters']});
    expect(ancestryBanned(e.house, goblin), isTrue);
    expect(ancestryBanned(e.house, e.ancestries.firstWhere((a) => a['id'] == 'human')), isFalse);
    setHouseRule(campaign, 'banAncestries', config: {'allowed': ['goblin'], 'banned': ['human']});
    expect(ancestryBanned(e.house, goblin), isFalse);
    expect(ancestryBanned(e.house, e.ancestries.firstWhere((a) => a['id'] == 'human')), isTrue);
    expect(ancestryInPreset('nonHumanoid', e.ancestries.firstWhere((a) => a['id'] == 'leshy')), isTrue);
    expect(ancestryInPreset('complex', e.ancestries.firstWhere((a) => a['id'] == 'automaton')), isTrue);
    // Jogador com ancestralidade banida não passa da etapa.
    final b = {'ancestry': 'human', 'heritage': ((e.ancestryById('human')!['heritages'] as List).first as Map)['id']};
    expect(e.buildIssues(b, 'ancestry', allowRestricted: false).map((i) => i.code), contains('banned'));
    expect(e.buildIssues(b, 'ancestry').map((i) => i.code), isNot(contains('banned')));
  });

  testWidgets('membros aparecem como um corpo, com cor por PV e detalhes ao tocar', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    setHouseRule(campaign, 'limbs', on: true, config: {'threshold': 15, 'fade': 6, 'dodge': 25});
    limbOf(c, 'armL')['status'] = 'broken';
    limbOf(c, 'armL')['dmg'] = limbMax(e, c, 'armL');
    var changed = 0;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(home: Scaffold(body: BodyView(engine: e, character: c, isDm: true, onChanged: () => changed++))),
    ));
    expect(find.byType(Image), findsNWidgets(7)); // 6 membros + o contorno do braço quebrado
    expect(BodyView.hpColor(1).g, greaterThan(BodyView.hpColor(1).r));
    expect(BodyView.hpColor(0).r, greaterThan(BodyView.hpColor(0).g));
    await tester.tap(find.byKey(const ValueKey('hr-limb-head')));
    await tester.pumpAndSettle();
    expect(find.text('Cabeça'), findsWidgets);
    expect(find.text('Chance de ser acertado: 10%'), findsOneWidget);
    expect(find.text('Dano mínimo para chegar ao membro: ${limbThreshold(e, c) + 1}'), findsOneWidget);
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('hr-limb-armL')));
    await tester.pumpAndSettle();
    expect(find.text('Braço esquerdo · quebrado'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hr-restore-armL')));
    await tester.pumpAndSettle();
    expect(changed, 1);
    expect(limbDisabled(c, 'armL'), isFalse);
  });
}

class _Dummy extends Combatant {
  _Dummy({required this.ac});
  @override
  final int ac;
  int _hp = 100;
  @override
  String get id => 'd';
  @override
  String get name => 'd';
  @override
  int get hp => _hp;
  @override
  int get maxHp => 100;
  @override
  int saveBonus(String saveId) => 0;
  @override
  int adjustDamage(int amount, String? type) => amount;
  @override
  void takeDamage(int amount) => _hp -= amount;
  @override
  void heal(int amount) => _hp += amount;
  @override
  void addCondition(String id, [int value = 1]) {}
}
