/// Lê do texto de uma habilidade de classe o custo (ação, ação bônus,
/// reação...) e os efeitos que dá para aplicar sozinho na ficha (vantagem,
/// bônus na CA, em ataques, em salvaguardas, no dano corpo a corpo).
///
/// Os dados dos sistemas não trazem custo nem efeitos estruturados nas
/// habilidades de classe, então isso vem do texto original em inglês. Um
/// campo `cost` / `effects` no JSON da habilidade sempre vence.
library;

const _attrs = {
  'strength': 'str',
  'dexterity': 'dex',
  'constitution': 'con',
  'intelligence': 'int',
  'wisdom': 'wis',
  'charisma': 'cha',
};

/// Custo da habilidade: 'action', 'bonus', 'reaction', 'free', um número de
/// ações (Paizo) ou null quando o texto não diz (habilidade passiva).
Object? featureCost(Map f, String text, {required bool paizo}) {
  final forced = f['cost'];
  if (forced != null) return forced;
  final t = text.toLowerCase();
  if (RegExp(r'as a reaction|use your reaction|you can use your reaction|\[reaction\]|reaction\s*trigger').hasMatch(t)) {
    return 'reaction';
  }
  if (!paizo && RegExp(r'as a bonus action|use a bonus action|bonus action to').hasMatch(t)) return 'bonus';
  if (RegExp(r'as a free action|\[free-action\]|free action').hasMatch(t)) return paizo ? 'free' : null;
  if (paizo) {
    if (RegExp(r'\[three-actions\]|three actions').hasMatch(t)) return 3;
    if (RegExp(r'\[two-actions\]|two actions|2 actions').hasMatch(t)) return 2;
    if (RegExp(r'\[one-action\]|single action|1 action|you gain the \w+(?: \w+)? action').hasMatch(t)) return 1;
    return null;
  }
  if (RegExp(r'as an action|use your action|take the \w+ action|magic action|as a magic action').hasMatch(t)) return 'action';
  return null;
}

/// Efeitos no formato das condições (`modifiers`, `rollMode`), mais
/// `damageBonus` (dano corpo a corpo). Null quando o texto não traz nenhum.
Map<String, dynamic>? featureEffects(Map f, String text) {
  final forced = f['effects'];
  if (forced is Map) return Map<String, dynamic>.from(forced);
  final t = text.toLowerCase();
  final rollMode = <Map<String, dynamic>>[];
  final modifiers = <Map<String, dynamic>>[];
  int? damage;

  // "advantage on Strength checks and Strength saving throws"
  for (final m in RegExp(r'(dis)?advantage on ([a-z ,]+?)(?:\.|;|:| while| if | until|$)').allMatches(t)) {
    final mode = m[1] == null ? 'advantage' : 'disadvantage';
    for (final part in m[2]!.split(RegExp(r',| and | or '))) {
      final p = part.trim();
      if (p.isEmpty) continue;
      String? to;
      if (p.contains('saving throw')) {
        to = 'saves';
      } else if (p.contains('attack roll')) {
        to = 'attacks';
      } else if (p.contains('check')) {
        to = 'checks';
      } else if (p.contains('initiative')) {
        to = 'initiative';
      }
      if (to == null) continue;
      final attr = _attrs.entries.where((e) => p.contains(e.key)).map((e) => e.value).toList();
      rollMode.add({
        'to': [to],
        'mode': mode,
        if (attr.isNotEmpty) 'attributes': attr,
      });
    }
  }

  // "+2 bonus to AC", "a +1 bonus to attack rolls", "+1 status bonus to saves"
  for (final m in RegExp(r'\+(\d+)\s*(?:(circumstance|status|item)\s+)?bonus to (?:your |its )?(ac|armor class|attack rolls?|saving throws?|saves|damage(?: rolls?)?)')
      .allMatches(t)) {
    final n = int.parse(m[1]!);
    final what = m[3]!;
    if (what.startsWith('damage')) {
      damage = n;
      continue;
    }
    final to = what == 'ac' || what == 'armor class' ? 'ac' : (what.startsWith('attack') ? 'attacks' : 'saves');
    modifiers.add({
      'to': [to],
      'amount': n,
      if (m[2] != null) 'type': m[2],
    });
  }
  // "you gain a +2 bonus to the damage roll" (Fúria da 5e)
  final dm = RegExp(r'\+(\d+) bonus to the damage roll').firstMatch(t);
  if (dm != null) damage ??= int.parse(dm[1]!);

  if (rollMode.isEmpty && modifiers.isEmpty && damage == null) return null;
  return {
    if (modifiers.isNotEmpty) 'modifiers': modifiers,
    if (rollMode.isNotEmpty) 'rollMode': rollMode,
    'damageBonus': ?damage,
  };
}

/// Texto curto dos efeitos (para o pop-up e o pedido ao mestre).
List<String> describeEffects(Map<String, dynamic> e, {required bool pt}) {
  String to(String k) => switch (k) {
        'saves' => pt ? 'salvaguardas' : 'saving throws',
        'attacks' => pt ? 'ataques' : 'attack rolls',
        'checks' => pt ? 'testes' : 'checks',
        'initiative' => pt ? 'iniciativa' : 'initiative',
        'ac' => pt ? 'CA' : 'AC',
        _ => k,
      };
  final out = <String>[];
  for (final r in ((e['rollMode'] as List?) ?? const []).whereType<Map>()) {
    final attrs = ((r['attributes'] as List?) ?? const []).map((a) => '$a'.toUpperCase()).join('/');
    final kind = r['mode'] == 'advantage' ? (pt ? 'Vantagem' : 'Advantage') : (pt ? 'Desvantagem' : 'Disadvantage');
    out.add('$kind ${pt ? 'em' : 'on'} ${((r['to'] as List?) ?? const []).map((k) => to('$k')).join(', ')}${attrs.isEmpty ? '' : ' ($attrs)'}');
  }
  for (final m in ((e['modifiers'] as List?) ?? const []).whereType<Map>()) {
    final n = (m['amount'] as num?) ?? 0;
    out.add('${n >= 0 ? '+' : ''}$n ${pt ? 'em' : 'to'} ${((m['to'] as List?) ?? const []).map((k) => to('$k')).join(', ')}');
  }
  final d = e['damageBonus'];
  if (d is num) out.add('+$d ${pt ? 'de dano corpo a corpo' : 'melee damage'}');
  return out;
}
