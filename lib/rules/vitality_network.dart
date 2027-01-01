/// Rede de Vitalidade do Místico (SF2e; José, 30/12): reserva de PV que
/// enche no Refocar e no começo de cada turno em combate e que a ação
/// especial Transferir Vitalidade gasta para curar o místico ou um aliado
/// do vínculo. O gasto fica em `slotsUsed['vitality']` (zera no descanso
/// diário, como os espaços de magia).
library;

import 'dart:math';

import 'character.dart';
import 'rules_engine.dart';

const vitalityKey = 'vitality';

/// A ficha tem a Rede de Vitalidade (habilidade de classe do Místico).
bool hasVitalityNetwork(RulesEngine e, Character c) => e.classEntries(c).any(
      (entry) => e.featuresFor(c, entry).any((f) => f['id'] == 'vitality_network'),
    );

/// Capacidade: 6 + 4 PV por nível.
int vitalityMax(Character c) => 6 + 4 * c.level;

int vitalityLeft(Character c) => max(0, vitalityMax(c) - (c.slotsUsed[vitalityKey] ?? 0));

/// Quanto uma Transferir Vitalidade move: 10, +10 no 5º, 10º, 15º e 20º.
int transferCap(Character c) => 10 * (1 + c.level ~/ 5);

/// Recarga no começo do turno em combate: 4; mestre na CD de magia, 6;
/// lendário, 8.
int vitalityTurnRegain(RulesEngine e, Character c) {
  final dc = e.spellDc(c);
  final ab = e.castingAbility(c);
  if (dc == null || ab == null) return 4;
  final prof = dc - 10 - e.modifier(c, ab) - c.level;
  return prof >= 8 ? 8 : (prof >= 6 ? 6 : 4);
}

/// Gasta [n] PV da rede (no máximo o que sobra); devolve o gasto.
int spendVitality(Character c, int n) {
  final take = min(n, vitalityLeft(c));
  if (take > 0) c.slotsUsed[vitalityKey] = (c.slotsUsed[vitalityKey] ?? 0) + take;
  return take;
}

/// Devolve [n] PV à rede (null = enche toda). True se mudou algo.
bool regainVitality(Character c, [int? n]) {
  final spent = c.slotsUsed[vitalityKey] ?? 0;
  if (spent <= 0) return false;
  final left = n == null ? 0 : max(0, spent - n);
  if (left == 0) {
    c.slotsUsed.remove(vitalityKey);
  } else {
    c.slotsUsed[vitalityKey] = left;
  }
  return true;
}
