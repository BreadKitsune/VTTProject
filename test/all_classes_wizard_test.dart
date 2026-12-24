import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/new_character_dialog.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_wizard_driver.dart';
import 'game_data.dart';

/// Toda classe do SF2e (e uma amostra do PF2e) termina a criação pelo
/// assistente, clicando como o jogador (José, 24/12: o Mecânico travava).
void main() {
  const cases = {
    'sf2e': ['envoy', 'mechanic', 'mystic', 'operative', 'solarian', 'soldier', 'technomancer'],
    'pf2e': ['psychic', 'inventor', 'kineticist', 'summoner', 'commander', 'animist'],
  };
  cases.forEach((id, classes) {
    for (final cls in classes) {
      testWidgets('$id: $cls completa a criação', (tester) async {
        SharedPreferences.setMockInitialValues({'language': 'en', 'dice3d': false});
        final settings = await AppSettings.load();
        final e = RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json', lang: null), source: GameSource.bundled, origin: id));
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
        final name = '${(e.classById(cls)!['name'] as Object?) is Map ? (e.classById(cls)!['name'] as Map)['en'] : e.classById(cls)!['name']}';
        await driveCatalogWizard(tester,
            name: 'Teste', ancestry: 'Human', background: id == 'sf2e' ? 'Hacker' : 'Acolyte', klass: name, lang: 'en');
        await tester.pump(const Duration(milliseconds: 300));
        if (created == null) {
          final b = find.widgetWithText(FilledButton, 'Create character');
          final texts = tester.widgetList<Text>(find.descendant(of: find.byType(AlertDialog).first, matching: find.byType(Text))).map((t) => t.data).whereType<String>();
          fail('não criou (botão ${b.evaluate().isEmpty ? 'ausente' : tester.widget<FilledButton>(b).onPressed == null ? 'desligado' : 'ligado'}): ${texts.join(' | ')}');
        }
        expect(created!.classId, cls);
      });
    }
  });
}
