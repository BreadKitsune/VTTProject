/// Regras de itens do PDF "Inventário e equipamentos" (José, 25/12):
/// munição e baterias (SF2e), investimento diário (PF2e/SF2e) e runas de
/// propriedade (PF2e). Pilhas equivalentes e divisão do baú já existem em
/// shared_stash.dart (assinatura com o estado inteiro do item).
///
/// O inventário é a autoridade: o saldo de uma bateria fica só na
/// instância dela (`charges`/`max`), e a arma acha a fonte instalada pelo
/// campo `installedIn` da bateria (único por arma). Trocar a bateria não
/// copia saldo nenhum; reinstalar uma bateria usada mantém o que sobrou.
library;

import 'dart:math';

import 'character.dart';
import 'rules_engine.dart';

/// Escala dos graus (SF2e), do menor para o maior.
const gradeOrder = ['commercial', 'tactical', 'advanced', 'superior', 'elite', 'ultimate', 'paragon'];

/// Cargas padrão de uma bateria por grau (valores do VTT; a ficha do item
/// pode trazer `max` próprio).
const batteryChargesByGrade = {
  'commercial': 10, 'tactical': 20, 'advanced': 40, 'superior': 80, 'elite': 100, 'ultimate': 200, 'paragon': 400, //
};

/// Grupos de armas de energia (bateria) no SF2e.
const _energyGroups = {'laser', 'plasma', 'shock', 'sonic', 'cryo', 'flame', 'corrosive', 'disintegrator', 'magnetar', 'uncategorized_energy'};

/// Tipo de fonte de uma fonte de munição (item): bateria, projétil, químico.
String? ammoKindOf(Map<String, dynamic> item) {
  final id = '${item['baseId'] ?? item['compendiumId'] ?? item['id'] ?? ''}'.toLowerCase();
  final name = '${item['name'] is Map ? (item['name'] as Map)['en'] : item['name']}'.toLowerCase();
  final t = '${item['ammoKind'] ?? ''}';
  if (t.isNotEmpty) return t;
  if (id.contains('battery') || name.contains('battery') || name.contains('bateria')) return 'battery';
  if (id.contains('projectile_ammo') || name.contains('projectile ammo') || name.contains('munição de projétil')) return 'projectile';
  if (id.contains('chemical') || name.contains('chemical tank')) return 'chemical';
  return null;
}

/// Grau de um item: campo `grade` ou o sufixo do id ("battery_tactical").
String gradeIdOf(Map<String, dynamic> item) {
  final g = item['grade'];
  if (g is String && gradeOrder.contains(g)) return g;
  final id = '${item['compendiumId'] ?? item['baseId'] ?? item['id'] ?? ''}'.toLowerCase();
  for (final x in gradeOrder.reversed) {
    if (id.endsWith(x)) return x;
  }
  return 'commercial';
}

int gradeIndex(String grade) => max(0, gradeOrder.indexOf(grade));

extension ItemRules on RulesEngine {
  // ------------------------------------------------------- Munição (SF2e)

  /// Fonte que a arma pede: 'battery', 'projectile', 'chemical' ou null
  /// (não usa munição). Campo `feed` no item ou na base vence; senão,
  /// pelo grupo da arma (só nos sistemas com graus, o SF2e).
  String? feedOf(Map<String, dynamic> weapon) {
    final own = weapon['feed'] ?? weaponBase(weapon['baseId'])?['feed'];
    if (own is String) return own.isEmpty || own == 'none' ? null : own;
    if (!gradeModel) return null;
    final base = weaponBase(weapon['baseId']);
    if (base == null || base['ranged'] != true) return null;
    final group = '${base['group'] ?? ''}'.toLowerCase();
    final traits = {for (final t in (base['traits'] as List?) ?? const []) '$t'.toLowerCase()};
    // Arremessadas, que voltam ou embutidas não gastam fonte.
    const noFeed = {'consumable', 'grenade', 'thrown', 'recovery', 'installed'};
    if (traits.any(noFeed.contains)) return null;
    // Analógicas (e grupos de projétil sem "tech") usam carregador.
    if (traits.contains('analog')) return 'projectile';
    if (const {'projectile', 'dart', 'crossbow', 'sniper'}.contains(group) && !traits.contains('tech')) return 'projectile';
    if (_energyGroups.contains(group) || traits.contains('tech')) return 'battery';
    return null;
  }

  /// Gasto por ataque (`usage` do item ou da base; padrão 1).
  int usageOf(Map<String, dynamic> weapon) =>
      max(1, ((weapon['usage'] ?? weaponBase(weapon['baseId'])?['usage']) as num? ?? 1).toInt());

  /// Capacidade máxima de uma fonte (instância): `max` próprio, ou pelo grau.
  int sourceMax(Map<String, dynamic> source) {
    final own = (source['max'] as num?)?.toInt();
    if (own != null && own > 0) return own;
    return switch (ammoKindOf(source)) {
      'projectile' => max(1, ((source['per'] as num?) ?? 10).toInt()),
      'chemical' => 10,
      _ => batteryChargesByGrade[gradeIdOf(source)] ?? 10,
    };
  }

  /// Saldo atual (padrão: cheia).
  int sourceCharges(Map<String, dynamic> source) => ((source['charges'] as num?) ?? sourceMax(source)).toInt().clamp(0, sourceMax(source));

  /// Fonte instalada na arma (a primeira com `installedIn` = id da arma).
  Map<String, dynamic>? installedSource(Character c, Map<String, dynamic> weapon) {
    final id = weapon['id'];
    if (id == null) return null;
    return c.inventory.where((i) => i['installedIn'] == id).firstOrNull;
  }

  /// A fonte serve na arma? Tipo certo e grau até o da arma (bateria).
  bool sourceFits(Map<String, dynamic> weapon, Map<String, dynamic> source) {
    final feed = feedOf(weapon);
    if (feed == null || ammoKindOf(source) != feed) return false;
    if (feed == 'battery') return gradeIndex(gradeIdOf(source)) <= gradeIndex(gradeIdOf(weapon));
    return true;
  }

  /// Reservas compatíveis na mochila (não instaladas em outra arma), com
  /// as mais cheias primeiro.
  List<Map<String, dynamic>> compatibleSources(Character c, Map<String, dynamic> weapon) {
    final list = [
      for (final i in c.inventory)
        // Fonte presa a uma arma que saiu do inventário também serve.
        if ((i['installedIn'] == null || c.item(i['installedIn'] as String?) == null) && sourceFits(weapon, i) && ((i['qty'] as num?) ?? 1) > 0) i,
    ];
    list.sort((a, b) => sourceCharges(b).compareTo(sourceCharges(a)));
    return list;
  }

  /// Disparos completos que a fonte instalada ainda dá (null: não usa
  /// munição, munição infinita, ou controle manual: ficha sem nenhuma
  /// fonte compatível, como as antigas, não fica travada de repente).
  int? shotsLeft(Character c, Map<String, dynamic> weapon) {
    if (feedOf(weapon) == null || !house.consumesAmmo({...weapon, 'ranged': true})) return null;
    final src = installedSource(c, weapon);
    if (src == null) return compatibleSources(c, weapon).isEmpty ? null : 0;
    return sourceCharges(src) ~/ usageOf(weapon);
  }

  /// Texto curto do estado ("5/10 · gasta 2 · 2 disparos") ou null.
  ({int charges, int max, int usage, int shots})? ammoState(Character c, Map<String, dynamic> weapon) {
    final shots = shotsLeft(c, weapon);
    if (shots == null) return null;
    final src = installedSource(c, weapon);
    return (charges: src == null ? 0 : sourceCharges(src), max: src == null ? 0 : sourceMax(src), usage: usageOf(weapon), shots: shots);
  }

  /// Gasta a munição de UM ataque (área também gasta uma vez só). Devolve
  /// false se não havia saldo (nada muda).
  bool spendAmmo(Character c, Map<String, dynamic> weapon) {
    final shots = shotsLeft(c, weapon);
    if (shots == null) return true;
    if (shots <= 0) return false;
    final src = installedSource(c, weapon)!;
    src['charges'] = sourceCharges(src) - usageOf(weapon);
    src['max'] = sourceMax(src);
    return true;
  }

  /// Instala [source] na arma: a fonte entra na arma (some da mochila) e a
  /// anterior volta com o saldo que tinha; carregador ou tanque vazio é
  /// jogado fora (bateria vazia volta, para recarregar). Pilha de fontes
  /// (qty > 1) separa uma unidade com id novo. Devolve a fonte instalada,
  /// ou null se não serve.
  Map<String, dynamic>? installSource(Character c, Map<String, dynamic> weapon, Map<String, dynamic> source) {
    if (!sourceFits(weapon, source) || weapon['id'] == null) return null;
    for (final old in c.inventory.where((i) => i['installedIn'] == weapon['id']).toList()) {
      old.remove('installedIn');
      if (sourceCharges(old) <= 0 && ammoKindOf(old) != 'battery') c.inventory.remove(old);
    }
    var unit = source;
    final qty = ((source['qty'] as num?) ?? 1).toInt();
    if (qty > 1) {
      source['qty'] = qty - 1;
      unit = {...source, 'id': Character.newId(), 'qty': 1}..remove('cell');
      c.inventory.add(unit);
    }
    unit['max'] = sourceMax(unit);
    unit['charges'] = sourceCharges(unit);
    unit['installedIn'] = weapon['id'];
    return unit;
  }

  /// Tira a fonte da arma (fica na mochila com o saldo).
  void uninstallSource(Character c, Map<String, dynamic> weapon) {
    for (final i in c.inventory.where((i) => i['installedIn'] == weapon['id'])) {
      i.remove('installedIn');
    }
  }

  /// Arma saiu do inventário (dada, largada, apagada): a fonte instalada
  /// volta a ser só reserva, para não ficar presa a uma arma que sumiu.
  void releaseOrphanSources(Character c) {
    final ids = {for (final i in c.inventory) i['id']};
    for (final i in c.inventory) {
      if (i['installedIn'] != null && !ids.contains(i['installedIn'])) i.remove('installedIn');
    }
  }

  // --------------------------------------------------- Investimento diário

  /// Investimentos feitos hoje (tirar um não devolve o uso; a preparação
  /// diária zera).
  int investsToday(Character c) => ((c.build['investsToday'] as num?) ?? investedCount(c)).toInt();

  /// Pode investir mais um item hoje? Sem limite no sistema: sempre.
  bool canInvest(Character c) => maxInvested <= 0 || (investsToday(c) < maxInvested && investedCount(c) < maxInvested);

  /// Liga/desliga o investimento. Devolve false se o limite do dia impede.
  bool setInvested(Character c, Map<String, dynamic> item, bool on) {
    if (on == (item['invested'] == true)) return true;
    if (on) {
      if (!canInvest(c)) return false;
      c.build['investsToday'] = investsToday(c) + 1;
      item['invested'] = true;
    } else {
      c.build['investsToday'] = investsToday(c); // guarda o uso antes de tirar
      item.remove('invested');
    }
    return true;
  }

  /// Preparação diária: o contador volta aos itens que seguem investidos.
  void resetDailyInvest(Character c) => c.build['investsToday'] = investedCount(c);

  // --------------------------------------------------- Runas (PF2e)

  /// Runas de propriedade instaladas (nomes ou ids).
  List<String> propertyRunes(Map<String, dynamic> item) => [for (final r in (item['propertyRunes'] as List?) ?? const []) '$r'];

  /// Espaços de runa de propriedade: a potência (+1 → 1, +2 → 2...).
  int propertySlots(Map<String, dynamic> item) => gradeModel ? 0 : ((item['potency'] ?? item['enhancement']) as num? ?? 0).toInt();

  /// Runas que ficariam sem espaço com a potência [potency].
  List<String> runesOverflow(Map<String, dynamic> item, int potency) {
    final runes = propertyRunes(item);
    return runes.length <= potency ? const [] : runes.sublist(potency);
  }

  /// Prévia do dano com a golpeadora ("1d4 → 2d4").
  String strikingPreview(Map<String, dynamic> item) {
    final base = weaponBase(item['baseId']);
    final d = '${base?['damage'] ?? ''}';
    final m = RegExp(r'^(\d+)d(\d+)$').firstMatch(d);
    final s = ((item['striking'] as num?) ?? 0).toInt();
    if (m == null || s <= 0) return d;
    return '$d → ${int.parse(m[1]!) + s}d${m[2]}';
  }
}
