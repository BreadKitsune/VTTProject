import 'translations.dart';
import 'dart:convert';

import 'package:flutter/services.dart';
import '../combat/ability_actions.dart';
import '../combat/ability_logic.dart';

/// Compêndio de monstros de um sistema (`games/<id>/_bestiary.json`).
///
/// SF2e e PF2e vêm do Archive of Nethys (só as estatísticas, licença ORC).
/// Carregado só quando o painel abre.
class Bestiary {
  Bestiary(this.creatures);

  final List<Map<String, dynamic>> creatures;

  static final Map<String, Bestiary> _cache = {};

  static Future<Bestiary> load(String systemId, {AssetBundle? bundle}) async {
    final key = '$systemId|${GameTranslations.language}';
    final cached = _cache[key];
    if (cached != null) return cached;
    try {
      final raw = await (bundle ?? rootBundle).loadString('games/$systemId/_bestiary.json');
      final j = await GameTranslations.localize(systemId, 'bestiary', jsonDecode(raw) as Map<String, dynamic>, bundle: bundle);
      final list = ((j['creatures'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      return _cache[key] = Bestiary(list);
    } catch (_) {
      return Bestiary(const []);
    }
  }

  /// Bestiário do sistema já carregado (null se ainda não carregou).
  static Bestiary? loaded(String systemId) =>
      _cache.entries.where((e) => e.key.startsWith('$systemId|')).map((e) => e.value).firstOrNull;

  /// Habilidades da criatura de um token. Tokens salvos antes das ações
  /// (sem `grantedActions`) pegam as ações do compêndio atual pelo ID da
  /// habilidade; o texto da ficha antiga fica como estava.
  static List<Map<String, dynamic>> abilitiesWithActions(String systemId, Map cr) {
    final level = (cr['level'] as num?) ?? 1;
    // Lógica das habilidades conhecidas (Ataque em Bando, sopros...).
    final own = [
      for (final a in ((cr['abilities'] as List?) ?? const []).whereType<Map>())
        if (a['grantedActions'] == null && a['logic'] == null && logicOf(a, level) != null)
          {...Map<String, dynamic>.from(a), 'logic': logicOf(a, level)}
        else
          Map<String, dynamic>.from(a),
    ];
    if (own.any((a) => a['grantedActions'] != null)) return own;
    final base = loaded(systemId)?.creatures.where((x) => x['id'] == cr['id']).firstOrNull;
    if (base == null) return own;
    final byId = {
      for (final a in ((base['abilities'] as List?) ?? const []).whereType<Map>()) abilityId(a): a,
    };
    return [
      for (final a in own)
        if (byId[abilityId(a)]?['grantedActions'] case final List acts) {...a, 'grantedActions': acts} else a,
    ];
  }

  /// Nome no idioma (o compêndio só tem inglês por enquanto).
  static String nameOf(Map<String, dynamic> c) {
    final n = c['name'];
    if (n is Map) return '${n['tr'] ?? n['pt'] ?? n['en'] ?? '?'}';
    return '${n ?? '?'}';
  }

  /// Rótulo do nível da criatura.
  static String levelLabel(Map<String, dynamic> c) => '${c['level']}';
}

/// Ajuste de criatura: "elite" (forte) ou "weak" (fraca).
///
/// Forte: +2 em CA, ataques, dano, salvamentos, Percepção e perícias; PV
/// extras pelo nível; nível +1 (+2 se for -1 ou 0). Fraca: o contrário, com
/// nível -1 (-2 se for 1). Devolve uma cópia.
Map<String, dynamic> adjustCreature(Map<String, dynamic> base, String? adjust) {
  final c = jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
  c['adjust'] = adjust;
  if (adjust != 'elite' && adjust != 'weak') return c..remove('adjust');
  final elite = adjust == 'elite';
  final d = elite ? 2 : -2;
  final level = (base['level'] as num?)?.toInt() ?? 0;
  int hpDelta;
  if (elite) {
    hpDelta = level <= 1 ? 10 : (level <= 4 ? 15 : (level <= 19 ? 20 : 30));
  } else {
    hpDelta = level <= 2 ? -10 : (level <= 5 ? -15 : (level <= 20 ? -20 : -30));
  }
  int n(Object? v) => (v as num?)?.toInt() ?? 0;
  c['level'] = elite ? level + (level <= 0 ? 2 : 1) : level - (level == 1 ? 2 : 1);
  c['hp'] = (n(base['hp']) + hpDelta).clamp(1, 99999);
  c['ac'] = n(base['ac']) + d;
  c['perception'] = n(base['perception']) + d;
  c['saves'] = {for (final e in ((base['saves'] as Map?) ?? const {}).entries) '${e.key}': n(e.value) + d};
  c['skills'] = {for (final e in ((base['skills'] as Map?) ?? const {}).entries) '${e.key}': n(e.value) + d};
  c['strikes'] = [
    for (final s in ((base['strikes'] as List?) ?? const []).whereType<Map>())
      {...s, 'bonus': n(s['bonus']) + d, 'damage': shiftDamage('${s['damage'] ?? ''}', d)},
  ];
  return c;
}

/// Soma [delta] ao modificador do primeiro dado: "2d6+5 cortante" → "2d6+7 cortante".
String shiftDamage(String dmg, int delta) {
  final m = RegExp(r'(\d+d\d+)([+-]\d+)?').firstMatch(dmg);
  if (m == null) return dmg;
  final mod = int.tryParse(m[2] ?? '') ?? 0;
  final total = mod + delta;
  final next = '${m[1]}${total == 0 ? '' : (total > 0 ? '+$total' : '$total')}';
  return dmg.replaceRange(m.start, m.end, next);
}

/// Bônus do mestre na criatura (anel do token): `roll` vale no próximo
/// teste (com [consume], é gasto) e `ac` na CA, até expirar a rodada.
int creatureGmBonus(Map creature, String target, {bool consume = false}) {
  final list = (creature['gmBonus'] as List?) ?? const [];
  var total = 0;
  for (final fx in list.whereType<Map>()) {
    if (fx['target'] == target) total += ((fx['amount'] as num?) ?? 0).toInt();
  }
  if (consume && total != 0) list.removeWhere((fx) => fx is Map && fx['target'] == target);
  return total;
}

/// Golpes da criatura. Toda criatura sem golpe corpo a corpo próprio ganha um
/// ataque desarmado (punho): treinado (nível + 2) com o melhor entre FOR e
/// DES (ágil e acuidade), 1d4 + FOR de concussão, não letal.
List<Map<String, dynamic>> creatureStrikes(Map creature, {String unarmedName = 'Fist'}) {
  final strikes = [
    for (final s in ((creature['strikes'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(s),
  ];
  if (strikes.any((s) => s['kind'] != 'ranged')) return strikes;
  final attrs = (creature['attrs'] as Map?) ?? const {};
  int attr(String id) => (attrs[id] as num?)?.toInt() ?? 0;
  final str = attr('str');
  final level = (creature['level'] as num?)?.toInt() ?? 0;
  final best = str > attr('dex') ? str : attr('dex');
  return [
    ...strikes,
    {
      'name': unarmedName,
      'kind': 'melee',
      'bonus': level + 2 + best,
      'traits': 'agile, finesse, nonlethal, unarmed',
      'damage': '1d4${str == 0 ? '' : (str > 0 ? '+$str' : '$str')} bludgeoning',
      'unarmed': true,
    },
  ];
}
