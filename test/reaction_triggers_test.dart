import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/combat/reaction_triggers.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/character_sheet.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'game_data.dart';

/// Reações com gatilho (José, 27/12): o gatilho do texto vira um evento da
/// mesa, e a aba Ações configura cada reação.
void main() {
  test('gatilhos comuns viram eventos da mesa', () {
    const cases = {
      'A Strike targeting you fails': 'strikeMissed',
      'A creature targets you with an attack, and you can see the attacker': 'targeted',
      'Your shield is raised, and you would take damage from a physical attack': 'damaged',
      'A creature within your reach uses a manipulate action or a move action, makes a ranged attack, or leaves a square during a move action it\'s using':
          'leaveReach',
      'You roll initiative': 'initiative',
      'Your turn begins': 'turnStart',
      'You would be reduced to 0 Hit Points but not immediately killed': 'zeroHp',
      'An ally within 30 feet is hit by an attack': 'allyHit',
      'A creature within 30 feet attempts to Cast a Spell': 'spellCast',
      'You are critically hit by an attack that deals physical damage': 'crit',
      'You attempt a saving throw against a spell, but you haven\'t rolled yet': 'saveAttempt',
      'You bring a foe to 0 Hit Points': 'foeDowned',
      'You successfully Seek a Hidden creature': 'manual',
    };
    cases.forEach((text, ev) => expect(reactionEventOf(text), ev, reason: text));
  });

  test('o gatilho sai do texto da descrição; "você ou um aliado" vale para os dois', () {
    final r = ReactionInfo({
      'id': 'x',
      'actions': 'Reaction',
      'description': '<p><strong>Trigger</strong> You or an ally within 15 feet would take damage.</p><hr /><p>Effect...</p>',
    });
    expect(r.trigger, 'You or an ally within 15 feet would take damage');
    expect(r.event, 'allyHit');
    expect(r.fires('allyHit', self: true), isTrue);
    expect(r.fires('allyHit', self: false, ally: true), isTrue);
    expect(r.fires('allyHit', self: false, ally: false), isFalse);
    final miss = ReactionInfo({'id': 'y', 'actions': 'Reaction', 'trigger': 'A Strike targeting you fails'});
    expect(miss.fires('strikeMissed', self: true), isTrue);
    expect(miss.fires('strikeMissed', self: false, ally: true), isFalse);
  });

  final sf = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));

  test('SF2e Alvo Esquivo: reação do operativo com gatilho "ataque errou", na hotbar e na mesa', () {
    final c = sf.createCharacter(name: 'Op', classId: 'operative');
    c.feats.add({'id': 'elusive_target', 'name': 'Elusive Target', 'type': 'class', 'level': 1});
    final r = reactionsOf(sf.abilitiesOf(c).map((x) => x.$1)).firstWhere((x) => x.id == 'elusive_target');
    expect(r.event, 'strikeMissed');
    final caps = ActionManager(sf).forCharacter(c, const HotbarContext(mode: TableMode.combat));
    expect(caps.any((cap) => cap.id == r.key && cap.kind == 'reaction'), isTrue);
  });

  testWidgets('aba Ações: reação com gatilho e escolha perguntar / sempre / nunca', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    final c = sf.createCharacter(name: 'Op', classId: 'operative');
    c.feats.add({'id': 'elusive_target', 'name': 'Elusive Target', 'type': 'class', 'level': 1});
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: CharacterSheet(
            engine: sf,
            character: c,
            mode: TableMode.exploration,
            onChanged: () {},
            onRoll: (_, _) {},
            onLevelUp: () {},
            onDelete: () {},
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Ações')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    final card = find.byKey(const ValueKey('acts-react-elusive_target'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('Um ataque contra alguém errou')), findsOneWidget);
    // Reação nova: automática desligada (a mesa pergunta).
    expect(reactionMode(c.hotbarState, 'react:elusive_target'), 'ask');
    final sw = find.byKey(const ValueKey('acts-auto-elusive_target'));
    expect(tester.widget<SwitchListTile>(sw).value, isFalse);
    await tester.tap(sw);
    await tester.pump();
    expect(reactionMode(c.hotbarState, 'react:elusive_target'), 'auto');
    await tester.tap(sw);
    await tester.pump();
    expect(reactionMode(c.hotbarState, 'react:elusive_target'), 'ask');
  });
}
