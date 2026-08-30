/// The Basic Calculator — an expression calculator, not a four-function toy.
///
/// It has to work with three input methods, and each one is a first-class path:
///
///  * **PC keyboard** — the expression is a real editable field, so `sqrt(16)+2^3`
///    can simply be typed. Enter evaluates, Escape clears, arrows move the caret.
///  * **Phone keyboard** — a keyboard toggle switches the system keyboard on when
///    you would rather type than tap.
///  * **Mouse / touch** — the on-screen keypad inserts at the caret (not just at
///    the end), so a mouse alone can build and fix any expression. The keypad
///    buttons never steal focus, so typing keeps working after a click.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../calc/catalog.dart';
import '../../calc/expr.dart';
import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

/// Every function the expression engine accepts, offered as tappable chips so a
/// mouse-only user can reach all of them without knowing the names.
const _functions = <String, String>{
  'sqrt': '√x',
  'cbrt': '∛x',
  'sq': 'x²',
  'inv': '1/x',
  'abs': '|x|',
  'round': 'round',
  'floor': 'floor',
  'ceil': 'ceil',
  'ln': 'ln',
  'log': 'log₁₀',
  'log2': 'log₂',
  'exp': 'eˣ',
  'fact': 'x!',
  'pow': 'pow(a,b)',
  'min': 'min(…)',
  'max': 'max(…)',
  'avg': 'avg(…)',
  'sum': 'sum(…)',
  'mod': 'mod(a,b)',
  'hypot': 'hypot(…)',
  'deg': 'deg',
  'rad': 'rad',
  'sign': 'sign',
};

class BasicCalcPage extends StatefulWidget {
  final CalcDef def;
  final String? initialExpression;
  const BasicCalcPage({super.key, required this.def, this.initialExpression});

  @override
  State<BasicCalcPage> createState() => _BasicCalcPageState();
}

class _BasicCalcPageState extends State<BasicCalcPage> {
  late final TextEditingController _c;
  final _focus = FocusNode(debugLabel: 'calc-expression');

  double _ans = 0;
  double _mem = 0;
  bool _degrees = true;
  bool _showFunctions = false;
  String? _error;

  /// True while the display holds the result of `=`, so the next digit starts a
  /// fresh sum instead of being appended to the answer.
  bool _justEvaluated = false;

  /// Whether the field itself is editable. On desktop this is always true, so a
  /// physical keyboard types straight into it. On a phone it starts false — the
  /// field still takes a caret, but no system keyboard covers the keypad.
  late bool _typeMode;

  final List<({String expr, double value})> _tape = [];

  static bool get _touch =>
      defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: widget.initialExpression ?? '');
    _typeMode = !_touch;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  Map<String, double> get _vars => {'ans': _ans, 'mem': _mem};

  double? get _preview => tryEvalExpr(_c.text, vars: _vars);

  // ---- editing -------------------------------------------------------------

  void _replace(int start, int end, String text, {required int caretAt}) {
    final next = _c.text.replaceRange(start, end, text);
    final caret = caretAt.clamp(0, next.length);
    _c.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: caret),
    );
    _error = null;
    _justEvaluated = false;
    _focus.requestFocus();
    setState(() {});
    _pinCaret(caret);
  }

  /// Puts the caret back after the framework has finished with the field.
  ///
  /// A single-line TextField on a desktop platform selects all of its text when
  /// it gains focus — Flutter's EditableText does this deliberately, to match a
  /// native `<input>`. Rebuilding the field re-runs that adjustment even though
  /// focus never actually left, so the collapsed caret set just above was being
  /// replaced by a full selection before the next frame. The next keypad press
  /// then saw "everything is selected" and replaced the whole expression, which
  /// is why tapping keys with a mouse only ever showed the last key pressed.
  ///
  /// Re-asserting the caret one frame later wins, because this runs after that
  /// adjustment. The equality guard means a caret that is already right costs
  /// nothing and cannot loop.
  void _pinCaret(int caret) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final at = caret.clamp(0, _c.text.length);
      final sel = _c.selection;
      if (sel.baseOffset == at && sel.extentOffset == at) return;
      _c.selection = TextSelection.collapsed(offset: at);
    });
  }

  void _insert(String text, {int back = 0}) {
    final sel = _c.selection;
    final start = sel.isValid ? sel.start : _c.text.length;
    final end = sel.isValid ? sel.end : _c.text.length;
    _replace(start, end, text, caretAt: start + text.length - back);
  }

  /// Digits tapped straight after `=` start a new sum instead of appending to the
  /// previous answer — the behaviour every physical calculator has.
  void _insertValue(String text) {
    if (_justEvaluated) {
      _c.clear();
      _justEvaluated = false;
    }
    _insert(text);
  }

  void _insertFn(String name) {
    final sel = _c.selection;
    if (sel.isValid && sel.start != sel.end) {
      final inner = _c.text.substring(sel.start, sel.end);
      _replace(sel.start, sel.end, '$name($inner)', caretAt: sel.start + name.length + inner.length + 2);
    } else {
      _insert('$name()', back: 1);
    }
  }

  void _backspace() {
    final sel = _c.selection;
    final t = _c.text;
    if (t.isEmpty) return;
    if (sel.isValid && sel.start != sel.end) {
      _replace(sel.start, sel.end, '', caretAt: sel.start);
      return;
    }
    final at = sel.isValid ? sel.start : t.length;
    if (at == 0) return;
    _replace(at - 1, at, '', caretAt: at - 1);
  }

  void _clear() {
    _c.clear();
    setState(() {
      _error = null;
      _justEvaluated = false;
    });
    _focus.requestFocus();
  }

  // ---- evaluate ------------------------------------------------------------

  void _equals() {
    final src = _c.text.trim();
    if (src.isEmpty) return;
    try {
      final v = evalExpr(src, vars: _vars);
      if (!v.isFinite) throw const ExprError('Result is out of range');
      _ans = v;
      _tape.insert(0, (expr: src, value: v));
      if (_tape.length > 20) _tape.removeLast();
      final out = _displayOf(v);
      _c.value = TextEditingValue(text: out, selection: TextSelection.collapsed(offset: out.length));
      _error = null;
      _justEvaluated = true;
      _pinCaret(out.length);
      if (src.contains(RegExp(r'[-+*/^%×÷(]|[a-zπ]'))) _log(src, v);
    } on ExprError catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'That expression could not be worked out';
    }
    setState(() {});
    _focus.requestFocus();
  }

  /// Writes the sum to history. Deliberately fire-and-forget, and deliberately
  /// swallowing: history is a convenience, so a write that fails must not turn
  /// into an unhandled async error on top of a calculation the user can see is
  /// correct.
  Future<void> _log(String expr, double value) async {
    final app = context.read<AppState>();
    try {
      await app.calcRepo.log(CalcHistoryEntry(
        id: newId(),
        calcId: widget.def.id,
        title: 'Calculator',
        inputsJson: jsonEncode({'expr': expr}),
        resultText: '$expr = ${_displayOf(value)}',
        createdAt: nowMs(),
      ));
    } on Object catch (e) {
      debugPrint('calc history write skipped: $e');
    }
  }

  /// Grouped for reading (`12,34,567.5`). The lexer strips commas, so the result
  /// stays editable and re-evaluable exactly as shown.
  String _displayOf(double v) {
    if (!v.isFinite) return 'Error';
    final a = v.abs();
    if (a != 0 && (a >= 1e13 || a < 1e-7)) return v.toStringAsExponential(6);
    final s = Fmt.qty(v, max: 6);
    final neg = s.startsWith('-');
    final body = neg ? s.substring(1) : s;
    final dot = body.indexOf('.');
    final whole = dot < 0 ? body : body.substring(0, dot);
    final frac = dot < 0 ? '' : body.substring(dot);
    return '${neg ? '-' : ''}${Fmt.indianGroup(whole)}$frac';
  }

  Future<void> _copy() async {
    final v = _preview;
    if (v == null) return;
    await Clipboard.setData(ClipboardData(text: _displayOf(v)));
    if (mounted) showSnack(context, 'Copied ${_displayOf(v)}');
  }

  // ---- ui ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final preview = _preview;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calculator'),
        actions: [
          if (_touch)
            IconButton(
              tooltip: _typeMode ? 'Use the keypad' : 'Use the phone keyboard',
              onPressed: () {
                setState(() => _typeMode = !_typeMode);
                if (_typeMode) {
                  _focus.requestFocus();
                } else {
                  _focus.unfocus();
                }
              },
              icon: Icon(_typeMode ? Icons.dialpad_rounded : Icons.keyboard_alt_outlined),
            ),
          IconButton(
            tooltip: _degrees ? 'Angles in degrees' : 'Angles in radians',
            onPressed: () => setState(() => _degrees = !_degrees),
            icon: Text(
              _degrees ? 'DEG' : 'RAD',
              style: th.textTheme.labelMedium?.copyWith(color: Tint.onPrimary(context), fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: 'Copy answer',
            style: Tint.iconAction(context),
            onPressed: preview == null ? null : _copy,
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
      body: CallbackShortcuts(
        // Escape is the only key the field does not already handle for us.
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _clear},
        child: Column(
          children: [
            // ---- display -----------------------------------------------
            Container(
              width: double.infinity,
              color: th.brightness == Brightness.dark ? AppColor.dSurface : AppColor.primaryTint,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (_tape.isNotEmpty) _Tape(tape: _tape, display: _displayOf, onPick: _pickFromTape),
                    TextField(
                      controller: _c,
                      focusNode: _focus,
                      autofocus: true,
                      readOnly: !_typeMode,
                      showCursor: true,
                      maxLines: 1,
                      textAlign: TextAlign.right,
                      textInputAction: TextInputAction.done,
                      keyboardType: TextInputType.text,
                      cursorColor: AppColor.primary,
                      style: th.textTheme.headlineMedium?.copyWith(
                        color: th.colorScheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        hintText: '0',
                      ),
                      onChanged: (_) => setState(() {
                        _error = null;
                        _justEvaluated = false;
                      }),
                      onSubmitted: (_) => _equals(),
                    ),
                    const SizedBox(height: 2),
                    if (_error != null)
                      Text(_error!, style: th.textTheme.bodySmall?.copyWith(color: Tint.onDanger(context)))
                    else
                      Text(
                        preview == null ? (_c.text.trim().isEmpty ? ' ' : '…') : '= ${_displayOf(preview)}',
                        style: th.textTheme.titleMedium?.copyWith(
                          color: Tint.onPrimary(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    if (_mem != 0)
                      Text('M = ${_displayOf(_mem)}', style: th.textTheme.labelSmall),
                  ],
                ),
              ),
            ),

            // ---- keypad ------------------------------------------------
            Expanded(
              child: SingleChildScrollView(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _memoryBar(),
                          Gap.s,
                          _keypad(),
                          Gap.m,
                          ExcludeFocus(
                            child: OutlinedButton.icon(
                              onPressed: () => setState(() => _showFunctions = !_showFunctions),
                              icon: Icon(_showFunctions ? Icons.expand_less_rounded : Icons.functions_rounded, size: 18),
                              label: Text(_showFunctions ? 'Hide functions' : 'All functions & constants'),
                            ),
                          ),
                          if (_showFunctions) ...[
                            Gap.m,
                            _functionChips(th),
                          ],
                          Gap.m,
                          Text(
                            _touch
                                ? 'Tap the display to move the cursor. Long-press a past result to reuse it.'
                                : 'Type directly — Enter works out the answer, Esc clears. '
                                    'Names like sqrt, pow, avg and min can be typed too.',
                            textAlign: TextAlign.center,
                            style: th.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _pickFromTape(({String expr, double value}) e, bool restoreExpression) {
    if (restoreExpression) {
      final t = e.expr;
      _c.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
      setState(() {
        _error = null;
        _justEvaluated = false;
      });
      _focus.requestFocus();
    } else {
      _insert(_displayOf(e.value));
    }
  }

  Widget _memoryBar() => Row(
        children: [
          Expanded(child: _MiniKey(label: 'M+', tooltip: 'Add the answer to memory', onTap: () {
            final v = _preview;
            if (v != null) setState(() => _mem += v);
          })),
          const SizedBox(width: 6),
          Expanded(child: _MiniKey(label: 'M−', tooltip: 'Subtract the answer from memory', onTap: () {
            final v = _preview;
            if (v != null) setState(() => _mem -= v);
          })),
          const SizedBox(width: 6),
          Expanded(child: _MiniKey(label: 'MR', tooltip: 'Use the memory value', onTap: () => _insert('mem'))),
          const SizedBox(width: 6),
          Expanded(child: _MiniKey(label: 'MC', tooltip: 'Clear memory', onTap: () => setState(() => _mem = 0))),
        ],
      );

  Widget _keypad() {
    final rows = <List<_Key>>[
      [
        _Key('C', tone: _Tone.warn, onTap: _clear),
        _Key('(', onTap: () => _insert('(')),
        _Key(')', onTap: () => _insert(')')),
        _Key('%', onTap: () => _insert('%'), tooltip: '200+10% gives 220'),
        _Key('⌫', tone: _Tone.warn, onTap: _backspace),
      ],
      [
        _Key('7', onTap: () => _insertValue('7')),
        _Key('8', onTap: () => _insertValue('8')),
        _Key('9', onTap: () => _insertValue('9')),
        _Key('÷', tone: _Tone.op, onTap: () => _insert('÷')),
        _Key('√', tone: _Tone.fn, onTap: () => _insertFn('sqrt')),
      ],
      [
        _Key('4', onTap: () => _insertValue('4')),
        _Key('5', onTap: () => _insertValue('5')),
        _Key('6', onTap: () => _insertValue('6')),
        _Key('×', tone: _Tone.op, onTap: () => _insert('×')),
        _Key('x²', tone: _Tone.fn, onTap: () => _insert('^2')),
      ],
      [
        _Key('1', onTap: () => _insertValue('1')),
        _Key('2', onTap: () => _insertValue('2')),
        _Key('3', onTap: () => _insertValue('3')),
        _Key('−', tone: _Tone.op, onTap: () => _insert('-')),
        _Key('xʸ', tone: _Tone.fn, onTap: () => _insert('^')),
      ],
      [
        _Key('0', onTap: () => _insertValue('0')),
        _Key('.', onTap: () => _insertValue('.')),
        _Key('ANS', tone: _Tone.fn, onTap: () => _insert('ans'), tooltip: 'The last answer'),
        _Key('+', tone: _Tone.op, onTap: () => _insert('+')),
        _Key('=', tone: _Tone.equals, onTap: _equals),
      ],
    ];

    return LayoutBuilder(
      builder: (c, box) {
        const gap = 7.0;
        final w = (box.maxWidth - gap * 4) / 5;
        final h = math.min(w * 0.78, 58.0);
        return Column(
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: Row(
                  children: [
                    for (var i = 0; i < row.length; i++) ...[
                      if (i > 0) const SizedBox(width: gap),
                      SizedBox(width: w, height: h, child: _KeyButton(row[i])),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _functionChips(ThemeData th) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Functions', style: th.textTheme.labelMedium),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _chip('sin', () => _insertFn(_degrees ? 'sind' : 'sin')),
              _chip('cos', () => _insertFn(_degrees ? 'cosd' : 'cos')),
              _chip('tan', () => _insertFn(_degrees ? 'tand' : 'tan')),
              _chip('asin', () => _insertFn('asin')),
              _chip('acos', () => _insertFn('acos')),
              _chip('atan', () => _insertFn('atan')),
              for (final e in _functions.entries) _chip(e.value, () => _insertFn(e.key)),
            ],
          ),
          Gap.m,
          Text('Constants', style: th.textTheme.labelMedium),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _chip('π', () => _insert('pi')),
              _chip('e', () => _insert('e')),
              _chip('g (9.80665)', () => _insert('g')),
              _chip(',', () => _insert(','), tip: 'Separates arguments, e.g. max(12,18)'),
            ],
          ),
        ],
      );

  Widget _chip(String label, VoidCallback onTap, {String? tip}) {
    final w = InkWell(
      onTap: onTap,
      canRequestFocus: false,
      borderRadius: R.rChip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: R.rChip,
        ),
        child: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
      ),
    );
    return tip == null ? w : Tooltip(message: tip, child: w);
  }
}

// ---------------------------------------------------------------------------
// keys
// ---------------------------------------------------------------------------

enum _Tone { plain, op, fn, warn, equals }

class _Key {
  final String label;
  final VoidCallback onTap;
  final _Tone tone;
  final String? tooltip;
  const _Key(this.label, {required this.onTap, this.tone = _Tone.plain, this.tooltip});
}

class _KeyButton extends StatelessWidget {
  final _Key k;
  const _KeyButton(this.k);

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final (bg, fg) = switch (k.tone) {
      _Tone.equals => (AppColor.primaryDeep, Colors.white),
      _Tone.op => (Tint.primary(context), Tint.onPrimary(context)),
      _Tone.fn => (th.colorScheme.surfaceContainerHighest, th.colorScheme.onSurfaceVariant),
      _Tone.warn => (Tint.danger(context), Tint.onDanger(context)),
      _Tone.plain => (th.colorScheme.surface, th.colorScheme.onSurface),
    };

    final button = Material(
      color: bg,
      borderRadius: R.rInput,
      child: InkWell(
        onTap: k.onTap,
        // Never take focus — the expression field must keep it so a physical
        // keyboard still works after the mouse has been used.
        canRequestFocus: false,
        borderRadius: R.rInput,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: R.rInput,
            border: k.tone == _Tone.plain ? Border.all(color: th.colorScheme.outline) : null,
          ),
          child: Text(
            k.label,
            style: TextStyle(
              fontSize: k.label.length > 2 ? 14 : 19,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ),
      ),
    );
    return k.tooltip == null ? button : Tooltip(message: k.tooltip!, child: button);
  }
}

class _MiniKey extends StatelessWidget {
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  const _MiniKey({required this.label, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        height: 32,
        child: ExcludeFocus(
          child: OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              foregroundColor: th.colorScheme.onSurfaceVariant,
            ),
            child: Text(label),
          ),
        ),
      ),
    );
  }
}

/// The running tape of past results.
class _Tape extends StatelessWidget {
  final List<({String expr, double value})> tape;
  final String Function(double) display;
  final void Function(({String expr, double value}) e, bool restoreExpression) onPick;
  const _Tape({required this.tape, required this.display, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final shown = tape.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final e in shown.reversed)
          InkWell(
            onTap: () => onPick(e, false),
            onLongPress: () => onPick(e, true),
            canRequestFocus: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(
                '${e.expr} = ${display(e.value)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: th.textTheme.labelSmall,
              ),
            ),
          ),
      ],
    );
  }
}
