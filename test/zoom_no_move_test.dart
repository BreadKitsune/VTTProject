import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/platform.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/table/table_view.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';

/// Zoom não faz os tokens "andarem" (José, 31/12): quando um token sai da
/// vista e deixa de ser montado, os outros não herdam a animação dele.
void main() {
  testWidgets('ampliar a vista não anima tokens que não mudaram de casa', (tester) async {
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final m = TableMap(id: 'm', name: 'm', width: 30, height: 30);
    // O primeiro da lista sai da vista com o zoom; o segundo fica.
    m.tokens.addAll([
      MapToken(id: 'far', name: 'Longe', x: 1, y: 1),
      MapToken(id: 'near', name: 'Perto', x: 14, y: 13),
    ]);
    final campaign = <String, dynamic>{'maps': [m.toJson()], 'activeMap': 'm'};
    final ctl = TableController(campaign, onSaved: () {});
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: TableView(
            controller: ctl,
            engine: e,
            campaign: campaign,
            campaignId: 'c',
            characters: const [],
            mode: TableMode.exploration,
            selectedCharacterId: null,
            onSelectCharacter: (_) {},
            onLog: (_) {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Longe'), findsOneWidget);
    final at = tester.getCenter(find.byTooltip('Perto'));
    // Zoom pelo botão da mesa (o mesmo caminho da roda e da pinça).
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const ValueKey('table-zoom-in')));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.byTooltip('Longe'), findsNothing, reason: 'saiu da vista');
    final mid = tester.getCenter(find.byTooltip('Perto'));
    await tester.pumpAndSettle();
    final end = tester.getCenter(find.byTooltip('Perto'));
    // Sem animação herdada: já está no lugar certo logo depois do zoom.
    expect((mid - end).distance, lessThan(1));
    expect(tester.takeException(), isNull);
  });
}
