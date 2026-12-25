import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/npc_wizard.dart';
import 'game_data.dart';
import 'lote5_test.dart' show loadBestiary;

/// Criação de NPC em etapas (José, 24/12).
void main() {
  test('criação rápida: respostas viram números', () {
    final b = loadBestiary('pf2e');
    Map<String, dynamic> make(String tough, int power) => quickNpc(
        bestiary: b, name: 'Guarda', npc: true, partyLevel: 3, role: 'soldier', power: power, toughness: tough, move: 'fast', size: 'Large');
    final normal = make('normal', 0), tough = make('tough', 0), boss = make('normal', 3);
    expect(normal['level'], 3);
    expect(boss['level'], 6);
    // Nível escolhido na pergunta (José, 24/12) vence a força antiga.
    final lv9 = quickNpc(bestiary: b, name: 'Chefe', npc: true, partyLevel: 3, role: 'soldier', level: 9, toughness: 'normal', move: 'normal', size: 'Medium');
    expect(lv9['level'], 9);
    expect((lv9['hp'] as num) > (normal['hp'] as num), isTrue);
    expect(threatOf(9, 3), 'extreme');
    expect(threatOf(3, 3), 'moderate');
    expect(npcGroups([
      {'group': 'Bandidos da Babilônia'},
      {'group': ' Bandidos da Babilônia '},
      {'group': 'Guarda'},
      {},
    ]), ['Bandidos da Babilônia', 'Guarda']);
    expect((tough['hp'] as num) > (normal['hp'] as num), isTrue);
    expect((tough['ac'] as num), (normal['ac'] as num) + 1);
    expect(normal['speedFt'], 35);
    expect(normal['size'], 'Large');
    expect(normal['npc'], isTrue);
  });

  testWidgets('assistente: rápida até salvar, com ação, RP, grupo e roleplay no fim', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final b = loadBestiary('pf2e');
    Map<String, dynamic>? result;
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showNpcWizard(context, bestiary: b, engine: e, npc: true, partyLevel: 2, custom: [
                {'npc': true, 'group': 'Bandidos da Babilônia'},
              ]),
              child: const Text('criar'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('criar'));
    await tester.pumpAndSettle();
    // Tudo é criatura: o tipo vem no início (antes: NPC ou criatura).
    await tester.tap(find.byKey(const ValueKey('nw-ctype-aberration')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byKey(const ValueKey('nw-next'))); // perguntas → ações
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('nw-add-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nw-next'))); // → habilidades
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nw-ab-rp')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nw-next'))); // → magias
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nw-next'))); // → itens
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nw-next'))); // → nome e aparência
    await tester.pumpAndSettle();
    // Sem nome não avança.
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('nw-next'))).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('nw-name')), 'Taverneiro');
    await tester.enterText(find.byKey(const ValueKey('nw-group')), 'Bandidos da Babilônia');
    await tester.enterText(find.byKey(const ValueKey('nw-rp-history')), 'Fugiu de casa.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('nw-next'))); // → resumo
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nw-done')));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect((result!['name'] as Map)['pt'], 'Taverneiro');
    expect(result!['level'], 2);
    expect(result!['strikes'], hasLength(2));
    expect((result!['abilities'] as List).single['rp'], isTrue);
    expect(result!['custom'], isTrue);
    expect(result!['creatureType'], 'aberration');
    expect(result!['traits'], contains('Aberration'));
    expect(result!['group'], 'Bandidos da Babilônia');
    expect((result!['roleplay'] as Map)['history'], 'Fugiu de casa.');
  });
}
