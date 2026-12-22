import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/foundry_catalog.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

/// Bônus fixos dos talentos (FlatModifier do Foundry) funcionando na ficha:
/// dano por tipo (Queime! do goblin) e bônus em testes.
void main() {
  test('FlatModifier vira concessão (ou fica manual quando depende do alvo)', () {
    expect(flatModifierGrant({'key': 'FlatModifier', 'selector': 'spell-damage', 'damageType': 'fire', 'type': 'status', 'value': 'max(floor(@spell.level/2), 1)'}), [
      {'type': 'damageMod', 'on': 'spell', 'value': 'max(floor(rank/2), 1)', 'bonusType': 'status', 'damageType': 'fire'},
    ]);
    expect(flatModifierGrant({'key': 'FlatModifier', 'selector': 'reflex', 'type': 'circumstance', 'value': 1}), [
      {'type': 'modifier', 'to': ['saves'], 'skills': ['reflex'], 'amount': 1, 'bonusType': 'circumstance'},
    ]);
    // Persistente fica para o mestre; seletor desconhecido também.
    expect(flatModifierGrant({'key': 'FlatModifier', 'selector': 'damage', 'damageType': 'fire', 'damageCategory': 'persistent', 'value': 1}), isNull);
    expect(flatModifierGrant({'key': 'FlatModifier', 'selector': 'class-dc', 'value': 1}), isNull);
  });

  group('Queime! (goblin)', () {
    final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
    final goblinId = e.ancestries.firstWhere((a) => '${a['id']}'.contains('goblin'))['id'];
    Character goblin({bool feat = true}) {
      final c = Character(id: 'g', name: 'Fagulha', ancestryId: '$goblinId')..level = 7;
      if (feat) c.feats.add({'id': 'burn_it', 'name': 'Burn It!', 'type': 'ancestry', 'level': 1});
      e.syncGrants(c);
      return c;
    }

    test('magias de fogo: metade do grau (mínimo 1); outro tipo não', () {
      final c = goblin();
      expect(e.damageModifier(c, on: 'spell', damageType: 'fire', rank: 1), 1);
      expect(e.damageModifier(c, on: 'spell', damageType: 'fire', rank: 4), 2);
      expect(e.damageModifier(c, on: 'spell', damageType: 'cold', rank: 4), 0);
      expect(e.damageModifier(goblin(feat: false), on: 'spell', damageType: 'fire', rank: 4), 0);
    });

    test('golpes: só itens alquímicos de fogo, 1/4 do nível do item', () {
      final c = goblin();
      expect(e.damageModifier(c, on: 'strike', damageType: 'fire', traits: ['alchemical', 'bomb'], itemLevel: 11), 2);
      expect(e.damageModifier(c, on: 'strike', damageType: 'fire', traits: ['alchemical'], itemLevel: 1), 1);
      expect(e.damageModifier(c, on: 'strike', damageType: 'fire', traits: ['magical']), 0, reason: 'arma de fogo não alquímica');
    });
  });
}
