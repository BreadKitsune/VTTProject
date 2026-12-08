import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/campaign_screen.dart';
import 'package:hub_augusto_vtt/ui/sheet/class_tab.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

/// d20 sempre 10 e d6 sempre 4 (7d6 = 28).
class _FixedRandom implements Random {
  @override
  int nextInt(int max) => max == 20 ? 9 : (max == 6 ? 3 : 0);
  @override
  double nextDouble() => 0.5;
  @override
  bool nextBool() => false;
}

/// Sopro de dragão pela interface: o mestre seleciona o dragão, clica no
/// sopro na hotbar, aponta o cone e confirma. Dois alvos com resultados
/// diferentes na resistência; cancelar a mira devolve a ação.
void main() {
  testWidgets('sopro de dragão: mira em cone, dois alvos, cancelar devolve a ação', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    // Sem áudio no teste: a música de combate fala com canais que respondem vazio.
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers']) {
      messenger.setMockMethodCallHandler(MethodChannel(ch), (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(MethodChannel(ch), null));
    }
    for (final ch in ['xyz.luan/audioplayers.global/events', 'xyz.luan/audioplayers/events/table_a', 'xyz.luan/audioplayers/events/table_b']) {
      messenger.setMockStreamHandler(EventChannel(ch), MockStreamHandler.inline(onListen: (_, _) {}));
      addTearDown(() => messenger.setMockStreamHandler(EventChannel(ch), null));
    }
    CampaignScreen.debugRandom = _FixedRandom();
    addTearDown(() => CampaignScreen.debugRandom = null);
    final settings = await AppSettings.load();
    final system = GameSystem.fromJson(gameJson('dnd5e', 'system.json'), source: GameSource.bundled, origin: 'dnd5e');
    final dragon = Map<String, dynamic>.from(((gameJson('dnd5e', '_bestiary.json')['creatures'] as List)
        .firstWhere((x) => (x as Map)['id'] == 'red_dragon_wyrmling')) as Map);
    Map<String, dynamic> foe(String name, int dex) =>
        {'name': name, 'hp': 60, 'maxHp': 60, 'ac': 12, 'saves': {'dex': dex}, 'attrs': {'dex': dex}};
    final dir = Directory.systemTemp.createTempSync('breath_test');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final save = SaveGame.create(system, 'Mesa');
    final map = TableMap(id: 'm1', name: 'Mapa', width: 10, height: 6)
      ..tokens.addAll([
        MapToken(id: 'dr', name: 'Dragão', x: 1, y: 2, creature: dragon),
        MapToken(id: 'a', name: 'Ágil', x: 2, y: 2, creature: foe('Ágil', 5)),
        MapToken(id: 'b', name: 'Lento', x: 3, y: 2, creature: foe('Lento', -2)),
        MapToken(id: 'c', name: 'Longe', x: 1, y: 5, creature: foe('Longe', 0)),
      ]);
    save.campaign['maps'] = [map.toJson()];
    save.campaign['activeMap'] = 'm1';
    // Combate em andamento, vez do dragão (as ações contam por turno).
    save.campaign['tableMode'] = 'combat';
    save.campaign['combat'] = {
      'order': [
        {'tokenId': 'dr', 'name': 'Dragão', 'init': 20, 'side': 'enemy'},
      ],
      'current': 0,
      'round': 1,
    };

    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: CampaignScreen(save: save, system: system, saves: SaveRepository(folder: dir)),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);

    // Casa do mapa → ponto na tela (o mapa fica dentro de um zoom/pan).
    final board = find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == map.pixelSize.width && w.height == map.pixelSize.height);
    expect(board, findsOneWidget);
    Offset at(int x, int y) {
      final r = tester.getRect(board);
      final c = map.center(x, y);
      return r.topLeft + Offset(c.dx * r.width / map.pixelSize.width, c.dy * r.height / map.pixelSize.height);
    }

    Map<String, dynamic> live(String id) => Map<String, dynamic>.from(
        (((save.campaign['maps'] as List).first as Map)['tokens'] as List).cast<Map>().firstWhere((t) => t['id'] == id));

    // Seleciona o dragão: a hotbar dele mostra o sopro.
    await tester.tapAt(at(1, 2));
    await tester.pump(const Duration(milliseconds: 400)); // espera o toque duplo expirar
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final breath = find.byTooltip(RegExp(r'Sopro|Fire Breath'));
    expect(breath, findsWidgets);

    // 1) Cancelar a mira devolve a ação.
    await tester.tap(breath.first);
    await tester.pump(const Duration(milliseconds: 200));
    final used = ((live('dr')['creature'] as Map)['actionsUsed'] as Map?) ?? const {};
    expect(used['action'], 1, reason: 'a ação é gasta ao abrir a mira');
    await tester.tap(find.text('Cancelar').last);
    await tester.pump(const Duration(milliseconds: 200));
    final back = ((live('dr')['creature'] as Map)['actionsUsed'] as Map?) ?? const {};
    expect(back['action'] ?? 0, 0, reason: 'cancelar devolve a ação');

    // 2) Sopro de verdade: aponta para a direita (prévia), confirma no mesmo ponto.
    await tester.tap(breath.first);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(at(4, 2));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(at(4, 2));
    await tester.pump(const Duration(milliseconds: 300));

    final cr = live('dr')['creature'] as Map;
    expect((cr['actionsUsed'] as Map)['action'], 1, reason: 'custo gasto uma vez para os dois alvos');
    expect((cr['spent'] as Map).keys.single, contains('fire_breath'), reason: 'espera a recarga');
    // Ágil: 10+5 = 15 ≥ 13, passa: metade de 28. Lento: 10-2 = 8, falha: 28.
    expect((live('a')['creature'] as Map)['hpNow'], 60 - 14);
    expect((live('b')['creature'] as Map)['hpNow'], 60 - 28);
    expect((live('c')['creature'] as Map)['hpNow'], isNull, reason: 'fora do cone');

    // Histórico: uma linha por alvo com o resultado e o dano.
    final log = (save.campaign['rollLog'] as List?)?.cast<Map>() ?? const <Map>[];
    final entry = log.firstWhere((e) => '${e['label']}'.contains('Dragão'), orElse: () => const {});
    final detail = '${entry['detail']}';
    expect(detail, contains('Ágil: 15'));
    expect(detail, contains('14'));
    expect(detail, contains('Lento: 8'));
    expect(detail, contains('28'));
    expect(detail, isNot(contains('Longe')));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('área posicionada (estilo bola de fogo): alcance, casas acesas e alvos', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers']) {
      messenger.setMockMethodCallHandler(MethodChannel(ch), (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(MethodChannel(ch), null));
    }
    for (final ch in ['xyz.luan/audioplayers.global/events', 'xyz.luan/audioplayers/events/table_a', 'xyz.luan/audioplayers/events/table_b']) {
      messenger.setMockStreamHandler(EventChannel(ch), MockStreamHandler.inline(onListen: (_, _) {}));
      addTearDown(() => messenger.setMockStreamHandler(EventChannel(ch), null));
    }
    CampaignScreen.debugRandom = _FixedRandom();
    addTearDown(() => CampaignScreen.debugRandom = null);
    final settings = await AppSettings.load();
    final system = GameSystem.fromJson(gameJson('dnd5e', 'system.json'), source: GameSource.bundled, origin: 'dnd5e');
    // Criatura de teste com uma explosão de raio 2 casas a até 6 casas.
    final mage = {
      'name': 'Mago',
      'hp': 30,
      'ac': 12,
      'abilities': [
        {
          'id': 'fire_burst',
          'name': 'Fire Burst',
          'text': 'A burst of flame.',
          'grantedActions': [
            {
              'id': 'fire_burst',
              'cost': 'action',
              'shape': 'sphere',
              'size': 2,
              'range': 6,
              'check': 'save',
              'saveAttribute': 'dex',
              'dc': 15,
              'damage': [
                {'dice': '8d6', 'type': 'fire'},
              ],
            },
          ],
        },
      ],
    };
    Map<String, dynamic> foe(String name, int dex) =>
        {'name': name, 'hp': 60, 'ac': 12, 'saves': {'dex': dex}, 'attrs': {'dex': dex}};
    final dir = Directory.systemTemp.createTempSync('burst_test');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final save = SaveGame.create(system, 'Mesa');
    final map = TableMap(id: 'm1', name: 'Mapa', width: 10, height: 6)
      ..tokens.addAll([
        MapToken(id: 'mg', name: 'Mago', x: 0, y: 0, creature: mage),
        MapToken(id: 'a', name: 'Ágil', x: 5, y: 2, creature: foe('Ágil', 5)),
        MapToken(id: 'b', name: 'Lento', x: 5, y: 4, creature: foe('Lento', -2)),
        MapToken(id: 'c', name: 'Longe', x: 8, y: 5, creature: foe('Longe', 0)),
      ]);
    save.campaign['maps'] = [map.toJson()];
    save.campaign['activeMap'] = 'm1';
    save.campaign['tableMode'] = 'combat';
    save.campaign['combat'] = {
      'order': [
        {'tokenId': 'mg', 'name': 'Mago', 'init': 20, 'side': 'enemy'},
      ],
      'current': 0,
      'round': 1,
    };
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: CampaignScreen(save: save, system: system, saves: SaveRepository(folder: dir)),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    final board = find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == map.pixelSize.width && w.height == map.pixelSize.height);
    Offset at(int x, int y) {
      final r = tester.getRect(board);
      final c = map.center(x, y);
      return r.topLeft + Offset(c.dx * r.width / map.pixelSize.width, c.dy * r.height / map.pixelSize.height);
    }

    Map<String, dynamic> live(String id) => Map<String, dynamic>.from(
        (((save.campaign['maps'] as List).first as Map)['tokens'] as List).cast<Map>().firstWhere((t) => t['id'] == id));

    await tester.tapAt(at(0, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(RegExp(r'^Fire Burst')).first);
    await tester.pump(const Duration(milliseconds: 200));

    // Fora do alcance (8 casas): avisa e não marca a área.
    await tester.tapAt(at(8, 4));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Fora do alcance.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));

    // Prévia: o 1º toque acende as casas e mostra a chance em cada alvo.
    await tester.tapAt(at(5, 3));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining(RegExp(r'^[0-9]+%$')), findsNWidgets(2));
    // 2º toque no mesmo ponto confirma.
    await tester.tapAt(at(5, 3));
    await tester.pump(const Duration(milliseconds: 300));
    expect((live('a')['creature'] as Map)['hpNow'], 60 - 16); // 15 ≥ 15: metade de 32
    expect((live('b')['creature'] as Map)['hpNow'], 60 - 32); // 8: falhou
    expect((live('c')['creature'] as Map)['hpNow'], isNull);
    expect(((live('mg')['creature'] as Map)['actionsUsed'] as Map)['action'], 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('ficha: Fúria ativável na hotbar e Resiliência Anã perguntada na salvaguarda', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    CampaignScreen.debugRandom = _FixedRandom();
    addTearDown(() => CampaignScreen.debugRandom = null);
    final settings = await AppSettings.load();
    final system = GameSystem.fromJson(gameJson('dnd5e', 'system.json'), source: GameSource.bundled, origin: 'dnd5e');
    final dir = Directory.systemTemp.createTempSync('feat_test');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final save = SaveGame.create(system, 'Mesa');
    final hero = RulesEngine(system).createCharacter(name: 'Thorin', classId: 'barbarian', ancestryId: 'dwarf');
    save.campaign['characters'] = [hero.toJson()];
    final map = TableMap(id: 'm1', name: 'Mapa', width: 8, height: 6)
      ..tokens.add(MapToken(id: 'tk', name: 'Thorin', x: 2, y: 2, characterId: hero.id));
    save.campaign['maps'] = [map.toJson()];
    save.campaign['activeMap'] = 'm1';
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: CampaignScreen(save: save, system: system, saves: SaveRepository(folder: dir)),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    final board = find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == map.pixelSize.width && w.height == map.pixelSize.height);
    final r = tester.getRect(board);
    final c = map.center(2, 2);
    await tester.tapAt(r.topLeft + Offset(c.dx * r.width / map.pixelSize.width, c.dy * r.height / map.pixelSize.height));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    Map<String, dynamic> me() =>
        Map<String, dynamic>.from((save.campaign['characters'] as List).cast<Map>().firstWhere((x) => x['id'] == hero.id));

    // Passiva situacional não vira botão; a Fúria (ação concedida) sim.
    expect(find.byTooltip(RegExp(r'^(Resiliência|Dwarven Resilience)')), findsNothing);
    await tester.tap(find.text('Classe'));
    await tester.pump(const Duration(milliseconds: 200));
    final rage = find.byTooltip(RegExp(r'^(Fúria|Rage)'));
    expect(rage, findsWidgets);
    await tester.tap(rage.first);
    await tester.pump(const Duration(milliseconds: 200));
    final fx = (me()['activeEffects'] as List).cast<Map>();
    expect(fx.map((x) => x['abilityId']), contains('act:rage/rage'));

    // Salvaguarda de Constituição: a ficha pergunta se a condição vale.
    await tester.tap(find.text('Padrão'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byTooltip(RegExp(r'^(Testes|Checks)')).first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Constituição').first);
    await tester.pump(const Duration(milliseconds: 300));
    final rolls = find.byTooltip('Rolar');
    expect(rolls, findsWidgets);
    await tester.tap(rolls.at(1)); // linha da salvaguarda (a 1ª é o teste do atributo)
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Benefícios situacionais'), findsOneWidget);
    expect(find.textContaining('Contra veneno'), findsOneWidget);
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Rolar').last);
    await tester.pump(const Duration(milliseconds: 300));
    final log = (save.campaign['rollLog'] as List).cast<Map>();
    expect('${log.first['label']}', contains('Thorin'));
    expect('${log.first['expr']}', contains('vantagem'));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('ficha antiga: atalho por nome migra, habilidades seguem na ficha, peso antigo convertido', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final system = GameSystem.fromJson(gameJson('dnd5e', 'system.json'), source: GameSource.bundled, origin: 'dnd5e');
    final dir = Directory.systemTemp.createTempSync('old_sheet_test');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final save = SaveGame.create(system, 'Mesa');
    // Como uma ficha da versão anterior gravava: atalho pelo nome traduzido e
    // item do compêndio com o peso em libras, sem unidade.
    final old = RulesEngine(system).createCharacter(name: 'Velho', classId: 'barbarian', ancestryId: 'dwarf').toJson()
      ..['hotbar'] = ['feat:Fúria']
      ..['inventory'] = [
        {'id': 'i1', 'name': 'Chain Mail', 'compendiumId': 'chain_mail', 'weight': 55, 'qty': 1},
      ];
    save.campaign['characters'] = [old];
    final map = TableMap(id: 'm1', name: 'Mapa', width: 8, height: 6)
      ..tokens.add(MapToken(id: 'tk', name: 'Velho', x: 2, y: 2, characterId: old['id'] as String));
    save.campaign['maps'] = [map.toJson()];
    save.campaign['activeMap'] = 'm1';
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: CampaignScreen(save: save, system: system, saves: SaveRepository(folder: dir)),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    final board = find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == map.pixelSize.width && w.height == map.pixelSize.height);
    final r = tester.getRect(board);
    final c = map.center(2, 2);
    await tester.tapAt(r.topLeft + Offset(c.dx * r.width / map.pixelSize.width, c.dy * r.height / map.pixelSize.height));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Aba Custom: o atalho antigo ("feat:Fúria") continua lá, agora pelo ID.
    await tester.tap(find.text('Custom'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byTooltip(RegExp(r'^(Fúria|Rage)')), findsWidgets);

    // Abre a ficha: todas as habilidades na aba Classe (inclusive passivas).
    await tester.tap(find.byKey(const ValueKey('side-sheets')));
    await tester.pump(const Duration(milliseconds: 300));
    // Duplo clique na ficha da barra lateral abre a ficha.
    await tester.tap(find.text('Velho').last);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Velho').last);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Classe')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Fúria'), findsWidgets); // habilidade de classe
    final classList = find.descendant(of: find.byType(ClassFeaturesTab), matching: find.byType(Scrollable)).first;
    for (var i = 0; i < 40 && find.text('TRAÇOS DE ANCESTRALIDADE').evaluate().isEmpty; i++) {
      await tester.drag(classList, const Offset(0, -250));
      await tester.pump();
    }
    expect(find.text('TRAÇOS DE ANCESTRALIDADE'), findsOneWidget);
    expect(find.textContaining(RegExp(r'Resiliência|Resilience')), findsWidgets);
    // Inventário: o peso antigo (libras) vira kg uma vez.
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Inventário')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final chars = (save.campaign['characters'] as List).cast<Map>();
    final inv = ((chars.first['inventory'] as List).cast<Map>()).firstWhere((x) => x['id'] == 'i1');
    expect(inv['weight'], closeTo(24.95, 0.01));
    expect(chars.first['hotbar'], contains('act:rage/rage'));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });
}
