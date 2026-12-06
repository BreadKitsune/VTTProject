import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/sheet/creature_bar.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

void main() {
  for (final id in ['dnd5e', 'pf2e']) {
    testWidgets('hotbar de criatura $id renderiza sem erro', (tester) async {
      SharedPreferences.setMockInitialValues({'language': 'pt'});
      final settings = await AppSettings.load();
      final system = GameSystem.fromJson(gameJson(id, 'system.json') as Map<String, dynamic>, source: GameSource.bundled, origin: id);
      final best = gameJson(id, '_bestiary.json') as Map<String, dynamic>;
      final cr = Map<String, dynamic>.from((best['creatures'] as List)[20] as Map);
      final tok = MapToken(id: 't', name: 'Bicho', x: 0, y: 0, creature: cr);
      tester.view.physicalSize = const Size(1400, 300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(AppSettingsScope(
        settings: settings,
        child: MaterialApp(
          theme: buildHubTheme(),
          home: Scaffold(body: Center(child: RepaintBoundary(child: CreatureBar(
            engine: RulesEngine(system), token: tok, mode: TableMode.combat,
            onRoll: (_, _) {}, onLog: (_) {}, onChanged: () {}, collapsible: false)))),
        ),
      ));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 500)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }

}
