import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/rules/shared_stash.dart';
import 'package:hub_augusto_vtt/ui/items/stash_ui.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';

import 'game_data.dart';

/// Pela interface: menu "Dividir entre jogadores" → seletor de quantidade →
/// confirmar (3/3/3 e 2 na origem); cancelar conserva tudo; trocar para
/// combate com o diálogo aberto invalida.
void main() {
  Future<(Character, List<Character>, Map<String, dynamic>, ValueNotifier<TableMode>, BuildContext)> setup(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final dm = Character(id: 'd', name: 'Duda');
    final chars = [dm, Character(id: 'a', name: 'Ana', owner: 'ana'), Character(id: 'b', name: 'Beto', owner: 'beto')];
    dm.inventory.add({'id': 'p', 'name': 'Poção', 'kind': 'consumable', 'qty': 11});
    final campaign = <String, dynamic>{};
    final mode = ValueNotifier(TableMode.exploration);
    SharedInventory.current = SharedInventory(
      actor: 'DM',
      isDm: true,
      mode: () => mode.value,
      characters: () => chars,
      campaign: () => campaign,
      engine: e,
      submit: (op) async {
        final r = applyStashOp(
            StashContext(characters: chars, campaign: campaign, mode: mode.value.name, isEquippable: e.isEquippable, unequip: (_, _) {}),
            op);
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
    return (dm, chars, campaign, mode, ctx);
  }

  int qty(Character c) => c.inventory.fold(0, (a, i) => a + qtyOf(i));

  testWidgets('dividir 11 entre três: 3 em cada e 2 na origem', (tester) async {
    final (dm, chars, campaign, _, ctx) = await setup(tester);
    final sh = SharedInventory.current!;
    final run = runItemTransfer(ctx, shared: sh, from: dm, item: dm.inventory.single, action: 'distribute');
    await tester.pumpAndSettle();
    // Dois jogadores marcados: 5 e 5, resto 1. Com o baú não há 3º destino
    // aqui, então edita para 3/3 e manda 3 ao baú depois.
    expect(find.text('Dividir entre jogadores'), findsOneWidget);
    expect(find.textContaining('Disponível: 11'), findsOneWidget);
    expect(find.text('5'), findsNWidgets(2));
    await tester.enterText(find.byKey(const ValueKey('qty-0')), '3');
    await tester.enterText(find.byKey(const ValueKey('qty-1')), '3');
    await tester.pump();
    expect(find.textContaining('depois: 5'), findsOneWidget);
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    await run;
    expect(qty(dm), 5);
    expect(qty(chars[1]), 3);
    expect(qty(chars[2]), 3);
    // Mais 3 ao baú pelo menu "Enviar ao baú".
    final run2 = runItemTransfer(ctx, shared: sh, from: dm, item: dm.inventory.single, action: 'stash');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('qty-0')), '3');
    await tester.pump();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    await run2;
    expect(qty(dm), 2);
    expect((stashOf(campaign)['items'] as List).cast<Map<String, dynamic>>().single['qty'], 3);
  });

  testWidgets('cancelar conserva 11; combate com o diálogo aberto invalida', (tester) async {
    final (dm, chars, _, mode, ctx) = await setup(tester);
    final sh = SharedInventory.current!;
    final run = runItemTransfer(ctx, shared: sh, from: dm, item: dm.inventory.single, action: 'distribute');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await run;
    expect(qty(dm), 11);
    expect(dm.invRev, 0);

    final run2 = runItemTransfer(ctx, shared: sh, from: dm, item: dm.inventory.single, action: 'give');
    await tester.pumpAndSettle();
    mode.value = TableMode.combat; // o mestre avança para combate
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    await run2;
    expect(qty(dm), 11);
    expect(qty(chars[1]), 0);
    expect(find.textContaining('Só na exploração'), findsOneWidget);
  });
}
