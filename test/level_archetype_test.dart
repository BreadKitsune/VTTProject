import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/archetypes.dart';
import 'package:hub_augusto_vtt/rules/level_history.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/sheet/level_up_dialog.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

RulesEngine engineFor(String id) =>
    RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));

List<Map<String, dynamic>> featsOf(String id) =>
    [for (final f in (gameJson(id, '_feats.json')['feats'] as List)) Map<String, dynamic>.from(f as Map)];

/// Subida de nível, "Resetar Nível", travas da ficha e talentos de arquétipo.
void main() {
  group('Resetar Nível', () {
    test('volta ao nível anterior e mantém inventário e dinheiro', () {
      final e = engineFor('pf2e');
      final c = e.createCharacter(name: 'Valeros', classId: 'fighter');
      final str = c.scores['str'];
      expect(canResetLevel(c), isFalse);
      recordLevelSnapshot(c);
      applyLevelUpChoices(
          e,
          c,
          LevelUpChoices()
            ..attributeDelta['str'] = 1
            ..feats.add({'name': 'Power Attack', 'type': 'class', 'level': 2}));
      c.level = 2;
      c.inventory.add({'name': 'Corda', 'qty': 1});
      expect(canResetLevel(c), isTrue);
      expect(resetLevel(e, c), isTrue);
      expect(c.level, 1);
      expect(c.scores['str'], str);
      expect(c.feats.where((f) => f['name'] == 'Power Attack'), isEmpty);
      expect(c.inventory.where((i) => i['name'] == 'Corda'), hasLength(1));
      expect(resetCount(c), 1);
      expect(canResetLevel(c), isFalse);
    });

    test('cópia atrasada do jogador não desfaz o reset', () {
      final e = engineFor('pf2e');
      final dm = e.createCharacter(name: 'Kyra', classId: 'cleric');
      recordLevelSnapshot(dm);
      dm.level = 2;
      final stale = e.createCharacter(name: 'Kyra', classId: 'cleric')..level = 2;
      resetLevel(e, dm);
      // Mesma regra do merge da campanha: número menor de resets = cópia velha.
      if (resetCount(stale) < resetCount(dm)) copyBuild(dm, stale);
      expect(stale.level, 1);
      expect(resetCount(stale), 1);
    });
  });

  test('aumentos de perícia sobem um grau', () {
    final e = engineFor('pf2e');
    final c = e.createCharacter(name: 'Merisiel', classId: 'rogue');
    c.skillRanks['acrobatics'] = 1;
    applyLevelUpChoices(e, c, LevelUpChoices()..skillIncreases.add('acrobatics'));
    expect(c.skillRanks['acrobatics'], 2);
    expect(e.system.mapOf('levelUp')['skillIncreases'], isNotNull);
  });

  group('Arquétipos', () {
    for (final id in ['pf2e', 'sf2e']) {
      test('$id tem dedicações e talentos ligados a elas', () {
        final idx = ArchetypeIndex(featsOf(id));
        expect(idx.dedications, isNotEmpty);
        final linked = idx.members.values.where((m) => m.length > 1).length;
        expect(linked, greaterThan(idx.dedications.length ~/ 2), reason: id);
      });

      test('$id: compêndio tem a seção de arquétipos em PT', () {
        final rules = (gameJson(id, 'system.json')['rulesReference'] as List).cast<Map>();
        final arch = rules.firstWhere((r) => r['id'] == 'archetypes');
        expect('${(arch['name'] as Map)['tr']}', 'Arquétipos');
      });
    }

    test('PF2e: regras de Dedicação', () {
      final e = engineFor('pf2e');
      final feats = featsOf('pf2e');
      final idx = ArchetypeIndex(feats);
      Map<String, dynamic> f(String id) => feats.firstWhere((x) => x['id'] == id);
      expect(idx.dedicationOf(f('contortionist')), 'acrobat_dedication');
      // Talentos de arquétipo traduzidos para PT.
      expect('${(f('acrobat_dedication')['name'] as Map)['tr']}', 'Dedicação de Acrobata');

      final c = e.createCharacter(name: 'Amiri', classId: 'barbarian');
      expect(idx.blockReason(c, f('contortionist'), className: 'Barbarian'), 'arch.needDedication');
      expect(idx.blockReason(c, f('acrobat_dedication'), className: 'Barbarian'), isNull);
      expect(idx.blockReason(c, f('barbarian_dedication'), className: 'Barbarian'), 'arch.ownClass');

      c.feats.add({'id': 'acrobat_dedication', 'name': 'Acrobat Dedication', 'type': 'class'});
      expect(idx.blockReason(c, f('contortionist'), className: 'Barbarian'), isNull);
      // Outra Dedicação só depois de dois talentos do arquétipo atual.
      expect(idx.blockReason(c, f('archer_dedication'), className: 'Barbarian'), 'arch.needTwo');
      c.feats
        ..add({'id': 'contortionist', 'type': 'class'})
        ..add({'id': 'dodge_away', 'type': 'class'});
      expect(idx.takenFrom(c, 'acrobat_dedication'), 2);
      expect(idx.blockReason(c, f('archer_dedication'), className: 'Barbarian'), isNull);
    });
  });

  for (final dm in [true, false]) {
    testWidgets('ficha PF2e: ${dm ? 'mestre edita e reseta' : 'jogador não altera a build'}', (tester) async {
      SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
      final settings = await AppSettings.load();
      final e = engineFor('pf2e');
      final c = e.createCharacter(name: 'Seoni', classId: 'sorcerer');
      recordLevelSnapshot(c);
      c.level = 2;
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
      expect(find.byKey(const ValueKey('sheet-reset-level')), dm ? findsOneWidget : findsNothing);
      // Atributos: +/- só para o mestre.
      final plus = find.byIcon(Icons.add).evaluate().length;
      if (dm) {
        expect(plus, greaterThanOrEqualTo(6));
        await tester.tap(find.byKey(const ValueKey('sheet-reset-level')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('sheet-reset-level-ok')));
        await tester.pumpAndSettle();
        expect(c.level, 1);
      } else {
        expect(plus, lessThan(6));
      }
      expect(tester.takeException(), isNull);
    });
  }
}
