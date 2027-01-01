import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/spell_info.dart';

import 'game_data.dart';

/// Magias de efeito simples causam dano no VTT (José, 31/12): Arco Elétrico,
/// Atordoar, Lança Divina, Rajada de Vento, Garra Dilacerante, Pedra Arremessada.
void main() {
  Map spellOf(String sys, String id) =>
      ((gameJson(sys, '_actions.json', lang: null) as Map)['spells'] as List).cast<Map>().firstWhere((s) => s['id'] == id);

  test('pf2e: magias simples têm dano e salvaguarda certa', () {
    final arc = SpellInfo(Map<String, dynamic>.from(spellOf('pf2e', 'electric_arc')));
    expect(arc.damageDice, '2d4');
    expect(arc.damageType, 'electricity');
    expect(arc.halfOnSave, isTrue);
    expect(arc.needsTarget, isTrue);
    final daze = SpellInfo(Map<String, dynamic>.from(spellOf('pf2e', 'daze')));
    expect(daze.damageDice, '1d6');
    expect(daze.halfOnSave, isTrue, reason: 'Atordoar é salvaguarda básica de Vontade');
    for (final id in ['divine_lance', 'gale_blast', 'gouging_claw', 'focus_hurtling_stone']) {
      expect(SpellInfo(Map<String, dynamic>.from(spellOf('pf2e', id))).damageDice, isNotNull, reason: id);
    }
  });

  test('sf2e: Atordoar e Queimadura de Gelo são básicas', () {
    for (final id in ['daze', 'frostbite']) {
      expect(SpellInfo(Map<String, dynamic>.from(spellOf('sf2e', id))).halfOnSave, isTrue, reason: id);
    }
  });
}
