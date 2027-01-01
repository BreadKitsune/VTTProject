import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/catalog_build.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/ancestry_panel.dart';
import 'package:hub_augusto_vtt/ui/sheet/new_character_dialog.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_wizard_driver.dart' show pickClassTile;
import 'game_data.dart';

/// Demonstração pela interface: o assistente do SF2e monta o cenário 1
/// (Android + Hacker + Technomancer) clicando nas etapas, como o jogador faz.
void main() {
  testWidgets('assistente SF2e: cenário 1 completo pela interface', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'en', 'dice3d': false});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json', lang: null), source: GameSource.bundled, origin: 'sf2e'));
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Character? created;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async => created = await showDialog<Character>(context: context, builder: (_) => NewCharacterDialog(engine: e)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 300));

    final dialog = find.byType(AlertDialog).first;
    Finder inDialog(Finder f) => find.descendant(of: dialog, matching: f);
    bool nextEnabled() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Next')).onPressed != null;
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f);
      await tester.pump(const Duration(milliseconds: 200));
    }

    Future<void> next() async {
      expect(nextEnabled(), isTrue, reason: 'etapa deveria estar completa');
      await tap(find.widgetWithText(FilledButton, 'Next'));
    }

    Future<void> drop(String label, String option, {int index = 0}) async {
      await tap(inDialog(find.widgetWithText(DropdownButtonFormField<String?>, label)).at(index));
      await tester.tap(find.text(option).last);
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('3. Background'), findsOneWidget);
    expect(find.textContaining('. Summary'), findsOneWidget);

    // 1. Nome
    await tester.enterText(inDialog(find.byType(TextField)).first, 'Nyx');
    await tester.pump();
    await next();

    // 2. Ancestralidade
    final android = e.ancestryById('android')!;
    await tester.enterText(inDialog(find.byType(TextField)).first, 'Android');
    await tester.pump();
    await tap(inDialog(find.widgetWithText(ListTile, originalText(android['name']))).first);
    final her = e.heritageById(android, 'mod_fanatic_android')!;
    await tap(inDialog(find.widgetWithText(ChoiceChip, originalText(her['name']))));
    await drop('Free boost', 'Constitution');
    // Escolhas obrigatórias da ancestralidade/herança (se houver): a primeira opção.
    for (var i = 0; i < 6 && !nextEnabled(); i++) {
      final chips = inDialog(find.descendant(of: find.byType(AncestryChoicesEditor), matching: find.byType(FilterChip)));
      if (chips.evaluate().isEmpty) break;
      await tap(chips.first);
    }
    await next();

    // 3. Antecedente: Hacker, aumentos INT e DEX (DEX nos dois bloqueia).
    await tester.enterText(inDialog(find.byType(TextField)).first, 'Hacker');
    await tester.pump();
    await tap(inDialog(find.widgetWithText(ListTile, 'Hacker')).first);
    await drop('Boost 1', 'Dexterity');
    await drop('Boost 2', 'Intelligence');
    await next();

    // 4. Classe: Technomancer, linguagem Viper.
    await pickClassTile(inDialog, 'technomancer', tap);
    final viper = inDialog(find.widgetWithText(ChoiceChip, 'Viper'));
    if (viper.evaluate().isNotEmpty) await tap(viper.first);
    await next();

    // 5. Atributos: quatro livres distintos.
    for (final a in ['Intelligence', 'Dexterity', 'Constitution', 'Wisdom']) {
      await tap(inDialog(find.widgetWithText(FilterChip, a)));
    }
    await next();

    // 6. Perícias: substituta de Computers (classe já treina) + perícias da classe.
    final fallback = inDialog(find.descendant(of: find.byType(AncestryChoicesEditor), matching: find.byType(FilterChip)));
    expect(fallback, findsWidgets, reason: 'Computers repetida: oferece substituta');
    await tap(fallback.first);
    final title = tester.widgetList<Text>(inDialog(find.byType(Text))).map((t) => t.data ?? '').firstWhere((t) => t.startsWith('CLASS SKILLS:'));
    final max = int.parse(RegExp(r'/(\d+)').firstMatch(title)!.group(1)!);
    expect(max, greaterThan(0));
    for (var i = 0; i < max; i++) {
      final free = [
        for (final el in inDialog(find.byType(FilterChip)).evaluate())
          if (!(el.widget as FilterChip).selected &&
              find.descendant(of: find.byType(AncestryChoicesEditor), matching: find.byWidget(el.widget)).evaluate().isEmpty)
            el.widget,
      ];
      await tap(find.byWidget(free.first));
    }
    await next();

    // 7. Talentos: talento de ancestralidade Emotionless (classe só no 2º nível).
    await tap(inDialog(find.text('Ancestry feat')).first);
    // A lista geral de talentos vem do pacote de assets (E/S real).
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).last, 'Emotionless');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Emotionless').last);
    await tester.pump(const Duration(milliseconds: 300));
    if (!nextEnabled()) {
      // ignore: avoid_print
      print(tester.widgetList<Text>(inDialog(find.byType(Text))).map((t) => t.data).join(' | '));
    }
    await next();

    // Magias (Technomancer conjura): marca até completar.
    // Do fim para o começo: foco, 1º círculo e truques (grupo cheio ignora o toque).
    if (find.text('Buy equipment').evaluate().isEmpty) {
      final chips = inDialog(find.byType(FilterChip));
      for (var k = chips.evaluate().length - 1; k >= 0 && !nextEnabled(); k--) {
        if (!tester.widget<FilterChip>(chips.at(k)).selected) await tap(chips.at(k));
      }
    }
    if (find.text('Buy equipment').evaluate().isEmpty) await next();

    // Equipamento: loja do dinheiro inicial.
    await tap(find.text('Buy equipment'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Finish shopping'));
    await tester.pump(const Duration(milliseconds: 300));
    await next();

    // Resumo com a origem de cada alteração.
    expect(find.text('SHEET SUMMARY AND THE SOURCE OF EACH CHANGE'), findsOneWidget);
    await tap(find.widgetWithText(FilledButton, 'Create character'));
    await tester.pump(const Duration(milliseconds: 300));

    final c = created!;
    expect(c.name, 'Nyx');
    expect(c.backgroundId, 'hacker');
    expect(c.scores, {'str': 0, 'dex': 3, 'con': 2, 'int': 4, 'wis': 1, 'cha': -1});
    expect(e.maxHp(c), 16);
    expect(c.skillRanks['computers'], greaterThanOrEqualTo(1));
    expect(c.skillRanks['lore'], 1);
    expect(e.ownedFeatIds(c), containsAll(['phreaker', 'emotionless']));
    expect(c.build['background'], 'hacker');
    expect(c.inventory.any((i) => (i['tags'] as List?)?.contains('supplies') ?? false), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('assistente: etapas em ordem e mudar uma anterior limpa as seguintes', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'en', 'dice3d': false});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json', lang: null), source: GameSource.bundled, origin: 'sf2e'));
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: Scaffold(body: NewCharacterDialog(engine: e))),
    ));
    await tester.pump();
    final content = find.descendant(of: find.byType(AlertDialog), matching: find.byType(SingleChildScrollView)).first;
    Finder inDialog(Finder f) => find.descendant(of: content, matching: f);
    ChoiceChip step(String prefix) => tester.widget<ChoiceChip>(find.ancestor(of: find.textContaining(prefix), matching: find.byType(ChoiceChip)).first);
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f);
      await tester.pump(const Duration(milliseconds: 200));
    }

    await tester.enterText(inDialog(find.byType(TextField)).first, 'Nyx');
    await tester.pump();
    // Nome preenchido não libera pular para etapas não abertas.
    expect(step('3. ').onSelected, isNull);
    await tap(find.widgetWithText(FilledButton, 'Next'));

    final android = e.ancestryById('android')!;
    await tester.enterText(inDialog(find.byType(TextField)).first, 'Android');
    await tester.pump();
    await tap(inDialog(find.widgetWithText(ListTile, originalText(android['name']))).first);
    final heritages = [for (final h in (android['heritages'] as List)) originalText((h as Map)['name'])];
    bool nextEnabled() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Next')).onPressed != null;
    Future<void> finishAncestry() async {
      await tap(inDialog(find.widgetWithText(DropdownButtonFormField<String?>, 'Free boost')).first);
      await tester.tap(find.text('Constitution').last);
      await tester.pump(const Duration(milliseconds: 200));
      for (var i = 0; i < 6 && !nextEnabled(); i++) {
        final chips = inDialog(find.descendant(of: find.byType(AncestryChoicesEditor), matching: find.byType(FilterChip)));
        if (chips.evaluate().isEmpty) break;
        await tap(chips.first);
      }
      await tap(find.widgetWithText(FilledButton, 'Next'));
    }

    await tap(inDialog(find.widgetWithText(ChoiceChip, heritages.first)));
    await finishAncestry();
    await tester.enterText(inDialog(find.byType(TextField)).first, 'Hacker');
    await tester.pump();
    await tap(inDialog(find.widgetWithText(ListTile, 'Hacker')).first);
    expect(step('3. ').onSelected, isNotNull);
    expect(step('4. ').onSelected, isNull, reason: 'não pula a etapa 4');

    // Volta à ancestralidade só para ver: o antecedente continua escolhido.
    await tap(find.textContaining('2. '));
    expect(step('3. ').onSelected, isNotNull);
    // Troca a herança: o antecedente (etapa seguinte) é desfeito.
    await tap(inDialog(find.widgetWithText(ChoiceChip, heritages[1])));
    expect(step('3. ').onSelected, isNull, reason: 'etapas seguintes voltam a exigir ordem');
    await finishAncestry();
    expect(find.text('Hacker'), findsWidgets);
    expect(inDialog(find.byWidgetPredicate((w) => w is ListTile && w.selected)), findsNothing, reason: 'antecedente desfeito');
    expect(tester.takeException(), isNull);
  });
}
