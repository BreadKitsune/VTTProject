import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/shared_stash.dart';

/// Rede de verdade (127.0.0.1): dois jogadores pedem 4 de um baú com 5 ao
/// mesmo tempo; o mestre aplica na ordem de chegada (como a mesa faz em
/// `_applyPlayerAction`) e retransmite. Só uma retirada entra; reconectar e
/// reenviar não duplica.
/// ID público de quem entra sem perfil carregado (testes): sai do nome.
String idOf(String name) => UserProfile.publicIdOf(UserProfile.anonymousToken(name));

void main() {
  test('retiradas concorrentes pela rede e reenvio após reconexão', () async {
    final chars = [
      Character(id: 'a', name: 'Ana', owner: idOf('Ana')),
      Character(id: 'b', name: 'Beto', owner: idOf('Beto')),
    ];
    final campaign = <String, dynamic>{'tableMode': 'exploration'};
    stashOf(campaign)['items'] = [
      {'id': 'g', 'name': 'Granada', 'kind': 'consumable', 'qty': 5},
    ];
    late HostSession host;
    Map<String, dynamic> state() {
      campaign['characters'] = [for (final c in chars) c.toJson()];
      return jsonDecode(jsonEncode(campaign)) as Map<String, dynamic>;
    }

    void onAction(String player, Map<String, dynamic> msg) {
      for (final raw in ((msg['stashOps'] as List?) ?? const []).whereType<Map>()) {
        final op = {...Map<String, dynamic>.from(raw), 'by': player};
        final r = applyStashOp(
            StashContext(characters: chars, campaign: campaign, mode: 'exploration', isEquippable: (_) => false, unequip: (_, _) {}), op);
        if (!r.ok) {
          final s = stashOf(campaign);
          s['results'] = {...((s['results'] as Map?) ?? const {}), op['opId']: r.error};
        }
      }
      host.broadcastState(state());
    }

    host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'BAU12345',
      password: 'x',
      welcome: () => {'system': {'id': 'sf2e'}, 'campaign': state(), 'campaignName': 'Baú'},
      onAction: onAction,
    );
    await host.start();
    addTearDown(host.stop);
    Future<ClientSession> join(String name) =>
        ClientSession.connect(address: '127.0.0.1:${host.port}', name: name, code: 'BAU12345', password: 'x');
    final ana = await join('Ana');
    final beto = await join('Beto');
    addTearDown(beto.close);

    // Os dois abriram o diálogo com a mesma revisão do baú.
    final revs = {'stash': stashOf(state())['rev'] as int};
    Map<String, dynamic> op(String id, String charId) => buildOp(
        opId: id,
        kind: StashOpKind.give,
        by: 'quem-quer-que-seja', // o mestre troca pelo nome da conexão
        from: const StashPlace.stash(),
        itemId: 'g',
        moves: [(StashPlace.character(charId), 4)],
        revs: revs,
        mode: 'exploration');
    final seen = <Map<String, dynamic>>[];
    final sub = beto.states.listen(seen.add);
    addTearDown(sub.cancel);
    ana.send({'stashOps': [op('ana-1', 'a')]});
    beto.send({'stashOps': [op('beto-1', 'b')]});
    await Future<void>.delayed(const Duration(milliseconds: 600));

    int chestQty(Map<String, dynamic> st) => ((stashOf(st)['items'] as List).cast<Map<String, dynamic>>())
        .fold(0, (a, i) => a + qtyOf(i));
    expect(chestQty(campaign), 1);
    final got = chars.map((c) => c.inventory.fold<int>(0, (a, i) => a + qtyOf(i))).toList()..sort();
    expect(got, [0, 4]);
    // Nenhum estado transmitido mostrou quantidade negativa.
    for (final st in seen) {
      expect(chestQty(st), inInclusiveRange(1, 5));
      for (final c in (st['characters'] as List)) {
        for (final i in ((c as Map)['inventory'] as List)) {
          expect(qtyOf(i as Map), greaterThan(0));
        }
      }
    }
    final results = (stashOf(campaign)['results'] as Map?) ?? const {};
    expect(results.length, 1);
    expect(results.values.single, 'stash.err.stale');

    // Ana cai e volta; o cliente reenvia o mesmo pedido: nada muda.
    await ana.close();
    final ana2 = await join('Ana');
    addTearDown(ana2.close);
    final before = jsonEncode(stashOf(campaign)['items']);
    ana2.send({'stashOps': [op('ana-1', 'a')]});
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(jsonEncode(stashOf(campaign)['items']), before);
  });
}
