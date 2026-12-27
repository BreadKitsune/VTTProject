import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/table/draw_hotbar.dart';
import 'package:hub_augusto_vtt/ui/table/map_draw.dart';
import 'package:hub_augusto_vtt/ui/table/table_controller.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';

/// Hotbar de desenho: camadas e ferramentas por ícones, zonas invisíveis e
/// sair do desenho, em tela de computador e de celular.
void main() {
  testWidgets('objetos: o painel de texturas segue a ferramenta (porta, baú, árvore)', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final ctl = TableController({
      'maps': [TableMap(id: 'm1', name: 'Mapa').toJson()],
    }, onSaved: () {})
      ..setLayer(EditLayer.object);
    final draw = MapDrawSession(ctl);
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: DrawHotbar(ctl: ctl, draw: draw))),
      ),
    ));
    Future<void> tap(String key) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    ctl.setShapeTool('door');
    await tester.pumpAndSettle();
    await tap('dh-texture');
    expect(find.byKey(const ValueKey('dh-tex-door/wooden')), findsOneWidget);
    // Baú: só as texturas de baú.
    ctl.setShapeTool('chest');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dh-tex-door/wooden')), findsNothing);
    await tap('dh-obj-chest/steel');
    expect(ctl.chestTile, 'chest/steel');
    expect(ctl.shapeTool, 'chest');
    // Árvore: copa e tronco separados.
    ctl.setShapeTool('treeBrush');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dh-obj-chest/steel')), findsNothing);
    await tap('dh-tree-top-pine_heavy_snow');
    await tap('dh-tree-bottom-oak_ancient');
    expect((ctl.treeTop, ctl.treeBottom), ('pine_heavy_snow', 'oak_ancient'));
    expect(objectTextureName(ctl, true), contains(' / '));
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(1600, 900), Size(390, 800)]) {
    testWidgets('hotbar de desenho troca camada, ferramenta e zona (${size.width.toInt()} px)', (tester) async {
      SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
      final settings = await AppSettings.load();
      final ctl = TableController({
        'maps': [TableMap(id: 'm1', name: 'Mapa').toJson()],
      }, onSaved: () {})
        ..setLayer(EditLayer.floor);
      final draw = MapDrawSession(ctl);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(AppSettingsScope(
        settings: settings,
        child: MaterialApp(
          theme: buildHubTheme(),
          home: Scaffold(
            body: Stack(children: [
              Positioned(right: 8, top: 8, child: ActiveToolBadge(ctl: ctl)),
              Align(alignment: Alignment.bottomCenter, child: DrawHotbar(ctl: ctl, draw: draw)),
            ]),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(ctl.tool, TableTool.draw);

      // Camada Muros: as ferramentas mudam para as de muro.
      await tester.ensureVisible(find.byKey(const ValueKey('dh-layer-wall')));
      await tester.tap(find.byKey(const ValueKey('dh-layer-wall')));
      await tester.pumpAndSettle();
      expect(ctl.layer, EditLayer.wall);
      // As ferramentas ficam num painel próprio (a hotbar só mostra a atual).
      expect(find.byKey(const ValueKey('dh-tool-curve')), findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('dh-tool')));
      await tester.tap(find.byKey(const ValueKey('dh-tool')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dh-tool-curve')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dh-tool-poly')));
      await tester.pumpAndSettle();
      expect(ctl.shapeTool, 'poly');
      // Nome da ferramenta ativa no canto superior direito.
      expect(find.textContaining('Muros · Polígono'), findsOneWidget);

      // Reduzir: o painel some, a ferramenta segue ativa; tocar de novo volta.
      await tester.tap(find.byKey(const ValueKey('dh-panel-min')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dh-panel-tools')), findsNothing);
      expect(ctl.tool, TableTool.draw);
      await tester.tap(find.byKey(const ValueKey('dh-tool')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dh-panel-tools')), findsOneWidget);

      // Texturas num painel próprio.
      await tester.ensureVisible(find.byKey(const ValueKey('dh-texture')));
      await tester.tap(find.byKey(const ValueKey('dh-texture')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dh-panel-textures')), findsOneWidget);

      // X do painel: fecha e volta a só visualizar o mapa.
      await tester.tap(find.byKey(const ValueKey('dh-panel-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dh-panel-textures')), findsNothing);
      expect(ctl.tool, TableTool.move);
      expect(find.textContaining('Visualizar'), findsOneWidget);
      // Botão de só visualizar e volta a desenhar pela camada.
      await tester.ensureVisible(find.byKey(const ValueKey('dh-layer-wall')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dh-layer-wall')));
      await tester.pumpAndSettle();
      expect(ctl.tool, TableTool.draw);
      await tester.ensureVisible(find.byKey(const ValueKey('dh-view')));
      await tester.tap(find.byKey(const ValueKey('dh-view')));
      await tester.pumpAndSettle();
      expect(ctl.tool, TableTool.move);

      // Zonas: vidro invisível vira o muro atual.
      await tester.ensureVisible(find.byKey(const ValueKey('dh-zones')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dh-zones')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vidro invisível').last);
      await tester.pumpAndSettle();
      expect(ctl.wallTile, 'wall/invisible_glass');

      // Sair do desenho.
      await tester.ensureVisible(find.byKey(const ValueKey('dh-close')));
      await tester.tap(find.byKey(const ValueKey('dh-close')));
      await tester.pump();
      expect(ctl.tool, TableTool.move);
      expect(tester.takeException(), isNull);

      // Cada tópico abre seu painel sem estourar a tela.
      for (final id in const ['layers', 'map', 'options', 'generate', 'terrain', 'ambient']) {
        await tester.ensureVisible(find.byKey(ValueKey('dh-topic-$id')));
        await tester.tap(find.byKey(ValueKey('dh-topic-$id')));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('dh-panel-$id')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: id);
      }
      await tester.tap(find.byKey(const ValueKey('dh-topic-ambient')));
      await tester.pumpAndSettle();

      // Mapa de imagem: sem chão/líquidos/rampas normais; a textura vira zona.
      ctl.map.background = MapBackground(path: 'x.png', imgW: 100, imgH: 100);
      ctl.setLayer(EditLayer.liquid);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dh-layer-liquid')), findsNothing);
      expect(ctl.layer, EditLayer.floor);
      expect(ctl.floorTile, 'floor/zone_difficult');
      expect(find.byKey(const ValueKey('dh-topic-generate')), findsNothing);
      // Tópico "Mapa" abre o painel por cima da hotbar.
      await tester.ensureVisible(find.byKey(const ValueKey('dh-topic-map')));
      await tester.tap(find.byKey(const ValueKey('dh-topic-map')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('map-mode')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('mapa novo começa vazio (blank)', () {
    final ctl = TableController({'maps': <Map<String, dynamic>>[]}, onSaved: () {});
    expect(ctl.map.floors, isEmpty);
  });
}
