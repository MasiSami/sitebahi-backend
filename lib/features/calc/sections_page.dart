/// The steel section library — designation in, dimensions and mass out.
///
/// This is the screen a fabricator or a store keeper actually wants: they know
/// they are buying ISMB 200, not a 200 × 100 × 5.7 × 10.8 I-section. Picking a
/// row gives the published mass, the weight of the length being bought, and a way
/// through to the full metal calculator with every dimension already filled in.
///
/// Nothing is invented here. Only standards whose tables are bundled in
/// [SectionLibrary] are listed, and designations that state their own mass are
/// handled by reading the name rather than by guessing at a table.
library;

import 'package:flutter/material.dart';

import '../../calc/catalog.dart';
import '../../calc/sections.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'calculators_page.dart';

class SectionsPage extends StatefulWidget {
  final CalcDef def;
  const SectionsPage({super.key, required this.def});

  @override
  State<SectionsPage> createState() => _SectionsPageState();
}

class _SectionsPageState extends State<SectionsPage> {
  final _designation = TextEditingController();
  String _q = '';
  String _std = 'all';

  @override
  void dispose() {
    _designation.dispose();
    super.dispose();
  }

  // ---- one section --------------------------------------------------------

  Future<void> _open(SectionStandard std, SteelSection s) async {
    final action = await showFormSheet<String>(
      context,
      title: s.designation,
      builder: (_) => _SectionSheet(std: std, section: s),
    );
    if (action != 'open' || !mounted) return;
    final target = CalcCatalog.byId(SectionLibrary.calcIdFor(std.shape));
    if (target == null) return;
    await openCalculator(context, target, initial: SectionLibrary.prefill(std, s));
  }

  // ---- build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final hits = SectionLibrary.search(_q)
        .where((e) => _std == 'all' || e.$1.code == _std)
        .toList();

    // Grouped so the standard's name and its source code are on screen with the
    // numbers, not buried in a help page.
    final byStandard = <SectionStandard, List<SteelSection>>{};
    for (final (std, s) in hits) {
      byStandard.putIfAbsent(std, () => []).add(s);
    }

    final typed = massFromDesignation(_designation.text);

    return Scaffold(
      appBar: AppBar(title: const Text('Steel section library')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          PageBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${SectionLibrary.count} sections across ${SectionLibrary.all.length} standards. '
                  'Tap one for its weight, or send it to the full calculator.',
                  style: th.textTheme.bodySmall,
                ),
                Gap.m,
                SearchBox(
                  value: _q,
                  hint: 'ISMB 200, HEB, channel, 450…',
                  onChanged: (v) => setState(() => _q = v),
                ),
                Gap.m,
                ChipRow<String>(
                  value: _std,
                  options: [
                    ('all', 'All'),
                    for (final s in SectionLibrary.all) (s.code, s.code),
                  ],
                  onChanged: (v) => setState(() => _std = v),
                ),
                Gap.m,

                // ---- designations that state their own mass ----
                SbCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionTitle(
                        'Read a designation',
                        subtitle: 'American, British and pile sections name their own mass',
                        icon: Icons.label_outline_rounded,
                        padding: EdgeInsets.only(bottom: 10),
                      ),
                      SbField(
                        controller: _designation,
                        label: 'Designation',
                        hint: 'W12×26, UB 305×165×40, HP 310×110',
                        onChanged: (_) => setState(() {}),
                      ),
                      if (_designation.text.trim().isNotEmpty) ...[
                        Gap.m,
                        if (typed == null)
                          Text(
                            'Not a self-describing designation. Search the tables above, '
                            'or use the Beam calculator with the measured dimensions.',
                            style: th.textTheme.bodySmall?.copyWith(color: Tint.muted(context)),
                          )
                        else ...[
                          _Line('Mass per metre', '${q(typed.kgPerM, 3)} kg/m', strong: true),
                          _Line('Mass per foot', '${q(typed.lbPerFt, 3)} lb/ft'),
                          const SizedBox(height: 4),
                          Text(typed.basis, style: th.textTheme.bodySmall?.copyWith(color: Tint.muted(context))),
                        ],
                      ],
                    ],
                  ),
                ),
                Gap.m,

                // ---- the tables ----
                if (byStandard.isEmpty)
                  const EmptyState(
                    compact: true,
                    icon: Icons.search_off_rounded,
                    title: 'No section matches',
                    message: 'Try the standard code — ISMB, ISMC, ISA, IPE, IPN, HEA, HEB, HEM, UB — '
                        'or a depth like 200.',
                  )
                else
                  for (final std in SectionLibrary.all)
                    if (byStandard[std] != null) ...[
                      SectionTitle(
                        '${std.code} — ${std.name}',
                        subtitle: '${std.source} • ${byStandard[std]!.length} sizes',
                        icon: Icons.table_rows_outlined,
                        padding: const EdgeInsets.only(top: 6, bottom: 8),
                      ),
                      SbCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (final s in byStandard[std]!)
                              _SectionRow(
                                std: std,
                                section: s,
                                last: s == byStandard[std]!.last,
                                onTap: () => _open(std, s),
                              ),
                          ],
                        ),
                      ),
                      Gap.m,
                    ],

                Gap.s,
                Text(
                  'Nominal values from the published section tables. A rolled length is '
                  'allowed a mass tolerance of about ±2.5% (IS 1852, EN 10034), so a '
                  'weighbridge figure will differ. Confirm against the mill certificate '
                  'before placing an order.',
                  style: th.textTheme.bodySmall?.copyWith(color: Tint.muted(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// one row of a table
// ---------------------------------------------------------------------------

class _SectionRow extends StatelessWidget {
  final SectionStandard std;
  final SteelSection section;
  final bool last;
  final VoidCallback onTap;

  const _SectionRow({required this.std, required this.section, required this.last, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final s = section;
    final dims = std.shape == SectionShape.angle
        ? '${q(s.h)} × ${q(s.b)} × ${q(s.tf)} mm'
        : 'h ${q(s.h)} • b ${q(s.b)} • tw ${q(s.tw)} • tf ${q(s.tf)}';

    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: th.dividerColor.withValues(alpha: 0.5))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.designation, style: th.textTheme.titleSmall),
                  const SizedBox(height: 1),
                  Text(dims, style: th.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            Gap.s,
            Text('${q(s.kgPerM, 2)} kg/m',
                style: th.textTheme.titleSmall?.copyWith(color: Tint.onPrimary(context))),
            Icon(Icons.chevron_right_rounded, size: 18, color: Tint.faint(context)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// the sheet: what this section weighs for the length being bought
// ---------------------------------------------------------------------------

class _SectionSheet extends StatefulWidget {
  final SectionStandard std;
  final SteelSection section;
  const _SectionSheet({required this.std, required this.section});

  @override
  State<_SectionSheet> createState() => _SectionSheetState();
}

class _SectionSheetState extends State<_SectionSheet> {
  final _len = TextEditingController(text: '6');
  final _qty = TextEditingController(text: '1');
  final _rate = TextEditingController();

  @override
  void dispose() {
    _len.dispose();
    _qty.dispose();
    _rate.dispose();
    super.dispose();
  }

  double _num(TextEditingController c, [double fallback = 0]) {
    final v = double.tryParse(c.text.trim());
    return (v == null || v.isNaN || v.isInfinite || v < 0) ? fallback : v;
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final s = widget.section;
    final len = _num(_len);
    final qty = _num(_qty, 1) < 1 ? 1.0 : _num(_qty, 1);
    final rate = _num(_rate);

    final totalM = len * qty;
    final pieceKg = s.kgPerM * len;
    final totalKg = s.kgPerM * totalM;

    final isAngle = widget.std.shape == SectionShape.angle;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${widget.std.name} • ${widget.std.source}', style: th.textTheme.bodySmall),
        Gap.m,

        // ---- the table row itself ----
        SbCard(
          color: Tint.primary(context),
          child: AutoGrid(
            minTileWidth: 92,
            spacing: 10,
            children: [
              StatTile(label: 'Mass', value: '${q(s.kgPerM, 2)} kg/m', valueSize: 15),
              if (isAngle) ...[
                StatTile(label: 'Leg A', value: '${q(s.h)} mm', valueSize: 15),
                StatTile(label: 'Leg B', value: '${q(s.b)} mm', valueSize: 15),
                StatTile(label: 'Thickness', value: '${q(s.tf)} mm', valueSize: 15),
              ] else ...[
                StatTile(label: 'Depth h', value: '${q(s.h)} mm', valueSize: 15),
                StatTile(label: 'Flange b', value: '${q(s.b)} mm', valueSize: 15),
                StatTile(label: 'Web tw', value: '${q(s.tw)} mm', valueSize: 15),
                StatTile(label: 'Flange tf', value: '${q(s.tf)} mm', valueSize: 15),
              ],
              StatTile(label: 'Root r', value: '${q(s.r)} mm', valueSize: 15),
            ],
          ),
        ),
        Gap.m,

        // ---- what you are buying ----
        Row(
          children: [
            Expanded(
              child: SbField.number(
                controller: _len,
                label: 'Length',
                suffixText: 'm',
                decimals: 3,
                onChanged: (_) => setState(() {}),
              ),
            ),
            Gap.m,
            Expanded(
              child: SbField.number(
                controller: _qty,
                label: 'Pieces',
                decimals: 0,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        Gap.m,
        SbField.money(
          controller: _rate,
          label: 'Price per kg (optional)',
          onChanged: (_) => setState(() {}),
        ),
        Gap.m,

        _Line('One piece', '${q(pieceKg, 2)} kg'),
        _Line(
          'Total weight',
          '${q(totalKg, 2)} kg',
          strong: true,
          note: '${q(totalM, 3)} m • ${q(totalKg / 1000, 4)} tonne',
        ),
        if (rate > 0) _Line('Total price', rs(totalKg * rate), strong: true),

        Gap.l,
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ),
            Gap.m,
            Expanded(
              child: FilledButton.icon(
                onPressed: () => Navigator.pop(context, 'open'),
                icon: const Icon(Icons.calculate_outlined, size: 18),
                label: const Text('Calculator'),
              ),
            ),
          ],
        ),
        Gap.s,
        Text(
          'The calculator works from the dimensions above and adds the root fillets, '
          'so its answer sits a little either side of the table mass.',
          style: th.textTheme.bodySmall?.copyWith(color: Tint.muted(context)),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// one label/value line
// ---------------------------------------------------------------------------

/// [MoneyRow] only speaks paise, and most of the numbers here are kilograms, so
/// this is the same layout without the currency.
class _Line extends StatelessWidget {
  final String label;
  final String value;
  final String? note;
  final bool strong;

  const _Line(this.label, this.value, {this.note, this.strong = false});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: th.textTheme.bodyMedium),
                if (note != null)
                  Text(note!, style: th.textTheme.bodySmall?.copyWith(color: Tint.muted(context))),
              ],
            ),
          ),
          Gap.s,
          Text(
            value,
            style: strong
                ? th.textTheme.titleMedium?.copyWith(color: Tint.onPrimary(context))
                : th.textTheme.titleSmall,
          ),
        ],
      ),
    );
  }
}
