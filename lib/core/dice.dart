import 'dart:math';

/// Resultado de uma rolagem como "2d6+3" ou "4d6kh3".
class DiceResult {
  DiceResult(this.expression, this.groups, this.modifier);

  final String expression;
  final List<DiceGroupResult> groups;
  final int modifier;

  int get total =>
      groups.fold<int>(0, (sum, g) => sum + g.subtotal) + modifier;

  /// Verdadeiro se a rolagem é um único d20 que tirou 20 (ou 1).
  bool get isNatural20 =>
      groups.length == 1 && groups.first.sides == 20 && groups.first.kept.length == 1 && groups.first.kept.first == 20;
  bool get isNatural1 =>
      groups.length == 1 && groups.first.sides == 20 && groups.first.kept.length == 1 && groups.first.kept.first == 1;

  String get breakdown {
    final parts = groups.map((g) => '${g.sign < 0 ? '-' : ''}[${g.rolls.join(', ')}]${g.kept.length != g.rolls.length ? '→${g.kept}' : ''}').toList();
    if (modifier != 0) parts.add(modifier > 0 ? '+$modifier' : '$modifier');
    return parts.join(' ');
  }
}

class DiceGroupResult {
  DiceGroupResult(this.sign, this.count, this.sides, this.rolls, this.kept);

  final int sign;
  final int count;
  final int sides;
  final List<int> rolls;
  final List<int> kept;

  int get subtotal => sign * kept.fold<int>(0, (a, b) => a + b);
}

/// Interpreta e rola expressões de dados.
///
/// Suporta: `NdX`, `dX`, modificadores `+N`/`-N`, vários grupos (`1d8+1d6+2`),
/// e manter maiores/menores (`4d6kh3`, `2d20kl1`). `d%` equivale a `d100`.
class DiceRoller {
  DiceRoller([Random? random]) : _random = random ?? Random();

  final Random _random;

  static final _token = RegExp(r'([+-]?)\s*(\d*)d(\d+|%)(?:(kh|kl)(\d+))?|([+-]?)\s*(\d+)', caseSensitive: false);

  DiceResult roll(String expression) {
    final expr = expression.replaceAll(' ', '').toLowerCase();
    if (expr.isEmpty) throw const FormatException('Expressão vazia');

    final groups = <DiceGroupResult>[];
    var modifier = 0;
    var pos = 0;
    for (final m in _token.allMatches(expr)) {
      if (m.start != pos) throw FormatException('Expressão inválida: $expression');
      pos = m.end;
      if (m.group(3) != null) {
        final sign = m.group(1) == '-' ? -1 : 1;
        final count = m.group(2)!.isEmpty ? 1 : int.parse(m.group(2)!);
        final sides = m.group(3) == '%' ? 100 : int.parse(m.group(3)!);
        if (count < 1 || count > 200 || sides < 2 || sides > 1000) {
          throw FormatException('Dados fora do limite: $expression');
        }
        final rolls = List.generate(count, (_) => _random.nextInt(sides) + 1);
        var kept = List<int>.of(rolls);
        if (m.group(4) != null) {
          final n = int.parse(m.group(5)!).clamp(0, count);
          final sorted = List<int>.of(rolls)..sort();
          kept = m.group(4) == 'kh'
              ? sorted.sublist(count - n)
              : sorted.sublist(0, n);
        }
        groups.add(DiceGroupResult(sign, count, sides, rolls, kept));
      } else {
        final sign = m.group(6) == '-' ? -1 : 1;
        modifier += sign * int.parse(m.group(7)!);
      }
    }
    if (pos != expr.length || (groups.isEmpty && modifier == 0 && !expr.contains(RegExp(r'\d')))) {
      throw FormatException('Expressão inválida: $expression');
    }
    return DiceResult(expression, groups, modifier);
  }
}
