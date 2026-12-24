import 'dart:math';

import 'character.dart';
import 'house_rules.dart';
import 'rules_engine.dart';

/// Descansos da mesa (José, 22/12).
///
/// - [RestKind.supplies]: cada personagem gasta 1 suprimento; quem não tem
///   não recebe o descanso. Pedido pelos jogadores e aceito pelo mestre, ou
///   forçado pelo mestre. Só na exploração.
/// - [RestKind.free]: o mestre dá o descanso sem gastar suprimentos. Só na
///   exploração.
/// - [RestKind.supreme]: o mestre restaura tudo, em qualquer modo.
///
/// Descanso (supplies/free): recupera PV = modificador de Constituição
/// (mínimo 1) × nível, recupera espaços de magia, pontos de foco e usos
/// diários, tira fatigado, reduz drenado e condenado em 1 e tira ferido se
/// os PV ficarem cheios. Supremo: PV cheios e sem condições negativas.
enum RestKind { supplies, free, supreme }

bool isSupplies(Map item) => ((item['tags'] as List?) ?? const []).contains('supplies');

/// Suprimentos que o personagem carrega.
int suppliesOf(Character c) => c.inventory.where(isSupplies).fold(0, (a, i) => a + _qty(i));

int _qty(Map i) => (i['qty'] as num?)?.toInt() ?? 1;

/// Gasta 1 suprimento (o pacote some quando acaba). False = não tinha.
bool spendSupply(Character c) {
  final item = c.inventory.where((i) => isSupplies(i) && _qty(i) > 0).firstOrNull;
  if (item == null) return false;
  final left = _qty(item) - 1;
  if (left <= 0) {
    c.inventory.remove(item);
    c.equipped.removeWhere((_, id) => id == item['id']);
  } else {
    item['qty'] = left;
  }
  return true;
}

/// PV recuperados num descanso comum.
int restHealing(RulesEngine e, Character c) => max(1, e.modifier(c, 'con')) * max(1, c.level);

/// Condições que o descanso supremo tira.
const supremeClears = {
  'fatigued', 'drained', 'doomed', 'wounded', 'dying', 'unconscious', 'enfeebled', 'clumsy', 'stupefied',
  'sickened', 'frightened', 'slowed', 'stunned', 'confused', 'blinded', 'deafened', 'dazzled', 'paralyzed',
  'petrified', 'persistent-damage', 'off-guard', 'immobilized', 'grabbed', 'restrained', 'fascinated', 'fleeing',
  'controlled', 'stupified',
};

/// Aplica o descanso a [c]. Devolve os PV recuperados.
int applyRest(RulesEngine e, Character c, {bool supreme = false}) {
  final top = e.maxHp(c);
  final before = c.hp;
  c.hp = supreme ? top : min(top, max(0, c.hp) + restHealing(e, c));
  e.rest(c, long: true);
  void drop(String id, [int by = 99]) {
    final v = e.conditionValue(c, id);
    if (v > 0 || c.condition(id) != null) e.setConditionValue(c, id, max(0, v - by));
  }

  if (supreme) {
    for (final id in supremeClears) {
      drop(id);
    }
  } else {
    drop('fatigued');
    drop('drained', 1);
    drop('doomed', 1);
    if (c.hp >= top) drop('wounded');
    if (c.hp > 0) {
      drop('dying');
      drop('unconscious');
    }
  }
  return c.hp - before;
}

class RestOutcome {
  /// Quem descansou: personagem, PV recuperados e se gastou suprimento.
  final List<(Character, int, bool)> rested = [];

  /// Quem estava presente mas não tinha suprimentos (não descansou).
  final List<Character> noSupplies = [];
}

/// Personagens presentes no descanso: com dono que é jogador conectado.
/// Sem dono (ou do mestre) e dono fora do jogo não descansam.
List<Character> restParticipants(Iterable<Character> all, Set<String> online) => [
      for (final c in all)
        if (c.owner.isNotEmpty && c.owner != 'DM' && online.contains(c.owner)) c,
    ];

/// Algum presente tem suprimento (o descanso com suprimentos acontece)?
bool anyoneHasSupplies(Iterable<Character> present) => present.any((c) => suppliesOf(c) > 0);

RestOutcome performRest(RulesEngine e, Iterable<Character> present, RestKind kind) {
  final out = RestOutcome();
  for (final c in present) {
    var spent = false;
    if (kind == RestKind.supplies) {
      spent = spendSupply(c);
      if (!spent) {
        out.noSupplies.add(c);
        continue;
      }
    }
    final healed = applyRest(e, c, supreme: kind == RestKind.supreme);
    // Regras de casa: os PV recuperados curam membros; a armadura inteira volta.
    if (e.house.limbs || e.house.scars || e.house.armorHp) houseAfterRest(e, c, healed);
    out.rested.add((c, healed, spent));
  }
  return out;
}
