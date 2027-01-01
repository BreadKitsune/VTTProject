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

import 'game_data.dart';

/// Assistente (PF2e e SF2e): escolhas do antecedente (que passam pela ficha

/// Antecedentes: busca por nome e filtro pelos atributos do aumento fixo
/// (José, 31/12), para combinar com a classe.
void main() {
  for (final sys in ['pf2e', 'sf2e']) {
    testWidgets('$sys: filtro de atributo e busca na lista de antecedentes', (tester) async {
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

      Future<void> next() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Next'));
        await tester.pump(const Duration(milliseconds: 200));
      }

      await tester.enterText(inDialog(find.byType(TextField)).first, 'Teste');
      await tester.pump();
      await next();
      final anc = e.ancestryById(sys == 'pf2e' ? 'anao' : 'android')!;
      await tester.enterText(inDialog(find.byType(TextField)).first, originalText(anc['name']));
      await tester.pump();
      await tap(inDialog(find.widgetWithText(ListTile, originalText(anc['name']))).first);
      await tester.pump(const Duration(milliseconds: 200));
      final heritages = [for (final h in (anc['heritages'] as List)) originalText((h as Map)['name'])];
      await tap(inDialog(find.widgetWithText(ChoiceChip, heritages.first)));
      await tester.pump(const Duration(milliseconds: 200));
      await drops('Free boost', ['str', 'dex']);
      await choices();
      expect(nextEnabled(), isTrue);
      await next();
      final search = find.byKey(const ValueKey('wiz-search-background'));
      expect(search, findsOneWidget);
      // Total da lista (não só os itens à vista).
      int tiles() => (tester.widget<ListView>(inDialog(find.byType(ListView)).first).childrenDelegate as SliverChildBuilderDelegate).childCount!;
      final before = tiles();
      await tester.tap(find.byKey(const ValueKey('wiz-attr-background-str')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tiles(), greaterThan(0));
      for (final el in inDialog(find.byType(ListTile)).evaluate()) {
        final sub = (el.widget as ListTile).subtitle;
        expect(sub, isA<Text>());
        expect((sub as Text).textSpan!.toPlainText(), contains('Strength'));
      }
      await tester.enterText(search, 'zzzz-nada');
      await tester.pump(const Duration(milliseconds: 200));
      expect(tiles(), 0);
      await tester.enterText(search, '');
      await tester.tap(find.byKey(const ValueKey('wiz-attr-background-str')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tiles(), before);
      // Perícia treinada: só quem treina Atletismo.
      final dd = find.byKey(const ValueKey('wiz-skill-background'));
      tester.widget<DropdownButton<String?>>(dd).onChanged!('athletics');
      await tester.pump(const Duration(milliseconds: 200));
      expect(tiles(), greaterThan(0));
      expect(tiles(), lessThan(before));
    });
  }
}
