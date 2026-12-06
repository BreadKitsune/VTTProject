import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hub_augusto_vtt/ui/table/view_cull.dart';

void main() {
  test('retângulo visível segue a vista (arrastar e ampliar)', () {
    final t = TransformationController();
    final vp = TableViewport(t);
    expect(vp.scene(), isNull); // antes do layout: desenha tudo
    vp.size = const Size(800, 600);
    expect(vp.scene(margin: 0), const Rect.fromLTWH(0, 0, 800, 600));
    t.value = Matrix4.identity()
      ..translateByDouble(-1000, -500, 0, 1)
      ..scaleByDouble(2, 2, 1, 1);
    expect(vp.scene(margin: 0), const Rect.fromLTWH(500, 250, 400, 300));
  });

  test('batida só corre com algo animado na tela', () {
    final t = TransformationController();
    var onScreen = false;
    final tick = GatedTick(t, () => onScreen);
    void l() {}
    tick.addListener(l);
    expect(tick.running, isFalse);
    onScreen = true;
    t.value = Matrix4.identity()..translateByDouble(10, 0, 0, 1); // vista mudou
    expect(tick.running, isTrue);
    onScreen = false;
    tick.recheck();
    expect(tick.running, isFalse);
    onScreen = true;
    tick.removeListener(l); // ninguém ouvindo: para
    tick.recheck();
    expect(tick.running, isFalse);
    tick.dispose();
  });
}
