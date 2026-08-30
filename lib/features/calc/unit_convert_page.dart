/// Unit converter — length, area, volume, weight, strength and time, including
/// the trade units an Indian contractor actually quotes in (brass, cft, guntha,
/// bigha, quintal).
///
/// One value in, every unit of the family out. That avoids the usual two-dropdown
/// dance: pick a family, type once, and read whichever row you needed. The two
/// dropdowns are still there for the direct A→B answer at the top.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../calc/catalog.dart';
import '../../calc/units.dart';
import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class UnitConvertPage extends StatefulWidget {
  final CalcDef def;
  final Map<String, String>? initial;
  const UnitConvertPage({super.key, required this.def, this.initial});

  @override
  State<UnitConvertPage> createState() => _UnitConvertPageState();
}

class _UnitConvertPageState extends State<UnitConvertPage> {
  final _value = TextEditingController(text: '1');
  late UnitFamily _family;
  late String _from;
  late String _to;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _family = Units.family(i?['family'] ?? '') ?? Units.length;
    _from = _familyHas(i?['from']) ? i!['from']! : _family.units.first.id;
    _to = _familyHas(i?['to']) ? i!['to']! : _family.units[_family.units.length > 1 ? 1 : 0].id;
    if (i?['value'] != null) _value.text = i!['value']!;
  }

  bool _familyHas(String? id) => id != null && _family.unit(id) != null;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  double get _input => double.tryParse(_value.text.trim()) ?? 0;

  void _setFamily(UnitFamily f) {
    setState(() {
      _family = f;
      _from = f.units.first.id;
      _to = f.units[f.units.length > 1 ? 1 : 0].id;
    });
  }

  void _swap() => setState(() {
        final t = _from;
        _from = _to;
        _to = t;
      });

  String _fmt(double v) {
    if (!v.isFinite) return '—';
    final a = v.abs();
    if (a != 0 && (a >= 1e12 || a < 1e-6)) return v.toStringAsExponential(4);
    return Fmt.qty(v, max: a >= 1000 ? 2 : (a >= 1 ? 4 : 6));
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showSnack(context, 'Copied $text');
  }

  Future<void> _save() async {
    final out = _family.convert(_input, _from, _to);
    final fu = _family.unit(_from)!, tu = _family.unit(_to)!;
    final line = '${_fmt(_input)} ${fu.symbol} = ${_fmt(out)} ${tu.symbol}';
    await context.read<AppState>().calcRepo.log(CalcHistoryEntry(
          id: newId(),
          calcId: widget.def.id,
          title: '${_family.name} conversion',
          inputsJson: jsonEncode({
            'family': _family.id,
            'from': _from,
            'to': _to,
            'value': _value.text.trim(),
          }),
          resultText: line,
          createdAt: nowMs(),
        ));
    if (mounted) showSnack(context, 'Saved to calculator history.');
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= Bp.medium;
    final fu = _family.unit(_from)!;
    final tu = _family.unit(_to)!;
    final out = _family.convert(_input, _from, _to);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Unit Converter'),
        actions: [
          IconButton(tooltip: 'Save to history', onPressed: _save, icon: const Icon(Icons.bookmark_add_outlined)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          PageBody(
            maxWidth: 820,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChipRow<String>(
                  value: _family.id,
                  onChanged: (id) {
                    final f = Units.family(id);
                    if (f != null) _setFamily(f);
                  },
                  options: [for (final f in Units.families) (f.id, f.name)],
                ),
                Gap.l,

                // ---- direct A → B -------------------------------------
                SbCard(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SbField.number(
                        controller: _value,
                        label: 'Value',
                        autofocus: true,
                        suffixText: fu.symbol,
                        decimals: 6,
                        onChanged: (_) => setState(() {}),
                      ),
                      Gap.m,
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(child: _unitDrop('From', _from, (v) => setState(() => _from = v))),
                            _swapButton(),
                            Expanded(child: _unitDrop('To', _to, (v) => setState(() => _to = v))),
                          ],
                        )
                      else
                        Column(
                          children: [
                            _unitDrop('From', _from, (v) => setState(() => _from = v)),
                            Align(alignment: Alignment.centerRight, child: _swapButton()),
                            _unitDrop('To', _to, (v) => setState(() => _to = v)),
                          ],
                        ),
                      const Divider(height: 22),
                      InkWell(
                        onTap: () => _copy('${_fmt(out)} ${tu.symbol}'),
                        borderRadius: R.rInput,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${_fmt(_input)} ${fu.symbol} equals', style: th.textTheme.labelSmall),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${_fmt(out)} ${tu.symbol}',
                                      style: th.textTheme.headlineSmall?.copyWith(
                                        color: Tint.onPrimary(context),
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ),
                                  Icon(Icons.copy_rounded, size: 16, color: Tint.faint(context)),
                                ],
                              ),
                              Text('${tu.label} • tap to copy', style: th.textTheme.labelSmall),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                Gap.l,
                SectionTitle(
                  'The same value in every ${_family.name.toLowerCase()} unit',
                  subtitle: 'Tap any row to copy it',
                  icon: Icons.list_alt_rounded,
                  padding: const EdgeInsets.only(bottom: 8),
                ),
                SbCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Column(
                    children: [
                      for (final u in _family.units)
                        _Row(
                          label: u.label,
                          symbol: u.symbol,
                          value: _fmt(_family.convert(_input, _from, u.id)),
                          highlight: u.id == _to,
                          onTap: () => _copy('${_fmt(_family.convert(_input, _from, u.id))} ${u.symbol}'),
                        ),
                    ],
                  ),
                ),
                Gap.m,
                Text(
                  'Base unit: ${_family.baseSymbol}. Trade units are the ones in common '
                  'use on Indian sites — 1 brass = 100 cft, 1 guntha = 1089 sq ft, and bigha '
                  'differs by state, so the state is named on each row.',
                  style: th.textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _unitDrop(String label, String value, ValueChanged<String> onChanged) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SbDropdown<String>(
          label: label,
          value: value,
          items: [for (final u in _family.units) (u.id, '${u.label} (${u.symbol})')],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      );

  Widget _swapButton() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: IconButton.filledTonal(
          tooltip: 'Swap',
          onPressed: _swap,
          icon: const Icon(Icons.swap_horiz_rounded, size: 20),
        ),
      );
}

class _Row extends StatelessWidget {
  final String label;
  final String symbol;
  final String value;
  final bool highlight;
  final VoidCallback onTap;
  const _Row({
    required this.label,
    required this.symbol,
    required this.value,
    required this.highlight,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: th.textTheme.bodyMedium?.copyWith(
                  color: highlight ? Tint.onPrimary(context) : th.colorScheme.onSurface,
                  fontWeight: highlight ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Gap.s,
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: highlight ? Tint.onPrimary(context) : th.colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 5),
            SizedBox(
              width: 46,
              child: Text(symbol, style: th.textTheme.labelSmall),
            ),
          ],
        ),
      ),
    );
  }
}
