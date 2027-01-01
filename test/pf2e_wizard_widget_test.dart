import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/rules/catalog_build.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/ancestry_panel.dart';
import 'package:hub_augusto_vtt/ui/sheet/new_character_dialog.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_wizard_driver.dart' show pickClassTile;
import 'game_data.dart';

/// Assistente (PF2e e SF2e): escolhas do antecedente (que passam pela ficha
/// provisória) seguidas da escolha da subclasse na etapa da classe.
void main() {
  for (final sys in ['pf2e', 'sf2e']) {
    testWidgets('assistente $sys: todas as classes e subclasses depois das escolhas do antecedente', (tester) async {
      SharedPreferences.setMockInitialValues({'language': 'en', 'dice3d': false});
      final settings = await AppSettings.load();
      final e = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json', lang: null), source: GameSource.bundled, origin: sys));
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
      bool nextEnabled() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Next')).onPressed != null;
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pump();
        await tester.tap(f);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      }

      Future<void> choices() async {
        for (var i = 0; i < 8 && !nextEnabled(); i++) {
          final chips = inDialog(find.descendant(of: find.byType(AncestryChoicesEditor), matching: find.byType(FilterChip)));
          final free = [for (final el in chips.evaluate()) if (!(el.widget as FilterChip).selected) el.widget];
          if (free.isEmpty) break;
          await tap(find.byWidget(free.first));
        }
      }

      /// Preenche os campos vazios com esse rótulo: a primeira opção liberada,
      /// preferindo [prefer] (ids: str, dex...). Direto no onChanged do campo.
      Future<void> drops(String label, [List<String> prefer = const []]) async {
        for (var i = 0; i < 6; i++) {
          final fields = inDialog(find.widgetWithText(DropdownButtonFormField<String?>, label));
          final empty = [
            for (final el in find.descendant(of: fields, matching: find.byType(DropdownButton<String?>)).evaluate())
              if ((el.widget as DropdownButton<String?>).value == null) el.widget as DropdownButton<String?>,
          ];
          if (empty.isEmpty) return;
          final d = empty.first;
          final ok = [for (final it in d.items ?? const <DropdownMenuItem<String?>>[]) if (it.enabled && it.value != null) it.value!];
          if (ok.isEmpty || d.onChanged == null) return;
          d.onChanged!(prefer.firstWhere(ok.contains, orElse: () => ok.first));
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      await tester.enterText(inDialog(find.byType(TextField)).first, 'Teste');
      await tester.pump();
      await tap(find.widgetWithText(FilledButton, 'Next'));

      // Ancestralidade com um aumento livre: Dwarf (PF2e) / Android (SF2e).
      final anc = e.ancestryById(sys == 'pf2e' ? 'anao' : 'android')!;
      await tester.enterText(inDialog(find.byType(TextField)).first, originalText(anc['name']));
      await tester.pump();
      await tap(inDialog(find.widgetWithText(ListTile, originalText(anc['name']))).first);
      final heritages = [for (final h in (anc['heritages'] as List)) originalText((h as Map)['name'])];
      await tap(inDialog(find.widgetWithText(ChoiceChip, heritages.first)));
      await drops('Free boost', ['str', 'dex']);
      await choices();
      if (!nextEnabled()) {
        // ignore: avoid_print
        print(tester.widgetList<Text>(inDialog(find.byType(Text))).map((t) => t.data).join(' | '));
      }
      expect(nextEnabled(), isTrue);
      await tap(find.widgetWithText(FilledButton, 'Next'));

      // Antecedente com escolhas (perícia/Conhecimento à escolha).
      // A lista é preguiçosa (só monta o que está à vista): aciona cada item
      // pelo construtor da própria lista.
      final listFinder = inDialog(find.byType(ListView)).first;
      final delegate = tester.widget<ListView>(listFinder).childrenDelegate as SliverChildBuilderDelegate;
      final listCtx = tester.element(listFinder);
      var picked = false;
      for (var i = 0; i < (delegate.childCount ?? 0) && i < 60 && !picked; i++) {
        (delegate.builder(listCtx, i) as ListTile).onTap!();
        await tester.pump(const Duration(milliseconds: 200));
        final editor = inDialog(find.descendant(of: find.byType(AncestryChoicesEditor), matching: find.byType(FilterChip)));
        if (editor.evaluate().isEmpty) continue;
        // Com escolhas que o teste consegue completar (alguns pedem divindade).
        await drops('Boost 1', ['wis', 'cha', 'dex']);
        await drops('Boost 2', ['int']);
        await choices();
        picked = nextEnabled();
      }
      expect(picked, isTrue, reason: 'algum antecedente com escolhas');
      if (!nextEnabled()) {
        final t = tester.widgetList<Text>(inDialog(find.byType(Text))).map((t) => t.data).join(' | ');
        // ignore: avoid_print
        print('BG: ${t.substring(t.length > 1500 ? t.length - 1500 : 0)}');
      }
      expect(nextEnabled(), isTrue);
      await tap(find.widgetWithText(FilledButton, 'Next'));

      // Todas as classes: escolhe cada uma e toca em todas as opções (subclasse,
      // atributo-chave, divindade...). Nenhum toque pode dar erro.
      var axes = 0;
      // Grade de classes (José, 31/12): ícone, Continuar e a tela completa.
      final ids = [for (final c in e.classes) '${c['id']}'];
      expect(ids.length, greaterThan(5));
      for (final id in ids) {
        final back = inDialog(find.byKey(const ValueKey('wiz-class-back')));
        if (back.evaluate().isNotEmpty) await tap(back);
        await pickClassTile(inDialog, id, tap);
        final chips = inDialog(find.byType(ChoiceChip));
        final n = chips.evaluate().length;
        for (var i = 0; i < n && i < chips.evaluate().length; i++) {
          final c = tester.widget<ChoiceChip>(chips.at(i));
          if (c.onSelected == null || c.selected) continue;
          await tap(chips.at(i));
          axes++;
        }
      }
      expect(axes, greaterThan(0), reason: 'alguma classe com subclasse');
      expect(tester.takeException(), isNull);
    });
  }
}
