import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/ui/dice/dice3d.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final sides in [4, 6, 8, 10, 12, 20, 100]) {
    testWidgets('d$sides 3D rola e para sem erros', (tester) async {
      var landed = false;
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: Dice3D(sides: sides, result: sides == 100 ? 40 : sides, onLanded: () => landed = true),
        ),
      ));
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(landed, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('sobreposição de rolagem mostra o resultado e some', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDiceRoll(
            context,
            naturals: [17, 4],
            sides: 20,
            label: 'Tora · Atletismo',
            resultText: '17 + 5 = 22',
            style: const DiceStyle(),
          ),
          child: const Text('rolar'),
        ),
      ),
    ));
    await tester.tap(find.text('rolar'));
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('17 + 5 = 22'), findsOneWidget);
    expect(find.byType(Dice3D), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Dice3D), findsNothing);
  });
}
