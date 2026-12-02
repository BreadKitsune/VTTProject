import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/bestiary.dart';
import 'package:hub_augusto_vtt/ui/creature_creator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('editor de NPC do SF2e abre, gera e salva sem erro', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final j = jsonDecode(File('games/sf2e/_bestiary.json').readAsStringSync()) as Map<String, dynamic>;
    final b = Bestiary('${j['model']}',
        (j['creatures'] as List).cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList());
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    Map<String, dynamic>? result;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showCreatureEditor(context, bestiary: b, npc: true),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Gerar pelos valores de referência'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField).first, 'Capitã Nala');
    await tester.tap(find.text('Salvar'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(result?['npc'], isTrue);
    expect(Bestiary.nameOf(result!), 'Capitã Nala');
  });
}
