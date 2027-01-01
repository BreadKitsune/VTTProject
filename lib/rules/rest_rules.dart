import 'dart:math';

import 'ancestry_rules.dart' show shortRestUsePrefix;
import 'character.dart';
import 'house_rules.dart';
import 'rules_engine.dart';
import 'vitality_network.dart';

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

/// Descanso curto individual (10 minutos de exploração, como nos dois
/// sistemas): Refocar devolve 1 ponto de foco, as habilidades "1 vez a cada
/// X minutos" voltam e o amedrontado (que cai 1 por rodada) some. Não cura
/// PV nem devolve espaços ou usos por descanso; não gasta suprimento e pode
/// ser repetido (cada 10 minutos, mais 1 ponto de foco).
class ShortRestOutcome {
  const ShortRestOutcome({required this.focus, required this.uses, required this.cleared});

  /// Pontos de foco recuperados (0 ou 1).
  final int focus;

  /// Habilidades por minuto que voltaram.
  final int uses;

  /// Condições que acabaram.
  final List<String> cleared;

  bool get anything => focus > 0 || uses > 0 || cleared.isNotEmpty;
}


/// Condições que acabam em 10 minutos de descanso.
const shortRestClears = {'frightened'};

ShortRestOutcome performShortRest(RulesEngine e, Character c) {
  final spent = c.slotsUsed['focus'] ?? 0;
  if (spent > 0) c.slotsUsed['focus'] = spent - 1;
  // Refocar enche a Rede de Vitalidade do Místico.
  regainVitality(c);
  final uses = c.slotsUsed.keys.where((k) => k.startsWith(shortRestUsePrefix)).toList();
  for (final k in uses) {
    c.slotsUsed.remove(k);
  }
  final cleared = <String>[];
  for (final id in shortRestClears) {
    if (e.conditionValue(c, id) > 0 || c.condition(id) != null) {
      e.setConditionValue(c, id, 0);
      cleared.add(id);
    }
  }
  return ShortRestOutcome(focus: spent > 0 ? 1 : 0, uses: uses.length, cleared: cleared);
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
