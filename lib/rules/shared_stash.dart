import 'dart:convert';

import 'character.dart';

/// Baú comunitário da campanha ("Baú do viajante") e as transferências de
/// itens entre fichas.
///
/// Regras (José, 1.10):
/// - Um baú por campanha, salvo em `campaign['stash']`, compartilhado entre o
///   mestre e os jogadores. Por convenção do VTT ele está à mão durante a
///   exploração; em turnos e combate nada se move (interface e mestre).
/// - Cada transferência é UMA operação atômica aplicada só no mestre: valida
///   quem pede, o modo, a origem, os destinos, a revisão da origem e as
///   quantidades (inteiras e positivas) e grava débito, créditos e histórico
///   juntos. O `opId` torna a operação idempotente (repetir não move de novo).
/// - Cada pilha/exemplar tem ID de instância; o modelo do compêndio fica em
///   `compendiumId`/`uuid`. Só pilhas equivalentes em tudo se juntam.
/// - Fichas guardam `invRev`: o mestre aumenta a cada transferência, e uma
///   ficha de jogador com revisão antiga não devolve itens que já saíram
///   ([mergeIncomingInventory]).
///
/// Tudo aqui é Dart puro (sem Flutter) para os testes de rede e de economia.

/// Tipos de operação.
abstract final class StashOpKind {
  /// Separar pilha (mesma ficha, nova pilha).
  static const split = 'split';

  /// Dar a um jogador / retirar do baú / enviar ao baú (um destino).
  static const give = 'give';

  /// Dividir entre jogadores (vários destinos; resto fica na origem).
  static const distribute = 'distribute';

  /// Moeda entre fichas e baú (na menor unidade do sistema).
  static const money = 'money';

  /// Recompensa confirmada pelo mestre (itens criados + moeda), uma vez por
  /// `rewardId`.
  static const reward = 'reward';
}

/// Onde a pilha está ou para onde vai: uma ficha, o baú do viajante ou um
/// baú do mapa.
class StashPlace {
  const StashPlace.stash()
      : charId = null,
        mapId = null,
        chestId = null;
  const StashPlace.character(String this.charId)
      : mapId = null,
        chestId = null;
  const StashPlace.chest(String this.mapId, String this.chestId) : charId = null;

  final String? charId;
  final String? mapId;
  final String? chestId;

  /// Baú do viajante (o comunitário).
  bool get isStash => charId == null && chestId == null;

  /// Baú colocado num mapa.
  bool get isChest => chestId != null;

  /// Ficha de personagem.
  bool get isChar => charId != null;

  /// Chave da revisão enviada junto (`stash`, id da ficha ou `chest:mapa:baú`).
  String get revKey => isStash ? 'stash' : isChest ? 'chest:$mapId:$chestId' : charId!;

  Map<String, dynamic> toJson() => isStash
      ? {'type': 'stash'}
      : isChest
          ? {'type': 'chest', 'map': mapId, 'id': chestId}
          : {'type': 'char', 'id': charId};

  static StashPlace? fromJson(Object? j) {
    if (j is! Map) return null;
    if (j['type'] == 'stash') return const StashPlace.stash();
    final id = j['id'];
    if (j['type'] == 'chest') {
      final map = j['map'];
      return map is String && map.isNotEmpty && id is String && id.isNotEmpty ? StashPlace.chest(map, id) : null;
    }
    return j['type'] == 'char' && id is String && id.isNotEmpty ? StashPlace.character(id) : null;
  }

  @override
  bool operator ==(Object other) => other is StashPlace && other.charId == charId && other.mapId == mapId && other.chestId == chestId;

  @override
  int get hashCode => Object.hash(charId, mapId, chestId);
}

/// Recipiente de itens fora das fichas: o baú do viajante e os baús do mapa.
abstract class ItemContainer {
  List<Map<String, dynamic>> get items;
  int get money;
  set money(int v);
  int get rev;
  set rev(int v);

  /// Pilhas que cabem (fora as que estão dentro de recipientes).
  int get slots;

  /// Nome para mostrar.
  String label(bool pt);

  /// Mestre bloqueou a retirada (itens no chão): jogadores só olham.
  bool get pickupLocked;
}

/// O baú do viajante visto como recipiente (sem limite de espaços).
class _StashBox implements ItemContainer {
  _StashBox(this.stash);
  final Map<String, dynamic> stash;

  @override
  List<Map<String, dynamic>> get items => stash['items'] as List<Map<String, dynamic>>;
  @override
  int get money => stash['money'] as int;
  @override
  set money(int v) => stash['money'] = v;
  @override
  int get rev => stash['rev'] as int;
  @override
  set rev(int v) => stash['rev'] = v;
  @override
  int get slots => 1 << 30;
  @override
  String label(bool pt) => pt ? 'Baú do viajante' : "Traveler's chest";
  @override
  bool get pickupLocked => false;
}

/// Pilhas que ocupam espaço no recipiente (as de dentro de bolsas não contam).
int usedSlots(ItemContainer box) => box.items.where((i) => i['containerId'] == null).length;

/// Resultado de uma operação aplicada (ou recusada) no mestre.
class StashResult {
  StashResult._(this.ok, this.error, {this.duplicate = false, this.touched = const {}, this.giftFor = const {}});

  factory StashResult.fail(String error) => StashResult._(false, error);

  final bool ok;

  /// Chave de texto do motivo (ex.: `stash.err.mode`).
  final String? error;

  /// A operação já tinha sido aplicada antes (repetição/reconexão): nada mudou.
  final bool duplicate;

  /// Fichas alteradas (o baú aparece como '' quando mudou).
  final Set<String> touched;

  /// Fichas que recebem o aviso de presente (um por operação).
  final Set<String> giftFor;
}

/// Contexto do mestre para aplicar uma operação.
class StashContext {
  StashContext({
    required this.characters,
    required this.campaign,
    required this.mode,
    required this.isEquippable,
    required this.unequip,
    this.moneyTotal,
    this.setMoneyTotal,
    this.chest,
    this.reach,
  });

  final List<Character> characters;
  final Map<String, dynamic> campaign;

  /// Modo atual da mesa (`exploration`, `turns`, `combat`).
  final String mode;

  /// Equipáveis nunca empilham (regra do inventário).
  final bool Function(Map<String, dynamic> item) isEquippable;

  /// Desequipa o exemplar pelo fluxo existente (duas mãos inclusive).
  final void Function(Character c, String itemId) unequip;

  final int Function(Character c)? moneyTotal;
  final void Function(Character c, int total)? setMoneyTotal;

  /// Baú do mapa pelo id (null = não existe mais).
  final ItemContainer? Function(String mapId, String chestId)? chest;

  /// O jogador [by] tem um token em alcance corpo a corpo do baú?
  final bool Function(String by, String mapId, String chestId)? reach;

  Character? char(String? id) => characters.where((c) => c.id == id).firstOrNull;

  /// Recipiente do lugar (baú do viajante ou do mapa); null para fichas.
  ItemContainer? box(StashPlace p) => p.isStash
      ? _StashBox(stashOf(campaign))
      : p.isChest
          ? chest?.call(p.mapId!, p.chestId!)
          : null;

  /// Quem pede alcança o baú do mapa? (mestre sempre)
  bool reaches(String by, StashPlace p) => !p.isChest || by == 'DM' || (reach?.call(by, p.mapId!, p.chestId!) ?? false);
}

/// Campos que não identificam o item (posição, presente, quantidade...).
const _volatile = {'id', 'qty', 'cell', 'gift', 'giftQty', 'giftOp'};

int qtyOf(Map item) => (item['qty'] as num?)?.toInt() ?? 1;

/// Assinatura de equivalência: duas pilhas só se juntam se forem iguais em
/// todas as propriedades mecânicas e de identificação (cargas, runas,
/// material, avarias, notas, recipiente...).
String stackSignature(Map<String, dynamic> item) {
  Object? canon(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => '$k').toList()..sort();
      return {for (final k in keys) k: canon(v[k])};
    }
    if (v is List) return [for (final x in v) canon(x)];
    return v;
  }

  return jsonEncode(canon({for (final e in item.entries) if (!_volatile.contains(e.key)) e.key: e.value}));
}

/// Pode juntar [a] com [b]? Itens equipáveis e recipientes com conteúdo não.
bool canMerge(Map<String, dynamic> a, Map<String, dynamic> b, bool Function(Map<String, dynamic>) isEquippable) {
  if (isEquippable(a) || isEquippable(b)) return false;
  return stackSignature(a) == stackSignature(b);
}

/// Itens dentro do recipiente [id] (recursivo), sem o próprio.
List<Map<String, dynamic>> containedIn(List<Map<String, dynamic>> list, String id) {
  final out = <Map<String, dynamic>>[];
  final seen = <String>{id};
  var frontier = [id];
  while (frontier.isNotEmpty) {
    final next = <String>[];
    for (final i in list) {
      final parent = i['containerId'];
      final iid = '${i['id']}';
      if (parent is String && frontier.contains(parent) && seen.add(iid)) {
        out.add(i);
        next.add(iid);
      }
    }
    frontier = next;
  }
  return out;
}

/// Colocar [itemId] dentro de [containerId] criaria um ciclo?
bool wouldCycle(List<Map<String, dynamic>> list, String itemId, String? containerId) {
  if (containerId == null) return false;
  if (containerId == itemId) return true;
  return containedIn(list, itemId).any((i) => i['id'] == containerId);
}

/// Junta [piece] na lista (numa pilha equivalente, se houver) ou acrescenta.
/// Devolve a pilha onde ficou.
Map<String, dynamic> addStack(List<Map<String, dynamic>> list, Map<String, dynamic> piece,
    bool Function(Map<String, dynamic>) isEquippable, {bool merge = true}) {
  if (merge) {
    final same = list.where((i) => canMerge(i, piece, isEquippable)).firstOrNull;
    if (same != null) {
      same['qty'] = qtyOf(same) + qtyOf(piece);
      for (final k in const ['gift', 'giftQty', 'giftOp']) {
        if (piece.containsKey(k)) same[k] = piece[k];
      }
      return same;
    }
  }
  list.add(piece);
  return piece;
}

/// O mestre trancou o baú do viajante (`stash['locked']`): os jogadores
/// continuam guardando itens e moedas, mas só o mestre tira.
bool isStashLocked(Map<String, dynamic> stash) => stash['locked'] == true;

Map<String, dynamic> stashOf(Map<String, dynamic> campaign) {
  final s = campaign['stash'];
  if (s is Map<String, dynamic>) {
    s['items'] = _maps(s['items']);
    s['history'] = _maps(s['history']);
    if (s['ops'] is! Map<String, dynamic>) s['ops'] = Map<String, dynamic>.from((s['ops'] as Map?) ?? const {});
    if (s['treasure'] is! Map<String, dynamic>) s['treasure'] = Map<String, dynamic>.from((s['treasure'] as Map?) ?? const {});
    s['rev'] = (s['rev'] as num?)?.toInt() ?? 0;
    s['money'] = (s['money'] as num?)?.toInt() ?? 0;
    return s;
  }
  // Save antigo (ou baú em formato de outro tipo): começa vazio.
  final fresh = <String, dynamic>{
    'rev': 0,
    'items': <Map<String, dynamic>>[],
    'money': 0,
    'history': <Map<String, dynamic>>[],
    'ops': <String, dynamic>{},
    'treasure': <String, dynamic>{},
  };
  if (s is Map) {
    fresh.addAll(Map<String, dynamic>.from(s));
    return stashOf(campaign..['stash'] = fresh);
  }
  campaign['stash'] = fresh;
  return fresh;
}

List<Map<String, dynamic>> _maps(Object? v) {
  if (v is List<Map<String, dynamic>>) return v;
  return ((v as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
}

Map<String, dynamic> _copy(Map<String, dynamic> m) => jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

/// Quem pode mexer na ficha: o dono ou o mestre.
bool controls(String by, Character c) => by == 'DM' || c.owner == by;

/// Ficha que pode receber itens (qualquer ficha da campanha).
bool eligibleTarget(Character c) => true;

/// Revisões atuais que o cliente manda junto (para o mestre conferir).
Map<String, int> currentRevs(StashContext ctx, StashPlace from) => {
      from.revKey: from.isChar ? ctx.char(from.charId)?.invRev ?? 0 : ctx.box(from)?.rev ?? 0,
    };

/// Monta uma operação (cliente ou mestre). [moves] = destino → quantidade.
Map<String, dynamic> buildOp({
  required String opId,
  required String kind,
  required String by,
  required StashPlace from,
  String? itemId,
  required List<(StashPlace, int)> moves,
  required Map<String, int> revs,
  required String mode,
}) =>
    {
      'opId': opId,
      'kind': kind,
      'by': by,
      'from': from.toJson(),
      'itemId': ?itemId,
      'moves': [for (final (to, q) in moves) {'to': to.toJson(), 'qty': q}],
      'revs': revs,
      'mode': mode,
    };

/// Divisão igualitária inteira: cada destino recebe `qty ~/ n`; o resto
/// (padrão) fica na origem.
(int each, int rest) evenSplit(int qty, int targets) => targets <= 0 ? (0, qty) : (qty ~/ targets, qty % targets);

/// Aplica [op] no mestre. Ou tudo, ou nada.
StashResult applyStashOp(StashContext ctx, Map<String, dynamic> op) {
  final stash = stashOf(ctx.campaign);
  final ops = stash['ops'] as Map<String, dynamic>;
  final opId = op['opId'];
  if (opId is! String || opId.isEmpty) return StashResult.fail('stash.err.invalid');
  if (ops.containsKey(opId)) return StashResult._(true, null, duplicate: true);
  final by = '${op['by'] ?? ''}';
  final kind = '${op['kind'] ?? ''}';
  if (by.isEmpty) return StashResult.fail('stash.err.invalid');

  if (kind == StashOpKind.reward) return _applyReward(ctx, stash, op, opId, by);

  final from = StashPlace.fromJson(op['from']);
  if (from == null) return StashResult.fail('stash.err.invalid');
  final moves = <(StashPlace, int)>[];
  for (final m in ((op['moves'] as List?) ?? const []).whereType<Map>()) {
    final to = StashPlace.fromJson(m['to']);
    final q = m['qty'];
    if (to == null || q is! int || q <= 0) return StashResult.fail('stash.err.qty');
    moves.add((to, q));
  }
  if (moves.isEmpty) return StashResult.fail('stash.err.qty');

  // Movimentação compartilhada só na exploração (o modo de quando o diálogo
  // abriu também tem de ser exploração: trocou no meio = recusa). Baú do
  // mapa é um objeto à mão: vale em qualquer modo, com alcance corpo a corpo.
  final withChest = from.isChest || moves.any((m) => m.$1.isChest);
  if (!withChest && (ctx.mode != 'exploration' || op['mode'] != 'exploration')) return StashResult.fail('stash.err.mode');

  // Origem e permissões.
  final src = from.isChar ? ctx.char(from.charId) : null;
  final srcBox = from.isChar ? null : ctx.box(from);
  if (from.isChar ? src == null : srcBox == null) return StashResult.fail('stash.err.source');
  if (src != null && !controls(by, src)) return StashResult.fail('stash.err.control');
  if (!ctx.reaches(by, from)) return StashResult.fail('chest.err.reach');
  // Baú do viajante trancado pelo mestre: jogadores guardam, mas não retiram.
  if (from.isStash && by != 'DM' && isStashLocked(stash)) return StashResult.fail('stash.err.locked');
  // Itens no chão bloqueados pelo mestre: jogadores só olham.
  if (by != 'DM' && (srcBox?.pickupLocked ?? false)) return StashResult.fail('chest.err.locked');
  for (final (to, _) in moves) {
    if (!to.isChar) {
      if (ctx.box(to) == null) return StashResult.fail('stash.err.target');
      if (!ctx.reaches(by, to)) return StashResult.fail('chest.err.reach');
      continue;
    }
    final c = ctx.char(to.charId);
    if (c == null || !eligibleTarget(c)) return StashResult.fail('stash.err.target');
    // De um baú, o jogador só retira para uma ficha que controla.
    if (!from.isChar && !controls(by, c)) return StashResult.fail('stash.err.control');
  }
  if (kind == StashOpKind.split && moves.any((m) => m.$1 != from)) return StashResult.fail('stash.err.invalid');
  if (kind != StashOpKind.split && moves.any((m) => m.$1 == from)) return StashResult.fail('stash.err.target');

  // Revisão da origem: quem abriu o diálogo viu esta versão.
  final revs = (op['revs'] as Map?) ?? const {};
  final curRev = srcBox?.rev ?? src!.invRev;
  final sentRev = revs[from.revKey];
  if (sentRev is! int || sentRev != curRev) return StashResult.fail('stash.err.stale');

  final total = moves.fold<int>(0, (a, m) => a + m.$2);
  final touched = <String>{};
  final giftFor = <String>{};
  final changedBoxes = <StashPlace>{};
  final history = <String, dynamic>{
    'at': DateTime.now().toIso8601String(),
    'opId': opId,
    'kind': kind,
    'by': by,
    'from': from.toJson(),
  };

  if (kind == StashOpKind.money) {
    if (ctx.moneyTotal == null || ctx.setMoneyTotal == null) return StashResult.fail('stash.err.invalid');
    final have = srcBox?.money ?? ctx.moneyTotal!(src!);
    if (total > have) return StashResult.fail('stash.err.qty');
    if (srcBox != null) {
      srcBox.money = have - total;
      changedBoxes.add(from);
    } else {
      ctx.setMoneyTotal!(src!, have - total);
    }
    for (final (to, q) in moves) {
      final box = ctx.box(to);
      if (box != null) {
        box.money += q;
        changedBoxes.add(to);
      } else {
        final c = ctx.char(to.charId)!;
        ctx.setMoneyTotal!(c, ctx.moneyTotal!(c) + q);
        touched.add(c.id);
      }
    }
    history['money'] = total;
  } else {
    final list = srcBox?.items ?? src!.inventory;
    final itemId = op['itemId'];
    final item = list.where((i) => i['id'] == itemId).firstOrNull;
    if (item == null) return StashResult.fail('stash.err.gone');
    final have = qtyOf(item);
    if (total > have || (kind == StashOpKind.split && total >= have)) return StashResult.fail('stash.err.qty');
    final inner = containedIn(list, '${item['id']}');
    // Recipiente com conteúdo vai inteiro, para um destino só.
    if (inner.isNotEmpty && (total != have || moves.length != 1)) return StashResult.fail('stash.err.container');

    final whole = total == have && moves.length == 1;
    final base = _copy(item)..remove('cell');
    for (final k in const ['gift', 'giftQty', 'giftOp']) {
      base.remove(k);
    }
    base.remove('containerId'); // sai do recipiente de origem
    // Vínculos do portador anterior: investimento e fonte instalada numa
    // arma dele acabam; o saldo (cargas) é do objeto e vai junto.
    base
      ..remove('invested')
      ..remove('installedIn');

    // Espaços: baú do mapa tem limite de pilhas (confere antes de mudar algo).
    final need = <StashPlace, int>{};
    for (final (to, _) in moves) {
      final box = ctx.box(to);
      if (box == null) continue;
      final merges = kind != StashOpKind.split && box.items.any((i) => !identical(i, item) && canMerge(i, base, ctx.isEquippable));
      if (!merges) need[to] = (need[to] ?? 0) + 1;
    }
    for (final e in need.entries) {
      final box = ctx.box(e.key)!;
      final freed = e.key == from && total == have && item['containerId'] == null ? 1 : 0;
      if (usedSlots(box) - freed + e.value > box.slots) return StashResult.fail('chest.err.full');
    }

    if (src != null && src.equipped.containsValue(item['id']) && total == have) ctx.unequip(src, '${item['id']}');
    if (total == have) {
      final ids = {item['id'], for (final i in inner) i['id']};
      list.removeWhere((i) => ids.contains(i['id']));
    } else {
      item['qty'] = have - total;
    }
    if (srcBox != null) changedBoxes.add(from);
    var n = 0;
    for (final (to, q) in moves) {
      n++;
      final piece = _copy(base)
        ..['qty'] = q
        ..['id'] = whole ? base['id'] : '${Character.newId()}$n';
      if (piece['qty'] == 1 && ctx.isEquippable(piece)) piece.remove('qty');
      final box = ctx.box(to);
      final dest = box?.items ?? ctx.char(to.charId)!.inventory;
      if (to.isChar && to != from) {
        piece['gift'] = opId;
        piece['giftQty'] = q;
        giftFor.add(to.charId!);
      }
      final placed = addStack(dest, piece, ctx.isEquippable, merge: kind != StashOpKind.split);
      if (whole) {
        // Conteúdo do recipiente vai junto, com a mesma identidade.
        for (final i in inner) {
          dest.add(_copy(i)..remove('cell'));
        }
      }
      if (box != null) {
        changedBoxes.add(to);
      } else {
        touched.add(to.charId!);
      }
      if (!identical(placed, piece) && box == null) placed.remove('cell');
    }
    history['item'] = '${item['name'] ?? '?'}';
    history['qty'] = total;
  }

  String? nameOf(StashPlace p) => p.isChar ? ctx.char(p.charId)?.name : p.isChest ? ctx.box(p)?.label(true) : null;
  history['to'] = [for (final (to, q) in moves) {...to.toJson(), 'name': nameOf(to), 'qty': q}];
  if (src != null) {
    history['fromName'] = src.name;
    touched.add(src.id);
  } else if (from.isChest) {
    history['fromName'] = nameOf(from);
  }
  _commit(ctx, stash, opId, history, touched, changedBoxes);
  return StashResult._(true, null, touched: {...touched, for (final b in changedBoxes) b.isStash ? '' : 'chest'}, giftFor: giftFor);
}

void _commit(StashContext ctx, Map<String, dynamic> stash, String opId, Map<String, dynamic> history, Set<String> touched, Set<StashPlace> boxes) {
  for (final id in touched) {
    final c = ctx.char(id);
    if (c != null) c.invRev++;
  }
  for (final b in boxes) {
    ctx.box(b)?.rev++;
  }
  final hist = stash['history'] as List<Map<String, dynamic>>;
  hist.insert(0, history);
  if (hist.length > 200) hist.removeRange(200, hist.length);
  final ops = stash['ops'] as Map<String, dynamic>;
  ops[opId] = history['at'];
  if (ops.length > 400) {
    final old = ops.keys.take(ops.length - 400).toList();
    for (final k in old) {
      ops.remove(k);
    }
  }
}

/// Recompensa / itens novos do mestre: cria os exemplares uma única vez por
/// opId, numa ficha, no baú do viajante ou num baú do mapa (`cell` opcional
/// escolhe o espaço do baú do mapa). Com `level`, entra no livro do tesouro.
StashResult _applyReward(StashContext ctx, Map<String, dynamic> stash, Map<String, dynamic> op, String opId, String by) {
  if (by != 'DM') return StashResult.fail('stash.err.control');
  final grants = ((op['grants'] as List?) ?? const []).whereType<Map>().toList();
  final money = ((op['money'] as List?) ?? const []).whereType<Map>().toList();
  // Valida tudo antes de mudar algo.
  for (final g in [...grants, ...money]) {
    final to = StashPlace.fromJson(g['to']);
    if (to == null || (to.isChar ? ctx.char(to.charId) == null : ctx.box(to) == null)) return StashResult.fail('stash.err.target');
  }
  for (final g in grants) {
    final it = g['item'];
    if (it is! Map || qtyOf(it) <= 0) return StashResult.fail('stash.err.qty');
  }
  for (final m in money) {
    final a = m['amount'];
    if (a is! int || a < 0) return StashResult.fail('stash.err.qty');
    if (a > 0 && StashPlace.fromJson(m['to'])!.isChar && (ctx.moneyTotal == null || ctx.setMoneyTotal == null)) {
      return StashResult.fail('stash.err.invalid');
    }
  }
  // Espaços dos baús do mapa: cada item novo que não junta numa pilha ocupa um.
  final need = <StashPlace, List<Map<String, dynamic>>>{};
  for (final g in grants) {
    final to = StashPlace.fromJson(g['to'])!;
    if (!to.isChest) continue;
    final box = ctx.box(to)!;
    final it = Map<String, dynamic>.from(g['item'] as Map);
    final pending = need[to] ??= [];
    if (![...box.items, ...pending].any((i) => canMerge(i, it, ctx.isEquippable))) pending.add(it);
  }
  for (final e in need.entries) {
    final box = ctx.box(e.key)!;
    if (usedSlots(box) + e.value.length > box.slots) return StashResult.fail('chest.err.full');
  }

  final touched = <String>{};
  final giftFor = <String>{};
  final boxes = <StashPlace>{};
  var n = 0;
  for (final g in grants) {
    final to = StashPlace.fromJson(g['to'])!;
    final piece = _copy(Map<String, dynamic>.from(g['item'] as Map))
      ..['id'] = '${Character.newId()}r${n++}'
      ..remove('cell');
    final box = ctx.box(to);
    if (box != null) {
      final cell = g['cell'];
      if (to.isChest && cell is int && cell >= 0 && cell < box.slots && !box.items.any((i) => i['cell'] == cell)) piece['cell'] = cell;
      addStack(box.items, piece, ctx.isEquippable);
      boxes.add(to);
    } else {
      final c = ctx.char(to.charId)!;
      piece['gift'] = opId;
      piece['giftQty'] = qtyOf(piece);
      addStack(c.inventory, piece, ctx.isEquippable);
      touched.add(c.id);
      giftFor.add(c.id);
    }
  }
  var coins = 0;
  for (final m in money) {
    final to = StashPlace.fromJson(m['to'])!;
    final a = m['amount'] as int;
    if (a == 0) continue;
    coins += a;
    final box = ctx.box(to);
    if (box != null) {
      box.money += a;
      boxes.add(to);
    } else {
      final c = ctx.char(to.charId)!;
      ctx.setMoneyTotal!(c, ctx.moneyTotal!(c) + a);
      touched.add(c.id);
    }
  }
  // Livro do tesouro por nível (o que já foi concedido naquele nível).
  final level = '${op['level'] ?? ''}';
  if (level.isNotEmpty) {
    final t = stash['treasure'] as Map<String, dynamic>;
    final row = Map<String, dynamic>.from((t[level] as Map?) ?? const {});
    row['value'] = ((row['value'] as num?) ?? 0) + ((op['value'] as num?) ?? 0);
    row['money'] = ((row['money'] as num?) ?? 0) + coins;
    for (final k in const ['permanent', 'consumable']) {
      final used = Map<String, dynamic>.from((row[k] as Map?) ?? const {});
      ((op['quota'] as Map?)?[k] as Map?)?.forEach((lvl, q) => used['$lvl'] = ((used['$lvl'] as num?) ?? 0) + (q as num));
      row[k] = used;
    }
    row['rewards'] = [...((row['rewards'] as List?) ?? const []), op['rewardId'] ?? opId];
    t[level] = row;
    boxes.add(const StashPlace.stash());
  }
  String? nameOf(StashPlace p) => p.isChar ? ctx.char(p.charId)?.name : p.isChest ? ctx.box(p)?.label(true) : null;
  final history = <String, dynamic>{
    'at': DateTime.now().toIso8601String(),
    'opId': opId,
    'kind': StashOpKind.reward,
    'by': by,
    'item': '${grants.length}',
    'qty': grants.fold<int>(0, (a, g) => a + qtyOf(g['item'] as Map)),
    'money': coins,
    'to': [
      for (final g in grants)
        {...(g['to'] as Map).cast<String, dynamic>(), 'name': nameOf(StashPlace.fromJson(g['to'])!), 'qty': qtyOf(g['item'] as Map), 'item': '${(g['item'] as Map)['name']}'},
    ],
  };
  _commit(ctx, stash, opId, history, touched, boxes);
  return StashResult._(true, null, touched: {...touched, for (final b in boxes) b.isStash ? '' : 'chest'}, giftFor: giftFor);
}

/// Mestre recebendo a ficha completa de um jogador: se a revisão do
/// inventário dela é mais velha que a daqui, os itens, os equipados e o
/// dinheiro ficam como estão (a transferência confirmada vence a cópia
/// antiga do cliente). Devolve true se manteve o inventário do mestre.
bool mergeIncomingInventory(Character current, Character incoming) {
  if (incoming.invRev >= current.invRev) return false;
  incoming.inventory
    ..clear()
    ..addAll(current.inventory.map(_copy));
  incoming.equipped
    ..clear()
    ..addAll(current.equipped);
  incoming.money
    ..clear()
    ..addAll(current.money);
  incoming.invRev = current.invRev;
  return true;
}

/// Desfazer do mestre: o estado restaurado não pode trazer de volta itens
/// já transferidos. O baú atual fica, e cada ficha cujo inventário mudou por
/// transferência depois do instantâneo mantém o inventário atual.
void protectTransfersOnRestore(Map<String, dynamic> restored, Map<String, dynamic> current) {
  if (current.containsKey('stash')) {
    restored['stash'] = current['stash'];
  } else {
    restored.remove('stash');
  }
  final now = {
    for (final c in ((current['characters'] as List?) ?? const []).whereType<Map>()) '${c['id']}': c,
  };
  final list = ((restored['characters'] as List?) ?? const []).whereType<Map>().toList();
  for (var i = 0; i < list.length; i++) {
    final old = Map<String, dynamic>.from(list[i]);
    final cur = now['${old['id']}'];
    if (cur == null) continue;
    final curRev = (cur['invRev'] as num?)?.toInt() ?? 0;
    final oldRev = (old['invRev'] as num?)?.toInt() ?? 0;
    if (curRev == oldRev) continue;
    for (final k in const ['inventory', 'equipped', 'money', 'invRev']) {
      if (cur.containsKey(k)) {
        old[k] = jsonDecode(jsonEncode(cur[k]));
      } else {
        old.remove(k);
      }
    }
    list[i] = old;
  }
  restored['characters'] = list;
  // Baús do mapa: o conteúdo atual vence o do instantâneo (o lugar e a
  // textura voltam como estavam).
  final curChests = <String, Map>{
    for (final m in ((current['maps'] as List?) ?? const []).whereType<Map>())
      for (final c in ((m['chests'] as List?) ?? const []).whereType<Map>()) '${m['id']}/${c['id']}': c,
  };
  final maps = ((restored['maps'] as List?) ?? const []).whereType<Map>().toList();
  for (var i = 0; i < maps.length; i++) {
    final chests = ((maps[i]['chests'] as List?) ?? const []).whereType<Map>().toList();
    if (chests.isEmpty) continue;
    final m = Map<String, dynamic>.from(maps[i]);
    m['chests'] = [
      for (final c in chests)
        if (curChests['${m['id']}/${c['id']}'] case final cur?)
          {
            for (final e in c.entries)
              if (!const {'items', 'money', 'rev'}.contains(e.key)) '${e.key}': e.value,
            for (final k in const ['items', 'money', 'rev'])
              if (cur[k] != null) k: jsonDecode(jsonEncode(cur[k])),
          }
        else
          c,
    ];
    maps[i] = m;
  }
  if (maps.isNotEmpty) restored['maps'] = maps;
}
