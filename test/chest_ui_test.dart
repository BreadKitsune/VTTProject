import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/items/item_compendium.dart';
import 'package:hub_augusto_vtt/rules/shared_stash.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/items/chest_ui.dart';
import 'package:hub_augusto_vtt/ui/items/stash_ui.dart';
import 'package:hub_augusto_vtt/ui/table/table_controller.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';

import 'game_data.dart';

/// Abre o baú do mapa como jogador (perto e longe) e como mestre, em tela de
/// computador e de celular, sem erros de layout.
void main() {
  Future<(TableController, SharedInventory, BuildContext)> setup(WidgetTester tester, {required bool dm, required bool near}) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final ana = Character(id: 'a', name: 'Ana', owner: 'ana')..inventory.add({'id': 'p', 'name': 'Poção', 'kind': 'consumable', 'qty': 2});
    final chars = [ana];
    final campaign = <String, dynamic>{
      'maps': [
        TableMap(id: 'm1', name: 'Mapa', chests: [
          ChestObj(id: 'c1', tile: objectCatalog.first.id, x: 5, y: 5, items: [
            {'id': 'i', 'name': 'Corda', 'kind': 'gear', 'qty': 1, 'cell': 3},
          ]),
        ], tokens: [
          MapToken(id: 't', name: 'Ana', x: near ? 4 : 0, y: near ? 5 : 0, characterId: 'a'),
        ]).toJson(),
      ],
    };
    final table = TableController(campaign, onSaved: () {});
    ChestObj? chest(String m, String c) => table.maps.where((x) => x.id == m).firstOrNull?.chests.where((x) => x.id == c).firstOrNull;
    bool reach(String by, String m, String c) {
      final map = table.maps.firstWhere((x) => x.id == m);
      final ch = chest(m, c);
      return ch != null && map.tokens.any((t) => chars.any((x) => x.id == t.characterId && x.owner == by) && map.nearChest(ch, t));
    }

    final sh = SharedInventory(
      actor: dm ? 'DM' : 'ana',
      isDm: dm,
      mode: () => TableMode.combat,
      characters: () => chars,
      campaign: () => campaign,
      engine: e,
      chest: chest,
      reach: reach,
      submit: (op) async {
        final r = applyStashOp(
            StashContext(
                characters: chars, campaign: campaign, mode: 'combat', isEquippable: e.isEquippable, unequip: (_, _) {}, chest: chest, reach: reach),
            op);
        if (r.ok) table.save();
        return r.ok ? null : r.error;
      },
    );
    late BuildContext ctx;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox.expand();
        })),
      ),
    ));
    return (table, sh, ctx);
  }

  for (final size in [const Size(1400, 900), const Size(400, 780), const Size(800, 600)]) {
    testWidgets('jogador perto vê o baú e a própria mochila ($size)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (table, sh, ctx) = await setup(tester, dm: false, near: true);
      showChestDialog(ctx, shared: sh, table: table, mapId: 'm1', chestId: 'c1');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Baú de madeira'), findsOneWidget);
      expect(find.text('1/16 espaços'), findsOneWidget);
      expect(find.text('Chegue corpo a corpo do baú com um token seu para abrir.'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('jogador longe recebe o aviso de alcance', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (table, sh, ctx) = await setup(tester, dm: false, near: false);
    showChestDialog(ctx, shared: sh, table: table, mapId: 'm1', chestId: 'c1');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Chegue corpo a corpo do baú com um token seu para abrir.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mestre vê as ferramentas e o menu de geradores', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (table, sh, ctx) = await setup(tester, dm: true, near: false);
    showChestDialog(ctx, shared: sh, table: table, mapId: 'm1', chestId: 'c1');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Gerar conteúdo'), findsOneWidget);
    await tester.tap(find.text('Gerar conteúdo'));
    await tester.pump(const Duration(milliseconds: 400));
    for (final t in ['Recompensa por nível', 'Valor médio', 'Compra a partir de um valor', 'Totalmente aleatório']) {
      expect(find.text(t), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('mestre abre a lista de itens com filtros ao lado e adiciona', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (table, sh, ctx) = await setup(tester, dm: true, near: false);
    showChestDialog(ctx, shared: sh, table: table, mapId: 'm1', chestId: 'c1');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('chest-items')), findsNothing);
    await tester.runAsync(() => ItemCatalog.load(sh.engine.system.id));
    await tester.tap(find.byKey(const ValueKey('chest-add-items')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400)); // catálogo do cache
    expect(find.byKey(const ValueKey('chest-items')), findsOneWidget);
    expect(find.byType(RangeSlider), findsOneWidget); // filtro de nível
    expect(find.textContaining('{en:'), findsNothing); // nomes legíveis
    final add = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('itemc-add-'));
    expect(add, findsWidgets);
    final before = table.maps.first.chests.first.items.length;
    await tester.tap(add.first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(table.maps.first.chests.first.items.length, before + 1);
    expect(tester.takeException(), isNull);
  });
}
