// 1.13.4.1 (José, 31/12): chat separado das rolagens, idioma único e texto
// completo das magias.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/ui/widgets/spell_details.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';
import 'package:hub_augusto_vtt/core/campaign_view.dart';
import 'package:hub_augusto_vtt/core/l10n.dart';
import 'package:hub_augusto_vtt/core/session_log.dart';
import 'package:hub_augusto_vtt/games/catalog_translation.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/combat/spell_info.dart';
import 'package:hub_augusto_vtt/rules/spell_heightening.dart';
import 'package:hub_augusto_vtt/rules/spell_targets.dart';
import 'package:hub_augusto_vtt/rules/spell_texts.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/ui/sheet/class_tab.dart';
import 'package:hub_augusto_vtt/ui/sheet/proficiency_view.dart';
import 'package:hub_augusto_vtt/rules/spell_traits.dart';
import 'package:hub_augusto_vtt/rules/proficiencies.dart';
import 'package:hub_augusto_vtt/ui/sheet/sheet_pdf.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:hub_augusto_vtt/rules/languages.dart';
import 'package:hub_augusto_vtt/ui/spell_compendium.dart';
import 'package:hub_augusto_vtt/ui/widgets/trait_icons.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rolagem de dados vai ao histórico; o resto vai ao chat', () {
    expect(isDiceEntry({'label': 'Ataque', 'total': 17}), isTrue);
    expect(isDiceEntry({'label': 'Dano', 'total': '12'}), isTrue);
    expect(isDiceEntry({'label': 'Bola de Fogo', 'damage': '6d6'}), isTrue);
    expect(isDiceEntry({'text': 'olá', 'public': true}), isFalse);
    expect(isDiceEntry({'label': 'Conjurou Encantar'}), isFalse);
    expect(isDiceEntry({'label': 'Turno de Ana', 'total': '—'}), isFalse);
  });

  test('save não guarda chat nem rolagens', () {
    final g = SaveGame.fromJson({
      'id': 'x',
      'campaignName': 'c',
      'systemId': 'pf2e',
      'systemSnapshot': <String, dynamic>{},
      'createdAt': DateTime(2026).toIso8601String(),
      'updatedAt': DateTime(2026).toIso8601String(),
      'campaign': {
        'rollLog': [
          {'total': 3}
        ],
        'chat': [
          {'text': 'oi'}
        ],
        'maps': <dynamic>[],
      },
    });
    final c = g.toJson()['campaign'] as Map;
    expect(c.containsKey('chat'), isFalse);
    expect(c['rollLog'], isEmpty);
    expect(c.containsKey('maps'), isTrue);
  });

  test('mensagens ocultas do chat não vão aos jogadores', () {
    final view = playerCampaignView({
      'chat': [
        {'text': 'público'},
        {'text': 'só o mestre', 'hidden': true},
      ],
    }, 'Ana');
    expect([for (final e in view['chat'] as List) e['text']], ['público']);
  });

  test('uma opção de idioma: em inglês mostra o original, em português a tradução', () {
    const charm = {'en': 'Charm', 'tr': 'Encantar'};
    expect(AppStrings(AppLanguage.en).pick(charm), 'Charm');
    expect(AppStrings(AppLanguage.pt).pick(charm), 'Encantar');
    expect(AppStrings(AppLanguage.pt).pick({'en': 'Charm', 'pt': 'Encantar'}), 'Encantar');
  });

  test('texto completo de Encantar em inglês e traduzido', () async {
    final html = (jsonDecode(File('games/_shared/spell_text_pf2e.json').readAsStringSync()) as Map)['charm'] as String;
    expect(html, contains('honey'));
    final memory = CatalogTranslation.memoryFrom(File('games/pf2e/translations/catalog/pt.json').readAsStringSync());
    CatalogTranslation.seed('pf2e', 'pt', null, memory);
    SpellTexts.use('pf2e', {'charm': html});
    final saved = GameTranslations.language;
    try {
      GameTranslations.language = 'pt';
      final full = await SpellTexts.full('pf2e', 'charm');
      expect(full, isA<Map>());
      expect((full as Map)['en'], contains('your words are honey'));
      expect(full['tr'], contains('suas palavras são mel'));
      expect(full['tr'], contains('Falha Crítica'));
      GameTranslations.language = null;
      final en = await SpellTexts.full('pf2e', 'charm');
      expect(AppStrings(AppLanguage.en).pick(en), contains('your words are honey'));
    } finally {
      GameTranslations.language = saved;
    }
  });

  test('toda magia do PF2e tem texto completo', () {
    final texts = jsonDecode(File('games/_shared/spell_text_pf2e.json').readAsStringSync()) as Map;
    expect(texts.length, greaterThanOrEqualTo(600));
    expect(texts.values.where((v) => '$v'.trim().isEmpty), isEmpty);
  });

  testWidgets('mestre edita o XP e tira um marco entregue por engano', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final c = e.createCharacter(name: 'Asa', classId: 'fighter')
      ..xp = 800
      ..pendingMilestones = 1;
    var changed = 0;
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: Scaffold(body: CharacterSheet(engine: e, character: c, mode: TableMode.exploration, onChanged: () => changed++, onRoll: (_, _) {}, onLevelUp: () {}, onDelete: () {}, isDm: true))),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('sheet-edit-xp')));
    await tester.tap(find.byKey(const ValueKey('sheet-edit-xp')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '80');
    await tester.tap(find.text('Confirmar').last);
    await tester.pumpAndSettle();
    expect(c.xp, 80);
    await tester.tap(find.byKey(const ValueKey('sheet-remove-milestone')));
    await tester.pumpAndSettle();
    expect(c.pendingMilestones, 0);
    expect(changed, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('graus de sucesso viram blocos que abrem ao clicar', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SpellFullText('Texto da magia.\n—\nSucesso Crítico Nada.\nSucesso Metade do dano.\nFalha Dano completo.\nFalha Crítica Dobro do dano.')),
    ));
    expect(find.byType(DegreeBlock), findsNWidgets(4));
    expect(find.text('Metade do dano.', findRichText: true), findsNothing);
    await tester.tap(find.byKey(const ValueKey('spell-degree-Sucesso')));
    await tester.pumpAndSettle();
    expect(find.text('Metade do dano.', findRichText: true), findsOneWidget);
    expect(DegreeBlock.isSuccess('Sucesso Crítico'), isTrue);
    expect(DegreeBlock.isSuccess('Critical Failure'), isFalse);
  });

  test('toda magia dos dois sistemas tem texto completo', () {
    for (final sys in ['pf2e', 'sf2e']) {
      final texts = jsonDecode(File('games/_shared/spell_text_$sys.json').readAsStringSync()) as Map;
      final missing = <String>{};
      for (final f in Directory('games/$sys').listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
        void walk(Object? o) {
          if (o is List) return o.forEach(walk);
          if (o is Map) {
            if (o['id'] is String && o.containsKey('castingTime') && texts[o['id']] == null) missing.add('${o['id']}');
            o.values.forEach(walk);
          }
        }

        walk(jsonDecode(f.readAsStringSync()));
      }
      expect(missing, isEmpty, reason: sys);
    }
  });

  test('alcance em metros e palavras traduzidas no português', () {
    expect(spellRangeText('30 feet', pt: true), '9 m');
    expect(spellRangeText('1,000 feet', pt: true), '300 m');
    expect(spellRangeText('touch or 30 feet', pt: true), 'toque ou 9 m');
    expect(spellRangeText('15-foot cone', pt: true), 'cone de 4,5 m');
    expect(spellRangeText('1 mile', pt: true), '1,5 km');
    expect(spellRangeText('planetary', pt: true), 'planetário');
    expect(spellRangeText('30 feet', pt: false), '30 feet');
  });

  test('todo traço de magia tem nome e descrição em português', () {
    final data = jsonDecode(File('games/_shared/spell_traits.json').readAsStringSync()) as Map;
    for (final sys in ['pf2e', 'sf2e']) {
      for (final MapEntry(:key, :value) in (data[sys] as Map).entries) {
        expect('${value['text']['pt']}'.trim(), isNotEmpty, reason: '$sys $key');
        expect('${value['text']['pt']}', isNot(value['text']['en']), reason: '$sys $key sem tradução');
        expect('${value['name']['pt']}'.trim(), isNotEmpty, reason: '$sys $key');
      }
    }
  });

  testWidgets('clicar no traço da magia abre o que ele faz', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    SpellTraits.use(Map<String, dynamic>.from(jsonDecode(File('games/_shared/spell_traits.json').readAsStringSync()) as Map));
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: const MaterialApp(home: Scaffold(body: SpellTraitChips(system: 'pf2e', traits: ['Concentrate', 'Summon']))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Concentração'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spell-trait-summon')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Grau 1: nível -1'), findsOneWidget);
  });

  test('descrição curta e alvos das magias e habilidades de foco saem traduzidos', () {
    for (final sys in ['pf2e', 'sf2e']) {
      final data = Map<String, dynamic>.from(jsonDecode(File('games/$sys/_actions.json').readAsStringSync()) as Map);
      final memory = CatalogTranslation.memoryFrom(File('games/$sys/translations/catalog/pt.json').readAsStringSync())!;
      final table = Map<String, dynamic>.from(jsonDecode(File('games/$sys/translations/pt.json').readAsStringSync()) as Map);
      GameTranslations.localizeSystemWith(data, table, memory);
      final missing = <String>[];
      for (final sp in (data['spells'] as List).cast<Map>()) {
        for (final k in ['description', 'target']) {
          final v = sp[k];
          if (v is String && CatalogTranslation.eligible(v)) missing.add('${sp['id']}.$k');
        }
      }
      expect(missing, isEmpty, reason: sys);
    }
  });

  test('magias de cura curam no VTT, sobem de grau e só aceitam o alvo certo', () async {
    SpellHeightening.use(jsonDecode(File('games/_shared/spell_heightening.json').readAsStringSync()) as Map);
    final spells = {
      for (final sys in ['pf2e', 'sf2e'])
        for (final sp in (jsonDecode(File('games/$sys/_actions.json').readAsStringSync())['spells'] as List).cast<Map<String, dynamic>>())
          '$sys:${sp['id']}': sp,
    };
    // Toda magia das tabelas existe em algum sistema.
    for (final id in [...spellHeals.keys, ...spellTargetKinds.keys]) {
      expect(spells.containsKey('pf2e:$id') || spells.containsKey('sf2e:$id'), isTrue, reason: id);
    }
    final animal = SpellInfo(spells['pf2e:focus_heal_animal']!);
    expect(animal.healDice, '1d8');
    expect(animal.rangeFeet, 30);
    expect(SpellHeightening.apply('pf2e', spells['pf2e:focus_heal_animal']!, 3)['heal'], '3d8');
    expect(SpellHeightening.apply('pf2e', spells['pf2e:heal']!, 2)['heal'], '2d8');
    expect(SpellInfo(spells['pf2e:heal']!).healHarms, 'vitality');
    // Curar Animal: só animal vivo; sem traços conhecidos, aceita.
    expect(spellTargetAllowed('focus_heal_animal', {'animal'}), isTrue);
    expect(spellTargetAllowed('focus_heal_animal', targetTraits(null, isCharacter: true)), isFalse);
    expect(spellTargetAllowed('focus_heal_animal', {'undead', 'animal'}), isFalse);
    expect(spellTargetAllowed('focus_heal_animal', const {}), isTrue);
    // Cura: vivo ou morto-vivo, não constructo.
    expect(spellTargetAllowed('heal', {'construct'}), isFalse);
    expect(spellTargetAllowed('heal', {'undead'}), isTrue);
    expect(spellTargetAllowed('bestial_curse', {'humanoid'}), isTrue);
    expect(spellTargetAllowed('bestial_curse', {'animal'}), isFalse);
  });

  test('talento concedido pela classe aparece entre os talentos, com a origem e o tipo', () {
    final pf = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final c = pf.createCharacter(name: 'D', classId: 'druid')..ancestryId = 'human';
    final ch = pf.grantChoices(c).firstWhere((x) => x.source.key.contains('voice_of_nature'));
    pf.setChoice(c, ch.source, ch.group, ['animal_empathy']);
    final feat = ownedFeatEntries(pf, c).where((x) => x.raw['id'] == 'animal_empathy').single;
    expect(feat.category, 'class');
    expect((feat.grantedBy as Map)['en'], 'Voice of Nature');
  });

  testWidgets('tabelas de classe cabem no celular e no PC, com título e notas fora da grade', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    addTearDown(tester.view.reset);
    for (final sys in ['pf2e', 'sf2e']) {
      final e = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json'), source: GameSource.bundled, origin: sys));
      for (final w in [375.0, 1100.0]) {
        tester.view.physicalSize = Size(w, 2400);
        tester.view.devicePixelRatio = 1;
        for (final cls in e.classes.where((c) => ((c['featureTables'] as List?) ?? const []).isNotEmpty)) {
          await tester.pumpWidget(AppSettingsScope(
              settings: settings,
              child: MaterialApp(theme: buildHubTheme(), home: Scaffold(body: SingleChildScrollView(child: ClassTables(cls: cls))))));
          for (final tile in find.byType(ExpansionTile).evaluate().toList()) {
            await tester.tap(find.byWidget(tile.widget));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull, reason: '$sys ${cls['id']} $w');
        }
      }
    }
  });

  test('proficiências atuais seguem a classe e o nível (PF2e e SF2e)', () {
    final pf = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final f = pf.createCharacter(name: 'G', classId: 'fighter')..ancestryId = 'human';
    var p = currentProficiencies(pf, f);
    expect(p.armor, {'unarmored': 1, 'light': 1, 'medium': 1, 'heavy': 1});
    expect(p.weapons, {'unarmed': 2, 'simple': 2, 'martial': 2, 'advanced': 1});
    expect(p.spell, 0);
    expect(p.classDc, 1);
    expect(p.worn, 'unarmored');
    f.level = 20;
    pf.syncRanks(f);
    p = currentProficiencies(pf, f);
    expect(p.weapons['martial'], 4, reason: 'lendário em armas no 20');
    expect(p.armor['heavy'], 3);
    final r = pf.createCharacter(name: 'L', classId: 'rogue')..ancestryId = 'human';
    p = currentProficiencies(pf, r);
    expect(p.specificWeapons, containsAll(['rapier', 'shortsword']));
    expect(p.armor['medium'], 0);
    final w = pf.createCharacter(name: 'M', classId: 'wizard')..ancestryId = 'human';
    expect(currentProficiencies(pf, w).spell, 1);
    final sf = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));
    final s = sf.createCharacter(name: 'S', classId: 'soldier')..ancestryId = 'human';
    expect(currentProficiencies(sf, s).armor['heavy'], 1);
    expect(hasCategoryProficiencies(pf) && hasCategoryProficiencies(sf), isTrue);
  });

  testWidgets('ficha mostra proficiências atuais e idiomas por seleção, no celular e no PC', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    Languages.use(jsonDecode(File('games/_shared/languages.json').readAsStringSync()) as Map<String, dynamic>);
    addTearDown(tester.view.reset);
    for (final sys in ['pf2e', 'sf2e']) {
      final e = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json'), source: GameSource.bundled, origin: sys));
      expect(Languages.of(sys), contains('common'));
      final c = e.createCharacter(name: 'Ana', classId: sys == 'pf2e' ? 'rogue' : 'mystic')..ancestryId = 'human';
      c.build['languages'] = ['draconic'];
      for (final width in [375.0, 1100.0]) {
        tester.view.physicalSize = Size(width, 5000);
        tester.view.devicePixelRatio = 1;
        var changed = 0;
        await tester.pumpWidget(AppSettingsScope(
          settings: settings,
          child: MaterialApp(
              theme: buildHubTheme(),
              home: Scaffold(
                  body: CharacterSheet(key: ValueKey('$sys$width'), engine: e, character: c, mode: TableMode.exploration, onChanged: () => changed++, onRoll: (_, _) {}, onLevelUp: () {}, onDelete: () {}, isDm: true))),
        ));
        await tester.pumpAndSettle();
        expect(find.textContaining(RegExp('Proficiências atuais', caseSensitive: false)), findsOneWidget);
        expect(find.textContaining(RegExp('Armadura e ajustes', caseSensitive: false)), findsNothing);
        expect(find.text('Marciais'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('prof-rules')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$sys $width geral');
        // Aba RP: idiomas.
        await tester.tap(find.text('Roleplay').first);
        await tester.pumpAndSettle();
        expect(find.textContaining(RegExp('Idiomas falados', caseSensitive: false)), findsOneWidget);
        expect(find.byKey(const ValueKey('lang-fixed-common')), findsOneWidget);
        expect(find.descendant(of: find.byKey(const ValueKey('lang-draconic')), matching: find.text('Dracônico')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const ValueKey('lang-add')));
        await tester.tap(find.byKey(const ValueKey('lang-add')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const ValueKey('lang-search')), 'élf');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('lang-opt-elven')));
        await tester.pumpAndSettle();
        expect(c.build['languages'], ['draconic', 'elven']);
        expect(changed, greaterThan(0));
        expect(find.descendant(of: find.byKey(const ValueKey('lang-elven')), matching: find.text('Élfico')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$sys $width rp');
        c.build['languages'] = ['draconic'];
      }
    }
  });

  test('graus das habilidades de classe vêm dos dados do Foundry (Ladino, Mago, Operativo)', () {
    final pf = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final r = pf.createCharacter(name: 'L', classId: 'rogue')..ancestryId = 'human';
    r.level = 5;
    expect(currentProficiencies(pf, r).weapons, {'unarmed': 2, 'simple': 2, 'martial': 2, 'advanced': 0}, reason: 'Truques com Armas');
    final w = pf.createCharacter(name: 'M', classId: 'wizard')..ancestryId = 'human';
    w.level = 7;
    expect(currentProficiencies(pf, w).spell, 2, reason: 'conjurador especialista no 7');
    w.level = 19;
    expect(currentProficiencies(pf, w).spell, 4);
    final sf = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));
    final o = sf.createCharacter(name: 'O', classId: 'operative')..ancestryId = 'human';
    o.level = 13;
    expect(currentProficiencies(sf, o).weapons['martial'], 2);
  });

  test('ícones de tradição e de tipo de criatura existem para os nomes em PT e EN', () {
    for (final t in ['arcane', 'Divina', 'occult', 'primal', 'elemental']) {
      final a = traditionIconAsset(t);
      expect(a, isNotNull, reason: t);
      expect(File(a!).existsSync(), isTrue, reason: a);
    }
    for (final t in ['undead', 'Morto-vivo', 'animal', 'Dragão', 'construct', 'tech', 'fey']) {
      final a = creatureTypeIconAsset(t);
      expect(a, isNotNull, reason: t);
      expect(File(a!).existsSync(), isTrue, reason: a);
    }
    expect(traitIconAsset('Manipulate'), isNull);
  });

  testWidgets('compêndio de magias: busca, filtros e detalhes, no celular e no PC', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    SpellTraits.use(jsonDecode(File('games/_shared/spell_traits.json').readAsStringSync()) as Map<String, dynamic>);
    addTearDown(tester.view.reset);
    for (final sys in ['pf2e', 'sf2e']) {
      final e = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json'), source: GameSource.bundled, origin: sys));
      for (final w in [375.0, 1100.0]) {
        tester.view.physicalSize = Size(w, 1400);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(AppSettingsScope(
            settings: settings,
            child: MaterialApp(theme: buildHubTheme(), home: Scaffold(body: SpellCompendiumPanel(key: ValueKey('$sys$w'), engine: e)))));
        await tester.pumpAndSettle();
        expect(find.text('${e.allSpells.length} magias'), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('spellc-search')), 'curar');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('spellc-heal')), findsOneWidget);
        expect(find.text('[1] Curar'), findsOneWidget);
        if (w == 375) {
          await tester.tap(find.byKey(const ValueKey('spellc-filters')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('spellc-trad-arcane')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('spellc-heal')), findsNothing, reason: 'Curar não é arcana');
        await tester.tap(find.byKey(const ValueKey('spellc-trad-divine')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const ValueKey('spellc-heal')));
        await tester.tap(find.byKey(const ValueKey('spellc-heal')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('spell-trad-divine')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$sys $w');
        Navigator.of(tester.element(find.byKey(const ValueKey('spell-trad-divine')))).pop();
        await tester.pumpAndSettle();
      }
    }
  });

  test('exportar a ficha para o PDF oficial (SF2e por campos, PF2e por posição)', () {
    Languages.use(jsonDecode(File('games/_shared/languages.json').readAsStringSync()) as Map<String, dynamic>);
    final e = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));
    final c = e.createCharacter(name: 'Zara Vex', classId: 'mystic')..ancestryId = 'human';
    c.level = 5;
    c.scores['wis'] = 4;
    c.inventory.add({'id': 'w1', 'kind': 'weapon', 'baseId': 'acid_dart_rifle', 'name': 'Acid Dart Rifle', 'weight': 1});
    c.equipped['mainHand'] = 'w1';
    for (final x in [...e.allSpells.where(e.isCantrip).take(2), ...e.allSpells.where((x) => !e.isCantrip(x)).take(3)]) {
      c.spells.add({'id': x['id'], 'prepared': true});
    }
    final v = sheetPdfValues(e, c, AppStrings(AppLanguage.pt));
    expect(v['name'], 'Zara Vex');
    expect(v['class'], 'Místico');
    expect(v['attr.wis'], '+4');
    expect(v['ranged0.name'], 'Acid Dart Rifle');
    expect(v['ranged0.range'], '80', reason: '24 m = 80 pés');
    expect(v['spell.dc'], isNotNull);
    expect((v['spells.name'] as PdfColumn).lines, hasLength(3));
    final fields = jsonDecode(File('assets/sheets/sf2e/fields.json').readAsStringSync()) as Map<String, dynamic>;
    final out = fillPdfForm(File('assets/sheets/sf2e/sheet.pdf').readAsBytesSync(), fields, v);
    final doc = sf.PdfDocument(inputBytes: out);
    String text(String key) {
      for (var i = 0; i < doc.form.fields.count; i++) {
        final f = doc.form.fields[i];
        if (f.name == fields[key] && f is sf.PdfTextBoxField) return f.text;
      }
      return '';
    }
    bool checked(String name) {
      for (var i = 0; i < doc.form.fields.count; i++) {
        final f = doc.form.fields[i];
        if (f.name == name && f is sf.PdfCheckBoxField) return f.isChecked;
      }
      return false;
    }
    expect(text('name'), 'Zara Vex');
    expect(text('level'), '5');
    expect(text('spell.dc'), v['spell.dc']);
    final will = (fields['rank.save.will'] as List).cast<String>();
    expect(will.map(checked).toList(), [for (var i = 0; i < 4; i++) i < c.saveRanks['will']!], reason: 'graus T/E/M/L marcados');
    doc.dispose();
    expect(SheetPdf.supports('sf2e'), isTrue);
    expect(SheetPdf.supports('pf2e'), isTrue);
    // PF2e Remaster: ficha sem formulário, os valores são escritos por cima.
    final pf = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final cl = pf.createCharacter(name: 'Seelah', classId: 'cleric')..ancestryId = 'human';
    cl.money['gp'] = 15;
    final pv = sheetPdfValues(pf, cl, AppStrings(AppLanguage.pt));
    expect(pv['class'], 'Clérigo');
    expect(pv['money.gp'], '15');
    final layout = (jsonDecode(File('assets/sheets/pf2e/fields.json').readAsStringSync()) as Map)['layout'] as Map<String, dynamic>;
    for (final k in ['name', 'class', 'skill.thievery', 'rank.skill.religion', 'spells.name', 'money.gp']) {
      expect(layout[k], isNotNull, reason: k);
    }
    final drawn = sf.PdfDocument(inputBytes: drawPdfLayout(File('assets/sheets/pf2e/sheet.pdf').readAsBytesSync(), layout, pv));
    expect(drawn.pages.count, 4);
    drawn.dispose();
  });
}
