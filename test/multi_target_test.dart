import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/targeting.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/rules/spell_multi_targets.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/table/table_view.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';

/// Magias de vários alvos (José, 31/12): contador "Alvos selecionados" no
/// topo da mesa e fragmentos que podem repetir o alvo.
/// Toque no token (espera o tempo do toque duplo).
Future<void> tap(WidgetTester tester, String name) async {
  await tester.tap(find.byTooltip(name));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  test('quantos alvos cada magia aceita, pelo grau e pelas ações', () {
    expect(spellTargetCount('pf2e', 'electric_arc', 1), 2);
    expect(spellTargetCount('pf2e', 'fear', 1), 1);
    expect(spellTargetCount('pf2e', 'fear', 3), 5);
    expect(spellTargetCount('pf2e', 'resist_energy', 4), 2);
    expect(spellTargetCount('pf2e', 'resist_energy', 7), 5);
    // Rajada de Força: um fragmento por ação, +1 por ação a cada 2 graus.
    expect(spellTargetCount('pf2e', 'force_barrage', 1, actions: 1), 1);
    expect(spellTargetCount('pf2e', 'force_barrage', 1, actions: 3), 3);
    expect(spellTargetCount('pf2e', 'force_barrage', 3, actions: 2), 4);
    expect(spellRepeatsTarget('pf2e', 'force_barrage'), isTrue);
    expect(spellRepeatsTarget('pf2e', 'electric_arc'), isFalse);
    expect(spellTargetCount('sf2e', 'electric_arc', 1), 2);
    expect(spellTargetCount('pf2e', 'fireball', 3), 1);
  });

  Future<(TableController, List<List<String>>)> table(WidgetTester tester, {required bool repeat}) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final m = TableMap(id: 'm', name: 'm', width: 12, height: 12);
    m.tokens.addAll([
      MapToken(id: 'me', name: 'Maga', x: 2, y: 2),
      MapToken(id: 'a', name: 'Lobo', x: 4, y: 2),
      MapToken(id: 'b', name: 'Urso', x: 4, y: 4),
    ]);
    final campaign = <String, dynamic>{'maps': [m.toJson()], 'activeMap': 'm'};
    final ctl = TableController(campaign, onSaved: () {});
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: TableView(
            controller: ctl,
            engine: e,
            campaign: campaign,
            campaignId: 'c',
            characters: const [],
            mode: TableMode.exploration,
            selectedCharacterId: null,
            onSelectCharacter: (_) {},
            onLog: (_) {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final got = <List<String>>[];
    ctl.startTargeting(TargetRequest(
      actorTokenId: 'me',
      label: 'Maga · Magia',
      rangeSquares: 6,
      maxTargets: repeat ? 3 : 2,
      repeatTargets: repeat,
      onConfirm: (ts) => got.add([for (final t in ts) t.id]),
    ));
    await tester.pumpAndSettle();
    return (ctl, got);
  }

  testWidgets('dois alvos: contador no topo, desmarcar e confirmar', (tester) async {
    final (ctl, got) = await table(tester, repeat: false);
    expect(find.text('Alvos selecionados: 0/2'), findsOneWidget);
    await tap(tester, 'Lobo');
    expect(find.text('Alvos selecionados: 1/2'), findsOneWidget);
    // Clicar de novo no mesmo alvo desmarca (a magia não repete alvo).
    await tap(tester, 'Lobo');
    expect(find.text('Alvos selecionados: 0/2'), findsOneWidget);
    await tap(tester, 'Lobo');
    await tap(tester, 'Urso');
    expect(find.text('Alvos selecionados: 2/2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('target-multi-confirm')));
    await tester.pumpAndSettle();
    expect(got, [
      ['a', 'b'],
    ]);
    expect(ctl.targeting, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fragmentos: o mesmo alvo pode ser escolhido mais de uma vez', (tester) async {
    final (_, got) = await table(tester, repeat: true);
    await tap(tester, 'Lobo');
    await tap(tester, 'Lobo');
    expect(find.text('Alvos selecionados: 2/3'), findsOneWidget);
    expect(find.textContaining('×2'), findsOneWidget);
    await tap(tester, 'Urso');
    // Cheio: o quarto não entra.
    await tap(tester, 'Urso');
    expect(find.text('Alvos selecionados: 3/3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('target-multi-confirm')));
    await tester.pumpAndSettle();
    expect(got, [
      ['a', 'a', 'b'],
    ]);
    expect(tester.takeException(), isNull);
  });
}
