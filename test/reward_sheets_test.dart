import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/ui/campaign_screen.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

/// Mestre dá XP ou marco para várias fichas de uma vez, só para quem está
/// presente (José, 27/12).
void main() {
  testWidgets('recompensa em grupo: só as fichas marcadas recebem', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final system = GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e');
    final dir = Directory.systemTemp.createTempSync('reward_test');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final e = RulesEngine(system);
    final save = SaveGame.create(system, 'Mesa');
    final ana = e.createCharacter(name: 'Tora', classId: 'fighter', owner: 'Ana');
    final bia = e.createCharacter(name: 'Lira', classId: 'fighter', owner: 'Bia');
    final npc = e.createCharacter(name: 'Guarda', classId: 'fighter');
    save.campaign['characters'] = [ana.toJson(), bia.toJson(), npc.toJson()];
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: CampaignScreen(save: save, system: system, saves: SaveRepository(folder: dir))),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('side-sheets')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('reward-sheets')));
    await tester.pump(const Duration(milliseconds: 200));
    // Padrão: fichas de jogadores. Bia não veio hoje.
    await tester.tap(find.byKey(ValueKey('reward-${bia.id}')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('reward-amount')), '120');
    await tester.tap(find.byKey(const ValueKey('reward-confirm')));
    await tester.pump(const Duration(milliseconds: 200));
    int xpOf(String id) => ((save.campaign['characters'] as List).cast<Map>().firstWhere((c) => c['id'] == id)['xp'] as num).toInt();
    expect(xpOf(ana.id), 120);
    expect(xpOf(bia.id), 0);
    expect(xpOf(npc.id), 0);
    expect(save.campaign['rewardPresent'], [ana.id]);
    // Marco: a seleção salva vale de novo.
    await tester.tap(find.byKey(const ValueKey('reward-sheets')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Marco').last);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reward-confirm')));
    await tester.pump(const Duration(milliseconds: 200));
    int ms(String id) => (((save.campaign['characters'] as List).cast<Map>().firstWhere((c) => c['id'] == id)['pendingMilestones'] as num?) ?? 0).toInt();
    expect(ms(ana.id), 1);
    expect(ms(bia.id), 0);
  });
}
