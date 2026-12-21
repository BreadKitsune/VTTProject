/// Tiers universais de itens (José, 1.11): valem para todos os sistemas.
///
/// - -1 amaldiçoado (roxo escuro), 0 comum (sem aura), 1 incomum (branco),
///   2 raro (amarelo), 3 épico (roxo), 4 mestre (azul), 5 lendário (vermelho).
/// - `item['tier']` grava a escolha do mestre (itens customizados, ou o tier
///   trocado ao entregar). Sem ela, o tier sai dos dados do sistema:
///   raridade (incomum 1, raro 2, único 3), nível dos itens mágicos do PF2e
///   (1–4: 1, 5–8: 2, 9–12: 3, 13–16: 4, 17+: 5) e grau das armas e armaduras
///   do SF2e (tático 1, avançado 2, superior 3, elite 4, supremo/paradigma 5).
///   Vale o maior.
/// - Itens mágicos chegam aos jogadores não identificados: o mestre vê tudo e
///   pode revelar (`identified`) ou marcar qualquer item como não
///   identificado (`unidentified`).
///
/// Dart puro (sem Flutter) para os testes.
library;

const int tierCursed = -1;
const int tierMin = -1;
const int tierMax = 5;

/// Chave de texto do nome de cada tier (`item.tier.<n>`).
String tierKey(int tier) => 'item.tier.${tier < 0 ? 'cursed' : tier}';

const _rarityTier = {'uncommon': 1, 'rare': 2, 'unique': 3};
const _gradeTier = {'tactical': 1, 'advanced': 2, 'superior': 3, 'elite': 4, 'ultimate': 5, 'paragon': 5};
const _magicTraits = {'magical', 'invested', 'arcane', 'divine', 'occult', 'primal', 'rune', 'cursed', 'artifact', 'intelligent'};

List<String> _traits(Map item) => [for (final t in ((item['traitIds'] as List?) ?? const [])) '$t'];

bool isCursedItem(Map item) => item['cursed'] == true || _traits(item).contains('cursed') || item['tier'] == tierCursed;

/// Item mágico (pelos traços, por runas/bônus ou marcado no criador).
bool isMagicItem(Map item) =>
    item['magic'] == true ||
    _traits(item).any(_magicTraits.contains) ||
    ((item['enhancement'] ?? item['potency']) as num? ?? 0) > 0 ||
    ((item['striking'] as num?) ?? 0) > 0 ||
    (item['runes'] is List && (item['runes'] as List).isNotEmpty);

/// Tier automático (sem a escolha do mestre).
int autoTier(Map item) {
  if (isCursedItem(item)) return tierCursed;
  var t = _rarityTier['${item['rarity']}'] ?? 0;
  final grade = _gradeTier['${item['grade']}'];
  if (grade != null && grade > t) t = grade;
  if (isMagicItem(item)) {
    final level = (item['level'] as num?)?.toInt() ?? 0;
    final byLevel = level <= 0 ? 1 : ((level - 1) ~/ 4 + 1).clamp(1, tierMax);
    if (byLevel > t) t = byLevel;
  }
  return t.clamp(tierMin, tierMax);
}

/// Tier do item: o do mestre, se houver; senão o automático.
int itemTier(Map item) {
  final t = item['tier'];
  if (t is num) return t.toInt().clamp(tierMin, tierMax);
  return autoTier(item);
}

/// O mestre troca o tier ([tier] null volta ao automático).
void setItemTier(Map<String, dynamic> item, int? tier) {
  if (tier == null) {
    item.remove('tier');
  } else {
    item['tier'] = tier.clamp(tierMin, tierMax);
  }
}

/// Não identificado: marcado pelo mestre, ou mágico ainda não revelado.
bool isUnidentified(Map item) => item['unidentified'] == true || (isMagicItem(item) && item['identified'] != true);

/// O mestre revela (ou volta a esconder) o item.
void setIdentified(Map<String, dynamic> item, bool identified) {
  if (identified) {
    item.remove('unidentified');
    item['identified'] = true;
  } else {
    item.remove('identified');
    item['unidentified'] = true;
  }
}

/// O jogador vê só "item não identificado" (o mestre vê tudo).
bool hiddenFor(Map item, {required bool isDm}) => !isDm && isUnidentified(item);
