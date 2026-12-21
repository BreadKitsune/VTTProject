import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/ui/world/star_extras.dart';
import 'package:hub_augusto_vtt/ui/world/world_map.dart';
import 'package:hub_augusto_vtt/ui/world/world_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Map<String, dynamic> campaign() => <String, dynamic>{
        'world': <String, dynamic>{
          'planets': <Map<String, dynamic>>[
            {'id': 'p1', 'kind': 'planet', 'name': 'Absalom', 'x': 0.3, 'y': 0.3, 'size': 22, 'seed': 5, 'ring': true, 'belt': true,
              'moons': [{'primary': 0xFF9E9E9E, 'secondary': 0xFF6B4F34, 'seed': 9}]},
            {'id': 'p2', 'kind': 'planet', 'name': 'Akiton', 'x': 0.8, 'y': 0.8, 'size': 22, 'seed': 6},
          ],
          'sectors': <Map<String, dynamic>>[
            {'id': 's1', 'name': 'Pacto', 'color': 0xFF5CE1E6, 'description': 'Mundos do Pacto.',
              'points': [[0.1, 0.1], [0.5, 0.1], [0.5, 0.5], [0.1, 0.5]]},
          ],
        },
      };

  test('setor: contém os corpos de dentro; extras aumentam o espaço da prévia', () {
    final w = WorldState(campaign());
    final sec = w.sectors.single;
    expect(sectorBodies(w, sec).map((p) => p['id']), ['p1']);
    expect(sectorAt(w, Offset(0.2 * starSpace.width, 0.2 * starSpace.height))?['id'], 's1');
    expect(sectorAt(w, Offset(0.7 * starSpace.width, 0.7 * starSpace.height)), isNull);
    expect(hasExtras(w.planets[0]), isTrue);
    expect(hasExtras(w.planets[1]), isFalse);
    expect(extrasExtent(w.planets[0]), greaterThan(2.5));
    expect(extrasExtent(w.planets[1]), 1);
  });

  testWidgets('mapa estelar: clique destaca o setor, outro desmarca, dois abrem a lista', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final w = WorldState(campaign());
    String? selected = 'none';
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: WorldMapView(world: w, stars: true, isDm: false, onChanged: () {}, onSelect: (id) => selected = id),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    final space = tester.getRect(find.byKey(const ValueKey('star-space')));
    final inside = space.topLeft + Offset(0.45 * space.width, 0.45 * space.height);
    await tester.tapAt(inside);
    await tester.pump(const Duration(milliseconds: 400));
    expect(selected, 's1');
    await tester.tapAt(inside);
    await tester.pump(const Duration(milliseconds: 400));
    expect(selected, isNull);
    // Dois cliques seguidos: descrição e a lista dos corpos celestes.
    await tester.tapAt(inside);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(inside);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Mundos do Pacto.'), findsOneWidget);
    expect(find.byKey(const ValueKey('sector-body-p1')), findsOneWidget);
    expect(find.byKey(const ValueKey('sector-body-p2')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('painel: luas, anéis e novo setor', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final w = WorldState(campaign());
    final p2 = w.planets[1];
    String? sel = 'p2', drawing;
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => WorldPanel(
              world: w,
              stars: true,
              viewing: true,
              onView: (_) {},
              selectedId: sel,
              onSelect: (id) => setState(() => sel = id),
              drawingRegion: drawing,
              onDraw: (id) => setState(() => drawing = id),
              onChanged: () => setState(() {}),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('moon-plus')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('moon-plus')));
    await tester.pump();
    expect((p2['moons'] as List).length, 2);
    await tester.tap(find.byKey(const ValueKey('moon-minus')));
    await tester.pump();
    expect((p2['moons'] as List).length, 1);
    await tester.tap(find.byKey(const ValueKey('extra-ring')));
    await tester.pump();
    expect(p2['ring'], isTrue);
    expect(p2['ringColor'], isNotNull);
    await tester.ensureVisible(find.byKey(const ValueKey('sector-new')));
    await tester.tap(find.byKey(const ValueKey('sector-new')));
    await tester.pump();
    expect(w.sectors.length, 2);
    expect(drawing, w.sectors.last['id']);
    expect(sel, w.sectors.last['id']);
    await tester.pumpWidget(const SizedBox());
  });

  Offset px(double x, double y) => Offset(x * starSpace.width, y * starSpace.height);

  test('setores: formas de dois cliques viram contorno fechado', () {
    final w = WorldState(campaign());
    for (final tool in const ['rect', 'circle', 'semi']) {
      final x = <String, dynamic>{'id': tool, 'name': tool, 'points': <List<double>>[]};
      w.sectors.add(x);
      sectorTool.value = tool;
      sectorSnap.value = false;
      expect(addSectorPoint(w, x, const Offset(0.8, 0.2)), isFalse);
      expect(addSectorPoint(w, x, const Offset(0.9, 0.3)), isTrue);
      expect(sectorPoints(x).length, tool == 'rect' ? 4 : greaterThan(20));
      w.sectors.remove(x);
    }
    // Semicírculo: centro fora do arco, topo dentro.
    final semi = sectorShape('semi', px(0.5, 0.5), px(0.5, 0.3));
    final path = Path()..addPolygon(semi, true);
    expect(path.contains(px(0.5, 0.35)), isTrue);
    expect(path.contains(px(0.5, 0.6)), isFalse);
    sectorTool.value = 'poly';
    sectorSnap.value = true;
  });

  test('setores: ímã gruda no canto do vizinho e segue a borda dele', () {
    final w = WorldState(campaign());
    final x = <String, dynamic>{'id': 'n', 'name': 'Novo', 'points': <List<double>>[]};
    w.sectors.add(x);
    sectorTool.value = 'poly';
    // Perto do canto (0.5, 0.1) do Pacto: encaixa nele.
    // 1º toque perto do canto só destaca; o 2º confirma.
    addSectorPoint(w, x, const Offset(0.505, 0.105));
    expect(sectorPoints(x), isEmpty);
    expect(sectorArmed.value, px(0.5, 0.1));
    addSectorPoint(w, x, const Offset(0.505, 0.105));
    expect(sectorPoints(x).single, px(0.5, 0.1));
    // Canto (0.1, 0.5): o caminho segue a borda pelo canto (0.1, 0.1) ou (0.5, 0.5).
    // Com o mouse em cima, o canto já vem destacado: um clique basta.
    hoverSector(w, 'n', px(0.1, 0.5));
    addSectorPoint(w, x, const Offset(0.1, 0.5));
    expect(sectorPoints(x).length, 3);
    hoverSector(w, 'n', null);
  });

  test('setores sobrepostos: novo corta, anterior corta ou remove', () {
    Map<String, dynamic> inner() => <String, dynamic>{
          'id': 'n',
          'name': 'Novo',
          'points': [[0.2, 0.2], [0.3, 0.2], [0.3, 0.3], [0.2, 0.3]],
        };
    var w = WorldState(campaign());
    var x = inner();
    w.sectors.add(x);
    final old = w.sectors.first;
    applySectorOverlap(w, x, [old], 'new');
    expect(sectorContains(old, px(0.25, 0.25)), isFalse); // furo no anterior
    expect(sectorContains(old, px(0.4, 0.4)), isTrue);
    expect(sectorAt(w, px(0.25, 0.25))?['id'], 'n');

    w = WorldState(campaign());
    x = inner();
    w.sectors.add(x);
    applySectorOverlap(w, x, [w.sectors.first], 'old');
    expect(w.sectors.contains(x), isFalse); // ficou sem área: sai

    w = WorldState(campaign());
    x = inner();
    w.sectors.add(x);
    applySectorOverlap(w, x, [w.sectors.first], 'remove');
    expect(w.sectors.length, 1);
  });

  test('setor cortado: os cantos seguem a borda nova e o nome fica dentro', () {
    final w = WorldState(campaign());
    final old = w.sectors.first; // quadrado 0.1..0.5
    final bite = <String, dynamic>{'id': 'b', 'name': 'Mordida', 'points': [[0.3, 0.2], [0.6, 0.2], [0.6, 0.4], [0.3, 0.4]]};
    w.sectors.add(bite);
    applySectorOverlap(w, bite, [old], 'new');
    expect(old['cut'], isNull); // virou contorno de verdade
    final pts = sectorPoints(old);
    expect(pts.length, 8); // 4 cantos + 2 da mordida + 2 cruzamentos
    expect(pts.any((p) => (p - px(0.3, 0.2)).distance < 0.01), isTrue);
    expect(pts.any((p) => (p - px(0.5, 0.2)).distance < 0.01), isTrue);
    expect(sectorContains(old, px(0.4, 0.3)), isFalse);
    expect(sectorContains(old, px(0.2, 0.3)), isTrue);
    final path = sectorPath(old)!;
    expect(path.contains(sectorLabelPoint(old, path)), isTrue);
  });
}
