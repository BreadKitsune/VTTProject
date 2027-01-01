import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/companions.dart';
import 'package:hub_augusto_vtt/rules/rest_rules.dart' show performShortRest;
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/rules/vitality_network.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/ui/hotbar/game_hotbar.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/core/l10n.dart';
import 'package:hub_augusto_vtt/games/creature_terms.dart';
import 'package:hub_augusto_vtt/ui/sheet/companions_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

/// Drone do Mecânico e companhia animal pelas regras (José, 30/12).
void main() {
  late RulesEngine sf;
  setUpAll(() {
    CompanionCatalog.use(jsonDecode(File('games/_shared/companions.json').readAsStringSync()) as Map);
    CompanionCatalog.usePt(jsonDecode(File('games/_shared/companions_pt.json').readAsStringSync()) as Map);
    CreatureTerms.use(jsonDecode(File('games/_shared/creature_terms_pt.json').readAsStringSync()) as Map);
    sf = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));
  });

  test('cinco chassis de drone; animais do SF2e primeiro e os do PF2e também valem', () {
    final drones = CompanionCatalog.forKind('sf2e', 'drone').map((c) => c['name']).toList();
    expect(drones, ['Agile Chassis', 'Imitator Chassis', 'Powerful Chassis', 'Surveillance Chassis', 'Tank Chassis']);
    final animals = CompanionCatalog.forKind('sf2e', 'companion');
    expect(animals.first['system'], 'sf2e');
    expect(animals.any((c) => c['system'] == 'pf2e'), isTrue);
    expect(CompanionCatalog.forKind('pf2e', 'companion').every((c) => c['system'] == 'pf2e'), isTrue);
  });

  test('chassis Tanque no 1º nível: PV, CA, salvaguardas e golpe pela regra', () {
    final st = companionStats(CompanionCatalog.byId('sf2e_tank_chassis')!, level: 1);
    expect(st['hp'], 10 + 6 + 3); // base + (6 + Con) por nível
    expect(st['ac'], 10 + 1 + 3); // 10 + Des + treinado
    expect((st['saves'] as Map)['fortitude'], 3 + 3);
    final ram = (st['strikes'] as List).single as Map;
    expect(ram['bonus'], 3 + 2);
    expect(ram['damage'], '1d6+2 bludgeoning');
    expect(st['traits'], contains('Robot'));
    final mature = companionStats(CompanionCatalog.byId('sf2e_tank_chassis')!, level: 5, mature: true);
    expect(((mature['strikes'] as List).single as Map)['damage'], startsWith('2d6'));
    expect(mature['size'], 'Large');
  });

  test('Mecânico com exocórtex Drone: ficha permite drone e a hotbar ganha "Invocar drone"', () {
    final c = sf.createCharacter(name: 'Mec', classId: 'mechanic');
    sf.ensureClassLevels(c);
    c.classLevels.first['subclassId'] = 'drone';
    expect(companionKindsOf(sf, c), contains('drone'));
    c.companions.add(newCompanion('drone', CompanionCatalog.byId('sf2e_agile_chassis')!, level: 1));
    final cap = ActionManager(sf).forCharacter(c, const HotbarContext(mode: TableMode.exploration)).where((x) => x.kind == 'companion').single;
    expect((cap.name as Map)['pt'], 'Invocar drone');
    // Sobe de nível: o drone acompanha.
    c.level = 4;
    expect(liveCompanion(sf, c, c.companions.single)!['hp'], 6 + (6 + 2) * 4);
  });

  testWidgets('hotbar com "Invocar drone" e forma ativa desenha sem erro (José, 30/12)', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final c = sf.createCharacter(name: 'Mec', classId: 'mechanic');
    sf.ensureClassLevels(c);
    c.classLevels.first['subclassId'] = 'drone';
    c.companions.add(newCompanion('drone', CompanionCatalog.byId('sf2e_agile_chassis')!, level: 1));
    c.form = {'kind': 'disguise', 'name': 'Humano'};
    tester.view.physicalSize = const Size(2400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: GameHotbar(engine: sf, character: c, mode: TableMode.combat, onChanged: () {}, onLog: (_) {}))),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(ValueKey('cap-companion:${c.companions.single['id']}')), findsOneWidget);
    expect(find.byKey(const ValueKey('cap-form:end')), findsOneWidget);
  });

  test('Místico: Rede de Vitalidade e Transferir Vitalidade na hotbar (José, 30/12)', () {
    final c = sf.createCharacter(name: 'Mis', classId: 'mystic');
    sf.ensureClassLevels(c);
    expect(hasVitalityNetwork(sf, c), isTrue);
    expect(vitalityMax(c), 10);
    final cap = ActionManager(sf).forCharacter(c, const HotbarContext(mode: TableMode.combat)).where((x) => x.kind == 'vitality').single;
    expect(cap.quantity, 10);
    expect(spendVitality(c, 7), 7);
    expect(vitalityLeft(c), 3);
    expect(spendVitality(c, 7), 3, reason: 'não passa do que sobra');
    regainVitality(c, 4);
    expect(vitalityLeft(c), 4);
    performShortRest(sf, c);
    expect(vitalityLeft(c), 10, reason: 'Refocar enche a rede');
    expect(transferCap(c), 10);
    c.level = 5;
    expect(transferCap(c), 20);
    final fighter = sf.createCharacter(name: 'Sol', classId: 'soldier');
    expect(hasVitalityNetwork(sf, fighter), isFalse);
  });

  test('companheiros em português: todos traduzidos, e o resumo sai no idioma da tela (José, 31/12)', () {
    for (final c in CompanionCatalog.all) {
      for (final f in ['summary', 'support', 'maneuver']) { // nomes como Augdunar ficam iguais
        if ('${c[f] ?? ''}'.isEmpty) continue;
        expect(CompanionCatalog.text(c, f, pt: true), isNot(c[f]), reason: '${c['id']} $f');
      }
      for (final a in (c['attacks'] as List? ?? const [])) {
        expect(CreatureTerms.knowsStrike('${(a as Map)['name']}'), isTrue, reason: '${c['id']} ${a['name']}');
      }
    }
    final base = CompanionCatalog.byId('sf2e_surveillance_chassis')!;
    final st = companionStats(base, level: 1);
    final pt = companionLines(AppStrings(AppLanguage.pt), base, st, summary: true, saves: true);
    expect(CompanionCatalog.text(base, 'name', pt: true), 'Chassi de Vigilância');
    expect(pt.join('\n'), allOf(contains('PV ${st['hp']}'), contains('Pequeno'), contains('voo 6 m'), contains('Benefício de apoio: Seu robô'), isNot(contains('feet'))));
    expect(pt.any((l) => l.startsWith('Faísca') && l.contains('eletricidade')), isTrue, reason: pt.join(' | '));
    final en = companionLines(AppStrings(AppLanguage.en), base, st);
    expect(en.join('\n'), allOf(contains('HP ${st['hp']}'), contains('fly 6 m'), contains('Your robot companion')));
    final drone = newCompanion('drone', base, level: 1, name: CompanionCatalog.text(base, 'name', pt: true));
    expect(drone['name'], 'Chassi de Vigilância');
  });
}
