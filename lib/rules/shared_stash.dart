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

/// Onde a pilha está ou para onde vai.
class StashPlace {
  const StashPlace.stash() : charId = null;
  const StashPlace.character(String this.charId);

  final String? charId;
  bool get isStash => charId == null;

  Map<String, dynamic> toJson() => isStash ? {'type': 'stash'} : {'type': 'char', 'id': charId};

  static StashPlace? fromJson(Object? j) {
    if (j is! Map) return null;
    if (j['type'] == 'stash') return const StashPlace.stash();
    final id = j['id'];
    return j['type'] == 'char' && id is String && id.isNotEmpty ? StashPlace.character(id) : null;
  }

  @override
  bool operator ==(Object other) => other is StashPlace && other.charId == charId;

  @override
  int get hashCode => charId.hashCode;
}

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

  Character? char(String? id) => characters.where((c) => c.id == id).firstOrNull;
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
      if (from.isStash) 'stash': (stashOf(ctx.campaign)['rev'] as int) else from.charId!: ctx.char(from.charId)?.invRev ?? 0,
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

  // Movimentação compartilhada só na exploração (o modo de quando o diálogo
  // abriu também tem de ser exploração: trocou no meio = recusa).
  if (ctx.mode != 'exploration' || op['mode'] != 'exploration') return StashResult.fail('stash.err.mode');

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

  // Origem e permissões.
  final src = from.isStash ? null : ctx.char(from.charId);
  if (!from.isStash && src == null) return StashResult.fail('stash.err.source');
  if (src != null && !controls(by, src)) return StashResult.fail('stash.err.control');
  for (final (to, _) in moves) {
    if (to.isStash) continue;
    final c = ctx.char(to.charId);
    if (c == null || !eligibleTarget(c)) return StashResult.fail('stash.err.target');
    // Do baú, o jogador só retira para uma ficha que controla.
    if (from.isStash && !controls(by, c)) return StashResult.fail('stash.err.control');
  }
  if (kind == StashOpKind.split && moves.any((m) => m.$1 != from)) return StashResult.fail('stash.err.invalid');
  if (kind != StashOpKind.split && moves.any((m) => m.$1 == from)) return StashResult.fail('stash.err.target');

  // Revisão da origem: quem abriu o diálogo viu esta versão.
  final revs = (op['revs'] as Map?) ?? const {};
  final curRev = from.isStash ? stash['rev'] as int : src!.invRev;
  final sentRev = revs[from.isStash ? 'stash' : from.charId];
  if (sentRev is! int || sentRev != curRev) return StashResult.fail('stash.err.stale');

  final total = moves.fold<int>(0, (a, m) => a + m.$2);
  final touched = <String>{};
  final giftFor = <String>{};
  final history = <String, dynamic>{
    'at': DateTime.now().toIso8601String(),
    'opId': opId,
    'kind': kind,
    'by': by,
    'from': from.toJson(),
  };

  if (kind == StashOpKind.money) {
    final have = from.isStash ? stash['money'] as int : ctx.moneyTotal?.call(src!) ?? 0;
    if (ctx.moneyTotal == null || ctx.setMoneyTotal == null) return StashResult.fail('stash.err.invalid');
    if (total > have) return StashResult.fail('stash.err.qty');
    if (from.isStash) {
      stash['money'] = have - total;
    } else {
      ctx.setMoneyTotal!(src!, have - total);
    }
    for (final (to, q) in moves) {
      if (to.isStash) {
        stash['money'] = (stash['money'] as int) + q;
      } else {
        final c = ctx.char(to.charId)!;
        ctx.setMoneyTotal!(c, ctx.moneyTotal!(c) + q);
        touched.add(c.id);
      }
    }
    history['money'] = total;
  } else {
    final list = from.isStash ? stash['items'] as List<Map<String, dynamic>> : src!.inventory;
    final itemId = op['itemId'];
    final item = list.where((i) => i['id'] == itemId).firstOrNull;
    if (item == null) return StashResult.fail('stash.err.gone');
    final have = qtyOf(item);
    if (total > have || (kind == StashOpKind.split && total >= have)) return StashResult.fail('stash.err.qty');
    final inner = containedIn(list, '${item['id']}');
    // Recipiente com conteúdo vai inteiro, para um destino só.
    if (inner.isNotEmpty && (total != have || moves.length != 1)) return StashResult.fail('stash.err.container');
    if (src != null && src.equipped.containsValue(item['id']) && total == have) ctx.unequip(src, '${item['id']}');

    final whole = total == have && moves.length == 1;
    if (total == have) {
      final ids = {item['id'], for (final i in inner) i['id']};
      list.removeWhere((i) => ids.contains(i['id']));
    } else {
      item['qty'] = have - total;
    }
    final base = _copy(item)..remove('cell');
    for (final k in const ['gift', 'giftQty', 'giftOp']) {
      base.remove(k);
    }
    base.remove('containerId'); // sai do recipiente de origem
    var n = 0;
    for (final (to, q) in moves) {
      n++;
      final piece = _copy(base)
        ..['qty'] = q
        ..['id'] = whole ? base['id'] : '${Character.newId()}$n';
      if (piece['qty'] == 1 && ctx.isEquippable(piece)) piece.remove('qty');
      final dest = to.isStash ? stash['items'] as List<Map<String, dynamic>> : ctx.char(to.charId)!.inventory;
      if (!to.isStash && to != from) {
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
      if (!to.isStash) touched.add(to.charId!);
      if (!identical(placed, piece)) placed.remove('cell');
    }
    history['item'] = '${item['name'] ?? '?'}';
    history['qty'] = total;
  }

  history['to'] = [for (final (to, q) in moves) {...to.toJson(), 'name': to.isStash ? null : ctx.char(to.charId)?.name, 'qty': q}];
  if (src != null) {
    history['fromName'] = src.name;
    touched.add(src.id);
  }
  _commit(ctx, stash, opId, history, touched, moves.any((m) => m.$1.isStash) || from.isStash);
  return StashResult._(true, null, touched: {...touched, if (from.isStash || moves.any((m) => m.$1.isStash)) ''}, giftFor: giftFor);
}

void _commit(StashContext ctx, Map<String, dynamic> stash, String opId, Map<String, dynamic> history, Set<String> touched, bool stashChanged) {
  for (final id in touched) {
    final c = ctx.char(id);
    if (c != null) c.invRev++;
  }
  if (stashChanged) stash['rev'] = (stash['rev'] as int) + 1;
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

/// Recompensa: só o mestre; cria os exemplares uma única vez por rewardId.
StashResult _applyReward(StashContext ctx, Map<String, dynamic> stash, Map<String, dynamic> op, String opId, String by) {
  if (by != 'DM') return StashResult.fail('stash.err.control');
  final grants = ((op['grants'] as List?) ?? const []).whereType<Map>().toList();
  final money = ((op['money'] as List?) ?? const []).whereType<Map>().toList();
  // Valida tudo antes de mudar algo.
  for (final g in [...grants, ...money]) {
    final to = StashPlace.fromJson(g['to']);
    if (to == null || (!to.isStash && ctx.char(to.charId) == null)) return StashResult.fail('stash.err.target');
  }
  for (final g in grants) {
    final it = g['item'];
    if (it is! Map || qtyOf(it) <= 0) return StashResult.fail('stash.err.qty');
  }
  for (final m in money) {
    final a = m['amount'];
    if (a is! int || a < 0) return StashResult.fail('stash.err.qty');
    if (a > 0 && !StashPlace.fromJson(m['to'])!.isStash && (ctx.moneyTotal == null || ctx.setMoneyTotal == null)) {
      return StashResult.fail('stash.err.invalid');
    }
  }
  final touched = <String>{};
  final giftFor = <String>{};
  var stashChanged = false;
  var n = 0;
  for (final g in grants) {
    final to = StashPlace.fromJson(g['to'])!;
    final piece = _copy(Map<String, dynamic>.from(g['item'] as Map))
      ..['id'] = '${Character.newId()}r${n++}'
      ..remove('cell');
    if (to.isStash) {
      addStack(stash['items'] as List<Map<String, dynamic>>, piece, ctx.isEquippable);
      stashChanged = true;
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
    if (to.isStash) {
      stash['money'] = (stash['money'] as int) + a;
      stashChanged = true;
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
    stashChanged = true;
  }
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
        {...(g['to'] as Map).cast<String, dynamic>(), 'name': ctx.char(StashPlace.fromJson(g['to'])!.charId)?.name, 'qty': qtyOf(g['item'] as Map), 'item': '${(g['item'] as Map)['name']}'},
    ],
  };
  _commit(ctx, stash, opId, history, touched, stashChanged);
  return StashResult._(true, null, touched: {...touched, if (stashChanged) ''}, giftFor: giftFor);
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
}
