/// Fabricação (ação Craft em tempo livre) e criação de itens pelo mestre.
///
/// Duas coisas diferentes, com comandos próprios:
/// - **Criar uma definição de campanha** (modelo homebrew): o mestre registra
///   preço, raridade, grau/runas, ações, usos e efeito; salvar NÃO entrega o
///   item a ninguém.
/// - **Fabricar uma unidade**: uma ficha usa a ação Craft (regras transcritas
///   em `item_rules.json`), o mestre decide o resultado e os materiais gastos
///   ficam registrados; só então nasce o exemplar.
library;

import 'character.dart';

/// Talento exigido para fabricar o item (pelos traços). PF2e: alquímico e
/// mágico; SF2e: soros (medicinais), mágico e tecnológico.
List<String> requiredCraftFeats(String system, Map<String, dynamic> item) {
  final t = ((item['traitIds'] as List?) ?? const []).map((e) => '$e').toSet();
  final out = <String>[];
  if (system == 'pf2e') {
    if (t.contains('alchemical')) out.add('Alchemical Crafting');
    if (t.contains('magical') || t.contains('arcane') || t.contains('divine') || t.contains('occult') || t.contains('primal')) {
      out.add('Magical Crafting');
    }
  } else if (system == 'sf2e') {
    if (t.contains('medical') || t.contains('serum') || t.contains('medicinal')) out.add('Serum Crafting');
    if (t.contains('magical')) out.add('Magical Crafting');
    if (t.contains('tech')) out.add('Tech Crafting');
  }
  return out;
}

/// CD típica para fabricar pelo nível (tabela do GM Core incluída no arquivo
/// de regras; nível 0 = 14) com o ajuste de raridade.
int craftDc(Map<String, dynamic>? rules, int level, String rarity) {
  final table = ((rules?['criacaoPeloMestre'] as Map?)?['PF2eCDTipicaItemMagicoPorNivel1a20'] as List?)?.cast<num>() ?? const [];
  final base = level <= 0 ? 14 : (level <= table.length ? table[level - 1].toInt() : 14 + level);
  final adj = switch (rarity) { 'uncommon' => 2, 'rare' => 5, 'unique' => 10, _ => 0 };
  return base + adj;
}

/// Problemas para a ficha fabricar o item (lista vazia = pode tentar).
/// Chaves de texto com parâmetros: (chave, {parâmetros}).
List<(String, Map<String, String>)> craftProblems({
  required String system,
  required Character c,
  required Map<String, dynamic> item,
  required int craftingRank,
  bool hasAccess = false,
}) {
  final out = <(String, Map<String, String>)>[];
  final lvl = (item['level'] as num?)?.toInt() ?? 0;
  if (craftingRank < 1) out.add(('craft.err.trained', const {}));
  if (lvl > c.level) out.add(('craft.err.level', {'n': '$lvl'}));
  if (lvl >= 17 && craftingRank < 4) {
    out.add(('craft.err.legendary', const {}));
  } else if (lvl >= 9 && craftingRank < 3) {
    out.add(('craft.err.master', const {}));
  }
  if ('${item['rarity'] ?? 'common'}' != 'common' && !hasAccess) out.add(('craft.err.access', const {}));
  final names = c.feats.map((f) => '${f['name'] ?? ''}'.toLowerCase()).toSet()
    ..addAll(c.features.map((f) => '${f['name'] ?? ''}'.toLowerCase()));
  for (final f in requiredCraftFeats(system, item)) {
    if (!names.any((n) => n.contains(f.toLowerCase()))) out.add(('craft.err.feat', {'feat': f}));
  }
  return out;
}

/// Grau de sucesso da ação Craft decidido pelo mestre.
enum CraftDegree { criticalSuccess, success, failure, criticalFailure }

/// Resultado de uma tentativa (o que é gasto e se nasce o item).
class CraftOutcome {
  CraftOutcome(this.degree, this.materialsSpent, this.completed, this.setupDays);

  final CraftDegree degree;

  /// Materiais consumidos (menor unidade).
  final int materialsSpent;

  /// O item ficou pronto (pagando o saldo na hora ou com dias extras).
  final bool completed;
  final int setupDays;
}

/// Aplica as regras da ação Craft. [price] é o preço do item (lote), em
/// menor unidade; [extraPaid] é o saldo pago para concluir (materiais além da
/// metade, já descontada a redução dos dias extras que o mestre informou).
CraftOutcome resolveCraft({
  required int price,
  required CraftDegree degree,
  required bool hasFormula,
  int extraPaid = 0,
}) {
  final half = (price + 1) ~/ 2;
  final setup = hasFormula ? 1 : 2;
  return switch (degree) {
    // Sucesso: gasta os materiais (metade) e conclui pagando o restante.
    CraftDegree.criticalSuccess || CraftDegree.success => CraftOutcome(degree, half + extraPaid, true, setup),
    // Falha: recupera tudo; nova tentativa recomeça a preparação.
    CraftDegree.failure => CraftOutcome(degree, 0, false, setup),
    // Falha crítica: perde 10% dos materiais fornecidos.
    CraftDegree.criticalFailure => CraftOutcome(degree, (half / 10).ceil(), false, setup),
  };
}

/// Comparáveis do mesmo sistema, nível e função (tipo/categoria), até [max].
List<Map<String, dynamic>> comparableItems(List<Map<String, dynamic>> catalog, Map<String, dynamic> item, {int max = 2}) {
  final lvl = (item['level'] as num?)?.toInt() ?? 0;
  final kind = '${item['kind'] ?? 'gear'}';
  final cat = item['category'];
  bool same(Map<String, dynamic> i) =>
      i['id'] != item['id'] && i['uuid'] != item['uuid'] && (i['level'] as num?)?.toInt() == lvl && '${i['kind'] ?? 'gear'}' == kind && i['price'] is num;
  final exact = catalog.where((i) => same(i) && i['category'] == cat).toList();
  final loose = catalog.where((i) => same(i) && i['category'] != cat).toList();
  int key(Map a, Map b) => '${a['uuid'] ?? a['id']}'.compareTo('${b['uuid'] ?? b['id']}');
  exact.sort(key);
  loose.sort(key);
  return [...exact, ...loose].take(max).toList();
}

/// Campos que o mestre precisa decidir (sem valor de referência).
List<String> unreferencedFields(Map<String, dynamic> def) => [
      for (final k in const ['price', 'level', 'rarity'])
        if (def[k] == null || (def[k] is String && (def[k] as String).isEmpty)) k,
      if (def['effect'] == null && def['notes'] == null) 'effect',
    ];
