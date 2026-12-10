import 'dart:math';

import '../core/dice.dart';
import '../rules/ancestry_rules.dart';
import '../rules/character.dart';
import '../rules/rules_engine.dart';

/// Base do combate e da interação entre tokens. Um [Combatant] é qualquer
/// coisa que pode atacar e ser atacada: a ficha de um personagem ou uma
/// criatura do bestiário. O [CombatResolver] aplica as regras do sistema
/// (5e: acerto/crítico no 20; Paizo: graus de sucesso com ±10) e devolve
/// resultados prontos para o histórico da mesa e para animações futuras.
abstract class Combatant {
  String get id;
  String get name;
  int get ac;
  int get hp;
  int get maxHp;
  bool get down => hp <= 0;

  /// Bônus de salvaguarda pelo id (fortitude, reflex, will / str, dex...).
  int saveBonus(String saveId);

  /// Multiplicador/redução de dano por tipo (resistência, fraqueza, imunidade).
  int adjustDamage(int amount, String? type);

  void takeDamage(int amount);
  void heal(int amount);
  void addCondition(String id, [int value = 1]);
}

/// Personagem (ficha) como combatente.
class CharacterCombatant extends Combatant {
  CharacterCombatant(this.engine, this.character);
  final RulesEngine engine;
  final Character character;

  @override
  String get id => character.id;
  @override
  String get name => character.name;
  @override
  int get hp => character.hp;
  @override
  int get maxHp => engine.maxHp(character);

  @override
  int get ac {
    final def = engine.derivedDefs.where((d) => d['affectedAs'] == 'ac').firstOrNull;
    if (def == null) return 10;
    return engine.derivedLine(character, def, engine.derived(character)).total;
  }

  @override
  int saveBonus(String saveId) {
    final def = [...engine.saves, ...engine.otherChecks].where((d) => d['id'] == saveId).firstOrNull;
    if (def != null) return engine.save(character, def).total;
    // 5e: salvaguarda por atributo.
    if (engine.system.attributes.any((a) => a['id'] == saveId)) return engine.modifier(character, saveId);
    return 0;
  }

  /// Resistências das concessões (ancestralidade, herança, talentos): valor
  /// fixo subtraído do dano do tipo (PF2e). "thunder" do sistema = sônico.
  @override
  int adjustDamage(int amount, String? type) {
    if (type == null || amount <= 0) return amount;
    final res = engine.resistancesOf(character);
    if (res.isEmpty) return amount;
    final t = type.toLowerCase();
    final v = res[t] ?? (t == 'thunder' ? res['sonic'] : (t == 'sonic' ? res['thunder'] : null));
    return v == null ? amount : max(0, amount - v);
  }

  @override
  void takeDamage(int amount) => engine.damage(character, amount);
  @override
  void heal(int amount) => engine.heal(character, amount);
  @override
  void addCondition(String id, [int value = 1]) => engine.setConditionValue(character, id, value);
}

/// Criatura do bestiário (dados do token) como combatente.
class CreatureCombatant extends Combatant {
  CreatureCombatant(this.tokenId, this.creature, {this.paizo = true});
  final String tokenId;
  final Map<String, dynamic> creature;
  final bool paizo;

  @override
  String get id => tokenId;
  @override
  String get name => '${creature['name'] is Map ? (creature['name'] as Map)['tr'] ?? (creature['name'] as Map)['en'] : creature['name']}';
  @override
  int get ac {
    final base = (creature['ac'] as num?)?.toInt() ?? 10;
    // Desprevenido (off-guard, Paizo): -2 na CA.
    final off = paizo && ((creature['conditions'] as Map?)?['off_guard'] ?? 0) as num > 0;
    return off ? base - 2 : base;
  }
  @override
  int get maxHp => (creature['hp'] as num?)?.toInt() ?? 1;
  @override
  int get hp => ((creature['hpNow'] ?? creature['hp']) as num?)?.toInt() ?? 1;

  @override
  int saveBonus(String saveId) {
    final v = (creature['saves'] as Map?)?[saveId] ?? (creature['attrs'] as Map?)?[saveId];
    return (v as num?)?.toInt() ?? 0;
  }

  @override
  int adjustDamage(int amount, String? type) {
    if (type == null || amount <= 0) return amount;
    final t = type.toLowerCase();
    bool has(Object? v) => v is List ? v.map((e) => '$e'.toLowerCase()).contains(t) : (v is Map && v.containsKey(t));
    if (has(creature['immunities'])) return 0;
    var out = amount;
    final res = creature['resistances'];
    final weak = creature['weaknesses'];
    if (res is Map && res.containsKey(t)) {
      final v = res[t];
      out = v is num ? max(0, out - v.toInt()) : out ~/ 2; // Paizo: valor fixo; 5e: metade
    }
    if (weak is Map && weak.containsKey(t)) {
      final v = weak[t];
      out = v is num ? out + v.toInt() : out * 2; // Paizo: valor fixo; 5e: dobro
    }
    return out;
  }

  @override
  void takeDamage(int amount) => creature['hpNow'] = (hp - amount).clamp(0, maxHp);
  @override
  void heal(int amount) => creature['hpNow'] = (hp + amount).clamp(0, maxHp);
  @override
  void addCondition(String id, [int value = 1]) {
    final c = Map<String, dynamic>.from((creature['conditions'] as Map?) ?? const {});
    if (value <= 0) {
      c.remove(id);
    } else {
      c[id] = value;
    }
    creature['conditions'] = c;
  }
}

/// Grau de sucesso (Paizo) ou acerto/erro (5e).
enum Degree { criticalFailure, failure, success, criticalSuccess }

class AttackResult {
  AttackResult({required this.roll, required this.total, required this.degree, this.damage = 0, this.damageRoll});
  final DiceResult roll;
  final int total;
  final Degree degree;
  final int damage;
  final DiceResult? damageRoll;
  bool get hit => degree.index >= Degree.success.index;
  bool get critical => degree == Degree.criticalSuccess;
}

class SaveResult {
  SaveResult({required this.roll, required this.total, required this.degree, this.damage = 0});
  final DiceResult roll;
  final int total;
  final Degree degree;
  final int damage;
}

class CombatResolver {
  CombatResolver({required this.paizo, DiceRoller? roller}) : roller = roller ?? DiceRoller();
  final bool paizo;
  final DiceRoller roller;

  /// Grau de sucesso de [total] contra [dc] com o d20 natural [natural].
  Degree degreeOf(int total, int dc, int natural) {
    if (!paizo) {
      if (natural == 20) return Degree.criticalSuccess;
      if (natural == 1) return Degree.criticalFailure;
      return total >= dc ? Degree.success : Degree.failure;
    }
    var d = total >= dc + 10
        ? Degree.criticalSuccess
        : total >= dc
            ? Degree.success
            : total <= dc - 10
                ? Degree.criticalFailure
                : Degree.failure;
    if (natural == 20 && d != Degree.criticalSuccess) d = Degree.values[d.index + 1];
    if (natural == 1 && d != Degree.criticalFailure) d = Degree.values[d.index - 1];
    return d;
  }

  static String _d20(int b) => b < 0 ? '1d20$b' : '1d20+$b';

  static int _natural(DiceResult r) =>
      r.groups.isNotEmpty && r.groups.first.sides == 20 && r.groups.first.kept.isNotEmpty ? r.groups.first.kept.first : 0;

  /// Ataque: d20 + [bonus] contra a CA do alvo; no acerto rola [damage]
  /// (dobrado no crítico) e aplica no alvo, com resistências e fraquezas.
  AttackResult attack(Combatant target,
      {required int bonus, required String damage, String? damageType, bool apply = true, int rollMode = 0, int acBonus = 0}) {
    final d = rollMode > 0 ? '2d20kh1' : (rollMode < 0 ? '2d20kl1' : '1d20');
    final r = roller.roll(_d20(bonus).replaceFirst('1d20', d));
    // acBonus: cobertura do alvo.
    final degree = degreeOf(r.total, target.ac + acBonus, _natural(r));
    if (degree.index < Degree.success.index) return AttackResult(roll: r, total: r.total, degree: degree);
    final dmg = roller.roll(damage);
    var amount = degree == Degree.criticalSuccess ? dmg.total * 2 : dmg.total;
    amount = target.adjustDamage(max(0, amount), damageType);
    if (apply) target.takeDamage(amount);
    return AttackResult(roll: r, total: r.total, degree: degree, damage: amount, damageRoll: dmg);
  }

  /// Salvaguarda do alvo contra [dc]. Com [damage], aplica o dano pelo
  /// resultado: Paizo "básica" (crítico 0, sucesso ½, falha inteiro, falha
  /// crítica dobro); 5e com [halfOnSave] (sucesso ½, falha inteiro).
  SaveResult save(Combatant target, {required String saveId, required int dc, String? damage, String? damageType, bool halfOnSave = true, bool apply = true}) {
    final r = roller.roll(_d20(target.saveBonus(saveId)));
    final degree = degreeOf(r.total, dc, _natural(r));
    var amount = 0;
    if (damage != null) {
      final base = roller.roll(damage).total;
      amount = switch (degree) {
        Degree.criticalSuccess => paizo ? 0 : (halfOnSave ? base ~/ 2 : 0),
        Degree.success => halfOnSave ? base ~/ 2 : 0,
        Degree.failure => base,
        Degree.criticalFailure => paizo ? base * 2 : base,
      };
      amount = target.adjustDamage(amount, damageType);
      if (apply && amount > 0) target.takeDamage(amount);
    }
    return SaveResult(roll: r, total: r.total, degree: degree, damage: amount);
  }
}
