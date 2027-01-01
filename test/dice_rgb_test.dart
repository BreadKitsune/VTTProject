import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/ui/dice/dice3d.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dado RGB (José, 31/12): cores giram e o número fica na cor oposta.
void main() {
  test('cores do RGB: número na cor oposta ao interior', () {
    for (final t in [0.0, 0.25, 0.5, 0.9]) {
      final (fill, edge, number) = DiceStyle.rgbAt(t);
      final hf = HSVColor.fromColor(fill).hue, hn = HSVColor.fromColor(number).hue;
      expect(((hn - hf) % 360 - 180).abs(), lessThan(2), reason: '$t');
      expect(HSVColor.fromColor(number).value, greaterThan(HSVColor.fromColor(fill).value));
      expect(edge, isNot(fill));
    }
    expect(DiceStyle.rgbAt(0).$1, isNot(DiceStyle.rgbAt(0.5).$1));
  });

  testWidgets('opção salva e o dado desenha no modo RGB', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final st = await AppSettings.load();
    expect(st.diceRgb, isFalse);
    st.diceRgb = true;
    expect(DiceStyle.of(st).rgb, isTrue);
    await tester.pumpWidget(MaterialApp(home: Center(child: Dice3D(sides: 20, result: 7, style: DiceStyle.of(st)))));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
