import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hub_augusto_vtt/table/map_generator.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/widgets/loading_steps.dart';

void main() {
  test('árvore: JSON de ida e volta e failsafes', () {
    final t = TreeObj(id: 't1', x: 3, y: 4, top: 'pine_heavy_snow', bottom: 'oak_forest', canopy: 4.5, solid: false, dx: 0.2, rot: 0.3, layer: 'L');
    final m = TableMap(id: 'm', name: 'M', width: 10, height: 10, trees: [t]);
    final back = TableMap.fromJson(m.toJson()).trees.single;
    expect((back.x, back.y, back.top, back.bottom, back.solid, back.layer), (3, 4, 'pine_heavy_snow', 'oak_forest', false, 'L'));
    expect(back.canopy, closeTo(4.5, 0.01));
    // Lixo no JSON não derruba: árvore inválida some, valores saem do limite.
    final bad = TableMap.fromJson({...m.toJson(), 'trees': [{'x': 'a'}, 42, {'id': 'z', 'x': 1, 'y': 1, 'c': 99}]});
    expect(bad.trees.every((t) => t.canopy <= treeCanopyMax), isTrue);
  });

  test('tronco sólido bloqueia (voando passa); copa e tronco não sólido, não', () {
    final m = TableMap(id: 'm', name: 'M', width: 10, height: 10, trees: [
      TreeObj(id: 'a', x: 2, y: 2),
      TreeObj(id: 'b', x: 5, y: 5, solid: false),
    ]);
    expect(m.canEnter(2, 2), isFalse);
    expect(m.canEnter(2, 2, fly: true), isTrue);
    expect(m.canEnter(3, 2), isTrue); // embaixo da copa
    expect(m.canEnter(5, 5), isTrue);
    // Árvore nova entra na conta sem precisar avisar o mapa.
    m.trees.add(TreeObj(id: 'c', x: 7, y: 7));
    expect(m.canEnter(7, 7), isFalse);
    // Camada escondida: a árvore some (e não bloqueia).
    m.drawLayers.add(DrawLayer(id: 'L', name: 'L', visible: false));
    m.trees.first.layer = 'L';
    m.layersChanged();
    expect(m.canEnter(2, 2), isTrue);
  });

  test('folhagem: token inteiro embaixo da copa fica em meia-luz (claro) ou oculto (escuro)', () {
    final m = TableMap(id: 'm', name: 'M', width: 12, height: 12, trees: [TreeObj(id: 'a', x: 5, y: 5, canopy: 5)]);
    final under = MapToken(id: 't', name: 'T', x: 6, y: 5);
    final edge = MapToken(id: 'e', name: 'E', x: 8, y: 5);
    final big = MapToken(id: 'b', name: 'B', x: 6, y: 6, size: 'huge');
    expect(m.canopyCover(under), 1);
    expect(m.canopyCover(edge), 0); // só metade embaixo
    expect(m.canopyCover(big), 0); // grande demais para a copa
    m.ambient = Ambient.dim;
    expect(m.canopyCover(under), 2);
    m.ambient = Ambient.dark;
    expect(m.canopyCover(under), 2);
    // Camada escondida: sem copa.
    m.drawLayers.add(DrawLayer(id: 'L', name: 'L', visible: false));
    m.trees.first.layer = 'L';
    expect(m.canopyCover(under), 0);
  });

  test('geração: árvores na gruta e na tundra, camadas e nada fechado', () {
    for (final mode in ['gruta', 'tundra', 'cidade']) {
      for (var seed = 1; seed <= 4; seed++) {
        final m = TableMap(id: 'm', name: 'M', width: 36, height: 28);
        final r = generateMap(m, mode, seed: seed, layerNames: const {'terrain': 'T', 'build': 'B', 'veg': 'V'});
        expect(m.trees, isNotEmpty, reason: '$mode $seed');
        expect(m.trees.every((t) => t.layer == 'gen-veg' && treeStyle(t.top) != null), isTrue);
        if (mode == 'tundra') expect(m.trees.every((t) => t.top.startsWith('pine')), isTrue);
        expect(m.drawLayers.map((l) => l.name), contains('V'));
        expect(m.floors.every((f) => f.layer.isNotEmpty), isTrue);
        // Troncos nunca vizinhos e fora das casas por onde se anda.
        final trunks = m.trunkCells;
        for (final k in trunks) {
          expect(r.floorCells.contains(k), isFalse);
          final x = k % m.width, y = k ~/ m.width;
          for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
            expect(trunks.contains(m.key(x + dx, y + dy)) && m.inside(x + dx, y + dy), isFalse);
          }
        }
      }
    }
  });

  test('geração: casas variadas com baús, baús nas masmorras e laboratórios', () {
    var polyHouses = 0, cityChests = 0;
    for (var seed = 1; seed <= 6; seed++) {
      final m = TableMap(id: 'm', name: 'M', width: 40, height: 30);
      generateMap(m, 'cidade', seed: seed);
      polyHouses += m.floors.where((f) => f.kind == 'poly').length;
      cityChests += m.chests.length;
      expect(m.drawLayers.map((l) => l.id), containsAll(['gen-terrain', 'gen-build', 'gen-veg']));
      // Nenhum baú na boca de uma porta.
      for (final c in m.chests) {
        final center = m.center(c.x, c.y);
        expect(m.doors.every((d) => ((d.a + d.b) / 2 - center).distance >= 1.5 * TableMap.cell), isTrue);
      }
    }
    expect(polyHouses, greaterThan(0));
    expect(cityChests, greaterThan(3));
    var dungeonChests = 0, labChests = 0;
    for (var seed = 1; seed <= 6; seed++) {
      final d = TableMap(id: 'd', name: 'D', width: 40, height: 30);
      generateMap(d, 'masmorra', seed: seed);
      dungeonChests += d.chests.length;
      final l = TableMap(id: 'l', name: 'L', width: 40, height: 30);
      generateMap(l, 'laboratorio', seed: seed);
      labChests += l.chests.length;
      expect(l.chests.every((c) => c.tile.startsWith('chest/scifi')), isTrue);
    }
    expect(dungeonChests, greaterThan(2));
    expect(labChests, greaterThan(2));
  });

  testWidgets('pop-up de carregamento mostra os passos e fecha', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox.expand();
    })));
    final future = LoadingSteps.show(ctx, title: 'Carregando', steps: const ['Sistema', 'Mapa']);
    await tester.pump(const Duration(milliseconds: 100));
    final dlg = await future;
    expect(find.byKey(const ValueKey('loading-steps')), findsOneWidget);
    expect(find.text('Sistema'), findsOneWidget);
    final f2 = dlg.step(0, () async => 7);
    await tester.pump(const Duration(milliseconds: 50));
    expect(await f2, 7);
    // Erro num passo não derruba: devolve null.
    final f3 = dlg.step<int>(1, () async => throw StateError('x'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(await f3, isNull);
    dlg.close();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('loading-steps')), findsNothing);
  });
}
