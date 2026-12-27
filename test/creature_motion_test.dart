import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/movement_modes.dart';
import 'package:hub_augusto_vtt/rules/creature_art.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/npc_wizard.dart';
import 'package:hub_augusto_vtt/ui/table/token_animations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('imagens do bestiário: arquivos existem e casam com criaturas', () {
    for (final a in creatureArts) {
      expect(File(a.asset).existsSync(), isTrue, reason: a.asset);
    }
    expect(creatureArtFor('pf2e', {'id': 'kobold_warrior'}), 'assets/creatures/pf2e/criaturas__kobold_mineiro.png');
    expect(creatureArtFor('pf2e', {'id': 'mimic'}), contains('mimico'));
    expect(creatureArtFor('pf2e', {'id': 'custom_x', 'baseId': 'griffon'}), contains('grifo'));
    expect(creatureArtFor('sf2e', {'id': 'space_goblin_junker'}), contains('goblin_espacial'));
    expect(creatureArtFor('sf2e', {'id': 'mimic'}), isNull);
    // Escolhida na galeria vale mais que o id.
    expect(creatureArtFor('pf2e', {'id': 'mimic', 'art': 'assets/creatures/pf2e/criaturas__troll.png'}), contains('troll'));
  });

  test('deslocamentos da criatura customizada viram o texto do bestiário', () {
    final sp = {'walk': 30, 'fly': 60, 'burrow': 15};
    final text = speedText(sp);
    expect(text, '30 feet, fly 60 feet, burrow 15 feet');
    expect(creatureSpeeds({'speed': text}), sp);
    expect(creatureMoveSquares({'speed': text}, 6), {'fly': 12, 'burrow': 3});
    expect(creatureSpeeds({'speed': 'fly 40 feet', 'speedFt': 0}), {'fly': 40});
  });

  test('alcance corpo a corpo medido pela borda de tokens grandes', () {
    final m = TableMap(id: 'm', name: 'm', width: 12, height: 12);
    MapToken tok(int x, int y, String size) => MapToken(id: '$x$y', name: 'n', x: x, y: y, color: 0, size: size);
    final big = tok(0, 0, 'large'); // ocupa (0..1, 0..1)
    final small = tok(2, 1, 'medium'); // vizinho pelo lado direito
    expect(m.tokenGap(small, big), 1);
    expect(m.tokenGap(big, small), 1);
    expect(m.tokenGap(big, tok(3, 3, 'medium')), 2);
    // Criatura grande alcança 2 casas (10 pés); média, 1.
    expect(creatureMeleeReach(big, const {'name': 'claw'}), 2);
    expect(creatureMeleeReach(small, const {'name': 'claw'}), 1);
    expect(creatureMeleeReach(small, const {'traits': 'reach 15 feet'}), 3);
    expect(m.gapToCell(big, 1, 3), 2);
  });

  testWidgets('animações: voo balança com sombra; escavação cava, some e sai', (tester) async {
    Widget at(String? mode, {bool under = false, bool see = false}) => MaterialApp(
          home: Center(
            child: SizedBox(
              width: 60,
              height: 60,
              child: TokenMotion(size: 60, mode: mode, underground: under, seeThrough: see, child: const Text('T')),
            ),
          ),
        );
    await tester.pumpWidget(at('fly'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(DecoratedBox), findsWidgets); // sombra
    await tester.pumpWidget(at('burrow'));
    await tester.pumpWidget(at('burrow', under: true));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(CustomPaint), findsWidgets); // buraco e poeira
    await tester.pump(TokenAnimConfig.burrowDig);
    final op = tester.widget<Opacity>(find.ancestor(of: find.text('T'), matching: find.byType(Opacity)).first);
    expect(op.opacity, 0); // outros jogadores não veem o token embaixo da terra
    await tester.pumpWidget(at('walk'));
    await tester.pump(TokenAnimConfig.burrowEmerge);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(Opacity), findsNothing);
  });
}

