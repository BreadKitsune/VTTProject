import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/combat/movement_modes.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/rules/creature_traits.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/ui/widgets/creature_trait_chips.dart';

/// Sentidos e movimentos das criaturas: reconhecidos nos textos do
/// bestiário, com descrição e uso na mesa.
void main() {
  test('lê sentidos com alcance e o uso na mesa', () {
    final m = creatureTraitsIn('greater darkvision, lifesense 30 feet, tremorsense (imprecise) 60 feet, blood scent, Light Blindness');
    expect(m.map((x) => x.trait?.id), ['greater_darkvision', 'lifesense', 'tremorsense', 'blood_scent', 'light_blindness']);
    expect(m[1].squares, 6);
    expect(m[2].squares, 12);
    expect(m[3].squares, 6, reason: 'sem alcance escrito: o padrão (30 pés)');
    expect(tableSensesIn('darkvision, scent (imprecise) 30 feet, no vision, echolocation (precise) 20 feet').map((x) => x.trait!.use),
        [SenseUse.imprecise, SenseUse.blind, SenseUse.precise]);
    // Ids das fichas (ancestralidade) também.
    expect(creatureTraitOf('low_light_vision')?.id, 'low_light_vision');
    expect(creatureTraitOf('fly', kind: 'move')?.id, 'fly');
    expect(creatureTraitOf('walk', kind: 'move'), isNull);
  });

  test('movimentos especiais da criatura', () {
    expect(creatureMoveTraits({'speed': '25 feet, burrow 20 feet, earth glide, unfettered movement'}),
        {'burrow', 'earth_glide', 'unfettered_movement'});
    expect(creatureMoveTraits({'speed': '30 feet, water walk'}), {'water_walk'});
    expect(creatureMoveTraits(null), isEmpty);
  });

  test('todos têm nome, descrição e uso no VTT em PT e EN', () {
    for (final t in creatureTraits) {
      for (final f in [t.name, t.description, t.vtt]) {
        expect(f['pt'], isNotEmpty, reason: t.id);
        expect(f['en'], isNotEmpty, reason: t.id);
      }
    }
  });

  test('os sentidos e movimentos mais comuns dos bestiários têm descrição', () {
    for (final g in ['pf2e', 'sf2e']) {
      final list = ((jsonDecode(File('games/$g/_bestiary.json').readAsStringSync()) as Map)['creatures'] as List).cast<Map>();
      var senses = 0, known = 0;
      for (final c in list) {
        for (final m in creatureTraitsIn('${c['senses'] ?? ''}', kind: 'sense')) {
          senses++;
          if (m.trait != null) known++;
        }
      }
      expect(known / senses, greaterThan(0.95), reason: '$g: $known de $senses');
    }
  });

  testWidgets('toque no sentido mostra o que é e o que faz no VTT', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: const Scaffold(body: CreatureTraitChips(text: 'darkvision, tremorsense (imprecise) 30 feet', kind: 'sense')),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('trait-tremorsense')));
    await tester.pumpAndSettle();
    expect(find.text('Sentido sísmico'), findsOneWidget);
    expect(find.text('No VTT'), findsOneWidget);
    expect(find.textContaining('Quem voa não aparece'), findsOneWidget);
  });
}
