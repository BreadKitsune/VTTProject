import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/rules/creature_art.dart';

/// Ícones das invocações (José, 31/12): invocações, companheiros e
/// criaturas parecidas do bestiário usam a arte; todo arquivo existe.
void main() {
  test('toda imagem do catálogo de arte existe', () {
    for (final a in creatureArts) {
      expect(File(a.asset).existsSync(), isTrue, reason: a.asset);
    }
    expect(creatureArts.where((a) => a.group == 'invocacoes' && a.system == 'pf2e').length, 140);
  });

  test('invocação, companheiro e bestiário pegam o ícone', () {
    expect(creatureArtFor('pf2e', {'id': 'wolf'}), 'assets/creatures/pf2e/invocacoes__lobo_cinza.png');
    expect(creatureArtFor('pf2e', {'id': 'pf2e_wolf'}), 'assets/creatures/pf2e/invocacoes__lobo_cinza.png');
    expect(creatureArtFor('pf2e', {'id': 'pf2e_air_elemental'}), 'assets/creatures/pf2e/invocacoes__elemental_de_ar.png');
    expect(creatureArtFor('sf2e', {'id': 'giant_centipede'}), 'assets/creatures/sf2e/invocacoes__centopeia.png');
    // As imagens antigas continuam valendo onde já casavam.
    expect(creatureArtFor('pf2e', {'id': 'animated_armor'}), 'assets/creatures/pf2e/criaturas__armadura_animada.png');
  });
}
