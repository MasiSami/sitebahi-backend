/// Basic + conversion calculators.
///
/// `basic`, `unit_convert` and `custom_formula` are rendered by their own
/// screens (see [CalcDef.special]); the rest use the generic form.
library;

import 'catalog.dart';
import 'units.dart';

final List<CalcDef> calcDefsBasic = [
  CalcDef(
    id: 'basic',
    name: 'Basic Calculator',
    group: CalcGroup.basic,
    blurb: 'Type or tap. Works with keyboard, mouse and touch.',
    special: 'basic',
    tags: const ['calculator', 'arithmetic', 'keypad', 'free', '+', '-', '×', '÷', '%'],
    run: (i) => const CalcResult([]),
  ),
  CalcDef(
    id: 'unit_convert',
    name: 'Unit Converter',
    group: CalcGroup.conversion,
    blurb: 'Length, area, volume, weight, strength and time — including brass, guntha, cft and quintal.',
    special: 'units',
    tags: const ['convert', 'brass', 'cft', 'sqft', 'guntha', 'bigha', 'quintal', 'metre', 'feet'],
    run: (i) => const CalcResult([]),
  ),
  CalcDef(
    id: 'custom_formula',
    name: 'Custom Formula',
    group: CalcGroup.basic,
    blurb: 'Build and save your own formulas with named inputs.',
    special: 'formula',
    tags: const ['formula', 'expression', 'custom', 'variable'],
    run: (i) => const CalcResult([]),
  ),

  // ---- everyday numeric helpers -------------------------------------------
  CalcDef(
    id: 'percentage',
    name: 'Percentage',
    group: CalcGroup.basic,
    blurb: 'Percent of a value, increase, decrease and change between two values.',
    formula: 'part = value × percent ÷ 100',
    tags: const ['percent', '%', 'discount', 'increase', 'decrease'],
    fields: const [
      CalcField('value', 'Value', initial: 1000),
      CalcField('percent', 'Percent', unit: '%', initial: 18),
      CalcField('other', 'Compare with (optional)', optional: true, hint: 'For % change between two values'),
    ],
    run: (i) {
      final v = i.n('value');
      final p = i.n('percent');
      final rows = <CalcRow>[
        CalcRow('$p% of ${q(v)}', q(v * p / 100), emphasis: true),
        CalcRow('Value + $p%', q(v * (1 + p / 100))),
        CalcRow('Value − $p%', q(v * (1 - p / 100))),
      ];
      final o = i.n('other');
      if (o != 0) {
        final change = (o - v) / (v == 0 ? 1 : v) * 100;
        rows.add(CalcRow('Change ${q(v)} → ${q(o)}', '${q(change, 2)}%',
            note: change >= 0 ? 'Increase' : 'Decrease'));
        rows.add(CalcRow('${q(v)} as % of ${q(o)}', o == 0 ? '—' : '${q(v / o * 100, 2)}%'));
      }
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'ratio_split',
    name: 'Ratio Divider',
    group: CalcGroup.basic,
    blurb: 'Split a quantity or an amount in a ratio like 1:2:4.',
    formula: 'part = total × share ÷ (sum of shares)',
    tags: const ['ratio', 'proportion', 'share', 'split', 'partner'],
    fields: const [
      CalcField('total', 'Total to divide', initial: 100000),
      CalcField('a', 'Share A', initial: 1),
      CalcField('b', 'Share B', initial: 2),
      CalcField('c', 'Share C', initial: 0, optional: true),
      CalcField('d', 'Share D', initial: 0, optional: true),
    ],
    run: (i) {
      final total = i.n('total');
      final shares = [i.n('a'), i.n('b'), i.n('c'), i.n('d')];
      final sum = shares.fold<double>(0, (s, v) => s + v);
      if (sum <= 0) return const CalcResult.failed('Enter at least one share greater than zero.');
      const names = ['A', 'B', 'C', 'D'];
      final rows = <CalcRow>[];
      for (var k = 0; k < shares.length; k++) {
        if (shares[k] <= 0) continue;
        rows.add(CalcRow('Part ${names[k]}', q(total * shares[k] / sum, 2),
            note: '${q(shares[k] / sum * 100, 1)}%', emphasis: k == 0));
      }
      rows.add(CalcRow('Sum of shares', q(sum)));
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'average_set',
    name: 'Average & Spread',
    group: CalcGroup.basic,
    blurb: 'Mean, total, range and per-unit rate for up to six readings.',
    tags: const ['average', 'mean', 'sum', 'statistics'],
    fields: const [
      CalcField('v1', 'Value 1', initial: 0),
      CalcField('v2', 'Value 2', initial: 0, optional: true),
      CalcField('v3', 'Value 3', initial: 0, optional: true),
      CalcField('v4', 'Value 4', initial: 0, optional: true),
      CalcField('v5', 'Value 5', initial: 0, optional: true),
      CalcField('v6', 'Value 6', initial: 0, optional: true),
    ],
    run: (i) {
      final vals = [
        for (final k in ['v1', 'v2', 'v3', 'v4', 'v5', 'v6'])
          if (i.n(k) != 0) i.n(k)
      ];
      if (vals.isEmpty) return const CalcResult.failed('Enter at least one value.');
      final sum = vals.reduce((a, b) => a + b);
      final mn = vals.reduce((a, b) => a < b ? a : b);
      final mx = vals.reduce((a, b) => a > b ? a : b);
      return CalcResult([
        CalcRow('Average', q(sum / vals.length, 3), emphasis: true),
        CalcRow('Total', q(sum, 3)),
        CalcRow('Count', '${vals.length}'),
        CalcRow('Minimum', q(mn)),
        CalcRow('Maximum', q(mx)),
        CalcRow('Range', q(mx - mn)),
      ]);
    },
  ),
  CalcDef(
    id: 'unit_rate',
    name: 'Rate per Unit',
    group: CalcGroup.conversion,
    blurb: 'Convert a rate between sqft/sqm, cft/cum, kg/ton or bag/kg.',
    formula: 'new rate = old rate × (units per new unit)',
    tags: const ['rate', 'sqft to sqm', 'cft to cum', 'per kg', 'per ton'],
    fields: [
      const CalcField('rate', 'Rate', unit: '₹', initial: 100),
      CalcField.choice('basis', 'Rate is per', options: const [
        'sqft → sqm',
        'sqm → sqft',
        'cft → cum',
        'cum → cft',
        'kg → tonne',
        'tonne → kg',
        'bag (50 kg) → kg',
        'kg → bag (50 kg)',
        'brass → cum',
        'cum → brass',
      ], initialOption: 'sqft → sqm'),
    ],
    run: (i) {
      final r = i.n('rate');
      if (r <= 0) return const CalcResult.failed('Enter a rate greater than zero.');
      final basis = i.c('basis', 'sqft → sqm');
      final factor = switch (basis) {
        'sqft → sqm' => 1 / 0.09290304,
        'sqm → sqft' => 0.09290304,
        'cft → cum' => 1 / 0.028316846592,
        'cum → cft' => 0.028316846592,
        'kg → tonne' => 1000.0,
        'tonne → kg' => 0.001,
        'bag (50 kg) → kg' => 1 / 50,
        'kg → bag (50 kg)' => 50.0,
        'brass → cum' => 1 / 2.8316846592,
        'cum → brass' => 2.8316846592,
        _ => 1.0,
      };
      final to = basis.split('→').last.trim();
      return CalcResult([
        CalcRow('Rate per $to', rs(r * factor), emphasis: true),
        CalcRow('Conversion factor', '× ${q(factor, 6)}'),
      ]);
    },
  ),
  CalcDef(
    id: 'weight_volume',
    name: 'Weight ⇄ Volume',
    group: CalcGroup.conversion,
    blurb: 'Convert between volume and weight using standard site densities.',
    formula: 'weight = volume × density',
    tags: const ['density', 'kg', 'cum', 'sand weight', 'aggregate weight', 'tonne'],
    fields: [
      const CalcField('qty', 'Quantity', initial: 1),
      CalcField.choice('direction', 'Convert', options: const ['Volume (m³) → Weight', 'Weight (kg) → Volume'],
          initialOption: 'Volume (m³) → Weight'),
      CalcField.choice('material', 'Material', options: kDensities.keys.toList(), initialOption: 'Sand (dry)'),
    ],
    run: (i) {
      final v = i.n('qty');
      if (v <= 0) return const CalcResult.failed('Enter a quantity greater than zero.');
      final density = kDensities[i.c('material', 'Sand (dry)')] ?? 1600;
      final toWeight = i.c('direction', 'Volume (m³) → Weight').startsWith('Volume');
      if (toWeight) {
        final kg = v * density;
        return CalcResult([
          CalcRow('Weight', '${q(kg, 1)} kg', emphasis: true),
          CalcRow('In tonnes', '${q(kg / 1000, 3)} t'),
          CalcRow('In quintals', '${q(kg / 100, 2)} qtl'),
          CalcRow('Volume in cft', q(Units.cumToCft(v), 2)),
          CalcRow('Density used', '${q(density)} kg/m³'),
        ]);
      }
      final cum = v / density;
      return CalcResult([
        CalcRow('Volume', '${q(cum, 4)} m³', emphasis: true),
        CalcRow('In cft', q(Units.cumToCft(cum), 2)),
        CalcRow('In brass', q(Units.cumToBrass(cum), 3)),
        CalcRow('Density used', '${q(density)} kg/m³'),
      ]);
    },
  ),
  CalcDef(
    id: 'fraction_inch',
    name: 'Feet–Inch Converter',
    group: CalcGroup.conversion,
    blurb: 'Turn 12′-6″ into metres, millimetres and decimal feet.',
    formula: '1 ft = 0.3048 m, 1 in = 25.4 mm',
    tags: const ['feet', 'inch', 'mm', 'metre', 'imperial'],
    fields: const [
      CalcField('ft', 'Feet', unit: 'ft', initial: 12, integer: true),
      CalcField('inch', 'Inches', unit: 'in', initial: 6),
    ],
    run: (i) {
      final ft = i.n('ft');
      final inch = i.n('inch');
      final totalFt = ft + inch / 12;
      if (totalFt <= 0) return const CalcResult.failed('Enter feet or inches.');
      final m = totalFt * 0.3048;
      return CalcResult([
        CalcRow('Metres', '${q(m, 4)} m', emphasis: true),
        CalcRow('Millimetres', '${q(m * 1000, 1)} mm'),
        CalcRow('Centimetres', '${q(m * 100, 2)} cm'),
        CalcRow('Decimal feet', '${q(totalFt, 4)} ft'),
        CalcRow('Total inches', '${q(totalFt * 12, 2)} in'),
      ]);
    },
  ),
  CalcDef(
    id: 'gst_split',
    name: 'GST Add / Remove',
    group: CalcGroup.basic,
    blurb: 'Add GST to a base amount or extract GST from an inclusive amount.',
    formula: 'GST = amount × rate ÷ 100  •  base = inclusive × 100 ÷ (100 + rate)',
    tags: const ['gst', 'tax', 'cgst', 'sgst', 'igst', 'inclusive'],
    fields: [
      const CalcField('amount', 'Amount', unit: '₹', initial: 100000),
      CalcField.choice('rate', 'GST rate', options: const ['5', '12', '18', '28'], initialOption: '18'),
      CalcField.choice('mode', 'Amount is', options: const ['Excluding GST', 'Including GST'],
          initialOption: 'Excluding GST'),
    ],
    run: (i) {
      final amt = i.n('amount');
      if (amt <= 0) return const CalcResult.failed('Enter an amount greater than zero.');
      final rate = double.tryParse(i.c('rate', '18')) ?? 18;
      final inclusive = i.c('mode', 'Excluding GST') == 'Including GST';
      final base = inclusive ? amt * 100 / (100 + rate) : amt;
      final gst = base * rate / 100;
      return CalcResult([
        CalcRow('Total (incl. GST)', rs(base + gst), emphasis: true),
        CalcRow('Taxable value', rs(base)),
        CalcRow('GST @ ${q(rate)}%', rs(gst)),
        CalcRow('CGST ${q(rate / 2)}%', rs(gst / 2)),
        CalcRow('SGST ${q(rate / 2)}%', rs(gst / 2)),
      ], note: 'Use IGST = full GST for inter-state supply.');
    },
  ),
];
