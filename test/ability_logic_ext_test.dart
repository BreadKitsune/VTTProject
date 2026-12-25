import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/combat/ability_logic.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/npc_abilities_ui.dart';
import 'game_data.dart';

/// Editor de habilidades estendido (PDF do José, 1.12.9.0).
void main() {
  editorTests();
  test('filtros ALL/ANY/NONE', () {
    final l = {'when': {'all': ['strike.melee'], 'any': ['target.offGuard', 'target.wounded'], 'none': ['target.ally']}};
    expect(logicConditionsMet(l, {'strike.melee', 'target.wounded'}), isTrue);
    expect(logicConditionsMet(l, {'strike.melee'}), isFalse);
    expect(logicConditionsMet(l, {'strike.melee', 'target.wounded', 'target.ally'}), isFalse);
    expect(logicConditionsMet({}, const {}), isTrue);
  });

  test('composição do crítico: (7 + 3) × 2 + 4 = 24', () {
    expect(composeDamage(normal: [7, 3], critOnly: [4], crit: true), 24);
    expect(composeDamage(normal: [7, 3], critOnly: [4]), 10);
    expect(damagePartApplies({'critical': 'only'}, crit: false), isFalse);
    expect(damagePartApplies({'precision': true}, crit: true, immunities: {'precision'}), isFalse);
  });

  test('valores dinâmicos pelo nível', () {
    expect(resolveDice('{halfLevel}d6', 7), '4d6');
    expect(resolveDice('{level}d4', 0), '1d4');
  });

  test('limite por turno e imunidade por alvo', () {
    final cr = <String, dynamic>{};
    final l = {'limit': {'max': 1, 'per': 'turn'}};
    expect(limitAllows(cr, 'a', l, turnKey: '1/0'), isTrue);
    recordLimitUse(cr, 'a', l, turnKey: '1/0');
    expect(limitAllows(cr, 'a', l, turnKey: '1/0'), isFalse);
    expect(limitAllows(cr, 'a', l, turnKey: '1/1'), isTrue);
    final im = {'check': 'save', 'immunity': {'after': 'success', 'hours': 24}};
    expect(immunityEarned(im, 1), isFalse);
    expect(immunityEarned(im, 2), isTrue);
    grantImmunity(cr, 'aura', 't1');
    expect(isImmuneTo(cr, 'aura', 't1'), isTrue);
    expect(isImmuneTo(cr, 'aura', 't2'), isFalse);
  });

  test('simulador e validação', () {
    final sim = simulateLogic({'check': 'save', 'basic': true});
    expect([for (final r in sim) r.damage], [2.0, 1.0, 0.5, 0.0]);
    expect(validateLogic({'mode': 'active', 'cost': 'reaction', 'effects': []}), containsAll(['logic.val.noEffects', 'logic.val.noTrigger', 'logic.val.noTarget']));
    for (final t in logicTemplates.values) {
      expect(validateLogic(t), isEmpty, reason: '$t');
    }
  });

  test('habilidades conhecidas usam a lógica nova', () {
    expect(knownAbilityLogic('Frightful Presence', 5)!['immunity'], isNotNull);
    expect((knownAbilityLogic('Sneak Attack', 3)!['effects'] as List).first['precision'], isTrue);
    expect(knownAbilityLogic('Heat', 4)!['pulse'], 'turnStart');
  });
}

void editorTests() {
  testWidgets('editor: modelo preenche, mostra a frase, o simulador e salva', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    Map<String, dynamic>? result;
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showAbilityLogicEditor(context, engine: e, ability: {'name': 'Calor'}, level: 5),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('al-template')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aura de pulso (ex.: calor do zumbi ciclope)').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('al-sentence')), findsOneWidget);
    expect(find.byKey(const ValueKey('al-sim-0')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('al-when-target.wounded')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('al-when-target.wounded')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('al-limit')));
    await tester.tap(find.byKey(const ValueKey('al-limit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('al-save')));
    await tester.pumpAndSettle();
    final l = result!['logic'] as Map;
    expect(l['pulse'], 'turnStart');
    expect((l['when'] as Map)['all'], containsAll(['target.living', 'target.wounded']));
    expect(l['limit'], {'max': 1, 'per': 'turn'});
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('editor: remover efeito tira da lógica salva; empurrar guarda as casas', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    Map<String, dynamic>? result;
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    final ability = {
      'name': 'Investida',
      'logic': {
        'mode': 'passive', 'passive': 'trigger', 'trigger': 'move',
        'effects': [
          {'kind': 'condition', 'id': 'frightened', 'value': 1},
          {'kind': 'special', 'id': 'push', 'value': 3},
        ],
      },
    };
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showAbilityLogicEditor(context, engine: e, ability: ability, level: 5),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Ao andar'), findsWidgets);
    await tester.ensureVisible(find.byKey(const ValueKey('al-fx-remove-0')));
    await tester.tap(find.byKey(const ValueKey('al-fx-remove-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('al-save')));
    await tester.pumpAndSettle();
    final fx = (result!['logic'] as Map)['effects'] as List;
    expect(fx, [
      {'kind': 'special', 'id': 'push', 'value': 3},
    ]);
    await tester.binding.setSurfaceSize(null);
  });

  test('gatilhos e efeitos novos existem', () {
    expect(abilityTriggers, containsAll(['move', 'miss', 'spellHit', 'saveSuccess']));
    expect(abilitySpecials, containsAll(['push', 'pull', 'noMap']));
    expect(logicBonusStats, contains('speed'));
  });

  test('filtros: quem é afetado, tipo, grupo, nível e condições', () {
    const enemyUndead = LogicTargetInfo(type: 'undead', group: 'Cripta', level: 3, conditions: {'frightened'});
    const ally = LogicTargetInfo(ally: true, type: 'humanoid', level: 5);
    const me = LogicTargetInfo(self: true, ally: true, type: 'humanoid', level: 5);
    expect(logicAffectsTarget({'affects': 'allies'}, ally), isTrue);
    expect(logicAffectsTarget({'affects': 'allies'}, me), isFalse);
    expect(logicAffectsTarget({'affects': 'alliesAndSelf'}, me), isTrue);
    expect(logicAffectsTarget({'affects': 'enemies'}, ally), isFalse);
    expect(logicAffectsTarget({'affects': 'enemies'}, enemyUndead), isTrue);
    expect(logicAffectsTarget({'filter': {'types': ['undead']}}, ally), isFalse);
    expect(logicAffectsTarget({'filter': {'types': ['undead'], 'groups': ['cripta']}}, enemyUndead), isTrue);
    expect(logicAffectsTarget({'filter': {'levelMax': 2}}, enemyUndead), isFalse);
    expect(logicAffectsTarget({'filter': {'conditions': ['frightened']}}, enemyUndead), isTrue);
    expect(logicAffectsTarget({'filter': {'notConditions': ['frightened']}}, enemyUndead), isFalse);
    expect(hasLogicFilter({'affects': 'any'}), isFalse);
    // A ação da barra leva os filtros.
    final act = logicAction({'name': 'Bênção'}, {'mode': 'active', 'affects': 'allies', 'filter': {'types': ['humanoid']}});
    expect(act['affects'], 'allies');
    expect(act['filter'], {'types': ['humanoid']});
    expect(creatureTypeOf({'traits': ['Undead', 'Mindless']}), 'undead');
    expect(logicBonusStats, contains('actions'));
  });
}
