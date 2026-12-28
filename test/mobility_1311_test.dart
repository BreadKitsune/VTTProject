import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/table/map_generator.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/ui/hotbar/action_tooltip.dart';
import 'package:hub_augusto_vtt/ui/table/grid_pick.dart';
import 'package:hub_augusto_vtt/ui/hotbar/game_hotbar.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

void main() {
  const c = TableMap.cell;

  test('voo passa por cima de muros baixos e não dos que vão até o teto', () {
    final m = TableMap(id: 'm', name: 'm', width: 8, height: 8);
    // Muro vertical entre as colunas 2 e 3.
    final w = WallLine(id: 'w', tile: 'wall/stone_brick', pts: const [Offset(3 * c, 0), Offset(3 * c, 8 * c)]);
    m.walls.add(w);
    m.layersChanged();
    expect(m.pathClear(1, 4, 5, 4), isFalse);
    expect(m.pathClear(1, 4, 5, 4, fly: true), isTrue);
    w.blocksFly = true;
    m.walls
      ..clear()
      ..add(w);
    m.layersChanged();
    expect(m.pathClear(1, 4, 5, 4, fly: true), isFalse);
    expect(WallLine.fromJson(w.toJson()).blocksFly, isTrue);
  });

  test('troncos: voo e escavação passam', () {
    final m = TableMap(id: 'm', name: 'm', width: 8, height: 8);
    m.trees.add(TreeObj(id: 't', x: 3, y: 4));
    m.layersChanged();
    expect(m.canEnter(3, 4), isFalse);
    expect(m.canEnter(3, 4, fly: true), isTrue);
    expect(m.canEnter(3, 4, burrow: true), isTrue);
  });

  test('geração: cavernas e masmorras barram o voo; a cidade não', () {
    for (final (mode, blocks) in [('caverna', true), ('masmorra', true), ('cidade', false)]) {
      final m = TableMap(id: 'm', name: 'm', width: 40, height: 30);
      generateMap(m, mode, seed: 2);
      expect(m.walls, isNotEmpty, reason: mode);
      expect(m.walls.every((w) => w.blocksFly == blocks), isTrue, reason: mode);
    }
  });

  test('grid desenhado: casas cortadas pela borda da imagem ficam bloqueadas', () {
    for (final centered in [true, false]) {
      final m = TableMap(id: 'm', name: 'm', width: 12, height: 12);
      // Imagem de 500 px com quadrados de 50 px começando em 20 px.
      m.background = MapBackground(path: 'x.png', imgW: 500, imgH: 500);
      m.calibrateBackground(const Rect.fromLTWH(20, 20, 50, 50), centered: centered);
      final b = m.background!;
      expect(b.cut, isTrue);
      expect(b.sx * 50, closeTo(c, 0.01));
      // O quadrado desenhado vira exatamente uma casa do grid.
      final left = b.x + 20 * b.sx, top = b.y + 20 * b.sy;
      expect((left / c - (left / c).round()).abs(), lessThan(0.001));
      expect((top / c - (top / c).round()).abs(), lessThan(0.001));
      // A grade cobre a imagem inteira e o canto dela fica na primeira casa.
      expect(b.x, inInclusiveRange(-c, 0.5));
      expect(m.width * c, greaterThanOrEqualTo(b.x + b.w - 0.01));
      expect(m.height * c, greaterThanOrEqualTo(b.y + b.h - 0.01));
      // Casa fora da imagem (ou cortada) não entra; casa inteira dentro entra.
      final inside = m.cellAt(Offset(b.x + c * 2.5, b.y + c * 2.5));
      expect(m.canEnter(inside.x, inside.y), isTrue);
      expect(m.cutCells, isNotEmpty);
      for (final k in m.cutCells) {
        expect(m.canEnter(k % m.width, k ~/ m.width, fly: true, translucent: true), isFalse);
      }
      expect(MapBackground.fromJson(b.toJson())!.cut, isTrue);
    }
  });

  testWidgets('hotbar no celular: ocultar, tela cheia e voltar; escalada com o deslocamento normal', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final Character ch = e.createCharacter(name: 'Valeros', classId: 'fighter');
    tester.view.physicalSize = const Size(420, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final full = <bool>[];
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: StatefulBuilder(builder: (context, setOuter) => Column(children: [
            const Expanded(child: SizedBox()),
            Flexible(
              flex: full.isNotEmpty && full.last ? 1000 : 0,
              fit: FlexFit.tight,
              child: GameHotbar(
                engine: e,
                character: ch,
                mode: TableMode.combat,
                collapsible: true,
                onFullScreen: (v) => setOuter(() => full.add(v)),
                onChanged: () {},
                onLog: (_) {},
                onEndTurn: () {},
              ),
            ),
          ])),
        ),
      ),
    ));
    await tester.pump();
    // Começa oculta no celular.
    expect(find.byKey(const ValueKey('bar-full')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('bar-toggle')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('bar-full')));
    await tester.pump();
    await tester.pump();
    expect(full, [true]);
    expect(find.byKey(const ValueKey('bar-full-scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Escalada não é botão (1.13.2.0): é automática para quem tem escalada.
    expect(find.byKey(const ValueKey('hotbar-mode-climb')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('bar-full')));
    await tester.pump();
    expect(full, [true, false]);
    await tester.tap(find.byKey(const ValueKey('bar-toggle')));
    await tester.pump();
    expect(find.byKey(const ValueKey('bar-full')), findsNothing);
  });

  test('pop-up: faixa de dano dos dados', () {
    expect(diceRange('2d6'), (2, 12));
    expect(diceRange('1d8+4 piercing'), (5, 12));
    expect(diceRange('2d6+1d4-1'), (2, 15));
    expect(diceRange('5'), isNull);
  });

  testWidgets('computador: passar o mouse na ação mostra o cartão', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final Character ch = e.createCharacter(name: 'Valeros', classId: 'fighter');
    var rested = 0;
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
            child: GameHotbar(engine: e, character: ch, mode: TableMode.combat, onChanged: () {}, onLog: (_) {}, onEndTurn: () {}, onRest: () => rested++),
          ),
        ),
      ),
    ));
    await tester.pump();
    final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: Offset.zero);
    addTearDown(g.removePointer);
    await g.moveTo(tester.getCenter(find.byKey(const ValueKey('cap-basic:stride'))));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ActionTooltipCard), findsOneWidget);
    expect(find.text('Caminhar'), findsWidgets);
    // O cartão some ao sair do atalho, mesmo passando por cima dele.
    final card = tester.getCenter(find.byType(ActionTooltipCard));
    await g.moveTo(card);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ActionTooltipCard), findsNothing);
    expect(tester.takeException(), isNull);
    // Todos os atalhos montam o cartão sem erro (ataques, magias, reações...).
    final keys = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('cap-'));
    var n = 0;
    for (final el in keys.evaluate().toList()) {
      final r = el.renderObject as RenderBox?;
      if (r == null || !r.hasSize) continue;
      await g.moveTo(r.localToGlobal(r.size.center(Offset.zero)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      n++;
    }
    expect(n, greaterThan(5));
    // Ações sem efeito na mesa ficam só na ficha.
    expect(find.byKey(const ValueKey('cap-basic:point_out')), findsNothing);
    expect(find.byKey(const ValueKey('cap-basic:sense_motive')), findsNothing);
    expect(ActionManager(e).forCharacter(ch, const HotbarContext(mode: TableMode.combat)).any((x) => x.id == 'basic:point_out'), isTrue);
    // Fogueira ao lado do relógio abre o descanso.
    await tester.tap(find.byKey(const ValueKey('hotbar-rest')));
    expect(rested, 1);
  });

  testWidgets('mestre tira e põe ações na hotbar da ficha', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final Character ch = e.createCharacter(name: 'Valeros', classId: 'fighter');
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
            child: GameHotbar(engine: e, character: ch, mode: TableMode.combat, isDm: true, onChanged: () {}, onLog: (_) {}),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey('cap-basic:point_out')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('hotbar-dm-actions')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('dm-act-basic:point_out')), 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.byKey(const ValueKey('dm-act-basic:point_out')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dm-act-basic:point_out')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('dm-act-basic:stride')), -200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.byKey(const ValueKey('dm-act-basic:stride')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dm-act-basic:stride')));
    await tester.pump();
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cap-basic:point_out')), findsOneWidget);
    expect(find.byKey(const ValueKey('cap-basic:stride')), findsNothing);
    expect(ch.hotbarState['dmShow'], ['basic:point_out']);
    expect(ch.hotbarState['dmHide'], ['basic:stride']);
    expect(tester.takeException(), isNull);
  });

  test('grid invisível: distância em linha reta, escala por pixels e JSON', () {
    final m = TableMap(id: 'm', name: 'm', width: 10, height: 10);
    expect(m.distance(0, 0, 3, 3), 3); // grid comum: diagonal simples
    m.gridless = true;
    expect(m.distance(0, 0, 3, 3), 4); // 4,24 em linha reta
    expect(m.distance(0, 0, 2, 2), 3);
    expect(m.distance(0, 0, 0, 5), 5);
    // Imagem de 600 px; 30 px = 1 m -> uma casa (1,5 m) = 45 px da imagem.
    m.background = MapBackground(path: 'x.png', imgW: 600, imgH: 300);
    expect(setFreeScale(m, '30', '1', 'm'), isTrue);
    expect(m.background!.pxPerSquareX, closeTo(45, 0.001));
    expect(m.width, (600 / 45).ceil());
    // Pixel art: 1 px = 5 pés -> uma casa (5 pés) = 1 px.
    expect(setFreeScale(m, '1', '5', 'ft'), isTrue);
    expect(m.background!.pxPerSquareX, closeTo(1, 0.001));
    expect(setFreeScale(m, '0', '5', 'ft'), isFalse);
    final back = TableMap.fromJson(m.toJson());
    expect(back.gridless, isTrue);
    expect(back.freeUnit, 'ft');
    expect(back.freePx, 1);
    expect(TableMap.fromJson((m..gridless = false).toJson()).gridless, isFalse);
    // Posição livre do token vai e volta no JSON (rede e salvamento).
    final t = MapToken(id: 't', name: 'A', x: 2, y: 3)
      ..ox = 7.25
      ..oy = -12;
    final tb = MapToken.fromJson(t.toJson());
    expect((tb.x, tb.y), (2, 3));
    expect(tb.ox, closeTo(7.3, 0.051));
    expect(tb.oy, -12);
    expect(MapToken.fromJson(MapToken(id: 'u', name: 'B', x: 0, y: 0).toJson()).ox, 0);
  });

  testWidgets('importar: pergunta grid comum ou sem grid e a escala', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final m = TableMap(id: 'm', name: 'm', width: 10, height: 10)..background = MapBackground(path: 'x.png', imgW: 400, imgH: 400);
    bool? free;
    late BuildContext ctx;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      })),
    ));
    final f = askGridMode(ctx).then((v) => free = v);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('grid-mode-free')));
    await tester.pumpAndSettle();
    await f;
    expect(free, isTrue);
    final g = askFreeScale(ctx, m);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('free-px')), '20');
    await tester.enterText(find.byKey(const ValueKey('free-dist')), '1');
    await tester.tap(find.byKey(const ValueKey('free-scale-ok')));
    await tester.pumpAndSettle();
    expect(await g, isTrue);
    expect(m.gridless, isTrue);
    expect(m.background!.pxPerSquareX, closeTo(30, 0.001));
    expect(tester.takeException(), isNull);
  });
}

