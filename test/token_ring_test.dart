import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/bestiary.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/campaign_screen.dart';
import 'package:hub_augusto_vtt/ui/table/token_ring.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

void main() {
  final conditions = [
    for (final id in ['blinded', 'clumsy', 'concealed', 'confused', 'dazzled', 'doomed', 'drained', 'dying', 'enfeebled', 'frightened', 'grabbed', 'prone'])
      {'id': id, 'name': id.toUpperCase(), 'description': 'desc $id'},
  ];

  Future<Map<String, int>> pumpWheel(WidgetTester tester, Map<String, int> active) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Stack(children: [
              ConditionWheel(
                center: const Offset(400, 400),
                tokenRadius: 24,
                scale: 1,
                conditions: conditions,
                active: active,
                onSet: (id, v) => setState(() => v <= 0 ? active.remove(id) : active[id] = v),
                onClose: () {},
              ),
            ]),
          ),
        ),
      ),
    ));
    await tester.pump();
    return active;
  }

  testWidgets('roda de condições: a busca filtra pelo nome', (tester) async {
    await pumpWheel(tester, {});
    await tester.enterText(find.byKey(const ValueKey('cond-search')), 'gra');
    await tester.pump();
    // Filtrada, Agarrado (2ª página antes) aparece e as outras somem.
    expect(find.byKey(const ValueKey('cond-grabbed')), findsOneWidget);
    expect(find.byKey(const ValueKey('cond-blinded')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('cond-search')), 'zzz');
    await tester.pump();
    expect(find.text('Nenhuma condição com esse nome.'), findsOneWidget);
  });

  testWidgets('roda de condições: 10 por página, toque duplo no celular, valor nunca negativo', (tester) async {
    final active = await pumpWheel(tester, {});
    expect(find.byKey(const ValueKey('cond-blinded')), findsOneWidget);
    expect(find.byKey(const ValueKey('cond-grabbed')), findsNothing, reason: 'só 10 na primeira página');
    // Celular (padrão dos testes): o 1º toque mostra, o 2º aplica.
    await tester.tap(find.byKey(const ValueKey('cond-frightened')));
    await tester.pump();
    expect(find.text('desc frightened'), findsOneWidget);
    expect(active, isEmpty);
    await tester.tap(find.byKey(const ValueKey('cond-frightened')));
    await tester.pump();
    expect(active, {'frightened': 1});
    // Aumenta e diminui: em 0 a condição sai.
    await tester.tap(find.byKey(const ValueKey('cond-plus')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cond-plus')));
    await tester.pump();
    expect(active['frightened'], 3);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('cond-minus')));
      await tester.pump();
    }
    expect(active, isEmpty);
    // Próxima página: as setas ficam embaixo.
    await tester.tap(find.byKey(const ValueKey('cond-next')));
    await tester.pump();
    expect(find.byKey(const ValueKey('cond-grabbed')), findsOneWidget);
    final next = tester.getCenter(find.byKey(const ValueKey('cond-next')));
    expect(next.dy, greaterThan(400), reason: 'setas abaixo do token');
    expect(tester.takeException(), isNull);
  });

  testWidgets('roda de condições: no computador um clique aplica', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final active = await pumpWheel(tester, {'prone': 1});
    // Ativas primeiro.
    expect(find.byKey(const ValueKey('cond-prone')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cond-clumsy')));
    await tester.pump();
    expect(active, {'prone': 1, 'clumsy': 1});
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('anel do token: condições, esconder e bônus do mestre na criatura', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final system = GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e');
    final dir = Directory.systemTemp.createTempSync('ring_test');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final save = SaveGame.create(system, 'Mesa');
    final hero = RulesEngine(system).createCharacter(name: 'Tora', classId: 'fighter', owner: 'Ana');
    save.campaign['characters'] = [hero.toJson()];
    save.campaign['maps'] = [
      (TableMap(id: 'm1', name: 'Mapa', width: 10, height: 10)
            ..tokens.add(MapToken(id: 'gob', name: 'Goblin', x: 5, y: 5, creature: {'name': 'Goblin', 'hp': 6, 'ac': 16, 'perception': 2, 'saves': {'fortitude': 4, 'reflex': 7, 'will': 3}})))
          .toJson(),
    ];
    save.campaign['activeMap'] = 'm1';
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: CampaignScreen(save: save, system: system, saves: SaveRepository(folder: dir))),
    ));
    await tester.pump(const Duration(milliseconds: 200));

    Map creature() => (((save.campaign['maps'] as List).single as Map)['tokens'] as List).single['creature'] as Map;
    Map token() => (((save.campaign['maps'] as List).single as Map)['tokens'] as List).single as Map;

    await tester.tap(find.byTooltip('Goblin'));
    // O mestre tem toque duplo no token: o toque simples espera o tempo dele.
    await tester.pump(const Duration(milliseconds: 400));
    // Fechado: só o "+"; abre o círculo inteiro.
    expect(find.byKey(const ValueKey('ring-hide')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('ring-expand')));
    await tester.pump();
    expect(find.byKey(const ValueKey('ring-collapse')), findsOneWidget);
    for (final id in ['hp', 'sheet', 'attitude', 'roll', 'bonus', 'conditions', 'hide', 'settings']) {
      expect(find.byKey(ValueKey('ring-$id')), findsOneWidget, reason: id);
    }
    expect(find.byKey(const ValueKey('ring-move')), findsNothing, reason: 'movimento só em turnos/combate');

    // Esconder dos jogadores.
    await tester.tap(find.byKey(const ValueKey('ring-hide')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(token()['hidden'], isTrue);

    // Bônus de +2 na CA.
    await tester.tap(find.byKey(const ValueKey('ring-bonus')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('CA atual'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ring-bonus-apply')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(creatureGmBonus(creature(), 'ac'), 2);

    // Condições: a roda troca o anel; aplica Amedrontado (toque duplo no celular).
    await tester.tap(find.byKey(const ValueKey('ring-conditions')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('ring-hide')), findsNothing);
    final fright = find.byKey(const ValueKey('cond-frightened'));
    while (fright.evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('cond-next')));
      await tester.pump();
    }
    await tester.tap(fright);
    await tester.pump();
    await tester.tap(fright);
    await tester.pump(const Duration(milliseconds: 100));
    expect((creature()['conditions'] as Map)['frightened'], 1);
    await tester.tap(find.byKey(const ValueKey('cond-close')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('ring-conditions')), findsOneWidget);

    // Configurações: o painel antigo do canto saiu; os ajustes estão no diálogo.
    await tester.tap(find.byKey(const ValueKey('ring-settings')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('tok-gob')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });
}
