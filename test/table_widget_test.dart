import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/campaign_screen.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final size in [const Size(1600, 1000), const Size(860, 400)]) {
    testWidgets('mesa: token, combate e iniciativa em ${size.width.toInt()}px', (tester) async {
      SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
      final settings = await AppSettings.load();
      final system = GameSystem.fromJson(
        jsonDecode(File('games/dnd5e/system.json').readAsStringSync()) as Map<String, dynamic>,
        source: GameSource.bundled,
        origin: 'dnd5e',
      );
      final dir = Directory.systemTemp.createTempSync('table_test');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final save = SaveGame.create(system, 'Mesa');
      final hero = RulesEngine(system).createCharacter(name: 'Tora', classId: 'fighter', owner: 'Ana');
      save.campaign['characters'] = [hero.toJson()];
      // O token do personagem já no mapa (o mestre arrasta a ficha para o mapa).
      save.campaign['maps'] = [
        (TableMap(id: 'm1', name: 'Mapa', width: 8, height: 8)
              ..tokens.add(MapToken(id: 'tk', name: 'Tora', x: 2, y: 2, characterId: hero.id)))
            .toJson(),
      ];
      save.campaign['activeMap'] = 'm1';

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(AppSettingsScope(
        settings: settings,
        child: MaterialApp(
          theme: buildHubTheme(),
          home: CampaignScreen(save: save, system: system, saves: SaveRepository(folder: dir)),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      final maps = save.campaign['maps'] as List;
      final tokens = (maps.single as Map)['tokens'] as List;
      expect((tokens.single as Map)['characterId'], hero.id);

      // Combate: rola iniciativa e mostra a ordem.
      await tester.tap(find.text('Combate'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(); // a iniciativa é rolada logo após o frame
      expect(find.text('Rodada 1'), findsOneWidget);
      expect(((save.campaign['combat'] as Map)['order'] as List).length, 1);
      await tester.tap(find.text('Próximo turno'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Rodada 2'), findsOneWidget);

      // Volta à exploração: a ordem de iniciativa é limpa.
      await tester.tap(find.text('Exploração'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect((save.campaign['combat'] as Map), isEmpty);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    });
  }
}
