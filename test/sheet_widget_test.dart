import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/ui/campaign_screen.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final id in ['dnd5e', 'pf2e']) {
    for (final size in [const Size(1600, 1000), const Size(420, 900)]) {
      testWidgets('ficha $id renderiza e rola em ${size.width.toInt()}px', (tester) async {
        SharedPreferences.setMockInitialValues({'language': 'pt'});
        final settings = await AppSettings.load();
        final system = GameSystem.fromJson(
          jsonDecode(File('games/$id/system.json').readAsStringSync()) as Map<String, dynamic>,
          source: GameSource.bundled,
          origin: id,
        );
        final dir = Directory.systemTemp.createTempSync('sheet_test');
        addTearDown(() {
          try {
            dir.deleteSync(recursive: true);
          } catch (_) {} // o save do dispose pode ainda estar gravando
        });
        final save = SaveGame.create(system, 'Teste');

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
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Novo personagem').last);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.enterText(
            find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
            'Tora');
        await tester.pump();
        await tester.tap(find.text('Confirmar'));
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Tora'), findsWidgets);
        expect(find.text('Pontos de Vida'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Rolar Atletismo pela ficha registra no log com o nome do personagem.
        await tester.scrollUntilVisible(find.text('Atletismo'), 200,
            scrollable: find.byType(Scrollable).at(size.width > 1000 ? 3 : 2));
        await tester.tap(find.text('Atletismo'));
        await tester.pump(const Duration(milliseconds: 200));
        final log = (save.campaign['rollLog'] as List);
        expect(log, isNotEmpty);
        expect((log.first as Map)['label'], 'Tora · Atletismo');
        expect((save.campaign['characters'] as List).length, 1);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      });
    }
  }
}
