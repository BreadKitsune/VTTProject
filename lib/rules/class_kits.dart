import 'dart:math';

import 'ammo.dart';
import 'item_rules.dart';
import 'rules_engine.dart';

/// Kit inicial da classe (compra inicial da criação, José 27/12).
///
/// PF2e: os pacotes rápidos de equipamento do Player Core 1 e 2 (armadura,
/// armas, munição e equipamento), com a melhor opção de arma que cabe no
/// dinheiro. Itens que o catálogo não tem (kits de ferramentas, gancho)
/// ficam de fora; a mochila de aventureiro entra no lugar do pacote.
/// SF2e (e classes sem pacote): kit montado pelo VTT com a melhor armadura
/// e as melhores armas que a classe sabe usar, munição, mochila, luz e cura,
/// sem passar do dinheiro inicial.
///
/// Devolve o carrinho: uma entrada do catálogo por compra (munição de 10 em
/// 10 conta como uma compra por pacote).
List<Map<String, dynamic>> classKit(RulesEngine e, Map<String, dynamic>? cls, List<Map<String, dynamic>> catalog, int budget) {
  final byId = {for (final i in catalog) '${i['id']}': i};
  final official = cls == null ? null : (e.system.id == 'pf2e' ? _pf2eKits[cls['id']] : null);
  if (official != null) return _fromLines(e, cls, byId, official, budget);
  return _autoKit(e, cls, catalog, byId, budget);
}

int _price(Map i) => ((i['price'] as num?) ?? 0).toInt();

/// Pacote de aventureiro do catálogo do VTT: mochila, tochas e pederneira.
const _pack = [('vtt_backpack_adventurer', 1), ('vtt_torch', 5), ('vtt_flint_steel', 1)];

/// Munições de uma arma só do Player Core, trocadas no catálogo do VTT pela
/// munição comum da família (veja adaptAmmoCatalog).
const _legacyAmmo = {'arrows', 'bolts', 'sling_bullets', 'blowgun_darts'};

/// (id, compras). Linhas depois de [_opt] são a opção de arma: entram se
/// couberem no dinheiro.
const _opt = ('', 0);

const _pf2eKits = <String, List<(String, int)>>{
  'alchemist': [('studded_leather_armor', 1), ('dagger', 1), ('sling', 1), ('sling_bullets', 2), ..._pack],
  'barbarian': [('hide_armor', 1), ('javelin', 4), ..._pack, _opt, ('greataxe', 1)],
  'bard': [('studded_leather_armor', 1), ('dagger', 1), ('rapier', 1), ('sling', 1), ('sling_bullets', 2), ..._pack],
  'champion': [('chain_mail', 1), ('dagger', 1), ('javelin', 4), ..._pack, _opt, ('longsword', 1), ('steel_shield', 1)],
  'cleric': [('explorer_s_clothing', 1), ..._pack, _opt, ('mace', 1)],
  'druid': [('hide_armor', 1), ('javelin', 4), ('spear', 1), ..._pack],
  'fighter': [('scale_mail', 1), ('dagger', 1), ..._pack, _opt, ('longsword', 1), ('steel_shield', 1)],
  'investigator': [('studded_leather_armor', 1), ('crossbow', 1), ('bolts', 2), ('sap', 1), ('shortsword', 1), ..._pack],
  'monk': [('explorer_s_clothing', 1), ('dart', 10), ('smoke_ball_lesser', 1), ..._pack, _opt, ('staff', 1)],
  'oracle': [('studded_leather_armor', 1), ('mace', 1), ('sling', 1), ('sling_bullets', 2), ..._pack, _opt, ('steel_shield', 1)],
  'ranger': [('leather_armor', 1), ('dagger', 1), ..._pack, _opt, ('longbow', 1), ('arrows', 2)],
  'rogue': [('leather_armor', 1), ('dagger', 1), ('rapier', 1), ..._pack],
  'sorcerer': [('explorer_s_clothing', 1), ('dagger', 1), ('sling', 1), ('sling_bullets', 2), ..._pack],
  'swashbuckler': [('leather_armor', 1), ('hand_crossbow', 1), ('bolts', 2), ('rapier', 1), ..._pack, _opt, ('buckler', 1), ('main_gauche', 1)],
  'witch': [('explorer_s_clothing', 1), ('sickle', 1), ('sling', 1), ('sling_bullets', 2), ('staff', 1), ..._pack],
  'wizard': [('explorer_s_clothing', 1), ('staff', 1), ..._pack, _opt, ('crossbow', 1), ('bolts', 2)],
};

List<Map<String, dynamic>> _fromLines(
    RulesEngine e, Map<String, dynamic>? cls, Map<String, Map<String, dynamic>> byId, List<(String, int)> lines, int budget) {
  final cart = <Map<String, dynamic>>[];
  var left = budget;
  var optional = false;
  final opt = <Map<String, dynamic>>[];
  Map<String, dynamic>? lastWeapon;
  for (final (id, n) in lines) {
    if (id.isEmpty) {
      optional = true;
      continue;
    }
    // Flechas, virotes e balas de funda saíram do catálogo (viraram as
    // munições por família): entra a munição comum da arma anterior, para o
    // kit não ficar sem munição (José, 31/12: patrulheiro sem flechas).
    var it = byId[id];
    if (it == null && _legacyAmmo.contains(id) && lastWeapon != null) {
      final family = e.ammoFamilyOf(lastWeapon);
      it = family == null ? null : byId['ammo_$family'];
    }
    if (it?['kind'] == 'weapon') lastWeapon = it;
    if (it == null || !e.classCanUse(cls, it)) continue;
    for (var k = 0; k < n; k++) {
      (optional ? opt : cart).add(it);
    }
  }
  for (final i in cart) {
    left -= _price(i);
  }
  // A opção de arma entra inteira, se couber.
  final optCost = opt.fold(0, (a, i) => a + _price(i));
  if (opt.isNotEmpty && optCost <= left) cart.addAll(opt);
  // Nunca passa do dinheiro: tira do fim (equipamento) até caber.
  while (cart.isNotEmpty && cart.fold(0, (a, i) => a + _price(i)) > budget) {
    cart.removeLast();
  }
  return cart;
}

double _avg(String? dice) {
  final m = RegExp(r'(\d+)d(\d+)').firstMatch(dice ?? '');
  return m == null ? 0 : int.parse(m[1]!) * (int.parse(m[2]!) + 1) / 2;
}

List<Map<String, dynamic>> _autoKit(
    RulesEngine e, Map<String, dynamic>? cls, List<Map<String, dynamic>> catalog, Map<String, Map<String, dynamic>> byId, int budget) {
  bool buyable(Map<String, dynamic> i) =>
      i['price'] != null && ((i['level'] as num?) ?? 0) <= 1 && i['rarity'] == 'common' && i['starship'] != true && e.classCanUse(cls, i);
  final cart = <Map<String, dynamic>>[];
  var left = budget;
  bool buy(Map<String, dynamic>? i, [int n = 1]) {
    if (i == null || _price(i) * n > left) return false;
    for (var k = 0; k < n; k++) {
      cart.add(i);
    }
    left -= _price(i) * n;
    return true;
  }

  // Armadura: o maior bônus que cabe em ~45% do dinheiro.
  double acOf(Map i) => ((e.armorItems.where((a) => a['id'] == i['baseId']).firstOrNull?['acBonus'] ?? i['ac']) as num? ?? 0).toDouble();
  final armors = catalog.where((i) => i['kind'] == 'armor' && buyable(i) && e.armorItems.any((a) => a['id'] == i['baseId'])).toList()
    ..sort((a, b) {
      final d = acOf(b).compareTo(acOf(a));
      return d != 0 ? d : _price(a).compareTo(_price(b));
    });
  // Sem armadura que sirva: roupas (sem bônus, mas com espaço de runas).
  buy(armors.where((i) => _price(i) <= budget * 0.45).firstOrNull) ||
      buy(catalog.where((i) => i['kind'] == 'armor' && buyable(i) && acOf(i) == 0).firstOrNull);

  // Armas: a melhor a distância (SF2e) ou corpo a corpo, e uma da outra.
  final weapons = <(Map<String, dynamic>, Map<String, dynamic>)>[
    for (final i in catalog)
      if (i['kind'] == 'weapon' && buyable(i))
        if (e.weaponBase(i['baseId']) case final b?)
          if (!((b['traits'] as List?) ?? const []).any((t) => const {'consumable', 'grenade'}.contains('$t'.toLowerCase())) &&
              _avg('${b['damage']}') > 0)
            (i, b),
  ];
  Map<String, dynamic>? best(bool ranged, double share) {
    final opts = weapons.where((w) => (w.$2['ranged'] == true) == ranged && _price(w.$1) <= left * share).toList()
      ..sort((a, b) {
        final d = _avg('${b.$2['damage']}').compareTo(_avg('${a.$2['damage']}'));
        return d != 0 ? d : _price(a.$1).compareTo(_price(b.$1));
      });
    return opts.firstOrNull?.$1;
  }

  final rangedFirst = e.gradeModel;
  final first = best(rangedFirst, 0.7);
  buy(first);
  final second = best(!rangedFirst, 0.6);
  buy(second);
  // Munição das armas que gastam fonte (bateria, projétil, químico).
  for (final w in [first, second].whereType<Map<String, dynamic>>()) {
    final feed = e.feedOf(w);
    if (feed == null) {
      // PF2e: arco, besta e funda usam a munição comum da família.
      final family = e.ammoFamilyOf(w);
      if (family != null) buy(byId['ammo_$family'], 2);
      continue;
    }
    final src = catalog.where((i) => buyable(i) && ammoKindOf(i) == feed && e.sourceFits(w, i)).toList()
      ..sort((a, b) => _price(a).compareTo(_price(b)));
    buy(src.firstOrNull, 2);
  }
  // Mochila, luz e um item de cura.
  buy(byId['vtt_backpack_adventurer']) || buy(byId['vtt_backpack_traveler']);
  buy(byId['vtt_flashlight']) || buy(byId['vtt_torch'], 5);
  final heal = catalog.where((i) {
    final use = i['use'];
    return buyable(i) && ((use is Map && use['heal'] != null) || const {'healing_potion_minor', 'medpatch_commercial'}.contains(i['id']));
  }).toList()
    ..sort((a, b) => _price(a).compareTo(_price(b)));
  if (heal.isNotEmpty) buy(heal.first, min(2, max(1, left ~/ max(1, _price(heal.first)))));
  return cart;
}
