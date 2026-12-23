import 'dart:convert';

/// Diferenças pequenas entre duas versões de uma parte da campanha, para o
/// mestre mandar só o que mudou (um token que andou, um PV de uma ficha) em
/// vez da parte inteira (o mapa com todos os quadrados, todas as fichas).
///
/// Caminho: lista de passos; texto = chave de objeto, `[id]` (lista com um
/// valor) = item de uma lista de objetos com `id` único.
/// Operações: `{'p': caminho, 'v': valor}` troca/cria, `{'p': caminho, 'x': 1}`
/// apaga, `{'p': caminho da lista, 'o': [ids]}` reordena.
const _maxDepth = 6;

bool _idList(Object? v) {
  if (v is! List) return false;
  final seen = <Object?>{};
  for (final e in v) {
    if (e is! Map) return false;
    final id = e['id'];
    if (id == null || (id is! String && id is! num) || !seen.add(id)) return false;
  }
  return true;
}

/// Operações que levam [old] a [now], com os caminhos a partir de [path].
List<Map<String, dynamic>> jsonDiff(Object? old, Object? now, {List<Object> path = const []}) {
  final ops = <Map<String, dynamic>>[];
  _diff(old, now, path, ops, 0);
  return ops;
}

void _diff(Object? old, Object? now, List<Object> path, List<Map<String, dynamic>> ops, int depth) {
  if (depth < _maxDepth && old is Map && now is Map) {
    for (final e in now.entries) {
      final k = '${e.key}';
      if (!old.containsKey(k)) {
        ops.add({'p': [...path, k], 'v': e.value});
      } else if (!_same(old[k], e.value)) {
        _diff(old[k], e.value, [...path, k], ops, depth + 1);
      }
    }
    for (final k in old.keys) {
      if (!now.containsKey(k)) ops.add({'p': [...path, '$k'], 'x': 1});
    }
    return;
  }
  if (depth < _maxDepth && _idList(old) && _idList(now) && (now as List).isNotEmpty) {
    final before = {for (final e in old as List) (e as Map)['id']: e};
    final after = <Object?>[];
    for (final e in now) {
      final id = (e as Map)['id'];
      after.add(id);
      final prev = before[id];
      if (prev == null) {
        ops.add({'p': [...path, [id]], 'v': e});
      } else if (!_same(prev, e)) {
        _diff(prev, e, [...path, [id]], ops, depth + 1);
      }
    }
    final keep = after.toSet();
    for (final id in before.keys) {
      if (!keep.contains(id)) ops.add({'p': [...path, [id]], 'x': 1});
    }
    final surviving = [for (final id in before.keys) if (keep.contains(id)) id];
    final newOnes = [for (final id in after) if (!before.containsKey(id)) id];
    // Ordem: novos entram no fim; se a ordem final for outra, manda a ordem.
    final natural = [...surviving, ...newOnes];
    var same = natural.length == after.length;
    for (var i = 0; same && i < after.length; i++) {
      same = natural[i] == after[i];
    }
    if (!same) ops.add({'p': path, 'o': after});
    return;
  }
  ops.add({'p': path, 'v': now});
}

bool _same(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is num && b is num) return a == b;
  if (a is String || a is bool || a == null) return a == b;
  return jsonEncode(a) == jsonEncode(b);
}

/// Aplica [ops] em [root] (mutável). Devolve a raiz (nova, se o caminho for vazio).
Object? applyJsonOps(Object? root, List ops) {
  for (final raw in ops) {
    if (raw is! Map) continue;
    final path = (raw['p'] as List?) ?? const [];
    if (path.isEmpty) {
      if (raw.containsKey('v')) root = raw['v'];
      continue;
    }
    Object? parent = root;
    for (var i = 0; i < path.length - 1 && parent != null; i++) {
      parent = _child(parent, path[i]);
    }
    final last = path.last;
    if (raw.containsKey('o')) {
      final list = _child(parent, last);
      if (list is List) _reorder(list, (raw['o'] as List?) ?? const []);
      continue;
    }
    if (parent is Map && last is String) {
      if (raw['x'] == 1) {
        parent.remove(last);
      } else {
        parent[last] = raw['v'];
      }
    } else if (parent is List && last is List && last.isNotEmpty) {
      final id = last.first;
      final i = parent.indexWhere((e) => e is Map && e['id'] == id);
      if (raw['x'] == 1) {
        if (i >= 0) parent.removeAt(i);
      } else if (i >= 0) {
        parent[i] = raw['v'];
      } else {
        parent.add(raw['v']);
      }
    }
  }
  return root;
}

Object? _child(Object? node, Object? step) {
  if (node is Map && step is String) return node[step];
  if (node is List && step is List && step.isNotEmpty) {
    final id = step.first;
    for (final e in node) {
      if (e is Map && e['id'] == id) return e;
    }
  }
  return null;
}

void _reorder(List list, List ids) {
  final byId = {for (final e in list) if (e is Map) e['id']: e};
  final out = <dynamic>[for (final id in ids) if (byId.containsKey(id)) byId.remove(id)];
  out.addAll(list.where((e) => e is! Map || byId.containsKey(e['id'])));
  list
    ..clear()
    ..addAll(out);
}
