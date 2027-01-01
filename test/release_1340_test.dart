import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/combat/combat.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/games/catalog_translation.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/companions.dart' show companionKindsOf;
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/forms_summons.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/rules/spell_heightening.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/sheet_editor_screen.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/ui/widgets/radial_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

/// 1.13.4.0 (José, 30/12): ações concedidas, grau maior, disfarce,
/// transformação, invocação, companheiros e Editor de fichas.
void main() {
  late RulesEngine pf;
  setUpAll(() {
    pf = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
  });

  group('ações concedidas (subraças/subclasses)', () {
    test('Anadi Venenoso: a ação concedida tem texto e custo e vai para a hotbar', () {
      final c = Character(id: 'a', name: 'A', ancestryId: 'anadi')..heritageId = 'venomous_anadi';
      final ab = pf.abilitiesOf(c).map((x) => x.$1).where((a) => originalText(a['name']).contains('Anadi Venom')).toList();
      expect(ab, hasLength(1));
      expect(originalText(ab.single['text']).length, greaterThan(40));
      expect(ab.single['actions'], '1');
      expect(pf.actionsOf(c).any((ga) => originalText(ga.name).contains('Anadi Venom')), isTrue);
    });

    test('ação sem texto nos dados mostra o aviso em vez de ficar vazia', () {
      final a = actionGrantAbility({'type': 'action', 'name': 'X', 'action': 'x'});
      expect(originalText(a['text']), isNotEmpty);
    });
  });

  group('magia em grau maior', () {
    test('soma dados do mesmo tipo e dano fixo por grau', () {
      expect(SpellHeightening.addDice('6d6', '2d6', 2), '10d6');
      expect(SpellHeightening.addDice('2d6+3', '1d6', 1), '3d6+3');
      expect(SpellHeightening.addDice('1d8', '1d4', 1), '1d8+1d4');
      expect(SpellHeightening.addDice('1d8', '2', 3), '1d8+6');
    });

    test('Bola de Fogo no 5º grau: +2d6 por grau acima do 3º', () {
      SpellHeightening.use(jsonDecode(File('games/_shared/spell_heightening.json').readAsStringSync()) as Map);
      final fb = pf.spellById('fireball')!;
      final up = SpellHeightening.apply('pf2e', fb, 5);
      expect(up['castRank'], 5);
      expect((up['damage'] as Map)['dice'], SpellHeightening.addDice('${(fb['damage'] as Map)['dice']}', '2d6', 2));
      expect(SpellHeightening.heightens('pf2e', fb), isTrue);
    });
  });

  group('formas e invocações', () {
    final bestiary = [
      {'id': 'wolf', 'name': 'Wolf', 'level': 1, 'traits': ['Animal'], 'hp': 24, 'ac': 15, 'size': 'Medium', 'strikes': [{'name': 'jaws', 'kind': 'melee', 'bonus': 7, 'damage': '1d6+2 piercing'}]},
      {'id': 'rat', 'name': 'Giant Rat', 'level': -1, 'traits': ['Animal'], 'hp': 8, 'ac': 15, 'size': 'Small'},
      {'id': 'zombie', 'name': 'Zombie', 'level': -1, 'traits': ['Undead'], 'hp': 20, 'ac': 12},
    ];

    test('tabela de nível da invocação e filtro por traço', () {
      expect(summonMaxLevel(1), -1);
      expect(summonMaxLevel(2), 1);
      expect(summonMaxLevel(5), 5);
      expect(creaturesFor(bestiary, summonTraits['summon_animal']!, summonMaxLevel(1)).map((c) => c['id']), ['rat']);
      expect(creaturesFor(bestiary, summonTraits['summon_animal']!, summonMaxLevel(2)).map((c) => c['id']), ['wolf', 'rat']);
      expect(creaturesFor(bestiary, summonTraits['summon_undead']!, 5).map((c) => c['id']), ['zombie']);
    });

    test('duração em rodadas; a forma acaba sozinha e tira o Disfarçado', () {
      expect(formRounds(60), 10);
      expect(formRounds(3600), 600);
      expect(formRounds('1 minute'), 10);
      expect(formRounds('varies'), 10);
      final c = Character(id: 'c', name: 'C')
        ..form = {'kind': 'disguise', 'rounds': 2}
        ..conditions.add(ActiveCondition('disguised', 1));
      expect(tickForm(c), isFalse);
      expect(tickForm(c), isTrue);
      expect(c.form, isNull);
      expect(c.condition('disguised'), isNull);
    });

    test('forma e companheiros vão no JSON da ficha (multiplayer)', () {
      final c = Character(id: 'c', name: 'C')
        ..form = {'kind': 'transform', 'creature': bestiary.first, 'rounds': 10}
        ..companions.add({'id': 'f1', 'kind': 'familiar', 'name': 'Pip', 'creature': bestiary[1]});
      final back = Character.fromJson(c.toJson());
      expect(back.form?['kind'], 'transform');
      expect(back.companions.single['name'], 'Pip');
    });

    test('transformado: golpes da forma, sem magias, CA da forma se maior e "Dispensar forma"', () {
      final c = pf.createCharacter(name: 'Druida', classId: 'druid');
      final own = CharacterCombatant(pf, c).ac;
      c.form = {'kind': 'transform', 'creature': {...bestiary.first, 'ac': own + 5}, 'rounds': 10};
      final caps = ActionManager(pf).forCharacter(c, const HotbarContext(mode: TableMode.exploration));
      expect(caps.any((x) => x.kind == 'strike'), isTrue);
      expect(caps.any((x) => x.kind == 'spell'), isFalse);
      expect(caps.any((x) => x.kind == 'attack'), isFalse);
      expect(caps.where((x) => x.kind == 'formEnd').single.cost, 1);
      expect(CharacterCombatant(pf, c).ac, own + 5);
      c.form = {'kind': 'disguise'};
      expect(ActionManager(pf).forCharacter(c, const HotbarContext(mode: TableMode.exploration)).where((x) => x.kind == 'formEnd').single.cost, 'free');
    });

    test('companheiro vira ação especial própria; invocação pode ser dispensada', () {
      final c = pf.createCharacter(name: 'Bruxa', classId: 'witch');
      c.companions.add({'id': 'f1', 'kind': 'familiar', 'name': 'Pip', 'creature': bestiary[1]});
      final caps = ActionManager(pf).forCharacter(c, const HotbarContext(mode: TableMode.exploration));
      final comp = caps.where((x) => x.kind == 'companion').single;
      expect(comp.region, HotbarRegion.special);
      expect((comp.name as Map)['pt'], 'Invocar familiar');
      final sum = ActionManager(pf).forCreature({...bestiary.first, 'summoner': 'c'}, const HotbarContext(mode: TableMode.exploration), strikes: const [], abilities: const []);
      expect(sum.any((x) => x.id == 'summon:dismiss'), isTrue);
      expect(companionKinds(['Familiar', 'Animal Companion', 'Drone Upgrade']), {'familiar', 'companion', 'drone'});
    });

    test('familiar pela regra: PV 5 por nível, CA e salvaguardas do mestre', () {
      final f = familiarStats(bestiary[1], level: 3, ac: 18, saves: {'fortitude': 7, 'reflex': 8, 'will': 9}, spellMod: 4);
      expect(f['hp'], 15);
      expect(f['ac'], 18);
      expect(f['perception'], 7);
      expect(f['size'], 'Tiny');
    });

    test('tamanho da forma vale por cima do token e vai no JSON', () {
      final t = MapToken(id: 't', name: 'T', x: 0, y: 0)..formSize = 'large';
      expect(t.sizeCategory, 'large');
      expect(t.footprint, 2);
      final back = MapToken.fromJson(t.toJson());
      expect(back.formSize, 'large');
      back.formSize = null;
      expect(back.sizeCategory, 'medium');
    });
  });

  group('interface', () {
    Future<Widget> app(Widget home) async {
      SharedPreferences.setMockInitialValues({'language': 'pt'});
      final settings = await AppSettings.load();
      return AppSettingsScope(settings: settings, child: MaterialApp(theme: buildHubTheme(), home: home));
    }

    testWidgets('seletor circular: busca filtra e o clique escolhe', (tester) async {
      Object? got = 'nada';
      await tester.pumpWidget(await app(Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async => got = await showRadialPicker<String>(context, title: 'Escolha', options: [
                for (final n in ['Elfo', 'Anão', 'Humano', 'Orc']) RadialOption(n, name: n, icon: Icons.person),
              ]),
              child: const Text('abrir'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('abrir'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('radial-3')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('radial-search')), 'ana');
      await tester.pump();
      expect(find.byKey(const ValueKey('radial-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('radial-0')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('radial-1')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(got, 'Anão');
    });

    test('biblioteca do Editor de fichas grava, lê e apaga', () async {
      final dir = Directory.systemTemp.createTempSync('sheet_lib');
      addTearDown(() => dir.deleteSync(recursive: true));
      final lib = SheetLibrary('pf2e', override: dir);
      final c = pf.createCharacter(name: 'Kyra', classId: 'cleric');
      await lib.save(c);
      final list = await lib.load();
      expect(list.single.name, 'Kyra');
      await lib.delete(list.single);
      expect(await lib.load(), isEmpty);
    });

    testWidgets('Editor de fichas: lista vazia e botão de nova ficha', (tester) async {
      final dir = Directory.systemTemp.createTempSync('sheet_lib_ui');
      addTearDown(() => dir.deleteSync(recursive: true));
      await tester.pumpWidget(await app(SheetLibraryScreen(system: pf.system, library: SheetLibrary('pf2e', override: dir))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('editor-new')), findsOneWidget);
      expect(find.byKey(const ValueKey('editor-import')), findsOneWidget);
      expect(find.text('Nenhuma ficha ainda. Toque em + para criar.'), findsOneWidget);
    });
  });

  group('habilidades de ancestralidade', () {
    String idOf(String name) => '${pf.ancestries.firstWhere((a) => originalText(a['name']) == name)['id']}';

    test('asas do strix: sem dano de queda; Cair de Pé: metade; humano: tudo', () {
      expect(pf.fallDamageFactor(Character(id: 's', name: 'S', ancestryId: idOf('Strix'))), 0);
      expect(pf.fallDamageFactor(Character(id: 'c', name: 'C', ancestryId: idOf('Catfolk'))), 0.5);
      expect(pf.fallDamageFactor(Character(id: 'h', name: 'H', ancestryId: 'human')), 1);
    });

    test('kitsune: Mudar de Forma oferece a forma sem cauda e não vira escolha', () {
      final c = Character(id: 'k', name: 'K', ancestryId: idOf('Kitsune'));
      expect([for (final f in pf.changeShapeForms(c)) f['id']], contains('tailless'));
      expect(pf.ancestryAbilities(c).any((a) => isChangeShape(a['name'])), isTrue);
      final cap = ActionManager(pf).forCharacter(c, const HotbarContext(mode: TableMode.exploration)).where((x) => x.kind == 'shape').single;
      expect(cap.cost, 1);
      expect(pf.changeShapeForms(Character(id: 'h', name: 'H', ancestryId: 'human')), isEmpty);
      // Imagem do token por forma (José, 31/12): guardada na ficha e no JSON.
      c.formImages['tailless'] = 'C:/img/humano.png';
      expect(Character.fromJson(c.toJson()).formImages, {'tailless': 'C:/img/humano.png'});
      expect(Character(id: 'x', name: 'X').toJson().containsKey('formImages'), isFalse);
    });

    test('Familiaridade com Magias Kitsune: escolhe 1 dos 3 truques (Ghost Sound = Figment)', () {
      final c = Character(id: 'k', name: 'K', ancestryId: 'kitsune', classId: 'wizard');
      c.feats.add({'id': 'kitsune_spell_familiarity', 'name': 'x', 'type': 'ancestry', 'level': 1});
      final ch = pf.grantChoices(c).firstWhere((x) => x.group == 'innateSpell');
      expect({for (final o in ch.options) o['id']}, {'daze', 'figment', 'forbidding_ward'});
      expect(pf.innateSpellsOf(c), isEmpty);
      pf.setChoice(c, ch.source, ch.group, ['daze']);
      final sp = pf.innateSpellsOf(c).single;
      expect(sp['id'], 'daze');
      expect(sp['atWill'], isTrue);
    });

    test('Orbe Estelar: regra legível e dá familiar', () {
      final f = pf.featDef('star_orb')!;
      final m = (f['manual'] as List).single as Map;
      expect(originalText(m['text']), contains('Familiar abilities'));
      expect(translatedText(m['text']), contains('Habilidades de familiar'));
      final c = Character(id: 'k', name: 'K', ancestryId: 'kitsune');
      c.feats.add({'id': 'star_orb', 'name': 'x', 'type': 'ancestry', 'level': 1});
      expect(companionKindsOf(pf, c), contains('familiar'));
    });

    test('textos montados depois da carga saem traduzidos pela memória', () {
      GameTranslations.language = 'pt';
      CatalogTranslation.seed('pf2e', 'pt', null, CatalogTranslation.memoryFrom(File('games/pf2e/translations/catalog/pt.json').readAsStringSync()));
      addTearDown(() => GameTranslations.language = null);
      final c = Character(id: 's', name: 'S', ancestryId: idOf('Strix'));
      final wings = pf.ancestryAbilities(c).firstWhere((a) => originalText(a['name']) == 'Wings');
      expect(GameTranslations.language, 'pt');
      final text = wings['text'];
      expect(text, isA<Map>());
      expect((text as Map)['tr'], contains('não sofre dano de queda'));
    });
  });
}
