import 'translations.dart';
import 'dart:convert';

import 'package:flutter/services.dart';
import '../combat/ability_actions.dart';

/// Compêndio de monstros de um sistema (`games/<id>/_bestiary.json`).
///
/// SF2e e PF2e vêm do Archive of Nethys (só as estatísticas, licença ORC);
/// D&D 5e vem do SRD 5.1 (CC-BY). Carregado só quando o painel abre.
class Bestiary {
  Bestiary(this.model, this.creatures);

  /// "paizo" (nível, Fort/Ref/Von, ajustes fraco/forte) ou "5e" (ND).
  final String model;
  final List<Map<String, dynamic>> creatures;

  bool get paizo => model == 'paizo';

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
      return _cache[key] = Bestiary('${j['model'] ?? 'paizo'}', list);
    } catch (_) {
      return Bestiary('paizo', const []);
    }
  }

  /// Bestiário do sistema já carregado (null se ainda não carregou).
  static Bestiary? loaded(String systemId) =>
      _cache.entries.where((e) => e.key.startsWith('$systemId|')).map((e) => e.value).firstOrNull;

  /// Habilidades da criatura de um token. Tokens salvos antes das ações
  /// (sem `grantedActions`) pegam as ações do compêndio atual pelo ID da
  /// habilidade; o texto da ficha antiga fica como estava.
  static List<Map<String, dynamic>> abilitiesWithActions(String systemId, Map cr) {
    final own = [for (final a in ((cr['abilities'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(a)];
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

  /// Rótulo do nível: "Nível 3" no Paizo, "ND 1/2" na 5e.
  static String levelLabel(Map<String, dynamic> c, {required bool paizo}) {
    final l = c['level'];
    if (paizo) return '$l';
    final cr = (c['cr'] as num?) ?? (l as num?) ?? 0;
    return switch (cr) { 0.125 => '1/8', 0.25 => '1/4', 0.5 => '1/2', _ => '${cr.toInt()}' };
  }
}

/// Ajuste de criatura do Paizo: "elite" (forte) ou "weak" (fraca).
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
