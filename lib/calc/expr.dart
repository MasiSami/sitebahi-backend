/// A small, safe arithmetic expression evaluator.
///
/// Used by the Basic Calculator (typed input, keyboard-first) and by the
/// Custom Formula builder. There is no `eval` anywhere: input is tokenised and
/// parsed by hand, only whitelisted functions/constants resolve, and unknown
/// identifiers raise [ExprError] instead of silently becoming 0.
library;

import 'dart:math' as math;

class ExprError implements Exception {
  final String message;
  final int? position;
  const ExprError(this.message, [this.position]);
  @override
  String toString() => message;
}

enum _T { num, ident, op, lparen, rparen, comma, end }

class _Tok {
  final _T type;
  final String text;
  final double value;
  final int pos;
  const _Tok(this.type, this.text, this.pos, [this.value = 0]);
}

/// Whitelisted single-argument functions.
const _fn1 = <String, double Function(double)>{
  'sqrt': math.sqrt,
  'cbrt': _cbrt,
  'abs': _abs,
  'ln': math.log,
  'log': _log10,
  'log10': _log10,
  'log2': _log2,
  'exp': _exp,
  'sin': math.sin,
  'cos': math.cos,
  'tan': math.tan,
  'asin': math.asin,
  'acos': math.acos,
  'atan': math.atan,
  'sind': _sind,
  'cosd': _cosd,
  'tand': _tand,
  'round': _round,
  'floor': _floor,
  'ceil': _ceil,
  'sign': _sign,
  'rad': _rad,
  'deg': _deg,
  'sq': _sq,
  'inv': _inv,
  'fact': _fact,
};

/// Whitelisted multi-argument functions.
const _fnN = <String, int>{'pow': 2, 'min': -1, 'max': -1, 'atan2': 2, 'mod': 2, 'hypot': -1, 'avg': -1, 'sum': -1};

const _consts = <String, double>{
  'pi': math.pi,
  'e': math.e,
  'PI': math.pi,
  'π': math.pi,
  'g': 9.80665,
};

double _cbrt(double x) => x < 0 ? -math.pow(-x, 1 / 3).toDouble() : math.pow(x, 1 / 3).toDouble();
double _abs(double x) => x.abs();
double _log10(double x) => math.log(x) / math.ln10;
double _log2(double x) => math.log(x) / math.ln2;
double _exp(double x) => math.exp(x);
double _sind(double x) => math.sin(x * math.pi / 180);
double _cosd(double x) => math.cos(x * math.pi / 180);
double _tand(double x) => math.tan(x * math.pi / 180);
double _round(double x) => x.roundToDouble();
double _floor(double x) => x.floorToDouble();
double _ceil(double x) => x.ceilToDouble();
double _sign(double x) => x.sign;
double _rad(double x) => x * math.pi / 180;
double _deg(double x) => x * 180 / math.pi;
double _sq(double x) => x * x;
double _inv(double x) => 1 / x;
double _fact(double x) {
  final n = x.round();
  if (n < 0 || n > 170 || (x - n).abs() > 1e-9) throw const ExprError('fact() needs a whole number 0–170');
  var r = 1.0;
  for (var i = 2; i <= n; i++) {
    r *= i;
  }
  return r;
}

/// Evaluates [source] with optional [vars].
///
/// Supported: `+ - * / % ^ ( ) , !` (postfix factorial), implicit
/// multiplication (`2(3+4)`, `2pi`), percent-of (`200+10%` → 220),
/// the functions and constants above, and any key of [vars].
double evalExpr(String source, {Map<String, double> vars = const {}}) =>
    _Parser(_lex(source), vars).parse();

/// Never throws — returns null when [source] is empty or invalid.
double? tryEvalExpr(String source, {Map<String, double> vars = const {}}) {
  if (source.trim().isEmpty) return null;
  try {
    final v = evalExpr(source, vars: vars);
    return v.isFinite ? v : null;
  } on ExprError {
    return null;
  } catch (_) {
    return null;
  }
}

/// Validates an expression for the Custom Formula builder.
/// Returns null when valid, otherwise a human-readable reason.
String? validateExpr(String source, Iterable<String> varNames) {
  if (source.trim().isEmpty) return 'Formula is empty';
  try {
    evalExpr(source, vars: {for (final v in varNames) v: 1.0});
    return null;
  } on ExprError catch (e) {
    return e.message;
  } catch (e) {
    return 'Invalid formula';
  }
}

/// Free identifiers used by an expression (so the builder can offer inputs).
Set<String> exprVariables(String source) {
  final out = <String>{};
  try {
    for (final t in _lex(source)) {
      if (t.type == _T.ident && !_fn1.containsKey(t.text) && !_fnN.containsKey(t.text) && !_consts.containsKey(t.text)) {
        out.add(t.text);
      }
    }
  } catch (_) {
    // partial input while typing — return what we managed to read
  }
  return out;
}

// ---------------------------------------------------------------------------
// lexer
// ---------------------------------------------------------------------------

List<_Tok> _lex(String src) {
  final out = <_Tok>[];
  var i = 0;
  var s = src.replaceAll('×', '*').replaceAll('÷', '/').replaceAll('−', '-');

  // A comma means two different things and they cannot both win: it separates
  // function arguments (`max(3, 9)`) and it groups digits (`1,25,000`). Stripping
  // commas up front — which this used to do — silently turned `max(3,9)` into the
  // number 39, breaking every multi-argument function.
  //
  // So: with no bracket in the source there can be no function call, hence no
  // argument list, hence every comma must be digit grouping and is safe to drop.
  // Once a bracket appears, commas are separators. Money fields never come
  // through here — they use [Money.parse], which handles grouping on its own.
  if (!s.contains('(')) s = s.replaceAll(',', '');
  while (i < s.length) {
    final c = s[i];
    if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
      i++;
      continue;
    }
    if (_isDigit(c) || (c == '.' && i + 1 < s.length && _isDigit(s[i + 1]))) {
      final start = i;
      while (i < s.length && (_isDigit(s[i]) || s[i] == '.')) {
        i++;
      }
      // exponent form: 1.2e5 / 3E-2
      if (i < s.length && (s[i] == 'e' || s[i] == 'E')) {
        final save = i;
        i++;
        if (i < s.length && (s[i] == '+' || s[i] == '-')) i++;
        if (i < s.length && _isDigit(s[i])) {
          while (i < s.length && _isDigit(s[i])) {
            i++;
          }
        } else {
          i = save;
        }
      }
      final text = s.substring(start, i);
      final v = double.tryParse(text);
      if (v == null) throw ExprError('"$text" is not a number', start);
      out.add(_Tok(_T.num, text, start, v));
      continue;
    }
    if (_isAlpha(c)) {
      final start = i;
      while (i < s.length && (_isAlpha(s[i]) || _isDigit(s[i]) || s[i] == '_')) {
        i++;
      }
      out.add(_Tok(_T.ident, s.substring(start, i), start));
      continue;
    }
    switch (c) {
      case '(':
        out.add(_Tok(_T.lparen, c, i));
      case ')':
        out.add(_Tok(_T.rparen, c, i));
      case ',':
        out.add(_Tok(_T.comma, c, i));
      case '+':
      case '-':
      case '*':
      case '/':
      case '%':
      case '^':
      case '!':
        out.add(_Tok(_T.op, c, i));
      default:
        throw ExprError('Unexpected character "$c"', i);
    }
    i++;
  }
  out.add(const _Tok(_T.end, '', -1));
  return out;
}

bool _isDigit(String c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
bool _isAlpha(String c) {
  final u = c.codeUnitAt(0);
  return (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || u == 0x03C0; // π
}

// ---------------------------------------------------------------------------
// parser  (precedence climbing)
// ---------------------------------------------------------------------------

class _Parser {
  final List<_Tok> t;
  final Map<String, double> vars;
  int i = 0;
  _Parser(this.t, this.vars);

  _Tok get cur => t[i];
  _Tok get next => t[i + 1 < t.length ? i + 1 : t.length - 1];

  /// True when the operand just parsed ended in a bare `%` (e.g. the `10%`
  /// in `200+10%`). Lets `+`/`-` mean "percent of the left side".
  bool _pct = false;

  double parse() {
    final v = _addSub();
    if (cur.type != _T.end) throw ExprError('Unexpected "${cur.text}"', cur.pos);
    if (v.isNaN) throw const ExprError('Result is not a number');
    return v;
  }

  double _addSub() {
    var left = _mulDiv();
    while (cur.type == _T.op && (cur.text == '+' || cur.text == '-')) {
      final op = cur.text;
      i++;
      var right = _mulDiv();
      // "200 + 10%" means 10% of 200 — how a site engineer expects it to work.
      if (_pct) right = left * right;
      left = op == '+' ? left + right : left - right;
    }
    return left;
  }

  double _mulDiv() {
    var left = _power();
    while (true) {
      if (cur.type == _T.op && (cur.text == '*' || cur.text == '/' || cur.text == '%')) {
        // A trailing `%` (nothing to divide into) is a percentage, not modulo.
        if (cur.text == '%' && !_startsOperand(next)) return left;
        final op = cur.text;
        i++;
        final right = _power();
        if ((op == '/' || op == '%') && right == 0) throw const ExprError('Division by zero');
        left = switch (op) {
          '*' => left * right,
          '/' => left / right,
          _ => left.remainder(right),
        };
        continue;
      }
      // implicit multiplication: 2(3+4), 3pi, 2sqrt(9)
      if (cur.type == _T.lparen || cur.type == _T.ident) {
        left = left * _power();
        continue;
      }
      return left;
    }
  }

  static bool _startsOperand(_Tok t) =>
      t.type == _T.num || t.type == _T.ident || t.type == _T.lparen || (t.type == _T.op && (t.text == '-' || t.text == '+'));

  double _power() {
    final base = _unary();
    if (cur.type == _T.op && cur.text == '^') {
      i++;
      final exp = _power(); // right associative
      final r = math.pow(base, exp);
      if (!r.toDouble().isFinite) throw const ExprError('Power is out of range');
      return r.toDouble();
    }
    return base;
  }

  double _unary() {
    if (cur.type == _T.op && (cur.text == '-' || cur.text == '+')) {
      final neg = cur.text == '-';
      i++;
      final v = _unary();
      return neg ? -v : v;
    }
    return _postfix();
  }

  double _postfix() {
    _pct = false;
    var v = _atom();
    while (cur.type == _T.op && (cur.text == '!' || cur.text == '%')) {
      if (cur.text == '!') {
        i++;
        v = _fact(v);
      } else {
        if (_startsOperand(next)) break; // it's modulo, leave it for _mulDiv
        i++;
        v = v / 100;
        _pct = true;
      }
    }
    return v;
  }

  double _atom() {
    final tok = cur;
    switch (tok.type) {
      case _T.num:
        i++;
        return tok.value;
      case _T.lparen:
        i++;
        final v = _addSub();
        if (cur.type != _T.rparen) throw const ExprError('Missing ")"');
        i++;
        return v;
      case _T.ident:
        i++;
        final name = tok.text;
        if (cur.type == _T.lparen) {
          i++;
          final args = <double>[];
          if (cur.type != _T.rparen) {
            args.add(_addSub());
            while (cur.type == _T.comma) {
              i++;
              args.add(_addSub());
            }
          }
          if (cur.type != _T.rparen) throw ExprError('Missing ")" after $name(', tok.pos);
          i++;
          return _callFn(name, args, tok.pos);
        }
        final lower = name.toLowerCase();
        if (vars.containsKey(name)) return vars[name]!;
        if (vars.containsKey(lower)) return vars[lower]!;
        if (_consts.containsKey(name)) return _consts[name]!;
        if (_consts.containsKey(lower)) return _consts[lower]!;
        if (_fn1.containsKey(lower) || _fnN.containsKey(lower)) {
          throw ExprError('$name needs brackets, e.g. $name(9)', tok.pos);
        }
        throw ExprError('Unknown name "$name"', tok.pos);
      default:
        throw ExprError(tok.type == _T.end ? 'Formula ends too early' : 'Unexpected "${tok.text}"', tok.pos);
    }
  }

  double _callFn(String rawName, List<double> a, int pos) {
    final name = rawName.toLowerCase();
    final f1 = _fn1[name];
    if (f1 != null) {
      if (a.length != 1) throw ExprError('$rawName() takes 1 value', pos);
      final r = f1(a.first);
      if (r.isNaN) throw ExprError('$rawName(${a.first}) is undefined', pos);
      return r;
    }
    if (!_fnN.containsKey(name)) throw ExprError('Unknown function "$rawName"', pos);
    if (a.isEmpty) throw ExprError('$rawName() needs values', pos);
    switch (name) {
      case 'pow':
        _need(a, 2, rawName, pos);
        return math.pow(a[0], a[1]).toDouble();
      case 'atan2':
        _need(a, 2, rawName, pos);
        return math.atan2(a[0], a[1]);
      case 'mod':
        _need(a, 2, rawName, pos);
        if (a[1] == 0) throw const ExprError('Division by zero');
        return a[0].remainder(a[1]);
      case 'min':
        return a.reduce(math.min);
      case 'max':
        return a.reduce(math.max);
      case 'sum':
        return a.reduce((x, y) => x + y);
      case 'avg':
        return a.reduce((x, y) => x + y) / a.length;
      case 'hypot':
        return math.sqrt(a.fold<double>(0, (s, v) => s + v * v));
      default:
        throw ExprError('Unknown function "$rawName"', pos);
    }
  }

  void _need(List<double> a, int n, String name, int pos) {
    if (a.length != n) throw ExprError('$name() takes $n values', pos);
  }
}
