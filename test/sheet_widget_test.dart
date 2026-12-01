import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/ui/campaign_screen.dart';
import 'package:hub_augusto_vtt/ui/sheet/action_bar.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final id in ['dnd5e', 'pf2e']) {
    for (final size in [const Size(1600, 1000), const Size(420, 900), const Size(860, 400)]) {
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
        // A campanha abre na Mesa; as fichas ficam na segunda aba.
        await tester.tap(find.text('Fichas'));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        await tester.tap(find.text('Novo personagem').last);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.enterText(
            find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
            'Tora');
        await tester.pump();
        await tester.tap(find.text('Confirmar'));
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Tora'), findsWidgets);
        if (size.height > 500) expect(find.text('Pontos de Vida'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Rolar Atletismo pela ficha registra no log com o nome do personagem.
        // Arrasta só a lista vertical da ficha (ensureVisible também rolaria as abas).
        final sheetList = find
            .descendant(
              of: find.descendant(of: find.byType(CharacterSheet), matching: find.byType(ListView)).last,
              matching: find.byType(Scrollable),
            )
            .first;
        bool visible() {
          final f = find.text('Atletismo');
          if (f.evaluate().isEmpty) return false;
          final r = tester.getRect(f);
          final box = tester.getRect(sheetList);
          return r.top >= box.top && r.bottom <= box.bottom;
        }

        for (var i = 0; i < 30 && !visible(); i++) {
          await tester.drag(sheetList, const Offset(0, -120));
          await tester.pump();
        }
        await tester.tap(find.text('Atletismo'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(DefaultTabController.of(tester.element(find.byType(CharacterSheet))).index, 1); // continua na aba Fichas
        final log = (save.campaign['rollLog'] as List);
        expect(log, isNotEmpty);
        expect((log.first as Map)['label'], 'Tora · Atletismo');
        expect((save.campaign['characters'] as List).length, 1);

        if (size.width > 1000) {
          // Barra de ações: FOR abre o menu do atributo com as perícias ligadas.
          await tester.tap(find.descendant(of: find.byType(ActionBar), matching: find.text('FOR')));
          await tester.pump(const Duration(milliseconds: 400));
          final dialog = find.byType(AlertDialog);
          expect(find.descendant(of: dialog, matching: find.text('Atletismo')), findsOneWidget);
          // Muda o grau de Atletismo para o 2º (5e: Proficiente; PF2e: Treinado).
          final rankLetter = id == 'dnd5e' ? 'P' : 'T';
          await tester.tap(find.descendant(of: dialog, matching: find.text(rankLetter)).last);
          await tester.pump();
          expect(save.campaign['characters'], isNotEmpty);
          final chars = save.campaign['characters'] as List;
          expect(((chars.first as Map)['skillRanks'] as Map)['athletics'], 1);
          await tester.tap(find.descendant(of: dialog, matching: find.byIcon(Icons.casino)).last);
          await tester.pump();
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Fechar'));
          await tester.pump(const Duration(milliseconds: 300));

          // Inventário: adicionar um item e equipá-lo nos pés.
          bool addVisible() {
            final f = find.text('Adicionar item');
            if (f.evaluate().isEmpty) return false;
            final r = tester.getRect(f);
            final box = tester.getRect(sheetList);
            return r.top >= box.top && r.bottom <= box.bottom;
          }

          for (var i = 0; i < 40 && !addVisible(); i++) {
            await tester.drag(sheetList, const Offset(0, -150));
            await tester.pump();
          }
          await tester.tap(find.text('Adicionar item'));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.enterText(
              find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
              'Botas élficas');
          await tester.pump();
          await tester.tap(find.text('Salvar'));
          await tester.pump(const Duration(milliseconds: 300));
          final inv = ((save.campaign['characters'] as List).first as Map)['inventory'] as List;
          expect((inv.single as Map)['name'], 'Botas élficas');
          expect(find.text('Botas élficas'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Criador de itens do mestre: abre a biblioteca e o editor de item.
          await tester.tap(find.byIcon(Icons.auto_fix_high));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(find.text('Novo item'));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('EFEITOS AO ACERTAR'), findsOneWidget); // títulos de seção ficam em maiúsculas
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Cancelar').last);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(find.text('Fechar').last);
          await tester.pump(const Duration(milliseconds: 300));
        }

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      });
    }
  }
}
