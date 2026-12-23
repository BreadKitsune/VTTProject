import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/sheet/sheet_icons.dart';
import 'package:hub_augusto_vtt/ui/sheet/sheet_style.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'game_data.dart';

/// Aparência própria das fichas do Pathfinder e do Starfinder (cores das
/// fichas oficiais e ícones); os demais sistemas seguem com a do app.
/// Com SHEET_SHOTS=pasta, grava imagens das fichas para conferir.
void main() {
  setUpAll(() async {
    final shots = Platform.environment['SHEET_SHOTS'];
    if (shots == null) return;
    for (final (family, file) in [('Cinzel', 'Cinzel-Variable.ttf'), ('CinzelDecorative', 'CinzelDecorative-Bold.ttf')]) {
      final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync())));
      await l.load();
    }
    final seg = File('C:/Windows/Fonts/segoeui.ttf');
    if (seg.existsSync()) {
      final l = FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(seg.readAsBytesSync())));
      await l.load();
    }
  });

  test('outros sistemas seguem com a aparência do app; letras dos graus', () {
    expect(SheetSkin.forSystem('outro').id, 'hub');
    expect(rankLetters([{'en': 'Untrained'}, {'en': 'Trained', 'pt': 'Treinado'}, {'en': 'Expert'}, {'en': 'Master'}, {'en': 'Legendary'}]), ['T', 'E', 'M', 'L']);
  });

  for (final (id, dark) in [('pf2e', false), ('sf2e', false), ('pf2e', true), ('sf2e', true)]) {
    testWidgets('ficha do $id com a aparência do sistema${dark ? ' (modo escuro)' : ''}', (tester) async {
      // Modo escuro: opção local (preferências do aparelho), não vai à mesa.
      SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false, 'darkSheets': dark});
      final settings = await AppSettings.load();
      final e = RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));
      final c = e.createCharacter(name: 'Valeros', classId: e.classes.first['id'] as String);
      final melee = e.weaponBases.where((w) => w['ranged'] != true && w['category'] != 'unarmed').firstOrNull;
      final ranged = e.weaponBases.where((w) => w['ranged'] == true).firstOrNull;
      if (melee != null) {
        c.inventory.add({'id': 'w1', 'kind': 'weapon', 'baseId': melee['id'], 'name': 'Espada'});
        c.equipped['mainHand'] = 'w1';
      }
      if (ranged != null) {
        c.inventory.add({'id': 'w2', 'kind': 'weapon', 'baseId': ranged['id'], 'name': 'Arco'});
        c.equipped['offHand'] = 'w2';
      }
      c.skillRanks[e.system.skills.first['id'] as String] = 2;
      if (e.conditionDef('dying') != null) e.setConditionValue(c, 'dying', 1);
      tester.view.physicalSize = const Size(1500, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      String? rolled;
      await tester.pumpWidget(AppSettingsScope(
        settings: settings,
        child: MaterialApp(
          theme: buildHubTheme(),
          home: Scaffold(
            body: RepaintBoundary(
              key: key,
              child: CharacterSheet(
                engine: e,
                character: c,
                mode: TableMode.exploration,
                onChanged: () {},
                onRoll: (label, _) => rolled = label,
                onLevelUp: () {},
                onDelete: () {},
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final skin = SheetSkin.forSystem(id, dark: dark);
      expect(skin.palette.dark, dark);
      final ctx = tester.element(find.byType(SheetTitle).first);
      expect(SheetStyle.of(ctx).id, skin.id);
      expect(find.byType(RankBoxes), findsWidgets);
      expect(Theme.of(ctx).brightness, dark ? Brightness.dark : Brightness.light);
      expect(ctx.palette, skin.palette);
      if (melee != null) {
        expect(find.byType(StrikeFrame), findsWidgets);
        await tester.tap(find.byKey(const ValueKey('strike-w1')));
        expect(rolled, 'Espada');
      }
      final shots = Platform.environment['SHEET_SHOTS'];
      if (shots != null) {
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$shots/sheet_$id${dark ? '_dark' : ''}.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    });
  }
}
