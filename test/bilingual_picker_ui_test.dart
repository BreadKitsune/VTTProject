// Interface: seletor de talentos com os catálogos bilíngues, em EN e PT.
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/level_up_dialog.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';

/// Abre o seletor de talentos [type] para [c] e busca [query].
Future<void> openPicker(WidgetTester tester, {required String sys, required String lang, required Character c, required String type, required String query}) async {
  SharedPreferences.resetStatic();
  SharedPreferences.setMockInitialValues({'language': lang});
  final settings = await AppSettings.load();
  GameTranslations.clearCache();
  final engine = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json', lang: lang == 'en' ? null : lang), source: GameSource.bundled, origin: sys));
  // _feats.json vem do pacote de assets: carrega fora do relógio falso.
  await tester.runAsync(() => FeatCatalog.load(sys));
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppSettingsScope(
    settings: settings,
    child: MaterialApp(
      theme: buildHubTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showFeatPicker(context, engine: engine, character: c, type: type, level: c.level),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pump();
  // _feats.json vem do pacote de assets (assíncrono de verdade).
  for (var i = 0; i < 20 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
  await tester.enterText(find.byType(TextField), query);
  await tester.pump();
}

void main() {
  for (final sys in ['pf2e', 'sf2e']) {
    for (final (lang, name, prereq) in [('pt', RegExp('Medicina de [Bb]atalha'), 'treinado em Medicina'), ('en', RegExp('^Battle Medicine\$'), 'trained in Medicine')]) {
      testWidgets('$sys/$lang: Medicina de Batalha no espaço de talento geral, com pré-requisito e nível', (tester) async {
        final trained = Character(id: 't', name: 'T', level: 1, skillRanks: {'medicine': 1});
        await openPicker(tester, sys: sys, lang: lang, c: trained, type: 'general', query: 'Medic');
        final title = find.byWidgetPredicate((w) => w is Text && w.data != null && name.hasMatch(w.data!));
        expect(title, findsOneWidget);
        expect(find.textContaining(prereq, findRichText: true), findsWidgets);
        expect(find.textContaining(lang == 'pt' ? 'Nível 1' : 'Level 1'), findsWidgets);
        final tile = tester.widget<ListTile>(find.ancestor(of: title, matching: find.byType(ListTile)));
        expect(tile.enabled, isTrue, reason: 'treinado em Medicina pode escolher');
      });
    }

    testWidgets('$sys: sem treino em Medicina o talento aparece bloqueado', (tester) async {
      final untrained = Character(id: 'u', name: 'U', level: 1);
      await openPicker(tester, sys: sys, lang: 'pt', c: untrained, type: 'skill', query: 'Battle Medicine');
      // Filtro "Só os que posso escolher" desligado: bloqueados aparecem (José, 31/12).
      expect(find.textContaining(RegExp('Medicina de [Bb]atalha')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('lvl-only-available')));
      await tester.pumpAndSettle();
      final tile = tester.widget<ListTile>(find.ancestor(of: find.textContaining(RegExp('Medicina de [Bb]atalha')), matching: find.byType(ListTile)));
      expect(tile.enabled, isFalse);
    });
  }

  for (final (lang, params) in [('pt', 'Intimidação'), ('en', 'Intimidation, Nature')]) {
    testWidgets('sf2e/$lang: Novian vê Ancestral Skills com os próprios parâmetros', (tester) async {
      final novian = Character(id: 'n', name: 'N', ancestryId: 'novian', level: 1);
      await openPicker(tester, sys: 'sf2e', lang: lang, c: novian, type: 'ancestry', query: 'Ancestral Skills');
      expect(find.textContaining(params), findsOneWidget);
      expect(find.textContaining(lang == 'pt' ? 'Parâmetros' : 'Parameters'), findsOneWidget);
    });
  }
}
