import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/platform.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/ui/campaign_screen.dart';
import 'package:hub_augusto_vtt/ui/hotbar/move_mode_bar.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

/// 1.13.3.0 (José, 30/12): interface de celular.
void main() {
  setUp(() => debugPhoneLayout = true);
  tearDown(() => debugPhoneLayout = false);

  Future<void> open(WidgetTester tester, {required Size size}) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final system = GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e');
    final dir = Directory.systemTemp.createTempSync('phone_test');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final e = RulesEngine(system);
    final save = SaveGame.create(system, 'Mesa de teste com nome comprido');
    save.campaign['characters'] = [e.createCharacter(name: 'Valeros Espada-Longa da Silva', classId: 'fighter', owner: 'Ana').toJson()];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: CampaignScreen(save: save, system: system, saves: SaveRepository(folder: dir))),
    ));
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('celular: mesa sem cabeçalho; engrenagem abre e fecha a barra lateral', (tester) async {
    await open(tester, size: const Size(820, 360));
    expect(find.byKey(const ValueKey('side-sheets')), findsNothing);
    expect(find.textContaining('Mesa de teste'), findsNothing);
    expect(find.byKey(const ValueKey('table-zoom-in')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('phone-gear')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('side-sheets')), findsOneWidget);
    expect(find.textContaining('Mesa de teste'), findsOneWidget);
    // Painel de fichas abre ao lado, sem estourar.
    await tester.tap(find.byKey(const ValueKey('side-sheets')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('phone-panel')), findsOneWidget);
    // Mestre no celular: peão ao lado dos três pontos para pôr o token no mapa.
    expect(find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('sheet-pawn-')), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Fichas em tela cheia (deitado): fecha pelo X do painel.
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('phone-panel')), matching: find.byIcon(Icons.close)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('phone-gear')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('side-sheets')), findsNothing);
  });

  testWidgets('celular: toque no peão e depois no mapa põe o token em branco', (tester) async {
    await open(tester, size: const Size(820, 360));
    await tester.tap(find.byKey(const ValueKey('phone-gear')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.ensureVisible(find.byKey(const ValueKey('side-pawn')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('side-pawn')));
    await tester.pump(const Duration(milliseconds: 200));
    // A barra fecha e o aviso pede o toque no mapa.
    expect(find.byKey(const ValueKey('side-sheets')), findsNothing);
    expect(find.byKey(const ValueKey('placing-banner')), findsOneWidget);
    await tester.tapAt(const Offset(410, 250));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('placing-banner')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('celular em pé (giro manual): barra, painel e ficha cabem', (tester) async {
    await open(tester, size: const Size(423, 900));
    await tester.tap(find.byKey(const ValueKey('phone-gear')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('side-sheets')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    // Abre a ficha pelo menu ⋮ (no celular, "Abrir" fica lá).
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Abrir ficha').last);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(tester.takeException(), isNull);
    // A ficha abriu com as abas em ícones.
    expect(find.byKey(const ValueKey('sheet-tab-sheet.tab.general')), findsOneWidget);
  });

  testWidgets('celular: zoom pelos botões não quebra', (tester) async {
    await open(tester, size: const Size(820, 360));
    await tester.tap(find.byKey(const ValueKey('table-zoom-in')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('table-zoom-out')));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('roda de modos de movimento devolve o modo tocado', (tester) async {
    MoveModeButton.animate = false;
    String? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => got = await showMoveModeWheel(context, modes: const ['walk', 'fly', 'swim'], current: 'walk', spent: (_) => 0, tip: (m) => m),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wheel-mode-fly')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('wheel-mode-fly')));
    await tester.pumpAndSettle();
    expect(got, 'fly');
  });
}
