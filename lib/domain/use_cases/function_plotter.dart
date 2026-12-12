import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';
import 'trace_curve_fitter.dart';

/// Pure-Dart mathematical expression parser & vector Bézier curve plotter for `y = f(x)`.
class FunctionPlotter {
  const FunctionPlotter._();

  static double evaluate(String expression, double xValue) {
    return compile(expression)(xValue);
  }

  static double Function(double) compile(String expression) {
    final tokens = _tokenize(expression);
    return (double xValue) {
      final _ExprParser parser = _ExprParser(tokens, xValue);
      final double val = parser.parseExpression();
      if (!parser.isAtEnd) {
        throw FormatException('Unexpected token in "$expression"');
      }
      return val;
    };
  }

  static ({List<NoteStroke> strokes, List<NoteTextBox> labels}) plot({
    required String expression,
    required Offset origin,
    required String Function() nextId,
    double xMin = -5.0,
    double xMax = 5.0,
    double yMin = -5.0,
    double yMax = 5.0,
    double unitPixels = 32.0,
    int curveColorValue = 0xFF1A3FA0,
    int axesColorValue = 0xFF0F172A,
    double curveWidth = 3.0,
    bool includeAxes = true,
    bool includeLabel = true,
  }) {
    final String cleaned = expression.trim();
    if (cleaned.isEmpty) {
      throw const FormatException('Please enter a function of x, e.g. x^2 - 4');
    }
    if (![xMin, xMax, yMin, yMax, unitPixels].every((v) => v.isFinite) ||
        xMin >= xMax ||
        yMin >= yMax ||
        unitPixels <= 0) {
      throw const FormatException('Enter increasing finite x and y ranges.');
    }
    // Validate syntax once at x = 1.123
    evaluate(cleaned, 1.123);

    final List<NoteStroke> strokes = <NoteStroke>[];
    final List<NoteTextBox> labels = <NoteTextBox>[];

    if (includeAxes) {
      void axis(bool horizontal, double min, double max) {
        final lo = math.min(min, 0.0), hi = math.max(max, 0.0);
        Offset at(double n) =>
            origin +
            (horizontal
                ? Offset(n * unitPixels, 0)
                : Offset(0, -n * unitPixels));
        InkPoint point(Offset o) => InkPoint(x: o.dx, y: o.dy);
        strokes.add(
          NoteStroke(
            id: nextId(),
            points: [point(at(lo - .65)), point(at(hi + .65))],
            colorValue: axesColorValue,
            strokeWidth: 2.2,
            arrowStyle: LineArrowStyle.bothArrows,
            shapeTag: horizontal ? 'axis-x' : 'axis-y',
          ),
        );
        final step = math.max(1, ((hi - lo) / 14).ceil());
        for (int k = (lo / step).ceil(); k <= (hi / step).floor(); k++) {
          if (k == 0) continue;
          final mid = at((k * step).toDouble());
          final d = horizontal ? const Offset(0, 4) : const Offset(4, 0);
          strokes.add(
            NoteStroke(
              id: nextId(),
              points: [point(mid - d), point(mid + d)],
              colorValue: axesColorValue,
              strokeWidth: 1.5,
              shapeTag: 'axis-tick',
            ),
          );
          labels.add(
            NoteTextBox(
              id: nextId(),
              rect:
                  (mid +
                      (horizontal
                          ? const Offset(-13, 1)
                          : const Offset(-36, -18))) &
                  const Size(52, 36),
              text: '${k * step}',
              fontSize: 12,
              colorValue: axesColorValue,
            ),
          );
        }
        labels.add(
          NoteTextBox(
            id: nextId(),
            rect: (at(hi + .8) + const Offset(-4, -17)) & const Size(46, 46),
            text: horizontal ? 'x' : 'y',
            isLatexMath: true,
            fontSize: 16,
            colorValue: axesColorValue,
          ),
        );
      }

      axis(true, xMin, xMax);
      axis(false, yMin, yMax);
    }

    const int samples = 360;
    final List<List<InkPoint>> branches = <List<InkPoint>>[];
    List<InkPoint> currentBranch = <InkPoint>[];
    double? prevY;

    for (int i = 0; i <= samples; i++) {
      final double x = xMin + (xMax - xMin) * (i / samples);
      double y;
      try {
        y = evaluate(cleaned, x);
      } on Object catch (_) {
        y = double.nan;
      }
      final bool inRange = y.isFinite && y >= yMin && y <= yMax;
      final bool asymptoteJump =
          prevY != null && inRange && (y - prevY).abs() > (yMax - yMin) * 0.65;

      if (!inRange || asymptoteJump) {
        if (currentBranch.length >= 2) {
          branches.add(currentBranch);
        }
        currentBranch = <InkPoint>[];
        prevY = inRange ? y : null;
        if (inRange) {
          currentBranch.add(
            InkPoint(
              x: origin.dx + x * unitPixels,
              y: origin.dy - y * unitPixels,
            ),
          );
        }
        continue;
      }

      currentBranch.add(
        InkPoint(x: origin.dx + x * unitPixels, y: origin.dy - y * unitPixels),
      );
      prevY = y;
    }
    if (currentBranch.length >= 2) {
      branches.add(currentBranch);
    }

    if (branches.isEmpty) {
      throw const FormatException('No visible curve in this range.');
    }
    for (final List<InkPoint> branch in branches) {
      final List<CubicSegment> beziers = TraceCurveFitter.fitTrace(
        branch,
        maxSquaredError: 1.4,
      );
      strokes.add(
        NoteStroke(
          id: nextId(),
          points: <InkPoint>[branch.first, branch.last],
          bezierSegments: beziers,
          colorValue: curveColorValue,
          strokeWidth: curveWidth,
          shapeTag: 'plot-curve',
        ),
      );
    }

    if (includeLabel && branches.isNotEmpty) {
      final InkPoint anchor = branches.last.last;
      final String latexExpr = _toDisplayLatex(cleaned);
      labels.add(
        NoteTextBox(
          id: nextId(),
          rect: Rect.fromLTWH(anchor.x + 8, anchor.y - 26, 210, 54),
          text: '\\displaystyle y = $latexExpr',
          isLatexMath: true,
          colorValue: curveColorValue,
          fontSize: 18,
        ),
      );
    }

    return (strokes: strokes, labels: labels);
  }

  static String _toDisplayLatex(String expr) {
    String s = expr;
    final root = RegExp(r'sqrt\(([^()]*)\)');
    while (root.hasMatch(s)) {
      s = s.replaceAllMapped(root, (m) => '\\sqrt{${m[1]}}');
    }
    return s
        .replaceAll('*', r' \cdot ')
        .replaceAll('pi', r'\pi')
        .replaceAllMapped(RegExp(r'\^(-?\d+(?:\.\d+)?)'), (m) => '^{${m[1]}}')
        .replaceAllMapped(
          RegExp(r'(sin|cos|tan|ln|log|sec|csc|cot|exp)\b'),
          (m) => '\\${m[1]}',
        );
  }

  static List<_Tok> _tokenize(String src) {
    final List<_Tok> raw = <_Tok>[];
    final String s = src.replaceAll('−', '-').replaceAll('π', 'pi');
    int i = 0;
    while (i < s.length) {
      final String ch = s[i];
      if (ch.trim().isEmpty) {
        i++;
        continue;
      }
      if (RegExp(r'[0-9.]').hasMatch(ch)) {
        int start = i;
        while (i < s.length && RegExp(r'[0-9.]').hasMatch(s[i])) {
          i++;
        }
        raw.add(_Tok(_TokKind.number, s.substring(start, i)));
        continue;
      }
      if (RegExp(r'[a-zA-Z]').hasMatch(ch)) {
        int start = i;
        while (i < s.length && RegExp(r'[a-zA-Z]').hasMatch(s[i])) {
          i++;
        }
        final String word = s.substring(start, i).toLowerCase();
        if (word == 'x') {
          raw.add(const _Tok(_TokKind.variable, 'x'));
        } else if (word == 'pi' || word == 'e') {
          raw.add(_Tok(_TokKind.constant, word));
        } else {
          raw.add(_Tok(_TokKind.func, word));
        }
        continue;
      }
      if ('+-*/^(),'.contains(ch)) {
        raw.add(_Tok(_TokKind.symbol, ch));
        i++;
        continue;
      }
      throw FormatException('Unsupported character "$ch"');
    }

    // Insert implicit multiplication: e.g. 2x, 3sin(x), (x+1)(x-1), x(x+1)
    final List<_Tok> out = <_Tok>[];
    for (int k = 0; k < raw.length; k++) {
      if (k > 0 && _needsImplicitMul(raw[k - 1], raw[k])) {
        out.add(const _Tok(_TokKind.symbol, '*'));
      }
      out.add(raw[k]);
    }
    return out;
  }

  static bool _needsImplicitMul(_Tok left, _Tok right) {
    final bool leftVal =
        left.kind == _TokKind.number ||
        left.kind == _TokKind.variable ||
        left.kind == _TokKind.constant ||
        (left.kind == _TokKind.symbol && left.lexeme == ')');
    final bool rightVal =
        right.kind == _TokKind.variable ||
        right.kind == _TokKind.constant ||
        right.kind == _TokKind.func ||
        (right.kind == _TokKind.symbol && right.lexeme == '(');
    return leftVal && rightVal;
  }
}

enum _TokKind { number, variable, constant, func, symbol }

class _Tok {
  const _Tok(this.kind, this.lexeme);
  final _TokKind kind;
  final String lexeme;
}

class _ExprParser {
  _ExprParser(this._tokens, this._x);
  final List<_Tok> _tokens;
  final double _x;
  int _pos = 0;

  bool get isAtEnd => _pos >= _tokens.length;
  _Tok? get _peek => isAtEnd ? null : _tokens[_pos];

  bool _matchSymbol(String sym) {
    if (_peek?.kind == _TokKind.symbol && _peek?.lexeme == sym) {
      _pos++;
      return true;
    }
    return false;
  }

  double parseExpression() {
    double v = _parseTerm();
    while (!isAtEnd) {
      if (_matchSymbol('+')) {
        v += _parseTerm();
      } else if (_matchSymbol('-')) {
        v -= _parseTerm();
      } else {
        break;
      }
    }
    return v;
  }

  double _parseTerm() {
    double v = _parseUnary();
    while (!isAtEnd) {
      if (_matchSymbol('*')) {
        v *= _parseUnary();
      } else if (_matchSymbol('/')) {
        v /= _parseUnary();
      } else {
        break;
      }
    }
    return v;
  }

  // Standard math precedence: -x^2 = -(x^2), so unary wraps power!
  double _parseUnary() {
    if (_matchSymbol('+')) return _parseUnary();
    if (_matchSymbol('-')) return -_parseUnary();
    return _parsePower();
  }

  double _parsePower() {
    final double base = _parsePrimary();
    if (_matchSymbol('^')) {
      final double exp = _parseUnary();
      return math.pow(base, exp).toDouble();
    }
    return base;
  }

  double _parsePrimary() {
    final _Tok? t = _peek;
    if (t == null) throw const FormatException('Incomplete expression');
    _pos++;
    switch (t.kind) {
      case _TokKind.number:
        return double.parse(t.lexeme);
      case _TokKind.variable:
        return _x;
      case _TokKind.constant:
        return t.lexeme == 'pi' ? math.pi : math.e;
      case _TokKind.func:
        if (!_matchSymbol('(')) {
          throw FormatException('Expected "(" after ${t.lexeme}');
        }
        final double arg = parseExpression();
        if (!_matchSymbol(')')) {
          throw const FormatException('Missing closing ")"');
        }
        return _applyFunc(t.lexeme, arg);
      case _TokKind.symbol:
        if (t.lexeme == '(') {
          final double inner = parseExpression();
          if (!_matchSymbol(')')) {
            throw const FormatException('Missing closing ")"');
          }
          return inner;
        }
        throw FormatException('Unexpected symbol "${t.lexeme}"');
    }
  }

  static double _applyFunc(String fn, double a) {
    return switch (fn) {
      'sin' => math.sin(a),
      'cos' => math.cos(a),
      'tan' => math.tan(a),
      'sec' => 1.0 / math.cos(a),
      'csc' => 1.0 / math.sin(a),
      'cot' => math.cos(a) / math.sin(a),
      'asin' => math.asin(a),
      'acos' => math.acos(a),
      'atan' => math.atan(a),
      'sqrt' => a < 0 ? double.nan : math.sqrt(a),
      'cbrt' =>
        a < 0 ? -math.pow(-a, 1 / 3).toDouble() : math.pow(a, 1 / 3).toDouble(),
      'abs' => a.abs(),
      'ln' => a <= 0 ? double.nan : math.log(a),
      'log' => a <= 0 ? double.nan : math.log(a) / math.ln10,
      'exp' => math.exp(a),
      _ => throw FormatException('Unknown function "$fn"'),
    };
  }
}
