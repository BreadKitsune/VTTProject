/// Gerador de recompensas (tesouro por nível do grupo) para PF2e e SF2e.
///
/// Base: `games/_shared/item_rules.json` → `rules.sistemas.<id>.tesouroPorNivel`
/// e `rules.politicaGeradorVTT`. A tabela vale para quatro personagens e para
/// o nível inteiro; o total já inclui a moeda. O que já foi concedido naquele
/// nível fica no livro do baú (`stash.treasure[nível]`) e sai das cotas.
///
/// O sorteio usa uma semente guardada e a ordem estável dos itens (por UUID
/// ou ID), então a mesma semente com o mesmo estado repete a mesma prévia.
/// Gerar uma prévia não cria nada; só a operação `reward` (uma vez por
/// rewardId) entrega.
library;

/// Gerador pseudoaleatório pequeno e estável entre plataformas (mulberry32).
class SeededRandom {
  SeededRandom(int seed) : _s = seed & 0xFFFFFFFF;
  int _s;

  int nextInt(int max) {
    _s = (_s + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _s;
    t = _imul(t ^ (t >>> 15), t | 1);
    t ^= (t + _imul(t ^ (t >>> 7), t | 61)) & 0xFFFFFFFF;
    final r = (t ^ (t >>> 14)) & 0xFFFFFFFF;
    return max <= 0 ? 0 : r % max;
  }

  static int _imul(int a, int b) => (a * b) & 0xFFFFFFFF;
}

/// Linha da tabela de tesouro do nível.
class TreasureRow {
  TreasureRow(this.level, this.total, this.permanent, this.consumable, this.partyMoney, this.extraPcMoney);

  final int level;

  /// Orçamento total do nível (moeda incluída) na moeda da tabela.
  final num total;
  final Map<int, int> permanent;
  final Map<int, int> consumable;
  final num partyMoney;
  final num extraPcMoney;

  static TreasureRow? of(Map<String, dynamic>? rules, String system, int level) {
    final rows = (((rules?['sistemas'] as Map?)?[system] as Map?)?['tesouroPorNivel'] as List?) ?? const [];
    final r = rows.whereType<Map>().where((x) => x['nivel'] == level).firstOrNull;
    if (r == null) return null;
    Map<int, int> q(Object? l) => {
          for (final x in ((l as List?) ?? const []).whereType<Map>()) (x['nivelItem'] as num).toInt(): (x['quantidade'] as num).toInt(),
        };
    return TreasureRow(level, r['orcamentoTotal'] as num, q(r['permanentes']), q(r['consumiveis']), r['moedaDoGrupo'] as num,
        r['moedaPorPJAdicional'] as num);
  }
}

/// Fator da moeda da tabela para a menor unidade do sistema (PF2e: po → pc).
int tableMoneyFactor(String system) => system == 'pf2e' ? 100 : 1;

/// Classificação real do item: consumível (traço consumable, tipo consumível
/// ou munição; granadas são armas consumíveis) ou permanente.
bool isConsumableEntry(Map<String, dynamic> i) =>
    i['consumable'] == true ||
    i['kind'] == 'consumable' ||
    ((i['traitIds'] as List?) ?? const []).contains('consumable');

/// Entra no sorteio automático? (sistema próprio, preço conhecido, não único,
/// não tesouro monetário, não de nave).
bool rewardCandidate(Map<String, dynamic> i, Set<String> rarities) =>
    i['price'] is num &&
    (i['price'] as num) > 0 &&
    i['priceUnknown'] != true &&
    i['treasure'] != true &&
    i['starship'] != true &&
    i['rarity'] != 'unique' &&
    rarities.contains('${i['rarity'] ?? 'common'}');

class RewardLine {
  RewardLine({required this.item, required this.level, required this.consumable, required this.qty, required this.value});

  final Map<String, dynamic> item;
  final int level;
  final bool consumable;

  /// Unidades (lote inteiro quando o preço é por lote).
  final int qty;

  /// Valor na menor unidade.
  final num value;
}

class RewardPreview {
  RewardPreview({
    required this.system,
    required this.level,
    required this.partySize,
    required this.seed,
    required this.lines,
    required this.money,
    required this.openQuotas,
    required this.budget,
    required this.alreadyGranted,
    required this.manualAdjust,
  });

  final String system;
  final int level;
  final int partySize;
  final int seed;
  final List<RewardLine> lines;

  /// Moeda proposta (menor unidade).
  final int money;

  /// Cotas sem candidato: (permanente?, nível do item, quantidade).
  final List<(bool, int, int)> openQuotas;

  /// Orçamento total do nível para este grupo (menor unidade).
  final num budget;

  /// Valor já concedido neste nível (menor unidade).
  final num alreadyGranted;

  /// Grupo com menos de 4: ajuste manual sugerido (a tabela é para 4).
  final bool manualAdjust;

  num get itemsValue => lines.fold<num>(0, (a, l) => a + l.value);
  num get total => itemsValue + money;
  num get remaining => budget - alreadyGranted - total;

  String get rewardId => '$system-$level-$seed-${alreadyGranted.toInt()}';

  /// Cotas usadas por classificação e nível (para o livro do baú).
  Map<String, Map<String, int>> get quotaUse {
    final out = {'permanent': <String, int>{}, 'consumable': <String, int>{}};
    for (final l in lines) {
      final m = out[l.consumable ? 'consumable' : 'permanent']!;
      m['${l.level}'] = (m['${l.level}'] ?? 0) + 1;
    }
    return out;
  }
}

/// Gera a prévia do tesouro restante do nível.
///
/// [granted] = linha do livro do baú para o nível (`value`, `money`,
/// `permanent`/`consumable` por nível do item). [rarities] padrão: comum.
RewardPreview? generateReward({
  required Map<String, dynamic>? rules,
  required String system,
  required int level,
  required int partySize,
  required List<Map<String, dynamic>> catalog,
  required int seed,
  Map<String, dynamic>? granted,
  Set<String> rarities = const {'common'},
}) {
  final row = TreasureRow.of(rules, system, level);
  if (row == null) return null;
  final f = tableMoneyFactor(system);
  final extra = partySize - 4;
  final budget = (row.total + extra * row.extraPcMoney) * f;
  final moneyTarget = ((row.partyMoney + extra * row.extraPcMoney) * f).round();
  final g = granted ?? const {};
  final usedMoney = ((g['money'] as num?) ?? 0).toInt();
  Map<int, int> left(Map<int, int> q, Object? used) => {
        for (final e in q.entries) e.key: e.value - (((used as Map?)?['${e.key}'] as num?) ?? 0).toInt(),
      };
  final perm = left(row.permanent, g['permanent']);
  final cons = left(row.consumable, g['consumable']);

  // Ordem estável por UUID (ou ID) e índice por (classificação, nível).
  final pool = catalog.where((i) => rewardCandidate(i, rarities)).toList()
    ..sort((a, b) => '${a['uuid'] ?? a['id']}'.compareTo('${b['uuid'] ?? b['id']}'));
  final byKey = <String, List<Map<String, dynamic>>>{};
  for (final i in pool) {
    byKey.putIfAbsent('${isConsumableEntry(i)}|${(i['level'] as num?)?.toInt() ?? 0}', () => []).add(i);
  }

  final rnd = SeededRandom(seed);
  final lines = <RewardLine>[];
  final open = <(bool, int, int)>[];
  for (final (consumable, quotas) in [(false, perm), (true, cons)]) {
    final levels = quotas.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final lvl in levels) {
      final n = quotas[lvl]!;
      if (n <= 0) continue;
      final cands = byKey['$consumable|$lvl'] ?? const [];
      if (cands.isEmpty) {
        open.add((!consumable, lvl, n));
        continue;
      }
      for (var k = 0; k < n; k++) {
        final it = cands[rnd.nextInt(cands.length)];
        final per = (it['per'] as num?)?.toInt() ?? 1;
        lines.add(RewardLine(item: it, level: lvl, consumable: consumable, qty: per, value: it['price'] as num));
      }
    }
  }
  final money = (moneyTarget - usedMoney).clamp(0, 1 << 52);
  return RewardPreview(
    system: system,
    level: level,
    partySize: partySize,
    seed: seed,
    lines: lines,
    money: money,
    openQuotas: open,
    budget: budget,
    alreadyGranted: (g['value'] as num?) ?? 0,
    manualAdjust: partySize < 4,
  );
}
