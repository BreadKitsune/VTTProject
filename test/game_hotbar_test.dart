import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/hotbar/game_hotbar.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

void main() {
  testWidgets('hotbar nova: Caminhar, filtro de recurso, sub-aba do consumível e alternável', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final Character c = e.createCharacter(name: 'Valeros', classId: 'fighter');
    c.inventory.add({'id': 'p1', 'kind': 'consumable', 'name': 'Poção', 'qty': 2, 'use': {'heal': '1d8'}});
    final logs = <Map<String, dynamic>>[];
    var changes = 0;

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
            child: GameHotbar(
              engine: e,
              character: c,
              mode: TableMode.combat,
              onChanged: () => changes++,
              onLog: logs.add,
              onEndTurn: () {},
              // Cancelar a mira devolve o gasto (o erro do teste do José, 20/12).
              onAttack: (atk, label, refund, [then]) => refund(),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();

    // Caminhar gasta 1 ação e dá o deslocamento.
    await tester.tap(find.byKey(const ValueKey('cap-basic:stride')));
    await tester.pump();
    expect(c.actionsUsed['action'], 1);
    expect(c.actionsUsed['moveLeft'], greaterThan(0));

    // Ataque com a mira cancelada: a ação volta, sem erro de tipo.
    await tester.tap(find.byKey(const ValueKey('cap-attack:main')));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(c.actionsUsed['action'], 1);

    // Filtro pela reação: só o que usa reação fica (Golpe Reativo), sem Caminhar.
    await tester.tap(find.byKey(const ValueKey('res-reaction')));
    await tester.pump();
    expect(find.byKey(const ValueKey('cap-basic:stride')), findsNothing);
    expect(find.byKey(const ValueKey('cap-react:opportunity')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('res-reaction')));
    await tester.pump();

    // Botão direito com a sub-aba aberta desseleciona (sem abrir o menu).
    await tester.tap(find.byKey(const ValueKey('cap-item:p1')));
    await tester.pump();
    expect(find.byKey(const ValueKey('opt-consume')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('opt-throw')), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('opt-consume')), findsNothing);
    expect(find.byType(PopupMenuItem<String>), findsNothing);

    // Consumível: a sub-aba pergunta como usar; beber gasta 1 ação e 1 unidade.
    await tester.tap(find.byKey(const ValueKey('cap-item:p1')));
    await tester.pump();
    expect(find.byKey(const ValueKey('opt-consume')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('opt-consume')));
    await tester.pump();
    expect(c.inventory.firstWhere((i) => i['id'] == 'p1')['qty'], 1);
    expect(c.actionsUsed['action'], 2);

    // Alternável: ataques não letais liga e desliga.
    await tester.tap(find.byKey(const ValueKey('cap-toggle:nonlethal')));
    await tester.pump();
    expect(c.hotbarState['toggles'], contains('toggle:nonlethal'));

    // Navegação: só a região dos itens.
    await tester.tap(find.byKey(const ValueKey('nav-items')));
    await tester.pump();
    expect(find.byKey(const ValueKey('cap-basic:stride')), findsNothing);
    expect(find.byKey(const ValueKey('cap-item:p1')), findsOneWidget);
    expect(changes, greaterThan(0));
    expect(logs, isNotEmpty);
  });
  testWidgets("hotbar nova: Saltar pede a casa de chegada na mesa (alcance e arco)", (tester) async {
    SharedPreferences.setMockInitialValues({"language": "pt"});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson("pf2e", "system.json"), source: GameSource.bundled, origin: "pf2e"));
    final Character c = e.createCharacter(name: "Valeros", classId: "fighter");
    int? reach, height;
    VoidCallback? undo;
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
            child: GameHotbar(
              engine: e,
              character: c,
              mode: TableMode.combat,
              onChanged: () {},
              onLog: (_) {},
              onEndTurn: () {},
              onJump: (label, r, h, refund) {
                reach = r;
                height = h;
                undo = refund;
                return true;
              },
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey("cap-basic:leap")));
    await tester.pump();
    expect(c.actionsUsed["action"], 1);
    expect(reach, greaterThanOrEqualTo(2));
    expect(height, greaterThanOrEqualTo(1));
    expect(c.actionsUsed["moveLeft"] ?? 0, 0, reason: "o salto não vira deslocamento");
    // Cancelar a mira devolve a ação.
    undo!();
    expect(c.actionsUsed["action"] ?? 0, 0);
  });
}
