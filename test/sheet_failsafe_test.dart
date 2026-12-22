import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/error_log.dart';
import 'package:hub_augusto_vtt/core/l10n.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/ui/widgets/safe_build.dart';
import 'package:hub_augusto_vtt/ui/widgets/spell_details.dart';
import 'game_data.dart';

/// Proteções das fichas: a aba de Magias abre com todas as magias do
/// catálogo (o PF2e guarda a duração em segundos, como número) e uma parte
/// com dado estranho vira aviso, não tela cinza.
void main() {
  for (final id in ['pf2e', 'sf2e']) {
    testWidgets('aba Magias abre com todas as magias do $id', (tester) async {
      SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
      final settings = await AppSettings.load();
      final e = RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));
      final caster = e.classes.firstWhere((c) => c['spellcasting'] is Map, orElse: () => e.classes.first);
      final c = e.createCharacter(name: 'Teste', classId: caster['id'] as String);
      for (final sp in e.allSpells) {
        c.spells.add({'id': sp['id'], 'prepared': false});
      }
      // Magia própria com campos fora do formato (números, listas).
      c.spells.add({'custom': true, 'id': 'x', 'name': 'Estranha', 'level': 1, 'duration': 600, 'range': 30, 'school': ['a', 'b']});
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      ErrorLog.instance.clear();
      await tester.pumpWidget(AppSettingsScope(
        settings: settings,
        child: MaterialApp(
          theme: buildHubTheme(),
          home: Scaffold(
            body: CharacterSheet(
              engine: e,
              character: c,
              mode: TableMode.exploration,
              onChanged: () {},
              onRoll: (_, _) {},
              onLevelUp: () {},
              onDelete: () {},
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Magias')));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // A lista é preguiçosa: desce até o fim para montar todas as linhas.
      var sawDuration = false;
      for (var i = 0; i < 400; i++) {
        expect(tester.takeException(), isNull);
        expect(find.byType(BrokenPart), findsNothing);
        if (find.textContaining('10 minutos').evaluate().isNotEmpty) sawDuration = true;
        await tester.drag(find.byType(ListView).last, const Offset(0, -900));
        await tester.pump();
      }
      expect(ErrorLog.instance.pending.value, 0);
      expect(sawDuration, isTrue);
    });
  }

  testWidgets('parte com erro vira aviso e vai para o registro', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    ErrorLog.instance.clear();
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(
          body: Column(children: [
            safeBuild('teste', () => Text((1 as Object) as String)),
            const Text('resto'),
          ]),
        ),
      ),
    ));
    expect(find.byType(BrokenPart), findsOneWidget);
    expect(find.text('resto'), findsOneWidget);
    expect(ErrorLog.instance.pending.value, 1);
  });

  testWidgets('duração em segundos vira texto', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    late AppStrings s;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(home: Builder(builder: (context) {
        s = context.strings;
        return const SizedBox();
      })),
    ));
    expect(spellDurationText(s, 6), '1 rodada');
    expect(spellDurationText(s, 12), '2 rodadas');
    expect(spellDurationText(s, 60), '1 minuto');
    expect(spellDurationText(s, 600), '10 minutos');
    expect(spellDurationText(s, 28800), '8 horas');
    expect(spellDurationText(s, 86400), '1 dia');
    expect(spellDurationText(s, 'sustained'), 'sustained');
    expect(spellDurationText(s, null), '');
  });
}
