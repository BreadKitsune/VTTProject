import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/rest_rules.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/core/l10n.dart';
import 'package:hub_augusto_vtt/ui/rest_ui.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/sheet/inventory_grid.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'game_data.dart';

/// Descansos: suprimentos, quem está presente e o que cada tipo recupera.
void main() {
  final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));

  Character hero(String name, String owner, {int supplies = 0}) {
    final c = e.createCharacter(name: name, owner: owner, classId: 'fighter')
      ..level = 3
      ..scores['con'] = 2;
    if (supplies > 0) c.inventory.add({'id': 'sup-$name', 'name': 'Suprimentos', 'tags': ['supplies'], 'qty': supplies});
    c.hp = 1;
    c.slotsUsed['1'] = 2;
    return c;
  }

  test('só descansam personagens de jogadores que estão no jogo', () {
    final ana = hero('Tora', 'Ana'), beto = hero('Kel', 'Beto'), npc = hero('Guarda', 'DM'), solto = hero('Solto', '');
    expect(restParticipants([ana, beto, npc, solto], {'Ana'}), [ana]);
  });

  test('descanso com suprimentos: quem tem gasta 1 e cura; quem não tem fica sem', () {
    final ana = hero('Tora', 'Ana', supplies: 1), beto = hero('Kel', 'Beto');
    e.setConditionValue(ana, 'fatigued', 1);
    e.setConditionValue(ana, 'drained', 2);
    final out = performRest(e, [ana, beto], RestKind.supplies);
    expect(out.rested.single.$1, ana);
    expect(out.rested.single.$2, 2 * 3, reason: 'Con 2 × nível 3');
    expect(out.rested.single.$3, isTrue);
    expect(out.noSupplies, [beto]);
    expect(suppliesOf(ana), 0);
    expect(ana.inventory.any(isSupplies), isFalse, reason: 'pacote vazio some');
    expect(ana.slotsUsed, isEmpty);
    expect(e.conditionValue(ana, 'fatigued'), 0);
    expect(e.conditionValue(ana, 'drained'), 1);
    expect(beto.hp, 1);
    expect(beto.slotsUsed['1'], 2);
    expect(anyoneHasSupplies([beto]), isFalse);
  });

  test('sem suprimentos e supremo', () {
    final ana = hero('Tora', 'Ana', supplies: 3);
    performRest(e, [ana], RestKind.free);
    expect(suppliesOf(ana), 3);
    expect(ana.hp, 7);
    e.setConditionValue(ana, 'frightened', 2);
    e.setConditionValue(ana, 'wounded', 1);
    performRest(e, [ana], RestKind.supreme);
    expect(ana.hp, e.maxHp(ana));
    expect(e.conditionValue(ana, 'frightened'), 0);
    expect(e.conditionValue(ana, 'wounded'), 0);
    expect(suppliesOf(ana), 3);
  });

  testWidgets('pedido de descanso na tela: jogador entra, mestre aceita', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    bool? joined;
    var accepted = false;
    Future<void> pump({required bool dm, required String me}) => tester.pumpWidget(AppSettingsScope(
          settings: settings,
          child: MaterialApp(
            theme: buildHubTheme(),
            home: Scaffold(
              body: Center(
                child: RestBanner(
                  requests: const ['Ana', 'Beto'],
                  present: const ['Ana', 'Beto', 'Caio'],
                  isDm: dm,
                  me: me,
                  onJoin: (v) => joined = v,
                  onAccept: () => accepted = true,
                  onReject: () {},
                ),
              ),
            ),
          ),
        ));
    await pump(dm: false, me: 'Caio');
    expect(find.text('Ana e Beto querem descansar (2 de 3 jogadores na mesa).'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rest-join')));
    expect(joined, isTrue);
    await pump(dm: false, me: 'Ana');
    await tester.tap(find.byKey(const ValueKey('rest-leave')));
    expect(joined, isFalse);
    await pump(dm: true, me: 'DM');
    await tester.tap(find.byKey(const ValueKey('rest-accept')));
    expect(accepted, isTrue);
  });

  testWidgets('item do mestre recupera recursos ao ser consumido', (tester) async {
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
    final ana = hero('Tora', 'Ana');
    final potion = {'id': 'p', 'name': 'Elixir', 'kind': 'consumable', 'qty': 1, 'use': {'restore': 'spells'}};
    ana.inventory.add(potion);
    applyItemUse(s, e, ana, potion);
    expect(ana.slotsUsed, isEmpty);
    expect(ana.hp, 1, reason: 'só espaços/foco/usos');
    expect(ana.inventory.contains(potion), isFalse);
    final bed = {'id': 'b', 'name': 'Saco mágico', 'kind': 'consumable', 'qty': 2, 'use': {'restore': 'rest'}};
    ana.inventory.add(bed);
    applyItemUse(s, e, ana, bed);
    expect(ana.hp, 7);
    expect(bed['qty'], 1);
  });

  for (final dm in [false, true]) {
    testWidgets('jogador não recupera à mão (mestre: ${dm ? 'pode' : 'não'})', (tester) async {
      SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
      final settings = await AppSettings.load();
      final caster = e.classes.firstWhere((c) => c['id'] == 'wizard');
      final c = e.createCharacter(name: 'Mago', owner: 'Ana', classId: caster['id'] as String)..level = 3;
      c.slotsUsed['1'] = 1;
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
              isDm: dm,
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('Cura'), dm ? findsWidgets : findsNothing);
      await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Magias')));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Descanso longo'), dm ? findsOneWidget : findsNothing);
    });
  }

  test('descanso curto: +1 foco, usos por minuto voltam, amedrontado acaba; PV e espaços não', () {
    final c = hero('Lia', 'Ana');
    c.slotsUsed['focus'] = 2;
    c.slotsUsed['freq10:arrancada'] = 1;
    c.slotsUsed['freq:vez_por_dia'] = 1;
    e.setConditionValue(c, 'frightened', 2);
    final out = performShortRest(e, c);
    expect(out.focus, 1);
    expect(out.uses, 1);
    expect(out.cleared, ['frightened']);
    expect(c.slotsUsed['focus'], 1);
    expect(c.slotsUsed['freq:vez_por_dia'], 1);
    expect(c.slotsUsed['1'], 2);
    expect(c.hp, 1);
    expect(e.conditionValue(c, 'frightened'), 0);
    expect(performShortRest(e, c).focus, 1);
    expect(performShortRest(e, c).anything, isFalse);
  });

  test('frequência por minuto fica nos usos do descanso curto', () {
    final c = hero('Rui', 'Ana');
    const a = {'frequency': {'times': 1, 'per': 'minute'}};
    e.useFrequency(c, a, 'x');
    expect(e.frequencyLeft(c, a, 'x'), 0);
    performShortRest(e, c);
    expect(e.frequencyLeft(c, a, 'x'), 1);
  });

  test('descanso longo zera os usos por descanso dos itens', () {
    final c = hero('Bia', 'Ana');
    c.inventory.add({'id': 'anel', 'name': 'Anel', 'usesSpent': {'Luz': 1}});
    e.rest(c, long: true);
    expect(c.inventory.last.containsKey('usesSpent'), isFalse);
  });
}
