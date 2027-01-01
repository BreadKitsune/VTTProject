import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/level_up_dialog.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';

/// Filtros do seletor de talentos (José, 31/12): herança citada no
/// pré-requisito e dedicações só no espaço de talento de classe.
void main() {
  final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));

  test('pré-requisito de herança em texto confere a herança da ficha', () {
    final f = e.featDef('fang_sharpener')!;
    final iron = Character(id: 'a', name: 'A', ancestryId: 'goblin')..heritageId = 'irongut_goblin';
    final snow = Character(id: 'b', name: 'B', ancestryId: 'goblin')..heritageId = 'snow_goblin';
    expect(e.canTakeFeat(iron, f, 1).ok, isTrue);
    final r = e.canTakeFeat(snow, f, 1);
    expect(r.ok, isFalse, reason: 'outra herança');
    // Herança ou talento: com o talento citado, libera.
    final bite = e.featDef('ankle_bite')!;
    expect(e.canTakeFeat(snow, bite, 1).ok, isFalse);
    snow.choices['feat:1'] = ['fang_sharpener'];
    expect(e.heritageTextCheck(iron, 'irongut goblin or razortooth goblin heritage')!.ok, isTrue);
    // Alternativa que o app não entende: o mestre confirma.
    final mix = e.heritageTextCheck(snow, 'dokkaebi goblin heritage or Tian Xia origin');
    expect(mix == null || mix.needsGm, isTrue);
    expect(e.heritageTextCheck(snow, 'limited telepathy'), isNull);
  });

  testWidgets('espaço de ancestralidade: sem dedicações e sem talentos de outra herança', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'en'});
    final settings = await AppSettings.load();
    final c = e.createCharacter(name: 'G', classId: 'fighter')
      ..ancestryId = 'goblin'
      ..heritageId = 'snow_goblin';
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showFeatPicker(ctx, engine: e, character: c, type: 'ancestry', level: 1),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    for (var i = 0; i < 60 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lvl-archetypes')), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'fang sharpener');
    await tester.pumpAndSettle();
    expect(find.textContaining('Fang Sharpener'), findsNothing, reason: 'herança errada: escondido');
    // Desligado o filtro, aparece (bloqueado, com o motivo).
    await tester.tap(find.byKey(const ValueKey('lvl-only-available')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Fang Sharpener'), findsWidgets);
    // Todos os tipos: dedicação não aparece no espaço de ancestralidade.
    await tester.tap(find.text('Show feats of every type'));
    await tester.enterText(find.byType(TextField).first, 'wizard dedication');
    await tester.pumpAndSettle();
    expect(find.textContaining('Wizard Dedication'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
