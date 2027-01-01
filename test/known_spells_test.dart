import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/known_spells_dialog.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';

/// Trocar magias conhecidas (José, 31/12; só o mestre).
void main() {
  final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));

  test('candidatas: repertório + lista da tradição até o círculo; foco fica', () {
    final b = e.createCharacter(name: 'B', classId: 'bard')..ancestryId = 'human';
    b.spells
      ..clear()
      ..add({'id': 'soothe', 'prepared': true})
      ..add({'id': 'focus_counter_performance', 'focus': true});
    final cand = KnownSpellsDialog.candidates(e, b);
    expect(cand.any((sp) => sp['id'] == 'soothe'), isTrue);
    expect(cand.any((sp) => e.isCantrip(sp)), isTrue);
    expect(cand.where((sp) => !e.isCantrip(sp)).every((sp) => (sp['level'] as num) == 1), isTrue);
    final other = cand.firstWhere((sp) => sp['id'] != 'soothe' && !e.isCantrip(sp))['id'];
    KnownSpellsDialog.apply(e, b, {other});
    expect([for (final k in b.spells) k['id']], unorderedEquals(['focus_counter_performance', other]));
    expect(b.spells.firstWhere((k) => k['id'] == other)['prepared'], isTrue, reason: 'espontâneo: já usável');
  });

  test('quem prepara recebe a nova sem preparar', () {
    final d = e.createCharacter(name: 'D', classId: 'druid')..ancestryId = 'human';
    final id = KnownSpellsDialog.candidates(e, d).firstWhere((sp) => !e.isCantrip(sp))['id'];
    KnownSpellsDialog.apply(e, d, {id});
    expect(d.spells.firstWhere((k) => k['id'] == id)['prepared'], isFalse);
  });

  testWidgets('diálogo: troca uma e confirma', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final b = e.createCharacter(name: 'B', classId: 'bard')..ancestryId = 'human';
    Set<Object?>? got;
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
              onPressed: () async => got = await showDialog<Set<Object?>>(context: ctx, builder: (_) => KnownSpellsDialog(engine: e, character: b)),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Trocar magias conhecidas'), findsOneWidget);
    final before = got;
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reknow-save')));
    await tester.pumpAndSettle();
    expect(got, isNot(before));
    expect(tester.takeException(), isNull);
  });
}
