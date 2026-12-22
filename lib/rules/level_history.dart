import 'dart:convert';

import 'character.dart';
import 'rules_engine.dart';

/// Histórico de níveis: antes de cada subida, a ficha guarda as escolhas
/// do nível atual (classe, talentos, perícias, atributos, magias...). O
/// mestre pode "Resetar Nível": a ficha volta ao nível anterior com as
/// escolhas de antes, e um marco deixa o jogador escolher de novo.
///
/// Inventário, dinheiro, PV atuais, condições, anotações e roleplay não
/// voltam (são da mesa, não da evolução).

/// Partes da ficha que a subida de nível muda.
const levelBuildKeys = [
  'level',
  'classId',
  'ancestryId',
  'heritageId',
  'backgroundId',
  'build',
  'scores',
  'skillRanks',
  'saveRanks',
  'inputs',
  'keyAttribute',
  'classLevels',
  'features',
  'spells',
  'feats',
  'partialBoosts',
  'choices',
  'grantLedger',
];

const _historyKey = 'levelHistory';
const _resetsKey = 'levelResets';

/// Quantas vezes o mestre voltou o nível (a cópia atrasada do jogador, com
/// número menor, não desfaz o reset).
int resetCount(Character c) => (c.build[_resetsKey] as num?)?.toInt() ?? 0;

List<Map<String, dynamic>> levelHistory(Character c) =>
    [for (final x in ((c.build[_historyKey] as List?) ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];

/// Guarda as escolhas atuais antes de subir de nível.
void recordLevelSnapshot(Character c) {
  final j = jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>;
  final data = <String, dynamic>{for (final k in levelBuildKeys) if (j.containsKey(k)) k: j[k]};
  final b = data['build'];
  if (b is Map) {
    b.remove(_historyKey);
    b.remove(_resetsKey);
  }
  c.build[_historyKey] = [...levelHistory(c), {'level': c.level, 'data': data}];
}

/// Dá para voltar um nível (há escolhas guardadas do nível anterior).
bool canResetLevel(Character c) {
  final h = levelHistory(c);
  return h.isNotEmpty && (h.last['level'] as num?)?.toInt() == c.level - 1;
}

/// Copia as partes da evolução de [from] para [to] (mesmo objeto da mesa).
void copyBuild(Character from, Character to) {
  to
    ..level = from.level
    ..classId = from.classId
    ..ancestryId = from.ancestryId
    ..heritageId = from.heritageId
    ..backgroundId = from.backgroundId
    ..keyAttribute = from.keyAttribute;
  void maps<V>(Map<String, V> a, Map<String, V> b) => a
    ..clear()
    ..addAll(b);
  void lists(List<Map<String, dynamic>> a, List<Map<String, dynamic>> b) => a
    ..clear()
    ..addAll(b);
  maps(to.build, from.build);
  maps(to.scores, from.scores);
  maps(to.skillRanks, from.skillRanks);
  maps(to.saveRanks, from.saveRanks);
  maps(to.inputs, from.inputs);
  maps(to.choices, from.choices);
  maps(to.grantLedger, from.grantLedger);
  lists(to.classLevels, from.classLevels);
  lists(to.features, from.features);
  lists(to.spells, from.spells);
  lists(to.feats, from.feats);
  to.partialBoosts
    ..clear()
    ..addAll(from.partialBoosts);
}

/// Volta [c] ao nível anterior com as escolhas de antes. Devolve false se
/// não houver nível guardado.
bool resetLevel(RulesEngine e, Character c) {
  if (!canResetLevel(c)) return false;
  final h = levelHistory(c);
  final last = h.removeLast();
  final j = jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>;
  final data = Map<String, dynamic>.from(last['data'] as Map);
  for (final k in levelBuildKeys) {
    if (data.containsKey(k)) {
      j[k] = data[k];
    } else {
      j.remove(k);
    }
  }
  final resets = resetCount(c) + 1;
  final old = Character.fromJson(j);
  if (h.isEmpty) {
    old.build.remove(_historyKey);
  } else {
    old.build[_historyKey] = h;
  }
  copyBuild(old, c);
  c.build[_resetsKey] = resets;
  // Espaços/foco usados acima do que o nível anterior tem não fazem sentido.
  c.slotsUsed.removeWhere((k, _) => int.tryParse(k) != null && int.parse(k) > e.spellSlots(c).length);
  final max = e.maxHp(c);
  if (c.hp > max) c.hp = max;
  return true;
}
