/// The one screen that renders every non-special calculator.
///
/// A [CalcDef] carries its own inputs, maths and result rows, so this file only
/// turns fields into widgets and shows what `def.run` returned. Results are live:
/// every keystroke, dropdown change or stepper tap recomputes.
///
/// Works with all three input methods the app has to support — type on a PC
/// keyboard, type on a phone keyboard, or drive it entirely with a mouse using
/// the ▲▼ steppers and dropdowns.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../calc/catalog.dart';
import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class CalcFormPage extends StatefulWidget {
  final CalcDef def;

  /// Values to prefill, keyed the same way as [CalcDef.fields] — used when a
  /// history entry is reopened.
  final Map<String, String>? initial;

  const CalcFormPage({super.key, required this.def, this.initial});

  @override
  State<CalcFormPage> createState() => _CalcFormPageState();
}

class _CalcFormPageState extends State<CalcFormPage> {
  final Map<String, TextEditingController> _ctrl = {};
  final Map<String, String> _choice = {};
  CalcResult _result = const CalcResult.failed('');
  bool _saved = false;

  CalcDef get def => widget.def;

  @override
  void initState() {
    super.initState();
    for (final f in def.fields) {
      if (f.isChoice) {
        final saved = widget.initial?[f.key];
        _choice[f.key] = (saved != null && f.options!.contains(saved)) ? saved : f.defaultOption;
      } else {
        final saved = widget.initial?[f.key];
        _ctrl[f.key] = TextEditingController(
          text: saved ?? (f.initial == null ? '' : Fmt.qty(f.initial!, max: 4)),
        );
      }
    }
    _compute();
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _compute() {
    final nums = <String, double>{};
    for (final e in _ctrl.entries) {
      final v = double.tryParse(e.value.text.trim());
      if (v != null) nums[e.key] = v;
    }
    setState(() {
      _result = def.run(CalcInputs(nums, _choice));
      _saved = false;
    });
  }

  void _reset() {
    for (final f in def.fields) {
      if (f.isChoice) {
        _choice[f.key] = f.defaultOption;
      } else {
        _ctrl[f.key]!.text = f.initial == null ? '' : Fmt.qty(f.initial!, max: 4);
      }
    }
    _compute();
  }

  /// Mouse-only adjustment: nudges a field by a step that suits its magnitude.
  void _nudge(CalcField f, int dir) {
    final c = _ctrl[f.key]!;
    final now = double.tryParse(c.text.trim()) ?? 0;
    final step = f.integer ? 1.0 : _stepFor(now);
    var next = now + step * dir;
    if (next < 0) next = 0;
    c.text = f.integer ? next.round().toString() : Fmt.qty(next, max: 4);
    _compute();
  }

  static double _stepFor(double v) {
    final a = v.abs();
    if (a >= 10000) return 500;
    if (a >= 1000) return 100;
    if (a >= 100) return 10;
    if (a >= 10) return 1;
    if (a >= 1) return 0.5;
    return 0.1;
  }

  Map<String, String> get _snapshot => {
        for (final e in _ctrl.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
        ..._choice,
      };

  Future<void> _save() async {
    if (!_result.ok) return;
    final app = context.read<AppState>();
    await app.calcRepo.log(CalcHistoryEntry(
      id: newId(),
      calcId: def.id,
      title: def.name,
      inputsJson: jsonEncode(_snapshot),
      resultText: _result.summary,
      createdAt: nowMs(),
    ));
    if (!mounted) return;
    setState(() => _saved = true);
    showSnack(context, 'Saved to calculator history.');
  }

  Future<void> _copy() async {
    if (!_result.ok) return;
    await Clipboard.setData(ClipboardData(text: '${def.name}\n${_result.summary}'));
    if (mounted) showSnack(context, 'Result copied.');
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(def.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(def.group, style: th.textTheme.labelSmall),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Copy result',
            onPressed: _result.ok ? _copy : null,
            icon: const Icon(Icons.copy_rounded),
          ),
          IconButton(
            tooltip: _saved ? 'Saved' : 'Save to history',
            onPressed: _result.ok && !_saved ? _save : null,
            icon: Icon(_saved ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined),
          ),
          IconButton(tooltip: 'Reset', onPressed: _reset, icon: const Icon(Icons.restart_alt_rounded)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          PageBody(
            maxWidth: 860,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(def.blurb, style: th.textTheme.bodyMedium),
                Gap.l,
                AutoGrid(
                  minTileWidth: 250,
                  spacing: 14,
                  children: [for (final f in def.fields) _fieldFor(f)],
                ),
                Gap.l,
                _ResultCard(result: _result, calcName: def.name),
                if (def.formula != null) ...[
                  Gap.l,
                  _FormulaCard(formula: def.formula!),
                ],
                if (def.tags.isNotEmpty) ...[
                  Gap.l,
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final t in def.tags) TagChip(t)],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldFor(CalcField f) {
    if (f.isChoice) {
      return SbDropdown<String>(
        label: f.label,
        value: _choice[f.key],
        items: [for (final o in f.options!) (o, o)],
        helper: f.hint,
        onChanged: (v) {
          if (v == null) return;
          _choice[f.key] = v;
          _compute();
        },
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SbField.number(
            controller: _ctrl[f.key],
            label: f.optional ? '${f.label} (optional)' : f.label,
            hint: f.hint ?? (f.initial == null ? '0' : Fmt.qty(f.initial!, max: 4)),
            suffixText: f.unit,
            decimals: f.integer ? 0 : 4,
            action: TextInputAction.next,
            onChanged: (_) => _compute(),
          ),
        ),
        const SizedBox(width: 4),
        _Stepper(
          onUp: () => _nudge(f, 1),
          onDown: () => _nudge(f, -1),
        ),
      ],
    );
  }
}

/// Two small buttons so the whole form can be driven by a mouse.
class _Stepper extends StatelessWidget {
  final VoidCallback onUp;
  final VoidCallback onDown;
  const _Stepper({required this.onUp, required this.onDown});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          children: [
            _tap(context, Icons.keyboard_arrow_up_rounded, onUp, 'Increase'),
            const SizedBox(height: 2),
            _tap(context, Icons.keyboard_arrow_down_rounded, onDown, 'Decrease'),
          ],
        ),
      );

  Widget _tap(BuildContext c, IconData icon, VoidCallback onTap, String tip) => Tooltip(
        message: tip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(7),
          child: Container(
            width: 30,
            height: 22,
            decoration: BoxDecoration(
              color: Theme.of(c).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(icon, size: 17, color: Theme.of(c).colorScheme.onSurfaceVariant),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------

class _ResultCard extends StatelessWidget {
  final CalcResult result;
  final String calcName;
  const _ResultCard({required this.result, required this.calcName});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);

    if (result.error != null && result.error!.isNotEmpty) {
      return SbCard(
        color: Tint.warning(context),
        borderColor: AppColor.warning.withValues(alpha: .4),
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 19, color: Tint.onWarning(context)),
            Gap.m,
            Expanded(
              child: Text(
                result.error!,
                style: th.textTheme.bodyMedium?.copyWith(color: Tint.onWarning(context)),
              ),
            ),
          ],
        ),
      );
    }
    if (!result.ok) {
      return SbCard(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Icon(Icons.edit_outlined, size: 19, color: Tint.faint(context)),
            Gap.m,
            Expanded(child: Text('Fill the values above to see the answer.', style: th.textTheme.bodyMedium)),
          ],
        ),
      );
    }

    final head = result.rows.firstWhere((r) => r.emphasis, orElse: () => result.rows.first);
    final rest = result.rows.where((r) => r != head).toList();

    return SbCard(
      color: Tint.primary(context),
      borderColor: AppColor.primary.withValues(alpha: .3),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(head.label.toUpperCase(),
              style: th.textTheme.labelSmall?.copyWith(letterSpacing: 1.1, color: Tint.onPrimary(context))),
          const SizedBox(height: 3),
          Text(
            head.value,
            style: th.textTheme.headlineSmall?.copyWith(
              color: Tint.onPrimary(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (head.note != null) Text(head.note!, style: th.textTheme.labelSmall),
          if (rest.isNotEmpty) ...[
            const Divider(height: 18),
            for (final r in rest)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.label, style: th.textTheme.bodyMedium?.copyWith(color: th.colorScheme.onSurface)),
                          if (r.note != null) Text(r.note!, style: th.textTheme.labelSmall),
                        ],
                      ),
                    ),
                    Gap.s,
                    Text(
                      r.value,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: th.colorScheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (result.note != null) ...[
            const Divider(height: 12),
            Text(result.note!, style: th.textTheme.labelSmall),
          ],
        ],
      ),
    );
  }
}

class _FormulaCard extends StatelessWidget {
  final String formula;
  const _FormulaCard({required this.formula});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return SbCard(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.functions_rounded, size: 15, color: th.textTheme.bodySmall?.color),
              Gap.s,
              Text('Formula used', style: th.textTheme.labelMedium),
            ],
          ),
          const SizedBox(height: 6),
          Text(formula, style: th.textTheme.bodySmall?.copyWith(height: 1.5)),
        ],
      ),
    );
  }
}
