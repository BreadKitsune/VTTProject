/// Habilidades no formato do futuro editor:
///
///   Habilidade: Nome, Passiva/Ativa/Reação/Extra, Condição de ativação, Efeito
///
/// - Passiva: vale sozinha quando a condição acontece (ex.: entrar em
///   combate) e mostra um pop-up rápido do que ativou e do que fez.
/// - Ativa: o jogador usa (gasta ação, ação bônus...).
/// - Reação: só com um gatilho (ex.: inimigo sai do alcance).
/// - Extra: complemento de outra ação (ex.: dano a mais de um ataque).
///
/// Habilidade só de interpretação (RP) precisa só de nome e descrição; as
/// que dão vantagem em testes específicos também contam como RP (o mestre
/// decide na hora).
library;

import 'feature_effects.dart';

enum AbilityKind { passive, active, reaction, extra }

/// Quando a habilidade dispara.
enum AbilityTrigger { always, combatStart, turnStart, turnEnd, leaveReach, attacked, manual }

class Ability {
  Ability({
    required this.name,
    required this.kind,
    this.trigger = AbilityTrigger.manual,
    this.condition = '',
    this.effect = '',
    this.effects,
    this.cost,
  });

  final String name;
  final AbilityKind kind;
  final AbilityTrigger trigger;

  /// Condição de ativação em texto livre (como o jogador escreveu).
  final String condition;

  /// Efeito em texto (descrição).
  final String effect;

  /// Efeitos aplicáveis (formato das condições: `modifiers`, `rollMode`,
  /// `damageBonus`). Null = só texto.
  final Map<String, dynamic>? effects;

  /// Custo (como nas ações: 'action', 'bonus', 'reaction', 1, 2...).
  final Object? cost;

  /// Só interpretação: sem efeito aplicável, ou só vantagem/desvantagem em
  /// testes.
  bool get rp {
    final e = effects;
    if (e == null || e.isEmpty) return true;
    final onlyChecks = ((e['modifiers'] as List?) ?? const []).isEmpty &&
        e['damageBonus'] == null &&
        ((e['rollMode'] as List?) ?? const [])
            .whereType<Map>()
            .every((r) => ((r['to'] as List?) ?? const []).every((t) => t == 'checks'));
    return onlyChecks;
  }

  static const _kindWords = {
    AbilityKind.passive: ['passiva', 'passive'],
    AbilityKind.active: ['ativa', 'active'],
    AbilityKind.reaction: ['reação', 'reacao', 'reaction'],
    AbilityKind.extra: ['extra'],
  };

  /// Lê "Nome, Passiva, Condição, Efeito" (o prefixo "Habilidade:" é
  /// opcional; a vírgula do efeito pode continuar o texto).
  static Ability? parse(String line) {
    var t = line.trim();
    t = t.replaceFirst(RegExp(r'^(habilidade|ability)\s*:\s*', caseSensitive: false), '');
    final parts = t.split(',').map((p) => p.trim()).toList();
    if (parts.length < 2 || parts.first.isEmpty) return null;
    final kindWord = parts[1].toLowerCase();
    final kind = _kindWords.entries.where((e) => e.value.contains(kindWord)).firstOrNull?.key;
    if (kind == null) return null;
    final condition = parts.length > 2 ? parts[2] : '';
    final effect = parts.length > 3 ? parts.sublist(3).join(', ') : '';
    return Ability(
      name: parts.first,
      kind: kind,
      trigger: triggerOf(condition, kind),
      condition: condition,
      effect: effect,
      effects: featureEffects(const {}, effect),
    );
  }

  /// Gatilho a partir do texto da condição (PT ou EN).
  static AbilityTrigger triggerOf(String text, AbilityKind kind) {
    final t = text.toLowerCase();
    if (RegExp(r'entra(r)? em combate|início do combate|inicio do combate|roll initiative|start of combat|enter(s|ing)? combat')
        .hasMatch(t)) {
      return AbilityTrigger.combatStart;
    }
    if (RegExp(r'início do (seu )?turno|inicio do (seu )?turno|start of (your|its) turn').hasMatch(t)) {
      return AbilityTrigger.turnStart;
    }
    if (RegExp(r'fim do (seu )?turno|end of (your|its) turn').hasMatch(t)) return AbilityTrigger.turnEnd;
    if (RegExp(r'sai(r)? do (seu )?alcance|leaves? (your|its) reach').hasMatch(t)) return AbilityTrigger.leaveReach;
    if (RegExp(r'(é|for) atacad|(is|are) (hit|attacked)|hits you').hasMatch(t)) return AbilityTrigger.attacked;
    if (RegExp(r'\baura\b|sempre|always|while you are conscious|enquanto estiver consciente').hasMatch(t)) {
      return kind == AbilityKind.passive ? AbilityTrigger.combatStart : AbilityTrigger.always;
    }
    return kind == AbilityKind.passive ? AbilityTrigger.always : AbilityTrigger.manual;
  }

  /// Classifica uma habilidade de classe/talento dos dados do sistema pelo
  /// texto original (o campo `abilityKind` no JSON sempre vence).
  static Ability fromFeature(Map f, String name, String text, {required bool paizo}) {
    final cost = featureCost(f, text, paizo: paizo);
    final forced = AbilityKind.values.where((k) => k.name == f['abilityKind']).firstOrNull;
    final kind = forced ??
        switch (cost) {
          'reaction' => AbilityKind.reaction,
          null => AbilityKind.passive,
          _ => AbilityKind.active,
        };
    return Ability(
      name: name,
      kind: kind,
      trigger: triggerOf('$name. $text', kind),
      effect: text,
      effects: featureEffects(f, text),
      cost: cost,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'abilityKind': kind.name,
        'trigger': trigger.name,
        if (condition.isNotEmpty) 'condition': condition,
        if (effect.isNotEmpty) 'description': effect,
        'effects': ?effects,
        'cost': ?cost,
      };

  factory Ability.fromJson(Map<String, dynamic> j) {
    final kind = AbilityKind.values.where((k) => k.name == j['abilityKind']).firstOrNull ?? AbilityKind.passive;
    return Ability(
      name: '${j['name'] ?? ''}',
      kind: kind,
      trigger: AbilityTrigger.values.where((t) => t.name == j['trigger']).firstOrNull ?? triggerOf('${j['condition'] ?? ''}', kind),
      condition: '${j['condition'] ?? ''}',
      effect: '${j['description'] ?? ''}',
      effects: j['effects'] is Map ? Map<String, dynamic>.from(j['effects'] as Map) : null,
      cost: j['cost'],
    );
  }
}
