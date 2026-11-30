/// Avaliador de fórmulas simples usado pelos JSONs de sistema.
///
/// Suporta números, variáveis (letras, números, `_` e `.`), `+ - * /`,
/// parênteses, menos unário e as funções `floor`, `ceil`, `round`, `abs`,
/// `min` e `max` (estas duas com 2 ou mais argumentos).
///
/// Exemplos: `floor((score - 10) / 2)`, `10 + min(mod.dex, dexCap) + armor`.
class Formula {
  Formula(this.source) : _tokens = _tokenize(source);

  final String source;
  final List<_Token> _tokens;

  static final Map<String, Formula> _cache = {};

  /// Avalia [source] com as [vars] dadas (fórmulas são cacheadas).
  static num eval(String source, Map<String, num> vars) =>
      (_cache[source] ??= Formula(source)).evaluate(vars);

  num evaluate(Map<String, num> vars) {
    final p = _Parser(_tokens, vars, source);
    final v = p.expression();
    if (!p.atEnd) throw FormulaException(source, 'símbolo inesperado "${p.peek.text}"');
    return v;
  }

  /// Nomes de variáveis usados pela fórmula (útil para validar JSON).
  Set<String> get variables => {
        for (var i = 0; i < _tokens.length; i++)
          if (_tokens[i].kind == _Kind.ident &&
              !(i + 1 < _tokens.length && _tokens[i + 1].text == '('))
            _tokens[i].text,
      };

  static List<_Token> _tokenize(String s) {
    final tokens = <_Token>[];
    var i = 0;
    bool isIdentStart(String c) => RegExp(r'[A-Za-z_]').hasMatch(c);
    bool isIdent(String c) => RegExp(r'[A-Za-z0-9_.]').hasMatch(c);
    while (i < s.length) {
      final c = s[i];
      if (c.trim().isEmpty) {
        i++;
      } else if (RegExp(r'[0-9.]').hasMatch(c)) {
        final start = i;
        while (i < s.length && RegExp(r'[0-9.]').hasMatch(s[i])) {
          i++;
        }
        tokens.add(_Token(_Kind.number, s.substring(start, i)));
      } else if (isIdentStart(c)) {
        final start = i;
        while (i < s.length && isIdent(s[i])) {
          i++;
        }
        tokens.add(_Token(_Kind.ident, s.substring(start, i)));
      } else if ('+-*/(),'.contains(c)) {
        tokens.add(_Token(_Kind.op, c));
        i++;
      } else {
        throw FormulaException(s, 'caractere inválido "$c"');
      }
    }
    return tokens;
  }
}

class FormulaException implements Exception {
  FormulaException(this.formula, this.message);
  final String formula;
  final String message;
  @override
  String toString() => 'Fórmula "$formula": $message';
}

enum _Kind { number, ident, op, end }

class _Token {
  const _Token(this.kind, this.text);
  final _Kind kind;
  final String text;
}

class _Parser {
  _Parser(this.tokens, this.vars, this.source);

  final List<_Token> tokens;
  final Map<String, num> vars;
  final String source;
  int pos = 0;

  static const _endToken = _Token(_Kind.end, 'fim');

  _Token get peek => pos < tokens.length ? tokens[pos] : _endToken;
  bool get atEnd => pos >= tokens.length;

  bool _accept(String op) {
    if (peek.kind == _Kind.op && peek.text == op) {
      pos++;
      return true;
    }
    return false;
  }

  void _expect(String op) {
    if (!_accept(op)) {
      throw FormulaException(source, 'esperava "$op" e encontrou "${peek.text}"');
    }
  }

  num expression() {
    var v = term();
    while (true) {
      if (_accept('+')) {
        v += term();
      } else if (_accept('-')) {
        v -= term();
      } else {
        return v;
      }
    }
  }

  num term() {
    var v = unary();
    while (true) {
      if (_accept('*')) {
        v *= unary();
      } else if (_accept('/')) {
        final d = unary();
        if (d == 0) throw FormulaException(source, 'divisão por zero');
        v /= d;
      } else {
        return v;
      }
    }
  }

  num unary() {
    if (_accept('-')) return -unary();
    if (_accept('+')) return unary();
    return primary();
  }

  num primary() {
    final t = peek;
    if (t.kind == _Kind.number) {
      pos++;
      return num.tryParse(t.text) ??
          (throw FormulaException(source, 'número inválido "${t.text}"'));
    }
    if (t.kind == _Kind.ident) {
      pos++;
      if (_accept('(')) {
        final args = <num>[];
        if (!_accept(')')) {
          do {
            args.add(expression());
          } while (_accept(','));
          _expect(')');
        }
        return _call(t.text, args);
      }
      final v = vars[t.text];
      if (v == null) throw FormulaException(source, 'variável desconhecida "${t.text}"');
      return v;
    }
    if (_accept('(')) {
      final v = expression();
      _expect(')');
      return v;
    }
    throw FormulaException(source, 'símbolo inesperado "${t.text}"');
  }

  num _call(String name, List<num> a) {
    void arity(int n) {
      if (a.length != n) {
        throw FormulaException(source, '$name() precisa de $n argumento(s)');
      }
    }

    switch (name) {
      case 'floor':
        arity(1);
        return a[0].floor();
      case 'ceil':
        arity(1);
        return a[0].ceil();
      case 'round':
        arity(1);
        return a[0].round();
      case 'abs':
        arity(1);
        return a[0].abs();
      case 'min':
      case 'max':
        if (a.length < 2) throw FormulaException(source, '$name() precisa de 2+ argumentos');
        return a.reduce((x, y) => name == 'min' ? (x < y ? x : y) : (x > y ? x : y));
      default:
        throw FormulaException(source, 'função desconhecida "$name"');
    }
  }
}
