import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/items/item_wizard.dart';
import 'game_data.dart';

/// Criação de itens em etapas (José, 24/12).
void main() {
  RulesEngine engine(String id) => RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));

  test('arma criada: dano próprio, distância, conjunto e item chave', () {
    final e = engine('pf2e');
    final c = e.createCharacter(name: 'Kyra', classId: 'fighter', ancestryId: e.ancestries.first['id'] as String);
    final sword = {
      'id': 'w1',
      'kind': 'weapon',
      'name': 'Lâmina Solar',
      'baseId': ItemWizardSystem.of(e).modelWeapon('martial', ranged: false),
      'custom': {'dice': 2, 'die': 10, 'type': 'fire'},
      'set': 'Sol',
      'setSize': 2,
      'setBonuses': [
        {'need': 2, 'effect': 'extraDamage', 'dice': '1d6', 'type': 'fire'},
        {'need': 'all', 'effect': 'noMap'},
      ],
    };
    final ring = {'id': 'r1', 'kind': 'wondrous', 'name': 'Anel do Sol', 'tags': ['ring'], 'set': 'Sol', 'key': true, 'weight': 3};
    c.inventory.addAll([sword, ring]);
    c.equipped['mainHand'] = 'w1';
    var atk = e.attack(c, sword, strike: 1);
    expect(atk.damage, startsWith('2d10'));
    expect(atk.damageType, 'fire');
    expect(atk.line.parts.any((p) => p.label == 'map'), isTrue);
    c.equipped['ring1'] = 'r1';
    atk = e.attack(c, sword, strike: 1);
    expect(atk.damage, endsWith('+1d6'));
    expect(atk.line.parts.any((p) => p.label == 'map'), isFalse);
    expect(e.itemWeight(ring), 0);
    final bow = {
      'id': 'b1',
      'kind': 'weapon',
      'baseId': ItemWizardSystem.of(e).modelWeapon('simple', ranged: true),
      'custom': {'dice': 1, 'die': 8, 'type': 'piercing', 'ranged': true, 'range': 30},
    };
    expect(e.attack(c, bow).base['ranged'], isTrue);
    expect(e.attack(c, bow).base['range'], 30);
    final axe = {'id': 'a1', 'kind': 'weapon', 'baseId': sword['baseId'], 'custom': {'dice': 1, 'die': 6, 'thrown': true, 'returning': true}};
    expect(e.weaponTraits(axe), contains('thrown'));
  });

  testWidgets('assistente: arma em etapas até o resumo', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = engine('sf2e');
    Map<String, dynamic>? result;
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showItemWizard(context, e),
              child: const Text('criar'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('criar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('iw-key')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('iw-next'))); // → mecânica
    await tester.pumpAndSettle();
    await tester.tap(find.text('À distância'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('iw-next'))); // → magia
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('iw-next'))); // → ao acertar
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('iw-add-effect')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('iw-next'))); // → especiais
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('iw-next'))); // → nome
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('iw-name')), 'Rifle Estelar');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('iw-next'))); // → resumo
    await tester.pumpAndSettle();
    expect(find.text('Rifle Estelar'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('iw-done')));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!['name'], 'Rifle Estelar');
    expect(result!['key'], isTrue);
    expect((result!['custom'] as Map)['ranged'], isTrue);
    expect(result!['onHit'], hasLength(1));
    expect(result!['baseId'], isNotNull);
    expect(e.attack(e.createCharacter(name: 'x'), result!).base['ranged'], isTrue);
  });
}
