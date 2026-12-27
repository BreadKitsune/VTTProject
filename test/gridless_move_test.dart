import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/table/table_view.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';

void main() {
  testWidgets('sem grid: o token para onde foi solto, fora do centro da casa', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final m = TableMap(id: 'm', name: 'm', width: 12, height: 12)..gridless = true;
    m.tokens.add(MapToken(id: 't', name: 'Lobo', x: 2, y: 2));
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
    final tok = find.byTooltip('Lobo');
    expect(tok, findsOneWidget);
    final start = tester.getCenter(tok);
    final g = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    // Um terço de casa e mais um pouco: com grid voltaria para o centro.
    const step = Offset(TableMap.cell * 1.37, TableMap.cell * 0.31);
    for (var i = 1; i <= 8; i++) {
      await g.moveTo(start + step * (i / 8));
      await tester.pump();
    }
    await g.up();
    await tester.pumpAndSettle();
    final t = ctl.map.tokens.single;
    // Na tela, o token fica onde o ponteiro o soltou (sem pular para o centro da casa).
    expect((tester.getCenter(tok) - (start + step)).distance, lessThan(3));
    expect(t.ox != 0 || t.oy != 0, isTrue);
    expect(tester.takeException(), isNull);
  });
}
