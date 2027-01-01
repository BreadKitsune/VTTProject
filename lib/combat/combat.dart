import 'dart:math';

import '../core/dice.dart';
import '../games/bestiary.dart';
import '../games/translations.dart' show shownText;
import '../rules/ancestry_rules.dart';
import '../rules/character.dart';
import '../rules/house_rules.dart';
import '../rules/rules_engine.dart';

/// Base do combate e da interação entre tokens. Um [Combatant] é qualquer
/// coisa que pode atacar e ser atacada: a ficha de um personagem ou uma
/// criatura do bestiário. O [CombatResolver] aplica as regras do sistema
/// (graus de sucesso com ±10; 20 natural sobe e 1 natural desce) e devolve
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
    final own = def == null ? 10 : engine.derivedLine(character, def, engine.derived(character)).total;
    // Forma de batalha: a CA da forma, ou a própria se for maior (PF2e).
    final f = character.form;
    final formAc = f?['kind'] == 'transform' ? ((f!['creature'] as Map?)?['ac'] as num?)?.toInt() : null;
    return formAc == null ? own : max(own, formAc);
  }

  @override
  int saveBonus(String saveId) {
    final def = [...engine.saves, ...engine.otherChecks].where((d) => d['id'] == saveId).firstOrNull;
    if (def != null) return engine.save(character, def).total;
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
  CreatureCombatant(this.tokenId, this.creature);
  final String tokenId;
  final Map<String, dynamic> creature;

  @override
  String get id => tokenId;
  @override
  String get name => creature['name'] is Map ? shownText(creature['name']) : '${creature['name']}';
  @override
  int get ac {
    final base = (creature['ac'] as num?)?.toInt() ?? 10;
    // Desprevenido (off-guard): -2 na CA.
    final off = ((creature['conditions'] as Map?)?['off_guard'] ?? 0) as num > 0;
    return (off ? base - 2 : base) + creatureGmBonus(creature, 'ac');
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
      out = v is num ? max(0, out - v.toInt()) : out ~/ 2; // valor fixo (sem valor: metade)
    }
    if (weak is Map && weak.containsKey(t)) {
      final v = weak[t];
      out = v is num ? out + v.toInt() : out * 2; // valor fixo (sem valor: dobro)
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
      if (creatureImmune(creature, id)) return; // imune: a condição não pega
      c[id] = value;
    }
    creature['conditions'] = c;
  }
}

/// A criatura é imune a [id] (tipo de dano ou condição)? Aceita "off-guard",
/// "off guard" e "off_guard" como a mesma coisa.
bool creatureImmune(Map creature, String id) {
  String norm(Object? s) => '$s'.toLowerCase().trim().replaceAll(RegExp(r'[\s-]+'), '_');
  final v = creature['immunities'];
  final list = v is Map ? v.keys : (v is List ? v : const []);
  final want = norm(id);
  return list.any((e) => norm(e) == want);
}

/// Grau de sucesso.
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
  SaveResult({required this.roll, required this.total, required this.degree, this.damage = 0, this.minimum = false});
  final DiceResult roll;
  final int total;
  final Degree degree;
  final int damage;

  /// Trapaças mascaradas sem como passar: dano mínimo.
  final bool minimum;
}

class CombatResolver {
  CombatResolver({DiceRoller? roller}) : roller = roller ?? DiceRoller();
  final DiceRoller roller;

  /// Grau de sucesso de [total] contra [dc] com o d20 natural [natural].
  Degree degreeOf(int total, int dc, int natural) {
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
  ///
  /// Trapaças de jogadores (regra de casa, [cheat]): personagem jogável
  /// sempre acerta e acerta crítico com d20 natural ≥ [critNat]; criatura
  /// sempre erra personagem jogável. [mask]: a criatura só tira números
  /// abaixo do necessário; se não houver como, acerta com o dano mínimo.
  AttackResult attack(Combatant target,
      {required int bonus,
      required String damage,
      String? damageType,
      bool apply = true,
      int rollMode = 0,
      int acBonus = 0,
      CheatSide cheat = CheatSide.none,
      int critNat = 20,
      bool mask = false}) {
    final d = rollMode > 0 ? '2d20kh1' : (rollMode < 0 ? '2d20kl1' : '1d20');
    final expr = _d20(bonus).replaceFirst('1d20', d);
    var r = roller.roll(expr);
    // acBonus: cobertura do alvo.
    final dc = target.ac + acBonus;
    var degree = degreeOf(r.total, dc, _natural(r));
    var minimum = false;
    if (cheat == CheatSide.pcAttacks) {
      for (var i = 0; i < 40 && degree.index < Degree.success.index; i++) {
        r = roller.roll(expr);
        degree = degreeOf(r.total, dc, _natural(r));
      }
      if (degree.index < Degree.success.index) degree = Degree.success;
      if (_natural(r) >= critNat) degree = Degree.criticalSuccess;
    } else if (cheat == CheatSide.pcDefends) {
      if (mask) {
        for (var i = 0; i < 40 && degree.index >= Degree.success.index; i++) {
          r = roller.roll(expr);
          degree = degreeOf(r.total, dc, _natural(r));
        }
        if (degree.index >= Degree.success.index) {
          degree = Degree.success;
          minimum = true;
        }
      } else if (degree.index >= Degree.success.index) {
        degree = Degree.failure;
      }
    }
    if (degree.index < Degree.success.index) return AttackResult(roll: r, total: r.total, degree: degree);
    final dmg = roller.roll(minimum ? minDice(damage) : damage);
    var amount = degree == Degree.criticalSuccess ? dmg.total * 2 : dmg.total;
    amount = target.adjustDamage(max(0, amount), damageType);
    if (apply) target.takeDamage(amount);
    return AttackResult(roll: r, total: r.total, degree: degree, damage: amount, damageRoll: dmg);
  }

  /// Salvaguarda do alvo contra [dc]. Com [damage], aplica o dano pelo
  /// resultado da salvaguarda básica (crítico 0, sucesso ½, falha inteiro,
  /// falha crítica dobro); sem [halfOnSave], sucesso não sofre dano.
  ///
  /// Trapaças ([cheat]): personagem jogável sempre passa (pelo menos
  /// sucesso; mascarado, rola até passar e, se não houver como, sofre o dano
  /// mínimo); criatura contra magia de personagem jogável sempre falha.
  SaveResult save(Combatant target,
      {required String saveId,
      required int dc,
      String? damage,
      String? damageType,
      bool halfOnSave = true,
      bool apply = true,
      CheatSide cheat = CheatSide.none,
      bool mask = false}) {
    final expr = _d20(target.saveBonus(saveId));
    var r = roller.roll(expr);
    var degree = degreeOf(r.total, dc, _natural(r));
    var minimum = false;
    if (cheat == CheatSide.pcDefends) {
      for (var i = 0; mask && i < 40 && degree.index < Degree.success.index; i++) {
        r = roller.roll(expr);
        degree = degreeOf(r.total, dc, _natural(r));
      }
      if (degree.index < Degree.success.index) {
        degree = Degree.success;
        minimum = mask;
      }
    } else if (cheat == CheatSide.pcAttacks) {
      for (var i = 0; i < 40 && degree.index > Degree.failure.index; i++) {
        r = roller.roll(expr);
        degree = degreeOf(r.total, dc, _natural(r));
      }
      if (degree.index > Degree.failure.index) degree = Degree.failure;
    }
    var amount = 0;
    if (damage != null) {
      final base = roller.roll(minimum ? minDice(damage) : damage).total;
      amount = switch (degree) {
        Degree.criticalSuccess => 0,
        Degree.success => halfOnSave ? base ~/ 2 : 0,
        Degree.failure => base,
        Degree.criticalFailure => base * 2,
      };
      amount = target.adjustDamage(amount, damageType);
      if (apply && amount > 0) target.takeDamage(amount);
    }
    return SaveResult(roll: r, total: r.total, degree: degree, damage: amount, minimum: minimum);
  }
}

/// A mesma expressão com cada dado no mínimo ("2d6+3" → "2+3").
String minDice(String expr) => expr.replaceAllMapped(RegExp(r'(\d*)d(\d+|%)(?:k[hl]\d+)?', caseSensitive: false), (m) => m[1]!.isEmpty ? '1' : m[1]!);
