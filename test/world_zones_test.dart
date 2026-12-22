import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/ui/world/shapes.dart';
import 'package:hub_augusto_vtt/ui/world/world_map.dart';
import 'package:hub_augusto_vtt/ui/world/world_panel.dart';
import 'package:hub_augusto_vtt/ui/world/zones.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Zonas do mapa-mundi: mapas dentro de zonas, ícones, pontos de interesse.
void main() {
  Map<String, dynamic> campaign() => <String, dynamic>{
        'world': <String, dynamic>{
          'image': 'mundo.png',
          'regions': [
            {
              'id': 'z1',
              'name': 'Reino',
              'icon': 'crown',
              'image': 'reino.png',
              'points': [[0.1, 0.1], [0.5, 0.1], [0.5, 0.5], [0.1, 0.5]],
              'regions': [
                {'id': 'z11', 'name': 'Capital', 'image': 'capital.png', 'points': [[0.2, 0.2], [0.4, 0.2], [0.4, 0.4]]},
              ],
              'pois': [
                {'id': 'p1', 'name': 'Torre', 'icon': 'castle', 'description': 'Uma torre velha.', 'x': 0.7, 'y': 0.7},
              ],
            },
            {'id': 'z2', 'name': 'Bosque', 'icon': 'forest', 'description': 'Árvores antigas.', 'points': [[0.6, 0.6], [0.9, 0.6], [0.9, 0.9], [0.6, 0.9]]},
          ],
        },
      };

  test('caminho dos mapas, imagens aninhadas e caminho inválido', () {
    final w = WorldState(campaign());
    expect(nodeAt(w.data, ['z1'])['name'], 'Reino');
    expect(nodeAt(w.data, ['z1', 'z11'])['name'], 'Capital');
    // Zona sem mapa não abre: fica no mapa de cima.
    expect(validPath(w.data, ['z2']), isEmpty);
    expect(validPath(w.data, ['z1', 'nada']), ['z1']);
    expect(w.assetPaths, containsAll(['mundo.png', 'reino.png', 'capital.png']));
  });

  test('zona desenhada com retângulo no espaço da imagem', () {
    final zones = <Map<String, dynamic>>[];
    final set = ShapeSet(zones, zoneSpace(const Size(1000, 500)));
    expect(set.space, const Size(2400, 1200));
    final z = <String, dynamic>{'id': 'n', 'name': 'Nova', 'points': <List<double>>[]};
    zones.add(z);
    shapeTool.value = 'rect';
    shapeSnap.value = false;
    expect(set.addPoint(z, const Offset(0.1, 0.1)), isFalse);
    expect(set.addPoint(z, const Offset(0.3, 0.4)), isTrue);
    expect(set.points(z).length, 4);
    expect(set.at(set.px(0.2, 0.2))?['id'], 'n');
    shapeTool.value = 'poly';
    shapeSnap.value = true;
  });

  Future<void> pumpView(WidgetTester tester, WorldState w, List<String> path, {ValueChanged<List<String>>? onPath}) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: WorldMapView(world: w, stars: false, isDm: false, onChanged: () {}, path: path, onPath: onPath),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('dois cliques: zona com mapa entra nele; sem mapa mostra a descrição', (tester) async {
    final w = WorldState(campaign());
    List<String>? opened;
    await pumpView(tester, w, const [], onPath: (p) => opened = p);
    expect(tester.takeException(), isNull);
    final space = tester.getRect(find.byKey(const ValueKey('zone-space')));
    Future<void> doubleTap(double x, double y) async {
      final at = space.topLeft + Offset(x * space.width, y * space.height);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 400));
    }

    await doubleTap(0.3, 0.3);
    expect(opened, ['z1']);
    await doubleTap(0.75, 0.75);
    expect(find.text('Árvores antigas.'), findsOneWidget);
    await tester.tap(find.text('Fechar'));
    await tester.pump(const Duration(milliseconds: 400));

    // Hierarquia compacta: abre a árvore e navega para a sub-zona com mapa.
    await tester.tap(find.byKey(const ValueKey('zone-tree-toggle')));
    await tester.pump();
    expect(find.byKey(const ValueKey('zone-tree-z11')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('zone-tree-z11')));
    await tester.pump();
    expect(opened, ['z1', 'z11']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dentro da zona: pontos de interesse e caminho', (tester) async {
    final w = WorldState(campaign());
    List<String>? opened;
    await pumpView(tester, w, const ['z1'], onPath: (p) => opened = p);
    expect(find.text('Reino'), findsWidgets); // no caminho "Mundo › Reino"
    expect(find.byKey(const ValueKey('poi-p1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('poi-p1')));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(const ValueKey('poi-p1')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Uma torre velha.'), findsOneWidget);
    await tester.tap(find.text('Fechar'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('zone-crumb-0')));
    expect(opened, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('painel do mestre: nova zona, ícone e novo ponto', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final w = WorldState(campaign());
    String? sel;
    String? drawing;
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget panel() => AppSettingsScope(
          settings: settings,
          child: MaterialApp(
            theme: buildHubTheme(),
            home: Scaffold(
              body: WorldPanel(
                world: w,
                stars: false,
                viewing: true,
                onView: (_) {},
                selectedId: sel,
                onSelect: (id) => sel = id,
                drawingRegion: drawing,
                onDraw: (id) => drawing = id,
                onChanged: () {},
                path: const ['z1'],
              ),
            ),
          ),
        );
    await tester.pumpWidget(panel());
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('zone-new')));
    await tester.pump();
    final zones = nodeList(nodeAt(w.data, ['z1']), 'regions');
    expect(zones.length, 2);
    expect(drawing, zones.last['id']);
    await tester.pumpWidget(panel());
    await tester.ensureVisible(find.byKey(const ValueKey('zone-icon-mountain')));
    await tester.tap(find.byKey(const ValueKey('zone-icon-mountain')));
    expect(zones.last['icon'], 'mountain');
    await tester.ensureVisible(find.byKey(const ValueKey('poi-new')));
    await tester.tap(find.byKey(const ValueKey('poi-new')));
    await tester.pump();
    expect(nodeList(nodeAt(w.data, ['z1']), 'pois').length, 2);
    expect(drawing, startsWith('poi:'));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('jogador: desce além do mestre, mas não sobe acima dele', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final w = WorldState(campaign());
    List<String>? opened;
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: WorldMapView(
              world: w, stars: false, isDm: false, onChanged: () {}, path: const ['z1', 'z11'], floor: const ['z1'], onPath: (p) => opened = p),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    // Mundo (acima do mestre): não abre. Reino (onde o mestre está): abre.
    await tester.tap(find.byKey(const ValueKey('zone-crumb-0')));
    expect(opened, isNull);
    await tester.tap(find.byKey(const ValueKey('zone-crumb-1')));
    expect(opened, ['z1']);
    await tester.pumpWidget(const SizedBox());
  });

}
