import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hub_augusto_vtt/ui/widgets/damage_icons.dart';

/// Ícone do tipo de dano como sufixo (José, 24/12).
void main() {
  List<String> iconsIn(String text) {
    final span = damageSpan(text);
    final out = <String>[];
    span.visitChildren((s) {
      if (s is WidgetSpan) out.add(((s.child as Padding).child as DamageTypeIcon).type!.toLowerCase());
      return true;
    });
    return out;
  }

  test('todos os tipos têm ícone, inclusive nomes antigos e em português', () {
    for (final t in ['acid', 'bleed', 'bludgeoning', 'cold', 'electricity', 'fire', 'force', 'mental', 'piercing', 'poison',
        'precision', 'slashing', 'sonic', 'spirit', 'vitality', 'void', 'lightning', 'thunder', 'psychic', 'necrotic', 'radiant',
        'cortante', 'concussão', 'energia', 'trovejante', 'vitalidade']) {
      expect(damageIconAsset(t), isNotNull, reason: t);
    }
    expect(damageIconAsset('lightning'), damageIconAsset('electricity'));
    expect(damageIconAsset('banana'), isNull);
  });

  test('ícone só onde é dano', () {
    expect(iconsIn('1d8+1 cortante'), ['cortante']);
    expect(iconsIn('Dano: 9  ·  1d8+3 = 6+3 slashing'), ['slashing']);
    expect(iconsIn('Goblin: 5 fogo, 2d6 de frio'), ['fogo', 'frio']);
    expect(iconsIn('deals 2d6 fire damage'), ['fire']);
    expect(iconsIn('dano de fogo'), ['fogo']);
    expect(iconsIn('Força 18, mental'), isEmpty);
    expect(iconsIn('espada cortante'), isEmpty);
  });
}
