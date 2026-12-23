import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:hub_augusto_vtt/net/json_patch.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';

dynamic copy(Object? v) => jsonDecode(jsonEncode(v));

void main() {
  test('token que andou: só a posição dele vai', () {
    final old = {
      'maps': [
        {'id': 'm1', 'tiles': List.generate(10000, (i) => i % 7), 'tokens': [{'id': 't1', 'x': 1, 'y': 2}, {'id': 't2', 'x': 5, 'y': 5}]},
      ],
    };
    final now = copy(old) as Map<String, dynamic>;
    (((now['maps'] as List)[0] as Map)['tokens'] as List)[1]['x'] = 6;
    final ops = jsonDiff(old, now);
    expect(ops, [
      {'p': ['maps', ['m1'], 'tokens', ['t2'], 'x'], 'v': 6},
    ]);
    expect(jsonEncode(ops).length, lessThan(80));
    expect(jsonEncode(applyJsonOps(copy(old), ops)), jsonEncode(now));
  });

  test('aleatório: aplicar as diferenças sempre dá o mesmo resultado', () {
    final r = Random(7);
    Object? gen(int depth) {
      final k = r.nextInt(depth > 3 ? 3 : 6);
      switch (k) {
        case 0:
          return r.nextInt(100);
        case 1:
          return 'txt${r.nextInt(5)}';
        case 2:
          return r.nextBool() ? null : r.nextDouble();
        case 3:
          return {for (var i = 0; i < r.nextInt(4); i++) 'k${r.nextInt(6)}': gen(depth + 1)};
        case 4:
          return [for (var i = 0; i < r.nextInt(4); i++) gen(depth + 1)];
        default:
          final ids = <int>{for (var i = 0; i < r.nextInt(5); i++) r.nextInt(8)};
          return [for (final id in ids) {'id': 'i$id', 'v': gen(depth + 1), 'n': r.nextInt(3)}];
      }
    }

    Object? mutate(Object? v, int depth) {
      if (r.nextInt(4) == 0 || depth > 5) return gen(depth);
      if (v is Map) {
        final m = Map<String, dynamic>.from(v);
        if (m.isNotEmpty && r.nextBool()) {
          final key = m.keys.elementAt(r.nextInt(m.length));
          m[key] = mutate(m[key], depth + 1);
        }
        if (r.nextInt(3) == 0) m['k${r.nextInt(6)}'] = gen(depth + 1);
        if (m.isNotEmpty && r.nextInt(4) == 0) m.remove(m.keys.first);
        return m;
      }
      if (v is List) {
        final l = List<dynamic>.from(v);
        if (l.isNotEmpty && r.nextBool()) {
          final i = r.nextInt(l.length);
          final e = l[i];
          l[i] = e is Map && e['id'] != null ? {...Map<String, dynamic>.from(e), 'n': r.nextInt(9)} : mutate(e, depth + 1);
        }
        if (l.length > 1 && r.nextInt(3) == 0) l.insert(0, l.removeLast()); // reordena
        if (l.isNotEmpty && r.nextInt(4) == 0) l.removeAt(r.nextInt(l.length));
        if (r.nextInt(4) == 0 && l.every((e) => e is Map && e['id'] != null)) {
          final id = 'i${100 + r.nextInt(50)}';
          if (!l.any((e) => (e as Map)['id'] == id)) l.add({'id': id, 'n': 0});
        }
        return l;
      }
      return gen(depth);
    }

    for (var round = 0; round < 3000; round++) {
      final old = {'a': gen(0), 'b': gen(0), 'c': gen(0)};
      final now = mutate(copy(old), 0);
      final ops = jsonDiff(copy(old), now);
      final got = applyJsonOps(copy(old), copy(ops) as List);
      expect(jsonEncode(got), jsonEncode(now), reason: 'rodada $round');
    }
  });

  test('pela rede: o jogador recebe só a diferença e fica igual ao mestre', () async {
    final camp = <String, dynamic>{
      'maps': [
        {'id': 'm1', 'tiles': List.generate(20000, (i) => i % 9), 'tokens': [for (var i = 0; i < 30; i++) {'id': 't$i', 'x': i, 'y': i}]},
      ],
      'characters': [for (var i = 0; i < 8; i++) {'id': 'c$i', 'name': 'H$i', 'hp': 20, 'notes': 'x' * 5000}],
    };
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'ABCD2345',
      password: 'segredo',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': camp, 'campaignName': 'T'},
      onAction: (_, _) {},
    );
    await host.start();
    addTearDown(host.stop);
    final c = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'ABCD2345', password: 'segredo');
    addTearDown(c.close);
    expect(UserProfile.loaded, isFalse);
    // Um token anda e uma ficha perde PV.
    (((camp['maps'] as List)[0] as Map)['tokens'] as List)[3]['x'] = 99;
    (camp['characters'] as List)[2]['hp'] = 11;
    final next = c.states.first;
    host.broadcastState(camp);
    final st = await next.timeout(const Duration(seconds: 3));
    expect(jsonEncode(st['maps']), jsonEncode(camp['maps']));
    expect(jsonEncode(st['characters']), jsonEncode(camp['characters']));
    // Ficha nova e token removido.
    (camp['characters'] as List).add({'id': 'c9', 'name': 'Nova', 'hp': 5});
    (((camp['maps'] as List)[0] as Map)['tokens'] as List).removeAt(0);
    final next2 = c.states.first;
    host.broadcastState(camp);
    final st2 = await next2.timeout(const Duration(seconds: 3));
    expect(jsonEncode(st2['maps']), jsonEncode(camp['maps']));
    expect(jsonEncode(st2['characters']), jsonEncode(camp['characters']));
  });
}
