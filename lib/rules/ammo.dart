/// Munição por família (José, 28/12). Toda arma à distância usa uma das
/// famílias abaixo; a munição comum de uma família serve em qualquer arma
/// dela, e a munição mágica (elemental) troca o tipo de dano da arma pelo
/// dela e soma o efeito.
///
/// Dois modelos convivem:
/// - **fonte** (SF2e: bateria, carregador, tanque): o saldo fica na fonte
///   instalada (item_rules.dart);
/// - **família** (o resto: arcos, bestas, fundas, armas de fogo): a arma
///   guarda o que está carregado (`loaded`) até a capacidade; recarga 0
///   (arcos, fundas) tira direto da reserva a cada disparo.
///
/// Failsafe: ficha sem nenhuma munição da família (as antigas) atira sem
/// controle, para ninguém ficar travado de repente.
library;

import 'dart:math';

import 'character.dart';
import 'item_rules.dart';
import 'rules_engine.dart';

/// Efeitos das munições mágicas e tecnológicas dos livros (José, 28/12),
/// pelo id do compêndio: games/_shared/ammo_effects.json, gerado do texto e
/// das regras do Foundry. Campos: `family` ('any' = qualquer família que
/// não seja de energia), `extra`/`persistent`/`critPersistent` ([{dice,
/// type}]), `splash`, `damageType`, `replace`, `noDamage`, `area`, `save`
/// (type, dc, basic, success/fail/critFail, rounds), `conditions`,
/// `critConditions`, `nonlethal`, `distanceBonus` e `auto` (a mesa aplica).
class AmmoBook {
  static Map<String, Map<String, dynamic>> _data = const {};

  /// Usa a tabela lida do asset (a UI lê; os testes passam direto).
  static void use(Map raw) => _data = {
        for (final e in raw.entries)
          if (e.value is Map) '${e.key}': Map<String, dynamic>.from(e.value as Map),
      };

  static Map<String, dynamic>? byId(Object? id) => id == null ? null : _data['$id'];

  /// Entrada do livro para este item (null = munição sem efeito do livro).
  static Map<String, dynamic>? of(Map<String, dynamic> item) => byId(item['compendiumId']) ?? byId(item['id']);
}

/// A munição desta família serve na arma desta família? ('any' do livro
/// serve em arco, funda, pólvora e magnética, não em energia nem química).
bool ammoFamilyFits(String? weaponFamily, String? ammoFamily) =>
    weaponFamily != null &&
    ammoFamily != null &&
    (ammoFamily == weaponFamily || (ammoFamily == 'any' && weaponFamily != 'energy' && weaponFamily != 'chemical'));

/// Famílias na ordem do compêndio.
const ammoFamilies = ['primitive', 'arrow', 'gunpowder', 'magnetic', 'energy'];

/// Efeitos da munição mágica elemental (José, 28/12).
const ammoElements = {
  // tipo de dano, dano extra no alvo, raridade, preço base (po) e efeito.
  'fire': (type: 'fire', extra: '1d6', rarity: 'uncommon', price: 12),
  'ice': (type: 'cold', extra: '', rarity: 'uncommon', price: 12),
  'acid': (type: 'acid', extra: '2d6', rarity: 'uncommon', price: 15),
  'sonic': (type: 'sonic', extra: '2d6', rarity: 'rare', price: 18),
  'electric': (type: 'electricity', extra: '2d6', rarity: 'rare', price: 20),
};

/// Multiplicador do preço pela família (pólvora, ímã e energia custam mais).
const _familyPrice = {'primitive': 0.5, 'arrow': 1.0, 'gunpowder': 1.5, 'magnetic': 2.0, 'energy': 2.0};

/// Ícone de cada família (assets/icons/items/general); flecha mágica usa a aljava mágica.
const _iconDir = 'assets/icons/items/general';
const ammoFamilyIcons = {
  'primitive': '$_iconDir/municao-cinetica-primitiva.png',
  'arrow': '$_iconDir/aljava-comum.png',
  'gunpowder': '$_iconDir/municao-cinetica-de-polvora.png',
  'magnetic': '$_iconDir/municao-magnetica-sci-fi.png',
  'energy': '$_iconDir/municao-energetica-sci-fi.png',
};

/// Ícone da munição (família; flecha mágica, aljava mágica).
String ammoIcon(String family, {bool magic = false}) =>
    magic && family == 'arrow' ? '$_iconDir/aljava-magica.png' : ammoFamilyIcons[family] ?? ammoFamilyIcons['primitive']!;

/// Família de um item de munição (null = não é munição).
String? ammoFamilyOfItem(Map<String, dynamic> item) {
  final own = item['ammoFamily'];
  if (own is String && own.isNotEmpty) return own;
  final book = AmmoBook.of(item)?['family'];
  if (book is String) return book;
  final kind = ammoKindOf(item);
  if (kind == 'battery') return 'energy';
  if (kind == 'projectile') return 'gunpowder';
  final id = '${item['compendiumId'] ?? item['baseId'] ?? item['id'] ?? ''}'.toLowerCase();
  if (id == 'arrows' || id == 'bolts' || id.endsWith('_arrow') || id.endsWith('_bolt')) return 'arrow';
  if (id == 'sling_bullets' || id == 'blowgun_darts' || id.contains('catapult_stones')) return 'primitive';
  if (id.startsWith('rounds_') || id.endsWith('_bullet') || id.endsWith('_shot') || id.endsWith('_round')) return 'gunpowder';
  return null;
}

/// Munição mágica: com efeito elemental ou marcada como mágica.
bool isMagicAmmo(Map<String, dynamic> item) => item['ammoFx'] is String || item['magicAmmo'] == true || AmmoBook.of(item) != null;

/// Monta um item de munição (comum ou elemental) para o compêndio e o
/// criador de itens. [qty] = quantas vêm no pacote.
/// [unit] = moedas do catálogo por peça de ouro (PF2e: 100 pc; SF2e: 10 cr).
Map<String, dynamic> buildAmmoItem(String family, {String? element, int qty = 10, int unit = 100}) {
  final fx = element == null ? null : ammoElements[element];
  final names = _ammoNames(family, element);
  final price = (fx == null ? 0.1 : fx.price) * _familyPrice[family]! * unit;
  return {
    'id': element == null ? 'ammo_$family' : 'ammo_${family}_$element',
    'compendiumId': element == null ? 'ammo_$family' : 'ammo_${family}_$element',
    'kind': 'consumable',
    'category': 'Ammunition',
    'name': names,
    'ammoFamily': family,
    if (element != null) ...{
      'ammoFx': element,
      'magical': true,
      'rarity': fx!.rarity,
      'level': fx.rarity == 'rare' ? 5 : 3,
    } else ...{
      'rarity': 'common',
      'level': 0,
    },
    'qty': element == null ? qty : 1,
    'price': price.round(),
    if (element == null) 'per': qty,
    'bulk': 'L',
    'icon': ammoIcon(family, magic: element != null),
    'summary': _ammoText(family, element),
  };
}

/// Ids de munição de uma arma só (PF2e), trocados pelas famílias.
bool _weaponSpecificAmmo(String id) =>
    id.startsWith('rounds_') || const {'arrows', 'bolts', 'sling_bullets', 'blowgun_darts', 'backpack_catapult_stones'}.contains(id);

/// Ajusta o catálogo de itens: tira as munições de uma arma só (PF2e),
/// junta toda munição na categoria Ammunition com a família e soma as
/// munições geradas (no SF2e, baterias e carregadores continuam sendo a
/// munição comum de energia e de pólvora). [pt]: nomes com a tradução.
void adaptAmmoCatalog(String systemId, List<Map<String, dynamic>> items, List<Map<String, dynamic>> categories, {required bool pt}) {
  final sf = systemId == 'sf2e';
  items.removeWhere((i) => !sf && _weaponSpecificAmmo('${i['id']}'));
  for (final i in items) {
    if (i['tipo'] != 'ammo' || i['starship'] == true) continue;
    i['category'] = 'Ammunition';
    final f = ammoFamilyOfItem(i);
    if (f != null) i['ammoFamily'] = f;
  }
  for (final f in ammoFamilies) {
    for (final el in [null, ...ammoElements.keys]) {
      if (sf && el == null && (f == 'energy' || f == 'gunpowder')) continue;
      final it = buildAmmoItem(f, element: el, unit: sf ? 10 : 100);
      final n = it['name'] as Map;
      it['name'] = {'en': n['en'], if (pt) 'tr': n['pt']};
      it['tipo'] = 'ammo';
      items.add(it);
    }
  }
  if (!categories.any((c) => c['id'] == 'Ammunition')) {
    categories.add({'id': 'Ammunition', 'name': pt ? {'en': 'Ammunition', 'tr': 'Munição'} : 'Ammunition'});
  }
}


Map<String, String> _ammoNames(String family, String? element) {
  const basePt = {
    'primitive': 'Munição Cinética Primitiva',
    'arrow': 'Flechas',
    'gunpowder': 'Munição Cinética de Pólvora',
    'magnetic': 'Munição Cinética Magnética',
    'energy': 'Munição Energética',
  };
  const baseEn = {
    'primitive': 'Primitive Kinetic Ammunition',
    'arrow': 'Arrows',
    'gunpowder': 'Gunpowder Kinetic Ammunition',
    'magnetic': 'Magnetic Kinetic Ammunition',
    'energy': 'Energy Ammunition',
  };
  if (element == null) return {'pt': basePt[family]!, 'en': baseEn[family]!};
  const unitPt = {'primitive': 'Pedra', 'arrow': 'Flecha', 'gunpowder': 'Bala', 'magnetic': 'Prego', 'energy': 'Célula'};
  const unitEn = {'primitive': 'Stone', 'arrow': 'Arrow', 'gunpowder': 'Round', 'magnetic': 'Nail', 'energy': 'Cell'};
  const elPt = {'fire': 'de Fogo', 'ice': 'de Gelo', 'acid': 'Ácida', 'sonic': 'Trovejante', 'electric': 'Elétrica'};
  const elPtM = {'fire': 'de Fogo', 'ice': 'de Gelo', 'acid': 'Ácido', 'sonic': 'Trovejante', 'electric': 'Elétrico'};
  const elEn = {'fire': 'Fire', 'ice': 'Ice', 'acid': 'Acid', 'sonic': 'Thunder', 'electric': 'Shock'};
  final masc = family == 'primitive' || family == 'magnetic';
  return {
    'pt': '${unitPt[family]} ${(masc ? elPtM : elPt)[element]}',
    'en': '${elEn[element]} ${unitEn[family]}',
  };
}

Map<String, String> _ammoText(String family, String? element) {
  const usePt = {
    'primitive': 'Bolas de aço e pedras para fundas e afins.',
    'arrow': 'Flechas e virotes para arcos e bestas.',
    'gunpowder': 'Balas para revólveres e armas de fogo analógicas.',
    'magnetic': 'Pregos grandes para railguns e armas magnéticas.',
    'energy': 'Baterias para armas de energia.',
  };
  const useEn = {
    'primitive': 'Steel balls and pebbles for slings and the like.',
    'arrow': 'Arrows and bolts for bows and crossbows.',
    'gunpowder': 'Rounds for revolvers and analog firearms.',
    'magnetic': 'Large nails for railguns and magnetic weapons.',
    'energy': 'Batteries for energy weapons.',
  };
  if (element == null) return {'pt': usePt[family]!, 'en': useEn[family]!};
  const fxPt = {
    'fire': 'O dano da arma vira fogo, +1d6 de fogo no alvo e 1d4 de fogo em quem estiver nas casas em volta dele (3x3).',
    'ice': 'O dano da arma vira frio e, em vez de dano extra, as casas em volta do alvo viram terreno difícil (gelo) por 2 turnos.',
    'acid': 'O dano da arma vira ácido, +2d6 de ácido no alvo e −2 na CA dele por 2 turnos.',
    'sonic': 'O dano da arma vira sônico, +2d6 e empurra o alvo 1 casa para longe, se der (pode derrubá-lo num abismo ou de uma altura).',
    'electric': 'O dano da arma vira eletricidade, +2d6 no alvo e 1d6 em cada criatura a até 2 casas dele (aliados também).',
  };
  const fxEn = {
    'fire': 'The weapon damage becomes fire, +1d6 fire to the target and 1d4 fire to anyone in the squares around it (3x3).',
    'ice': 'The weapon damage becomes cold and, instead of extra damage, the squares around the target become difficult terrain (ice) for 2 turns.',
    'acid': 'The weapon damage becomes acid, +2d6 acid to the target and −2 AC for 2 turns.',
    'sonic': 'The weapon damage becomes sonic, +2d6 and pushes the target 1 square away if possible (it may fall into a chasm or from a height).',
    'electric': 'The weapon damage becomes electricity, +2d6 to the target and 1d6 to each creature within 2 squares of it (allies too).',
  };
  return {'pt': '${usePt[family]} ${fxPt[element]}', 'en': '${useEn[family]} ${fxEn[element]}'};
}

extension AmmoRules on RulesEngine {
  /// Família da arma à distância (null = não usa munição).
  String? ammoFamilyOf(Map<String, dynamic> weapon) {
    final own = weapon['ammoFamily'];
    if (own is String) return own.isEmpty || own == 'none' ? null : own;
    final base = weaponBase(weapon['baseId']) ?? (weapon['natural'] is Map ? Map<String, dynamic>.from(weapon['natural'] as Map) : null);
    if (base?['ammoFamily'] is String) return base!['ammoFamily'] as String;
    final feed = feedOf(weapon);
    if (feed == 'battery') return 'energy';
    if (feed == 'projectile') return 'gunpowder';
    if (feed == 'chemical') return 'chemical';
    if (base == null || base['ranged'] != true) return null;
    final traits = {for (final t in (base['traits'] as List?) ?? const []) '$t'.toLowerCase()};
    if (traits.any(const {'thrown', 'consumable', 'grenade', 'bomb'}.contains)) return null;
    final group = '${base['group'] ?? ''}'.toLowerCase();
    final name = '${base['id'] ?? ''} ${base['name'] is Map ? (base['name'] as Map)['en'] : base['name']}'.toLowerCase();
    if (RegExp(r'rail|magnet|gauss|coil').hasMatch(name)) return 'magnetic';
    return switch (group) {
      'bow' || 'crossbow' => 'arrow',
      'sling' || 'dart' => 'primitive',
      'firearm' || 'projectile' || 'sniper' => 'gunpowder',
      _ => null,
    };
  }

  /// Modelo de fonte (bateria/carregador/tanque do SF2e)?
  bool _sourceModel(Map<String, dynamic> weapon) => feedOf(weapon) != null;

  /// Gera a própria munição (arma mágica): a comum não é necessária.
  bool selfAmmo(Map<String, dynamic> weapon) => weapon['selfAmmo'] == true;

  /// Recarga da arma: 0 = tira da reserva a cada disparo.
  int reloadOf(Map<String, dynamic> weapon) {
    final own = weapon['reload'] ?? weaponBase(weapon['baseId'])?['reload'];
    return own is num ? own.toInt() : 0;
  }

  /// Capacidade do que fica carregado (capacidade 3, repetição 5, senão 1).
  int capacityOf(Map<String, dynamic> weapon) {
    final own = weapon['capacity'] ?? weaponBase(weapon['baseId'])?['capacity'];
    if (own is num && own > 0) return own.toInt();
    final traits = {for (final t in (weaponBase(weapon['baseId'])?['traits'] as List?) ?? const []) '$t'.toLowerCase()};
    if (traits.contains('repeating')) return 5;
    if (traits.contains('capacity')) return 3;
    return 1;
  }

  /// Munição da família na mochila (comum e mágica).
  List<Map<String, dynamic>> ammoItems(Character c, String family, {bool? magic}) => [
        for (final i in c.inventory)
          if (ammoFamilyFits(family, ammoFamilyOfItem(i)) &&
              i['installedIn'] == null &&
              ((i['qty'] as num?) ?? 1) > 0 &&
              (magic == null || isMagicAmmo(i) == magic))
            i,
      ];

  /// Reserva comum (soma das pilhas; fonte do SF2e conta 1 por fonte).
  int ammoReserve(Character c, Map<String, dynamic> weapon) {
    final f = ammoFamilyOf(weapon);
    if (f == null) return 0;
    if (_sourceModel(weapon)) return compatibleSources(c, weapon).length;
    return ammoItems(c, f, magic: false).fold(0, (a, i) => a + ((i['qty'] as num?) ?? 1).toInt());
  }

  /// Munição mágica é um consumível (José, 28/12): um disparo com uma arma
  /// à distância equipada da mesma família, sem passar pela recarga. A
  /// comum é a que carrega as armas. Devolve a arma (mão principal primeiro).
  Map<String, dynamic>? magicShotWeapon(Character c, Map<String, dynamic> ammo) {
    final f = ammoFamilyOfItem(ammo);
    if (f == null) return null;
    for (final slot in const ['mainHand', 'offHand']) {
      final w = c.item(c.equipped[slot]);
      if (w != null && w['kind'] == 'weapon' && ammoFamilyFits(ammoFamilyOf(w), f)) return w;
    }
    return null;
  }

  /// Gasta 1 da munição mágica; devolve uma cópia (efeito na mesa).
  Map<String, dynamic> spendMagicAmmo(Character c, Map<String, dynamic> ammo) {
    final copy = Map<String, dynamic>.from(ammo);
    _takeQty(c, ammo, 1);
    return copy;
  }

  /// A arma controla munição? Toda arma à distância com família controla,
  /// mesmo sem munição na mochila (aí fica vazia até achar ou comprar).
  bool tracksAmmo(Character c, Map<String, dynamic> weapon) => ammoFamilyOf(weapon) != null;

  /// Comum gasta munição? (regra da casa e armas que geram a própria)
  bool normalAmmoFree(Map<String, dynamic> weapon) => selfAmmo(weapon) || !house.consumesAmmo({...weapon, 'ranged': true});

  /// Disparos prontos agora com a munição comum (null = sem controle).
  int? readyShots(Character c, Map<String, dynamic> weapon) {
    if (!tracksAmmo(c, weapon) || normalAmmoFree(weapon)) return null;
    if (_sourceModel(weapon)) return shotsLeft(c, weapon) ?? 0;
    if (reloadOf(weapon) <= 0) return ammoReserve(c, weapon);
    return ((weapon['loaded'] as num?) ?? 0).toInt();
  }

  /// Estado para o contador da hotbar: carregado/máximo e reserva.
  ({int loaded, int max, int reserve})? ammoHud(Character c, Map<String, dynamic> weapon) {
    if (!tracksAmmo(c, weapon) || normalAmmoFree(weapon)) return null;
    if (_sourceModel(weapon)) {
      final st = ammoState(c, weapon);
      if (st == null) return (loaded: 0, max: 0, reserve: 0);
      return (loaded: st.shots, max: st.max ~/ max(1, st.usage), reserve: ammoReserve(c, weapon));
    }
    final reserve = ammoReserve(c, weapon);
    if (reloadOf(weapon) <= 0) return (loaded: min(reserve, capacityOf(weapon)), max: capacityOf(weapon), reserve: reserve);
    return (loaded: ((weapon['loaded'] as num?) ?? 0).toInt(), max: capacityOf(weapon), reserve: reserve);
  }

  /// Dá para recarregar agora (falta munição carregada e há reserva)?
  bool canReload(Character c, Map<String, dynamic> weapon) {
    if (!tracksAmmo(c, weapon) || normalAmmoFree(weapon)) return false;
    if (_sourceModel(weapon)) return compatibleSources(c, weapon).isNotEmpty;
    if (reloadOf(weapon) <= 0) return false;
    return ((weapon['loaded'] as num?) ?? 0) < capacityOf(weapon) && ammoReserve(c, weapon) > 0;
  }

  /// Dá para carregar a arma com esta munição (arrastar no inventário)?
  /// Só a comum da família, em arma com recarga ou fonte (SF2e); arco e
  /// funda tiram da mochila a cada disparo, não guardam nada.
  bool canLoadWith(Character c, Map<String, dynamic> weapon, Map<String, dynamic> ammo) {
    if (weapon['kind'] != 'weapon' || ammo['id'] == weapon['id'] || isMagicAmmo(ammo) || normalAmmoFree(weapon)) return false;
    if (_sourceModel(weapon)) return ammo['installedIn'] != weapon['id'] && sourceFits(weapon, ammo);
    final f = ammoFamilyOf(weapon);
    return f != null && ammoFamilyOfItem(ammo) == f && reloadOf(weapon) > 0 && ((weapon['loaded'] as num?) ?? 0) < capacityOf(weapon);
  }

  /// Carrega a arma com esta munição (entra na arma, sai da mochila).
  /// Devolve quantos disparos entraram.
  int loadWith(Character c, Map<String, dynamic> weapon, Map<String, dynamic> ammo) {
    if (!canLoadWith(c, weapon, ammo)) return 0;
    if (_sourceModel(weapon)) {
      final src = installSource(c, weapon, ammo);
      return src == null ? 0 : sourceCharges(src) ~/ usageOf(weapon);
    }
    final take = min(((ammo['qty'] as num?) ?? 1).toInt(), capacityOf(weapon) - ((weapon['loaded'] as num?) ?? 0).toInt());
    _takeQty(c, ammo, take);
    weapon['loaded'] = ((weapon['loaded'] as num?) ?? 0).toInt() + take;
    return take;
  }

  /// Recarrega (sem gastar ação: quem chama gasta). Devolve quantos entraram.
  int reloadWeapon(Character c, Map<String, dynamic> weapon) {
    if (_sourceModel(weapon)) {
      final spare = compatibleSources(c, weapon);
      if (spare.isEmpty) return 0;
      final src = installSource(c, weapon, spare.first);
      return src == null ? 0 : sourceCharges(src);
    }
    final f = ammoFamilyOf(weapon);
    if (f == null) return 0;
    var need = capacityOf(weapon) - ((weapon['loaded'] as num?) ?? 0).toInt();
    var got = 0;
    for (final i in ammoItems(c, f, magic: false)) {
      if (need <= 0) break;
      final q = ((i['qty'] as num?) ?? 1).toInt();
      final take = min(q, need);
      _takeQty(c, i, take);
      need -= take;
      got += take;
    }
    weapon['loaded'] = ((weapon['loaded'] as num?) ?? 0).toInt() + got;
    return got;
  }

  void _takeQty(Character c, Map<String, dynamic> item, int n) {
    final q = ((item['qty'] as num?) ?? 1).toInt() - n;
    if (q <= 0) {
      c.inventory.remove(item);
    } else {
      item['qty'] = q;
    }
  }

  /// Gasta a munição comum de um disparo.
  void spendShot(Character c, Map<String, dynamic> weapon) {
    if (!tracksAmmo(c, weapon) || normalAmmoFree(weapon)) return;
    if (_sourceModel(weapon)) {
      spendAmmo(c, weapon);
      return;
    }
    if (reloadOf(weapon) <= 0) {
      final f = ammoFamilyOf(weapon)!;
      final it = ammoItems(c, f, magic: false).firstOrNull;
      if (it != null) _takeQty(c, it, 1);
      return;
    }
    weapon['loaded'] = max(0, ((weapon['loaded'] as num?) ?? 0).toInt() - 1);
  }

  /// Arma com a munição mágica aplicada: tipo de dano trocado e dano extra.
  Map<String, dynamic> withAmmoEffect(Map<String, dynamic> weapon, Map<String, dynamic>? ammo) {
    final book = ammo == null ? null : AmmoBook.of(ammo);
    if (book != null) {
      // Munição do livro: o que muda o próprio ataque vai na arma; o resto
      // (salvaguarda, persistente, respingo, área) a mesa aplica no acerto.
      final rep = book['replace'] as Map?;
      final basic = (book['save'] as Map?)?['basic'] == true;
      return {
        ...weapon,
        'ammoBook': '${ammo!['compendiumId'] ?? ammo['id']}',
        'ammoName': ammo['name'],
        if (book['damageType'] is String) 'ammoDamageType': book['damageType'],
        if (rep != null) ...{'ammoReplace': '${rep['dice']}', 'ammoDamageType': rep['type']},
        if (book['noDamage'] == true) 'ammoNoDamage': true,
        if (book['nonlethal'] == true) 'ammoNonlethal': true,
        'extraDamage': [
          ...((weapon['extraDamage'] as List?) ?? const []),
          // Dano extra com salvaguarda básica é rolado à parte, no acerto.
          if (!basic)
            for (final x in ((book['extra'] as List?) ?? const []).whereType<Map>()) {'dice': x['dice'], 'type': x['type']},
        ],
      };
    }
    final el = ammo?['ammoFx'];
    final fx = el is String ? ammoElements[el] : null;
    if (fx == null) return weapon;
    return {
      ...weapon,
      'ammoDamageType': fx.type,
      'ammoFx': el,
      'extraDamage': [
        ...((weapon['extraDamage'] as List?) ?? const []),
        if (fx.extra.isNotEmpty) {'dice': fx.extra, 'type': fx.type},
      ],
    };
  }
}
