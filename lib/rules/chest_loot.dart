/// Geradores de conteúdo para os baús do mapa (mestre): valor monetário
/// médio, compra aleatória a partir de um valor e totalmente aleatório. A
/// recompensa por nível usa o gerador de tesouro (`treasure.dart`).
///
/// Preços na menor unidade do sistema; o preço do compêndio vale para o lote
/// (`per`) inteiro. Itens repetidos viram uma pilha só (um espaço).
library;

import 'treasure.dart';

class LootPick {
  LootPick(this.item, this.lots);

  final Map<String, dynamic> item;

  /// Quantos lotes (cada lote = `per` unidades).
  int lots;

  int get per => (item['per'] as num?)?.toInt() ?? 1;
  int get qty => lots * per;
  num get value => ((item['price'] as num?) ?? 0) * lots;
}

/// Itens que podem sair (preço conhecido, não de nave, raridades escolhidas).
List<Map<String, dynamic>> lootPool(List<Map<String, dynamic>> catalog, Set<String> rarities) =>
    catalog.where((i) => rewardCandidate(i, rarities)).toList()
      ..sort((a, b) => '${a['uuid'] ?? a['id']}'.compareTo('${b['uuid'] ?? b['id']}'));

void _add(List<LootPick> out, Map<String, dynamic> item, int lots) {
  final same = out.where((p) => p.item['id'] == item['id']).firstOrNull;
  if (same != null) {
    same.lots += lots;
  } else {
    out.add(LootPick(item, lots));
  }
}

/// [count] itens com preço perto de [average] (entre 60% e 140%; sem nenhum
/// nessa faixa, os 20 mais próximos).
List<LootPick> lootByAverage(List<Map<String, dynamic>> pool, num average, int count, SeededRandom rnd) {
  if (pool.isEmpty || count <= 0) return [];
  num price(Map i) => (i['price'] as num?) ?? 0;
  var window = pool.where((i) => price(i) >= average * 0.6 && price(i) <= average * 1.4).toList();
  if (window.isEmpty) {
    window = [...pool]..sort((a, b) => (price(a) - average).abs().compareTo((price(b) - average).abs()));
    window = window.take(20).toList();
  }
  final out = <LootPick>[];
  for (var k = 0; k < count; k++) {
    _add(out, window[rnd.nextInt(window.length)], 1);
  }
  return out;
}

/// Compra aleatória: vai sorteando itens que cabem no que sobra de [budget]
/// até acabar o dinheiro ou chegar a [maxStacks] pilhas.
List<LootPick> lootByBudget(List<Map<String, dynamic>> pool, num budget, int maxStacks, SeededRandom rnd) {
  final out = <LootPick>[];
  var left = budget;
  for (var guard = 0; guard < 200; guard++) {
    final affordable = [
      for (final i in pool)
        if (((i['price'] as num?) ?? 0) <= left && (out.length < maxStacks || out.any((p) => p.item['id'] == i['id']))) i,
    ];
    if (affordable.isEmpty) break;
    final it = affordable[rnd.nextInt(affordable.length)];
    _add(out, it, 1);
    left -= (it['price'] as num?) ?? 0;
  }
  return out;
}

/// Totalmente aleatório: de 1 a [maxStacks] pilhas de qualquer item (consumíveis
/// em 1 a 3 lotes).
List<LootPick> lootRandom(List<Map<String, dynamic>> pool, int maxStacks, SeededRandom rnd) {
  if (pool.isEmpty || maxStacks <= 0) return [];
  final n = 1 + rnd.nextInt(maxStacks);
  final out = <LootPick>[];
  for (var guard = 0; out.length < n && guard < n * 4; guard++) {
    final it = pool[rnd.nextInt(pool.length)];
    _add(out, it, isConsumableEntry(it) ? 1 + rnd.nextInt(3) : 1);
  }
  return out;
}
