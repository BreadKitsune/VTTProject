import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/items/item_compendium.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'game_data.dart';

/// Filtros da compra inicial (José, 27/12): proficientes, dano mínimo e
/// tipo de dano.
void main() {
  testWidgets('compra inicial: proficientes, dano mínimo e tipo de dano', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));
    await tester.runAsync(() => ItemCatalog.load('sf2e'));
    final cls = e.classes.firstWhere((c) => c['id'] == 'operative');
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showStartingShop(ctx, engine: e, budget: 150, cls: cls),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    Future<void> search(String q) async {
      await tester.enterText(find.byType(TextField).first, q);
      await tester.pump();
    }

    // Rifle Éon é arma avançada: o operativo não é proficiente.
    await search('aeon rifle');
    expect(find.textContaining('Aeon Rifle'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shop-proficient')));
    await tester.pump();
    expect(find.textContaining('Aeon Rifle'), findsWidgets);

    // Tipo de dano: só fogo.
    await search('');
    await tester.tap(find.byKey(const ValueKey('shop-dmg-fire')));
    await tester.pump();
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).length;
    expect(tiles, greaterThan(0));
    expect(find.textContaining('Assassin Rifle'), findsNothing);
  });

  test('dano médio do item', () {
    expect(itemAvgDamage({'damage': '1d10 P'}), 5.5);
    expect(itemAvgDamage({'damage': '2d6+1'}), 8);
    expect(itemAvgDamage({'damage': ''}), isNull);
  });
}
