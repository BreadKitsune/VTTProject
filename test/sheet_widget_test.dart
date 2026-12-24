import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/ui/campaign_screen.dart';
import 'package:hub_augusto_vtt/ui/sheet/attribute_menu.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_wizard_driver.dart';
import 'game_data.dart';

void main() {
  for (final id in ['pf2e']) {
    for (final size in [const Size(1600, 1000), const Size(420, 900), const Size(860, 400)]) {
      testWidgets('ficha $id renderiza e rola em ${size.width.toInt()}px', (tester) async {
        SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
        // Áudio da mesa sem plugin nativo no teste.
        final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        for (final ch in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers']) {
          messenger.setMockMethodCallHandler(MethodChannel(ch), (_) async => null);
          addTearDown(() => messenger.setMockMethodCallHandler(MethodChannel(ch), null));
        }
        for (final ch in ['xyz.luan/audioplayers.global/events', 'xyz.luan/audioplayers/events/table_a', 'xyz.luan/audioplayers/events/table_b']) {
          messenger.setMockStreamHandler(EventChannel(ch), MockStreamHandler.inline(onListen: (_, _) {}));
          addTearDown(() => messenger.setMockStreamHandler(EventChannel(ch), null));
        }
        final settings = await AppSettings.load();
        final system = GameSystem.fromJson(
          gameJson(id, 'system.json'),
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
        // A campanha abre na Mesa; as fichas abrem pela barra lateral
        // (janela no desktop, painel ao lado da mesa em telas estreitas).
        await tester.tap(find.byKey(const ValueKey('side-sheets')));
        await tester.pump(const Duration(milliseconds: 300));

        await tester.tap(find.text('Novo personagem').last);
        await tester.pump(const Duration(milliseconds: 400));
        if (id == 'pf2e') {
          // PF2e usa o assistente dos catálogos (antecedente, aumentos, resumo).
          await driveCatalogWizard(tester, name: 'Tora', ancestry: 'Human', background: 'Acolyte', klass: 'Guerreiro');
        } else {
          await tester.enterText(
              find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
              'Tora');
          await tester.pump();
          // Criação em etapas: avança até o fim (modo manual nos atributos e
          // loja do dinheiro inicial no PF2e/SF2e).
          for (var step = 0; step < 10 && find.text('Criar personagem').evaluate().isEmpty; step++) {
            if (find.text('Manual').evaluate().isNotEmpty) {
              await tester.ensureVisible(find.text('Manual'));
              await tester.tap(find.text('Manual'));
              await tester.pump();
            }
            await tester.tap(find.text('Próximo'));
            await tester.pump(const Duration(milliseconds: 300));
          }
          if (find.text('Comprar equipamento').evaluate().isNotEmpty) {
            await tester.ensureVisible(find.text('Comprar equipamento'));
            await tester.tap(find.text('Comprar equipamento'));
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(find.text('Concluir compras'));
            await tester.pump(const Duration(milliseconds: 300));
          }
          await tester.tap(find.text('Criar personagem'));
          await tester.pump(const Duration(milliseconds: 400));
        }

        expect(find.text('Tora'), findsWidgets);
        // Personagem novo, com o equipamento inicial, não começa sobrecarregado.
        final engine = RulesEngine(system);
        final tora = Character.fromJson(Map<String, dynamic>.from((save.campaign['characters'] as List).first as Map));
        final (enc, cap) = engine.capacity(tora);
        final limit = enc ?? cap;
        if (limit != null) expect(engine.carriedLoad(tora), lessThanOrEqualTo(limit));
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
        final log = (save.campaign['rollLog'] as List);
        expect(log, isNotEmpty);
        expect((log.first as Map)['label'], 'Tora · Atletismo');
        expect((save.campaign['characters'] as List).length, 1);

        if (size.width > 1000) {
          // Menu do atributo FOR (o mesmo que o anel do token abre em "Rolar").
          final sheetW = tester.widget<CharacterSheet>(find.byType(CharacterSheet).first);
          showAttributeMenu(tester.element(find.byType(CharacterSheet).first),
              engine: sheetW.engine,
              character: sheetW.character,
              attributeId: 'str',
              onRoll: sheetW.onRoll,
              onChanged: sheetW.onChanged);
          await tester.pump(const Duration(milliseconds: 400));
          final dialog = find.byType(AlertDialog);
          expect(find.descendant(of: dialog, matching: find.text('Atletismo')), findsOneWidget);
          // Muda o grau de Atletismo para o 2º (Treinado).
          await tester.tap(find.descendant(of: dialog, matching: find.text('T')).last);
          await tester.pump();
          expect(save.campaign['characters'], isNotEmpty);
          final chars = save.campaign['characters'] as List;
          expect(((chars.first as Map)['skillRanks'] as Map)['athletics'], 1);
          await tester.tap(find.descendant(of: dialog, matching: find.byIcon(Icons.casino)).last);
          await tester.pump();
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Fechar'));
          await tester.pump(const Duration(milliseconds: 300));

          // Abas Classe e Magias da ficha renderizam.
          await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Classe')));
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          if (id == 'pf2e') {
            // Criado pelo assistente dos catálogos, já com classe.
            expect(find.text('Escolha uma classe no cabeçalho da aba Geral.'), findsNothing);
          } else {
            expect(find.text('Escolha uma classe no cabeçalho da aba Geral.'), findsOneWidget); // criado sem classe
          }
          await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Magias')));
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);


          // Inventário (aba da ficha): adicionar um item pela grade.
          await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Inventário')));
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await tester.tap(find.byTooltip('Adicionar item').last);
          await tester.pump(const Duration(milliseconds: 300));
          // Mestre escolhe: item do sistema, salvo ou novo (fica salvo).
          await tester.tap(find.text('Criar item customizado (fica salvo)'));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.enterText(
              find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
              'Botas élficas');
          await tester.pump();
          await tester.tap(find.text('Salvar').last);
          await tester.pump(const Duration(milliseconds: 300));
          final inv = ((save.campaign['characters'] as List).first as Map)['inventory'] as List;
          expect(inv.cast<Map>().map((i) => i['name']), contains('Botas élficas'));
          // Todo personagem novo ganha o pacote de suprimentos.
          expect(inv.cast<Map>().any((i) => (i['tags'] as List?)?.contains('supplies') ?? false), isTrue);
          expect(tester.takeException(), isNull);

          // Fecha a janela da ficha e abre o compêndio de itens (com a aba
          // dos itens customizados do mestre) e as regras pela barra lateral.
          await tester.tap(find.byTooltip('Fechar').last);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(find.byKey(const ValueKey('side-itemc')));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Customizados'), findsWidgets);
          await tester.tap(find.byKey(const ValueKey('side-rules')));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Condições'), findsWidgets);
          await tester.tap(find.byKey(const ValueKey('side-map')));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 300));
          // O editor de mapas é só a hotbar de desenho, embaixo da mesa.
          expect(find.byKey(const ValueKey('dh-topic-map')), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      });
    }
  }
}
