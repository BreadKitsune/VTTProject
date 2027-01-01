import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/hotbar/game_hotbar.dart';
import 'package:hub_augusto_vtt/ui/hotbar/hotbar_systems.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';

void main() {
  RulesEngine engine(String id) => RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));

  test('cada sistema tem a sua hotbar (pergaminho no PF2e, console no SF2e)', () {
    expect(hotbarSkinFor('pf2e').id, 'pf2e');
    expect(hotbarSkinFor('sf2e').id, 'sf2e');
    expect(hotbarSkinFor('outro').id, 'hub');
    expect(hotbarSkinFor('sf2e').screen, isNotNull, reason: 'tela antiga com linhas de varredura');
    expect(hotbarSkinFor('pf2e').frame, isNotNull, reason: 'rolos do pergaminho');
  });

  for (final sys in ['pf2e', 'sf2e']) {
    test('$sys: o modo de jogo decide o que aparece', () {
      final e = engine(sys);
      final cls = sys == 'pf2e' ? 'wizard' : 'mystic';
      final Character c = e.createCharacter(name: 'Teste', classId: cls);
      c.inventory.add({'id': 'p1', 'kind': 'consumable', 'name': 'Poção', 'qty': 2, 'use': {'heal': '1d8'}});
      final cantrip = e.allSpells.firstWhere((s) => s['level'] == 0);
      c.spells.add({'id': cantrip['id'], 'prepared': true});
      final caps = ActionManager(e).forCharacter(c, const HotbarContext(mode: TableMode.combat));
      const policy = HotbarModePolicy();
      Set<String> ids(TableMode m) => {for (final x in policy.filter(caps, m)) x.id};
      final combat = ids(TableMode.combat), turns = ids(TableMode.turns), explo = ids(TableMode.exploration);
      // Combate: tudo.
      expect(combat.length, caps.length);
      // Exploração: movimento, furtividade e ataques; sem magias e consumíveis.
      expect(explo, containsAll(['basic:stride', 'basic:hide', 'attack:main']));
      expect(explo.any((x) => x.startsWith('spell:')), isFalse);
      expect(explo.any((x) => x.startsWith('item:')), isFalse);
      expect(explo, isNot(contains('basic:delay')));
      // Turnos: magias sim, consumíveis não.
      expect(caps.any((x) => x.kind == 'spell'), isTrue, reason: 'o personagem de teste conjura');
      expect(turns.any((x) => x.startsWith('spell:')), isTrue);
      expect(turns.any((x) => x.startsWith('item:')), isFalse);
      expect(turns, containsAll(['basic:stride', 'basic:hide']));
      // Mostrar tudo passa por cima.
      expect(policy.filter(caps, TableMode.exploration, showAll: true).length, caps.length);
    });
  }

  testWidgets('hotbar do SF2e na exploração: filtro do modo, mostrar tudo e Esc na sub-aba', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = engine('sf2e');
    final Character c = e.createCharacter(name: 'Navasi', classId: 'soldier');
    c.inventory.add({'id': 'p1', 'kind': 'consumable', 'name': 'Soro', 'qty': 2, 'use': {'heal': '1d8'}});
    tester.view.physicalSize = const Size(1800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: GameHotbar(engine: e, character: c, mode: TableMode.exploration, onChanged: () {}, onLog: (_) {}),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('cap-basic:stride')), findsOneWidget);
    expect(find.byKey(const ValueKey('cap-item:p1')), findsNothing, reason: 'consumível escondido na exploração');
    await tester.tap(find.byKey(const ValueKey('hotbar-mode-all')));
    await tester.pump();
    expect(c.hotbarState['modeAll'], isTrue);
    expect(find.byKey(const ValueKey('cap-item:p1')), findsOneWidget);
    // Sub-aba do consumível: Esc volta sem gastar.
    await tester.tap(find.byKey(const ValueKey('cap-item:p1')));
    await tester.pump();
    if (find.byKey(const ValueKey('subtab-back')).evaluate().isNotEmpty) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const ValueKey('subtab-back')), findsNothing);
    }
    expect(c.inventory.first['qty'], 2);
  });

  testWidgets('exploração: magias e truques numa seção própria (José, 30/12)', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = engine('pf2e');
    final Character c = e.createCharacter(name: 'Druida', classId: 'druid');
    final cantrip = e.allSpells.firstWhere((s) => s['level'] == 0);
    final first = e.allSpells.firstWhere((s) => s['level'] == 1 && s['focus'] != true);
    c.spells..add({'id': cantrip['id'], 'prepared': true})..add({'id': first['id'], 'prepared': true});
    tester.view.physicalSize = const Size(2400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: GameHotbar(engine: e, character: c, mode: TableMode.exploration, onChanged: () {}, onLog: (_) {}))),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('spell-section')), findsOneWidget);
    expect(find.byKey(ValueKey('cap-spell:${cantrip['id']}')), findsOneWidget);
    expect(find.byKey(ValueKey('cap-spell:${first['id']}')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav-spells')));
    await tester.pump();
    expect(find.byKey(ValueKey('cap-spell:${cantrip['id']}')), findsOneWidget);
  });
}
