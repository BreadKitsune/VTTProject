import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/ui/music_panel.dart';
import 'package:hub_augusto_vtt/ui/world/world_map.dart';
import 'package:hub_augusto_vtt/ui/world/world_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<Widget> wrap(Widget child) async {
  SharedPreferences.setMockInitialValues({'language': 'pt'});
  final settings = await AppSettings.load();
  return AppSettingsScope(settings: settings, child: MaterialApp(home: Scaffold(body: child)));
}

void main() {
  testWidgets('mapa estelar com planetas e rotas', (tester) async {
    final campaign = <String, dynamic>{
      'world': {
        'planets': [
          {'id': 'a', 'name': 'Absalom', 'x': 0.3, 'y': 0.4, 'primary': 0xFF2B5C8A, 'secondary': 0xFF3E6B35, 'seed': 3},
          {'id': 'b', 'name': 'Castrovel', 'x': 0.7, 'y': 0.6, 'primary': 0xFF1F6F8B, 'secondary': 0xFF6B4F34, 'seed': 9},
        ],
        'lanes': [
          {'id': 'l', 'a': 'a', 'b': 'b', 'type': 'commercial'},
        ],
      },
    };
    final world = WorldState(campaign);
    await tester.pumpWidget(await wrap(Row(children: [
      Expanded(child: WorldMapView(world: world, stars: true, isDm: true, onChanged: () {})),
      SizedBox(
        width: 380,
        child: WorldPanel(
          world: world,
          stars: true,
          viewing: true,
          onView: (_) {},
          selectedId: 'a',
          onSelect: (_) {},
          drawingRegion: null,
          onDraw: (_) {},
          onChanged: () {},
        ),
      ),
    ])));
    await tester.pump();
    expect(find.text('Absalom'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mapa-mundi com regiões sem imagem e painel', (tester) async {
    final world = WorldState({
      'world': {
        'regions': [
          {
            'id': 'r',
            'name': 'Costa da Espada',
            'points': [
              [0.1, 0.1],
              [0.5, 0.1],
              [0.3, 0.5],
            ],
          },
        ],
      },
    });
    await tester.pumpWidget(await wrap(Row(children: [
      Expanded(child: WorldMapView(world: world, stars: false, isDm: true, onChanged: () {})),
      SizedBox(
        width: 380,
        child: WorldPanel(
          world: world,
          stars: false,
          viewing: true,
          onView: (_) {},
          selectedId: 'r',
          onSelect: (_) {},
          drawingRegion: null,
          onDraw: (_) {},
          onChanged: () {},
        ),
      ),
    ])));
    await tester.pump();
    expect(find.text('Costa da Espada'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('painel de playlist com categorias', (tester) async {
    final music = <String, dynamic>{
      'tracks': [
        {'id': '1', 'title': 'Taverna', 'category': 'calm', 'kind': 'file', 'source': 'x.mp3'},
        {'id': '2', 'title': 'Batalha', 'category': 'combat_normal', 'kind': 'url', 'source': 'https://youtu.be/x'},
      ],
      'now': {'trackId': '1', 'title': 'Taverna', 'category': 'calm'},
    };
    Map<String, dynamic>? played;
    await tester.pumpWidget(await wrap(MusicPanel(
      music: music,
      onPlay: (t) => played = t,
      onStop: () {},
      onChanged: () {},
    )));
    await tester.pump();
    expect(find.text('Taverna'), findsWidgets);
    expect(find.text('COMBATE COMUM'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow).first);
    expect(played?['title'], 'Batalha');
  });
}
