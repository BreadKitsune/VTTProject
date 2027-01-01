import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/combat/combat.dart';
import 'package:hub_augusto_vtt/combat/movement_modes.dart';
import 'package:hub_augusto_vtt/core/l10n.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/creature_terms.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/ammo.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/house_rules.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/hotbar/ammo_check.dart';
import 'package:hub_augusto_vtt/ui/items/item_compendium.dart';
import 'package:hub_augusto_vtt/ui/items/item_icons.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/hotbar/game_hotbar.dart';
import 'package:hub_augusto_vtt/ui/rules_panel.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/sidebar/system_sidebar.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/ui/widgets/damage_wheel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/make_games_manifest.dart' as gm;
import 'package:hub_augusto_vtt/ui/startup_screen.dart';
import 'package:hub_augusto_vtt/ui/widgets/color_picker.dart';
import 'game_data.dart';

void main() {
  RulesEngine engine(String id) => RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));

  test('cada sistema tem a própria barra lateral', () {
    final pf = sidebarFor('pf2e'), sf = sidebarFor('sf2e');
    expect(identical(pf, sf), isFalse);
    expect(pf.panels, contains('bestiary'));
    expect(sf.panels, contains('bestiary'));
    expect(sf.icon('world'), Icons.public);
    expect(pf.icon('world'), Icons.travel_explore);
    expect(sidebarFor('outro').panels, pf.panels);
  });

  test('imunidade a dano e a condição; fraqueza e resistência', () {
    final cr = <String, dynamic>{
      'hp': 30,
      'immunities': ['fire', 'off-guard'],
      'resistances': {'cold': 5},
      'weaknesses': {'acid': 3},
    };
    final cb = CreatureCombatant('t1', cr);
    expect(cb.adjustDamage(10, 'fire'), 0);
    expect(cb.adjustDamage(10, 'cold'), 5);
    expect(cb.adjustDamage(10, 'acid'), 13);
    expect(cb.adjustDamage(10, null), 10);
    expect(creatureImmune(cr, 'off_guard'), isTrue);
    cb.addCondition('off_guard');
    expect((cr['conditions'] as Map?)?['off_guard'], isNull, reason: 'imune não ganha a condição');
    cb.addCondition('frightened', 2);
    expect(cr['conditions']['frightened'], 2);
  });

  test('fichas de criaturas traduzidas pela tabela de termos', () {
    CreatureTerms.use(jsonDecode(File('games/_shared/creature_terms_pt.json').readAsStringSync()) as Map);
    expect(CreatureTerms.strike('claws', pt: true), 'garras');
    expect(CreatureTerms.strike('_keen returning hatchet_', pt: true), 'machadinha (afiada, retornável)');
    expect(CreatureTerms.strike('claws', pt: false), 'claws');
    expect(CreatureTerms.ability('fist +4', pt: true), 'punho +4');
    expect(CreatureTerms.ability('Frightful Presence', pt: true), 'Presença Aterradora');
    expect(CreatureTerms.trait('Undead', pt: true), 'Morto-vivo');
    expect(CreatureTerms.size('Large', pt: true), 'Grande');
    expect(CreatureTerms.languages('Common, Draconic; telepathy 100 feet', pt: true), 'Comum, Dracônico, telepatia 100 pés');
    expect(CreatureTerms.languages('<i>truespeech</i> (constant)', pt: true), 'fala verdadeira (constante)');
    expect(CreatureTerms.immunity('death effects', pt: true), 'efeitos de morte');
    expect(CreatureTerms.damageText('1d4+1 piercing plus 1d6 fire', pt: true), '1d4+1 perfurante mais 1d6 fogo');
    // Cada criatura tem ataque com nome traduzido (as variações mantêm o dano dela).
    for (final sys in ['pf2e', 'sf2e']) {
      final raw = jsonDecode(File('games/$sys/_bestiary.json').readAsStringSync()) as Map;
      for (final c in (raw['creatures'] as List).cast<Map>()) {
        for (final st in ((c['strikes'] as List?) ?? const []).cast<Map>()) {
          final n = '${st['name']}';
          expect(CreatureTerms.knowsStrike(n), isTrue, reason: '$sys ${c['id']}: $n');
        }
      }
    }
    // Todos os nomes do PF2e têm tradução.
    final tr = jsonDecode(File('games/pf2e/translations/pt.json').readAsStringSync()) as Map;
    final raw = jsonDecode(File('games/pf2e/_bestiary.json').readAsStringSync()) as Map;
    for (final c in (raw['creatures'] as List).cast<Map>()) {
      expect((tr['bestiary'] as Map)['creatures/${c['id']}/name'], isNotNull, reason: '${c['id']}');
    }
  });

  test('voo: subir e descer custam 1 casa', () {
    expect(flightSwitchCost('walk', 'fly'), (up: 1, down: 0));
    expect(flightSwitchCost('fly', 'walk'), (up: 0, down: 1));
    expect(flightSwitchCost('walk', 'swim'), (up: 0, down: 0));
  });

  testWidgets('compêndio de regras: seções novas, ícones de movimento, exemplos e ações traduzidas', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = engine('pf2e');
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: Scaffold(body: RulesPanel(system: e.system))),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    expect(find.text('Movimento'), findsWidgets);
    await tester.tap(find.text('Movimento').first);
    await tester.pump();
    expect(find.byType(Image), findsWidgets, reason: 'movimento com ícones (sem animação)');
    await tester.tap(find.text('Voar').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Exemplo'), findsWidgets);
    await tester.ensureVisible(find.text('Distância e munição').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Distância e munição').first);
    await tester.pumpAndSettle();
    expect(find.text('Tipos de munição'), findsOneWidget);
    // Perícias: o que fazem e um exemplo.
    await tester.ensureVisible(find.text('Perícias').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perícias').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Arcanismo').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arcanismo').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Identificar Magia'), findsWidgets);
    // Atitudes dos PdMs (José, 31/12).
    await tester.ensureVisible(find.text('Atitudes dos PdMs').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Atitudes dos PdMs').first);
    await tester.pumpAndSettle();
    for (final a in ['Prestativo', 'Amistoso', 'Indiferente', 'Inamistoso', 'Hostil', 'Mudar atitudes']) {
      expect(find.text(a), findsWidgets, reason: a);
    }
    expect(tester.takeException(), isNull);
  });

  test('regras: ações de perícia, exploração e tempo livre traduzidas; toda perícia com exemplo', () {
    final guide = jsonDecode(File('games/_shared/skill_guide.json').readAsStringSync()) as Map;
    for (final sys in ['pf2e', 'sf2e']) {
      final raw = gameJson(sys, 'system.json');
      final pt = (jsonDecode(File('games/$sys/translations/pt.json').readAsStringSync()) as Map)['system'] as Map;
      for (final sk in (raw['skills'] as List).cast<Map>()) {
        expect((guide[sk['id']] as Map?)?['pt'], hasLength(2), reason: '$sys ${sk['id']}');
      }
      for (final sec in (raw['rulesReference'] as List).cast<Map>()) {
        if (!const {'skill', 'explore', 'downtime'}.contains(sec['id'])) continue;
        for (var i = 0; i < (sec['entries'] as List).length; i++) {
          expect(pt['rulesReference/${sec['id']}/entries/$i/text'], isNotNull, reason: '$sys ${sec['id']} $i');
        }
      }
    }
  });

  testWidgets('seletor radial do tipo de dano: genérico no meio, tipos em volta', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    String? picked = 'x';
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => picked = await showDamageTypeWheel(ctx, at: const Offset(400, 300), types: {
                  'fire': {'pt': 'Fogo', 'en': 'Fire'},
                  'cold': {'pt': 'Frio', 'en': 'Cold'},
                }),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dmg-wheel-generic')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dmg-wheel-fire')));
    await tester.pumpAndSettle();
    expect(picked, 'fire');
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dmg-wheel-generic')));
    await tester.pumpAndSettle();
    expect(picked, '');
  });

  testWidgets('hotbar: Caminhar dá todos os modos; voo sobe e desce gastando 1 casa; do voo só pousa', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = engine('pf2e');
    final Character c = e.createCharacter(name: 'Asa', classId: 'fighter');
    c.activeEffects.add({'name': 'Asas', 'effects': {'speeds': {'fly': 30, 'swim': 20}}});
    tester.view.physicalSize = const Size(1800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: GameHotbar(engine: e, character: c, mode: TableMode.combat, onChanged: () {}, onLog: (_) {}, onEndTurn: () {}),
          ),
        ),
      ),
    ));
    await tester.pump();
    for (final m in ['walk', 'fly', 'swim']) {
      expect(find.byKey(ValueKey('hotbar-mode-$m')), findsOneWidget, reason: m);
    }
    expect(find.byKey(const ValueKey('hotbar-mode-climb')), findsNothing, reason: 'escalada é automática');
    expect(find.byKey(const ValueKey('cap-basic:fly')), findsNothing, reason: 'os modos ficam nos botões');
    // Sem movimento de voo, não sobe.
    await tester.tap(find.byKey(const ValueKey('hotbar-mode-fly')));
    await tester.pump();
    expect(characterMoveMode(c), isNull);
    await tester.tap(find.byKey(const ValueKey('cap-basic:stride')));
    await tester.pump();
    final walk = c.actionsUsed['moveLeft']!;
    expect(walk, greaterThan(0));
    expect(c.actionsUsed[movePoolKey('fly')], 6);
    expect(c.actionsUsed[movePoolKey('swim')], 4);
    // Sobe: 1 casa do voo.
    await tester.tap(find.byKey(const ValueKey('hotbar-mode-fly')));
    await tester.pump();
    expect(characterMoveMode(c), 'fly');
    expect(c.actionsUsed['moveLeft'], 5);
    // Do voo direto para nadar: não.
    await tester.tap(find.byKey(const ValueKey('hotbar-mode-swim')));
    await tester.pump();
    expect(characterMoveMode(c), 'fly');
    // Pousa: 1 casa do voo, volta ao que restava de andar.
    await tester.tap(find.byKey(const ValueKey('hotbar-mode-walk')));
    await tester.pump();
    expect(characterMoveMode(c), isNull);
    expect(c.actionsUsed[movePoolKey('fly')], 4);
    expect(c.actionsUsed['moveLeft'], walk);
    await tester.tap(find.byKey(const ValueKey('hotbar-mode-swim')));
    await tester.pump();
    expect(characterMoveMode(c), 'swim');
    expect(c.actionsUsed['moveLeft'], 4);
    expect(tester.takeException(), isNull);
  });

  Map<String, dynamic> weapon(String base) => {'id': Character.newId(), 'kind': 'weapon', 'baseId': base, 'name': base, 'qty': 1};

  test('munição por família: arco tira da reserva, pistola carrega, mágica troca o dano', () {
    final e = engine('pf2e');
    final c = e.createCharacter(name: 'Arq', classId: 'fighter');
    final bow = weapon('shortbow'), gun = weapon('flintlock_pistol');
    c.inventory.addAll([bow, gun]);
    // Sem munição da família: a arma fica vazia (não atira de graça).
    expect(e.ammoFamilyOf(bow), 'arrow');
    expect(e.ammoFamilyOf(gun), 'gunpowder');
    expect(e.readyShots(c, bow), 0);
    expect(e.ammoHud(c, bow)?.reserve, 0);
    expect(e.canReload(c, gun), isFalse);
    final sf = engine('sf2e');
    final laser = weapon('laser_pistol');
    final sc = sf.createCharacter(name: 'L', classId: 'soldier')..inventory.add(laser);
    expect(sf.readyShots(sc, laser), 0, reason: 'SF2e sem bateria: vazia');
    final arrows = {...buildAmmoItem('arrow'), 'id': Character.newId(), 'qty': 3};
    final rounds = {...buildAmmoItem('gunpowder'), 'id': Character.newId(), 'qty': 2};
    c.inventory.addAll([arrows, rounds]);
    expect(e.readyShots(c, bow), 3);
    e.spendShot(c, bow);
    expect(arrows['qty'], 2);
    // Pistola: vazia, recarrega 1 (capacidade 1) e gasta ao atirar.
    expect(e.readyShots(c, gun), 0);
    expect(e.canReload(c, gun), isTrue);
    expect(e.reloadWeapon(c, gun), 1);
    expect(rounds['qty'], 1);
    expect(e.readyShots(c, gun), 1);
    expect(e.canReload(c, gun), isFalse, reason: 'já carregada');
    e.spendShot(c, gun);
    expect(e.ammoHud(c, gun)?.loaded, 0);
    expect(e.ammoHud(c, gun)?.reserve, 1);
    // Mágica (consumível): precisa de uma arma da família equipada; troca o
    // dano, soma o extra e sai sozinha, sem mexer na munição carregada.
    final fire = {...buildAmmoItem('arrow', element: 'fire'), 'id': Character.newId(), 'qty': 1};
    c.inventory.add(fire);
    expect(e.magicShotWeapon(c, fire), isNull, reason: 'arco não equipado');
    c.equipped['mainHand'] = bow['id'] as String;
    expect(e.magicShotWeapon(c, fire), same(bow));
    expect(e.readyShots(c, bow), 2, reason: 'a mágica não conta como reserva');
    final atk = e.attack(c, e.withAmmoEffect(bow, fire));
    expect(atk.damageType, 'fire');
    expect(atk.damage, contains('1d6+1d6'));
    expect(atk.item['ammoFx'], 'fire');
    final used = e.spendMagicAmmo(c, fire);
    expect(used['ammoFx'], 'fire');
    expect(c.item(fire['id'] as String), isNull);
    expect(arrows['qty'], 2);
    // Regra da casa: comum não gasta.
    e.houseOf = () => const HouseRules({'infiniteAmmo': {'on': true}});
    expect(e.readyShots(c, bow), isNull);
    expect(e.ammoHud(c, bow), isNull);
    // Hotbar: a comum some de Itens; a mágica aparece como disparo.
    e.houseOf = () => HouseRules.none;
    final ice = {...buildAmmoItem('arrow', element: 'ice'), 'id': Character.newId(), 'qty': 2};
    c.inventory.add(ice);
    final caps = ActionManager(e).forCharacter(c, const HotbarContext(mode: TableMode.combat));
    expect(caps.any((x) => x.id == 'item:${arrows['id']}'), isFalse);
    expect(caps.firstWhere((x) => x.id == 'ammoShot:${ice['id']}').blocked, isFalse);
    // Arma que gera a própria munição: não gasta a comum, aceita mágica.
    e.houseOf = () => HouseRules.none;
    final self = weapon('shortbow')..['selfAmmo'] = true;
    c.inventory.add(self);
    expect(e.readyShots(c, self), isNull);
  });

  test('compêndio de itens: munição de uma arma só sai, famílias e elementais entram', () {
    for (final sys in ['pf2e', 'sf2e']) {
      final raw = jsonDecode(File('games/$sys/_items.json').readAsStringSync()) as Map<String, dynamic>;
      final items = [for (final i in raw['items'] as List) Map<String, dynamic>.from(i as Map)];
      final cats = [for (final c in raw['categories'] as List) Map<String, dynamic>.from(c as Map)];
      adaptAmmoCatalog(sys, items, cats, pt: true);
      if (sys == 'pf2e') {
        expect(items.where((i) => '${i['id']}'.startsWith('rounds_')), isEmpty);
        expect(items.where((i) => i['id'] == 'arrows'), isEmpty);
      }
      final gen = items.where((i) => '${i['id']}'.startsWith('ammo_')).toList();
      expect(gen.length, sys == 'pf2e' ? 30 : 28, reason: sys);
      expect(cats.any((c) => c['id'] == 'Ammunition'), isTrue);
      final fire = gen.firstWhere((i) => i['id'] == 'ammo_arrow_fire');
      expect((fire['name'] as Map)['tr'], 'Flecha de Fogo');
      expect(fire['rarity'], 'uncommon');
      expect(fire['magical'], isTrue);
      expect(fire['icon'], contains('aljava-magica'));
      expect(items.where((i) => i['tipo'] == 'ammo').every((i) => i['category'] == 'Ammunition'), isTrue);
    }
    expect(buildAmmoItem('magnetic', element: 'electric')['name'], {'pt': 'Prego Elétrico', 'en': 'Shock Nail'});
  });

  test('gelo vira terreno difícil por 2 turnos; ícones de mochila e anotação', () {
    final m = TableMap(id: 'm', name: 'M');
    expect(m.difficultFor(2, 2, 1), isFalse);
    m.addFx('ice', [m.key(2, 2)], rounds: 2);
    expect(m.difficultFor(2, 2, 1), isTrue);
    final back = TableMap.fromJson(m.toJson());
    expect(back.iceCells, isNotEmpty);
    m.tickFx();
    expect(m.difficultFor(2, 2, 1), isTrue);
    m.tickFx();
    expect(m.difficultFor(2, 2, 1), isFalse);
    expect(defaultItemIconPath({'name': 'Backpack', 'kind': 'gear'}), endsWith('mochila-comum.png'));
    expect(defaultItemIconPath({'name': 'Bag of Holding (Type I)', 'kind': 'gear'}), endsWith('mochila-magica.png'));
    expect(defaultItemIconPath({'compendiumId': 'adventurers_pack', 'name': 'x'}), endsWith('mochila-de-aventureiro.png'));
    expect(defaultItemIconPath({'kind': 'reading', 'name': 'Carta'}), annotationIcons.first);
    expect(defaultItemIconPath({'ammoFamily': 'gunpowder', 'name': 'x'}), endsWith('municao-cinetica-de-polvora.png'));
    for (final a in annotationIcons) {
      expect(File(a).existsSync(), isTrue, reason: a);
    }
  });

  testWidgets('hotbar: arma vazia recarrega no clique e o contador mostra carregado/máximo e reserva', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = engine('pf2e');
    final Character c = e.createCharacter(name: 'Pist', classId: 'fighter');
    final gun = weapon('flintlock_pistol');
    final rounds = {...buildAmmoItem('gunpowder'), 'id': Character.newId(), 'qty': 5};
    c.inventory.addAll([gun, rounds]);
    e.equip(c, 'mainHand', gun['id'] as String);
    final floats = <String>[];
    tester.view.physicalSize = const Size(1800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: StatefulBuilder(
              builder: (context, set) => GameHotbar(
                  engine: e,
                  character: c,
                  mode: TableMode.combat,
                  onChanged: () => set(() {}),
                  onLog: (_) {},
                  onEndTurn: () {},
                  onAttack: (atk, label, refund, [then]) {},
                  onFloat: floats.add),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byType(AmmoCounter), findsOneWidget);
    expect(find.byKey(ValueKey('cap-reload:${gun['id']}')), findsOneWidget);
    expect(find.byKey(ValueKey('cap-ammoCheck:${gun['id']}')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cap-attack:main')));
    await tester.pumpAndSettle();
    expect(gun['loaded'], 1, reason: 'vazia: o clique recarrega');
    expect(rounds['qty'], 4);
    expect(floats, ['Recarregando']);
    expect(c.actionsUsed['action'], 1);
    // Verificar munição abre o estado da arma.
    await tester.tap(find.byKey(ValueKey('cap-ammoCheck:${gun['id']}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ammo-check')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('escalada automática: só quem tem deslocamento de escalada; salto conta no token', () {
    final e = engine('pf2e');
    final a = e.createCharacter(name: 'A', classId: 'fighter');
    final b = e.createCharacter(name: 'B', classId: 'fighter');
    b.activeEffects.add({'name': 'Garras', 'effects': {'speeds': {'climb': 20}}});
    final tok = MapToken(id: 't', name: 'T', x: 0, y: 0);
    expect(climbsNaturally(e, tok, a), isFalse);
    expect(climbsNaturally(e, tok, b), isTrue);
    final cr = MapToken(id: 'c', name: 'C', x: 0, y: 0)..creature = {'speed': '25 feet, climb 20 feet'};
    expect(climbsNaturally(e, cr, null), isTrue);
    setCharacterMoveMode(a, 'climb');
    expect(crossesRelief(tok, a), isFalse, reason: 'modo antigo de escalada não vale mais');
    tok.jumps = 2;
    expect(MapToken.fromJson(tok.toJson()).jumps, 2);
  });

  testWidgets('ficha: clicar no deslocamento mostra todos os modos', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = engine('pf2e');
    final c = e.createCharacter(name: 'Asa', classId: 'fighter');
    c.activeEffects.add({'name': 'Asas', 'effects': {'speeds': {'fly': 30, 'swim': 20}}});
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: Scaffold(body: CharacterSheet(engine: e, character: c, mode: TableMode.exploration, onChanged: () {}, onRoll: (_, _) {}, onLevelUp: () {}, onDelete: () {}, isDm: true))),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('sheet-derived-speed')));
    await tester.tap(find.byKey(const ValueKey('sheet-derived-speed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sheet-speeds')), findsOneWidget);
    for (final m in ['walk', 'fly', 'swim']) {
      expect(find.byKey(ValueKey('sheet-speed-$m')), findsOneWidget, reason: m);
    }
    expect(find.text('9 m'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('anotação da biblioteca chega na mochila com as páginas', () {
    final e = engine('pf2e');
    final note = {'id': 'n1', 'kind': 'reading', 'name': 'Carta', 'pages': ['Olá', 'Fim'], 'icon': 'assets/icons/items/general/x.png'};
    final inv = compendiumToInventory(e, AppStrings(AppLanguage.pt), note);
    expect(inv['kind'], 'reading');
    expect(inv['pages'], ['Olá', 'Fim']);
  });

  testWidgets('hotbar: munição especial ataca e só some ao confirmar', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = engine('pf2e');
    final Character c = e.createCharacter(name: 'Arq', classId: 'fighter');
    final bow = weapon('shortbow');
    final fire = {...buildAmmoItem('arrow', element: 'fire'), 'id': Character.newId(), 'qty': 2};
    c.inventory.addAll([bow, fire]);
    e.equip(c, 'mainHand', bow['id'] as String);
    Attack? got;
    VoidCallback? confirm;
    tester.view.physicalSize = const Size(1800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: GameHotbar(engine: e, character: c, mode: TableMode.combat, onChanged: () {}, onLog: (_) {}, onEndTurn: () {},
                onAttack: (atk, label, refund, [then]) {
                  got = atk;
                  confirm = then;
                }),
          ),
        ),
      ),
    ));
    await tester.pump();
    final key = find.byKey(ValueKey('cap-ammoShot:${fire['id']}'));
    expect(key, findsOneWidget);
    await tester.tap(key);
    await tester.pump();
    expect(got?.damageType, 'fire', reason: 'abre o ataque com o efeito');
    expect(fire['qty'], 2, reason: 'não some no clique');
    confirm!();
    expect(fire['qty'], 1, reason: 'some ao confirmar');
  });

  test('carregar arrastando: pistola tira da pilha; SF2e instala o carregador e descarta o vazio', () {
    final e = engine('pf2e');
    final c = e.createCharacter(name: 'P', classId: 'fighter');
    final gun = weapon('flintlock_pistol');
    final rounds = {...buildAmmoItem('gunpowder'), 'id': Character.newId(), 'qty': 3};
    final fire = {...buildAmmoItem('gunpowder', element: 'fire'), 'id': Character.newId(), 'qty': 1};
    c.inventory.addAll([gun, rounds, fire]);
    expect(e.canLoadWith(c, gun, fire), isFalse, reason: 'especial não carrega');
    expect(e.loadWith(c, gun, rounds), 1);
    expect(rounds['qty'], 2);
    expect(e.canLoadWith(c, gun, rounds), isFalse, reason: 'cheia');
    final sf = engine('sf2e');
    final sc = sf.createCharacter(name: 'S', classId: 'soldier');
    final rifle = {'id': 'r1', 'name': 'Rifle', 'kind': 'weapon', 'baseId': 'laser_pistol'};
    final b1 = {'id': 'b1', 'name': 'Battery', 'kind': 'consumable', 'baseId': 'battery', 'charges': 10, 'max': 10, 'qty': 2};
    sc.inventory.addAll([rifle, b1]);
    expect(sf.canLoadWith(sc, rifle, b1), isTrue);
    sf.loadWith(sc, rifle, b1);
    expect(sc.inventory.where((i) => i['installedIn'] == 'r1'), hasLength(1));
    expect(b1['qty'], 1);
  });

  test('munições do livro: família, efeito no ataque e asset coerente', () {
    final raw = jsonDecode(File('games/_shared/ammo_effects.json').readAsStringSync()) as Map;
    AmmoBook.use(raw);
    expect(raw.values.where((v) => (v as Map)['auto'] == true).length, greaterThan(60));
    for (final v in raw.values) {
      expect(['arrow', 'primitive', 'gunpowder', 'any'], contains((v as Map)['family']));
    }
    final e = engine('pf2e');
    final c = e.createCharacter(name: 'A', classId: 'fighter');
    final bow = weapon('shortbow');
    c.inventory.add(bow);
    c.equipped['mainHand'] = bow['id'] as String;
    final storm = {'id': Character.newId(), 'compendiumId': 'storm_arrow', 'name': 'Storm Arrow', 'kind': 'consumable', 'qty': 1};
    final elem = {'id': Character.newId(), 'compendiumId': 'elemental_ammunition_lesser_fire', 'name': 'Elemental', 'kind': 'consumable', 'qty': 1};
    final rock = {'id': Character.newId(), 'compendiumId': 'big_rock_bullet', 'name': 'Big Rock', 'kind': 'consumable', 'qty': 1};
    c.inventory.addAll([storm, elem, rock]);
    expect(isMagicAmmo(storm), isTrue);
    expect(ammoFamilyOfItem(elem), 'any');
    expect(e.magicShotWeapon(c, storm), bow, reason: 'flecha no arco');
    expect(e.magicShotWeapon(c, elem), bow, reason: 'qualquer munição serve no arco');
    expect(e.magicShotWeapon(c, rock), isNull, reason: 'bala de funda não vai no arco');
    // Salvaguarda básica: os 3d12 não entram no ataque (a mesa rola à parte).
    final w = e.withAmmoEffect(bow, storm);
    expect(w['ammoBook'], 'storm_arrow');
    expect(e.attack(c, w).damage.contains('3d12'), isFalse);
    expect(ammoFamilyFits('energy', 'any'), isFalse);
    final t = MapToken(id: 't', name: 'T', x: 0, y: 0, lingering: [{'kind': 'persistent', 'dice': '1d4', 'type': 'fire', 'source': 'x'}]);
    expect(MapToken.fromJson(jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>).lingering.single['dice'], '1d4');
    expect(t.copyAt(1, 1, 'u').lingering, isEmpty);
  });

  test('manifesto dos sistemas está em dia (rode dart run tool/make_games_manifest.dart)', () {
    final saved = (jsonDecode(File(gm.manifestPath).readAsStringSync()) as Map)['files'] as Map;
    expect(jsonEncode(saved), jsonEncode(gm.buildManifestFiles('.')));
  });

  testWidgets('abertura: aviso passa com clique e mostra o menu depois da carga', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    await tester.pumpWidget(AppSettingsScope(settings: settings, child: MaterialApp(home: StartupGate(warningTime: const Duration(seconds: 30), child: const Text('MENU')))));
    expect(find.text('WARNING'), findsOneWidget);
    expect(find.textContaining('you have been scammed'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('startup-warning')));
    await tester.pump();
    expect(find.text('WARNING'), findsNothing);
    for (var i = 0; i < 40 && find.text('MENU').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }
    expect(find.text('MENU'), findsOneWidget);
  });

  testWidgets('abertura: aviso passa sozinho', (tester) async {
    var done = false;
    await tester.pumpWidget(MaterialApp(home: WarningScreen(duration: const Duration(seconds: 2), onDone: () => done = true)));
    await tester.pump(const Duration(seconds: 3));
    expect(done, isTrue);
  });

  testWidgets('seletor de cor: paleta ampliada e roda RGB', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    int? picked = 0xFF2B5C8A;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => ColorSwatchPicker(colors: const [0xFF2B5C8A], value: picked, onChanged: (c) => set(() => picked = c)),
          ),
        ),
      ),
    ));
    expect(find.byKey(ValueKey('color-${0xFF5E35B1.toRadixString(16)}')), findsOneWidget, reason: 'paleta ampliada');
    await tester.tap(find.byKey(const ValueKey('color-wheel')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('color-wheel-hex')), '12AB34');
    await tester.tap(find.byKey(const ValueKey('color-wheel-apply')));
    await tester.pumpAndSettle();
    expect(picked, 0xFF12AB34);
    // Cor fora da paleta aparece como bolinha própria.
    expect(find.byKey(ValueKey('color-${0xFF12AB34.toRadixString(16)}')), findsOneWidget);
  });
}
