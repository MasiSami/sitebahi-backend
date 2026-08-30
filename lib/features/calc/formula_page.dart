/// Custom Formula Builder — Pro only.
///
/// The user writes their own formula once ("(L*B*H)*1.54*rate"), names the inputs,
/// and then it behaves like any other calculator. Expressions are evaluated by the
/// app's own parser in `lib/calc/expr.dart` — a whitelist of functions and
/// constants, no `eval`, no code execution, so a saved formula can never do more
/// than arithmetic.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../calc/expr.dart';
import '../../core/config.dart';
import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

/// Operators and functions offered as chips so the whole builder is usable with
/// a mouse alone.
const _tokens = <String>['+', '-', '×', '÷', '(', ')', '^', '%', ','];
const _fnTokens = <String>[
  'sqrt', 'sq', 'cbrt', 'abs', 'round', 'ceil', 'floor', 'min', 'max',
  'avg', 'sum', 'pow', 'mod', 'hypot', 'sind', 'cosd', 'tand', 'ln', 'log',
];

class FormulaPage extends StatefulWidget {
  const FormulaPage({super.key});

  @override
  State<FormulaPage> createState() => _FormulaPageState();
}

class _FormulaPageState extends State<FormulaPage> {
  List<CustomFormula> _list = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await context.read<AppState>().calcRepo.formulas();
    if (mounted) {
      setState(() {
        _list = list;
        _loading = false;
      });
    }
  }

  Future<void> _edit([CustomFormula? existing]) async {
    final saved = await showFormSheet<CustomFormula>(
      context,
      title: existing == null ? 'New formula' : 'Edit formula',
      maxWidth: 620,
      builder: (c) => _FormulaForm(existing: existing),
    );
    if (saved == null || !mounted) return;
    await context.read<AppState>().calcRepo.saveFormula(saved);
    await _load();
    if (mounted) showSnack(context, 'Formula saved.');
  }

  Future<void> _delete(CustomFormula f) async {
    final ok = await confirm(
      context,
      title: 'Delete “${f.name}”?',
      message: 'The formula is removed. Results you already saved to history stay.',
      yes: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<AppState>().calcRepo.deleteFormula(f.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();

    if (!app.entitlements.customFormula) {
      return Scaffold(
        appBar: AppBar(title: const Text('Custom Formula')),
        body: ListView(
          children: [
            PageBody(
              maxWidth: 620,
              child: Column(
                children: [
                  LockedBanner(
                    message: Entitlements.lockedCopy['formula']!,
                    onUpgrade: () => Navigator.pushNamed(context, Routes.plans),
                    cta: 'See Pro',
                  ),
                  const EmptyState(
                    icon: Icons.functions_rounded,
                    title: 'Write your own formulas',
                    message: 'Save the formulas your firm actually uses — your own '
                        'wastage factor, your own rate build-up — and run them like any '
                        'other calculator. Part of Pro.',
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Custom Formula')),
      body: _loading
          ? const LoadingState()
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                PageBody(
                  maxWidth: 820,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_list.isEmpty)
                        EmptyState(
                          icon: Icons.functions_rounded,
                          title: 'No formulas yet',
                          message: 'Write one like  (L*B*H)*1.54*rate  — every name you use '
                              'becomes an input field.',
                          actionLabel: 'Write a formula',
                          onAction: _edit,
                        )
                      else
                        for (final f in _list)
                          _FormulaCard(
                            formula: f,
                            onRun: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => FormulaRunPage(formula: f)),
                              );
                            },
                            onEdit: () => _edit(f),
                            onDelete: () => _delete(f),
                          ),
                    ],
                  ),
                ),
              ],
            ),
      floatingActionButton: _list.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _edit,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New formula'),
            ),
    );
  }
}

class _FormulaCard extends StatelessWidget {
  final CustomFormula formula;
  final VoidCallback onRun;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  const _FormulaCard({
    required this.formula,
    required this.onRun,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final vars = _varsOf(formula);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SbCard(
        onTap: onRun,
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(formula.name, style: th.textTheme.titleSmall),
                  const SizedBox(height: 3),
                  Text(formula.expression, style: th.textTheme.bodySmall?.copyWith(height: 1.4)),
                  if (vars.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [for (final v in vars) TagChip(v)],
                    ),
                  ],
                  if ((formula.notes ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(formula.notes!.trim(), style: th.textTheme.labelSmall),
                  ],
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Options',
              onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

List<String> _varsOf(CustomFormula f) {
  try {
    final raw = jsonDecode(f.varsJson);
    if (raw is List && raw.isNotEmpty) return raw.map((e) => '$e').toList();
  } catch (_) {
    // fall through — recompute from the expression
  }
  return exprVariables(f.expression).toList()..sort();
}

// ---------------------------------------------------------------------------
// editor
// ---------------------------------------------------------------------------

class _FormulaForm extends StatefulWidget {
  final CustomFormula? existing;
  const _FormulaForm({this.existing});

  @override
  State<_FormulaForm> createState() => _FormulaFormState();
}

class _FormulaFormState extends State<_FormulaForm> {
  final _name = TextEditingController();
  final _expr = TextEditingController();
  final _unit = TextEditingController();
  final _notes = TextEditingController();
  final _exprFocus = FocusNode(debugLabel: 'formula-expression');
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _name.text = e.name;
      _expr.text = e.expression;
      _unit.text = e.unit ?? '';
      _notes.text = e.notes ?? '';
    }
    _validate();
  }

  @override
  void dispose() {
    for (final c in [_name, _expr, _unit, _notes]) {
      c.dispose();
    }
    _exprFocus.dispose();
    super.dispose();
  }

  List<String> get _vars => exprVariables(_expr.text).toList()..sort();

  void _validate() => setState(() => _error = validateExpr(_expr.text, _vars));

  void _insert(String text, {int back = 0}) {
    final sel = _expr.selection;
    final start = sel.isValid ? sel.start : _expr.text.length;
    final end = sel.isValid ? sel.end : _expr.text.length;
    final next = _expr.text.replaceRange(start, end, text);
    _expr.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: (start + text.length - back).clamp(0, next.length)),
    );
    _exprFocus.requestFocus();
    _validate();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the formula a name');
      return;
    }
    final err = validateExpr(_expr.text, _vars);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(
      context,
      CustomFormula(
        id: widget.existing?.id ?? '',
        name: name,
        expression: _expr.text.trim(),
        varsJson: jsonEncode(_vars),
        unit: _unit.text.trim().isEmpty ? null : _unit.text.trim(),
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final vars = _vars;
    // A dry run with every input at 1 proves the formula computes before it is saved.
    final sample = _error == null ? tryEvalExpr(_expr.text, vars: {for (final v in vars) v: 1.0}) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SbField(
          controller: _name,
          label: 'Formula name',
          hint: 'Slab concrete cost',
          icon: Icons.title_rounded,
          capitalization: TextCapitalization.sentences,
        ),
        Gap.m,
        TextField(
          controller: _expr,
          focusNode: _exprFocus,
          maxLines: 3,
          minLines: 2,
          autofocus: true,
          textCapitalization: TextCapitalization.none,
          style: th.textTheme.bodyLarge?.copyWith(height: 1.5, color: th.colorScheme.onSurface),
          decoration: const InputDecoration(
            labelText: 'Formula',
            hintText: '(L*B*H)*1.54*rate',
            helperText: 'Every name you use — L, B, H, rate — becomes an input field.',
          ),
          onChanged: (_) => _validate(),
        ),
        Gap.s,
        _palette(th),
        Gap.m,
        if (_error != null)
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 16, color: Tint.onDanger(context)),
              Gap.s,
              Expanded(child: Text(_error!, style: th.textTheme.bodySmall?.copyWith(color: Tint.onDanger(context)))),
            ],
          )
        else ...[
          Row(
            children: [
              Icon(Icons.check_circle_outline_rounded, size: 16, color: Tint.onSuccess(context)),
              Gap.s,
              Expanded(
                child: Text(
                  vars.isEmpty
                      ? 'Valid — a fixed value of ${Fmt.qty(sample ?? 0, max: 4)}'
                      : 'Valid — ${vars.length} input${vars.length == 1 ? '' : 's'}: ${vars.join(', ')}',
                  style: th.textTheme.bodySmall?.copyWith(color: Tint.onSuccess(context)),
                ),
              ),
            ],
          ),
          if (vars.isNotEmpty && sample != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'With every input at 1 this gives ${Fmt.qty(sample, max: 4)}',
                style: th.textTheme.labelSmall,
              ),
            ),
        ],
        Gap.m,
        SbField(
          controller: _unit,
          label: 'Result unit (optional)',
          hint: 'm³, kg, ₹',
          icon: Icons.straighten_rounded,
          capitalization: TextCapitalization.none,
        ),
        Gap.m,
        SbField(controller: _notes, label: 'Notes (optional)', maxLines: 2),
        Gap.xl,
        Row(
          children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))),
            Gap.m,
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Save formula'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _palette(ThemeData th) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final t in _tokens) _chip(t, () => _insert(t == '×' ? '*' : (t == '÷' ? '/' : t))),
            ],
          ),
          const SizedBox(height: 6),
          Text('Functions', style: th.textTheme.labelSmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final f in _fnTokens) _chip('$f()', () => _insert('$f()', back: 1)),
              _chip('pi', () => _insert('pi')),
            ],
          ),
        ],
      );

  Widget _chip(String label, VoidCallback onTap) => InkWell(
        onTap: onTap,
        canRequestFocus: false,
        borderRadius: R.rChip,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: R.rChip,
          ),
          child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        ),
      );
}

// ---------------------------------------------------------------------------
// running a saved formula
// ---------------------------------------------------------------------------

class FormulaRunPage extends StatefulWidget {
  final CustomFormula formula;
  const FormulaRunPage({super.key, required this.formula});

  @override
  State<FormulaRunPage> createState() => _FormulaRunPageState();
}

class _FormulaRunPageState extends State<FormulaRunPage> {
  final Map<String, TextEditingController> _ctrl = {};
  late final List<String> _vars;

  @override
  void initState() {
    super.initState();
    _vars = _varsOf(widget.formula);
    for (final v in _vars) {
      _ctrl[v] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, double> get _values => {
        for (final e in _ctrl.entries) e.key: double.tryParse(e.value.text.trim()) ?? 0,
      };

  bool get _complete => _ctrl.values.every((c) => c.text.trim().isNotEmpty);

  double? get _result => _complete || _vars.isEmpty ? tryEvalExpr(widget.formula.expression, vars: _values) : null;

  void _nudge(String key, int dir) {
    final c = _ctrl[key]!;
    final now = double.tryParse(c.text.trim()) ?? 0;
    final a = now.abs();
    final step = a >= 1000 ? 100.0 : (a >= 100 ? 10.0 : (a >= 10 ? 1.0 : 0.5));
    final next = now + step * dir;
    c.text = Fmt.qty(next < 0 ? 0 : next, max: 4);
    setState(() {});
  }

  Future<void> _save() async {
    final v = _result;
    if (v == null) return;
    final unit = widget.formula.unit ?? '';
    await context.read<AppState>().calcRepo.log(CalcHistoryEntry(
          id: newId(),
          calcId: 'custom_formula',
          title: widget.formula.name,
          inputsJson: jsonEncode({for (final e in _ctrl.entries) e.key: e.value.text.trim()}),
          resultText: '${widget.formula.name}: ${Fmt.qty(v, max: 4)} $unit'.trim(),
          createdAt: nowMs(),
        ));
    if (mounted) showSnack(context, 'Saved to calculator history.');
  }

  Future<void> _copy() async {
    final v = _result;
    if (v == null) return;
    await Clipboard.setData(ClipboardData(text: Fmt.qty(v, max: 4)));
    if (mounted) showSnack(context, 'Result copied.');
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final v = _result;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.formula.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text('Custom formula', style: th.textTheme.labelSmall),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Copy result',
            style: Tint.iconAction(context),
            onPressed: v == null ? null : _copy,
            icon: const Icon(Icons.copy_rounded),
          ),
          IconButton(
            tooltip: 'Save to history',
            style: Tint.iconAction(context),
            onPressed: v == null ? null : _save,
            icon: const Icon(Icons.bookmark_add_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          PageBody(
            maxWidth: 720,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SbCard(
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Formula', style: th.textTheme.labelMedium),
                      const SizedBox(height: 4),
                      Text(widget.formula.expression, style: th.textTheme.bodyMedium?.copyWith(height: 1.4)),
                      if ((widget.formula.notes ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(widget.formula.notes!.trim(), style: th.textTheme.labelSmall),
                      ],
                    ],
                  ),
                ),
                Gap.l,
                if (_vars.isEmpty)
                  Text('This formula has no inputs — the answer is fixed.', style: th.textTheme.bodySmall)
                else
                  AutoGrid(
                    minTileWidth: 250,
                    spacing: 14,
                    children: [
                      for (final key in _vars)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: SbField.number(
                                controller: _ctrl[key],
                                label: key,
                                decimals: 6,
                                action: TextInputAction.next,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Column(
                                children: [
                                  _nudgeBtn(Icons.keyboard_arrow_up_rounded, () => _nudge(key, 1)),
                                  const SizedBox(height: 2),
                                  _nudgeBtn(Icons.keyboard_arrow_down_rounded, () => _nudge(key, -1)),
                                ],
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                Gap.l,
                SbCard(
                  color: Tint.primary(context),
                  borderColor: AppColor.primary.withValues(alpha: .3),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('RESULT',
                          style: th.textTheme.labelSmall?.copyWith(letterSpacing: 1.1, color: Tint.onPrimary(context))),
                      const SizedBox(height: 3),
                      Text(
                        v == null ? '—' : '${Fmt.qty(v, max: 4)} ${widget.formula.unit ?? ''}'.trim(),
                        style: th.textTheme.headlineSmall?.copyWith(
                          color: Tint.onPrimary(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (v == null)
                        Text('Fill every input above.', style: th.textTheme.labelSmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _nudgeBtn(IconData icon, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          width: 30,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 17, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
}
