/// Concrete, mortar, plaster and cement-consumption calculators.
library;

import 'dart:math' as math;

import 'catalog.dart';
import 'units.dart';

/// Splits a wet concrete volume into cement / sand / aggregate for a mix.
///
/// Dry volume = wet × 1.54; each ingredient is its share of the mix ratio.
List<CalcRow> _mixRows(double wetCum, List<double> mix, {double dryFactor = kConcreteDryFactor}) {
  final dry = wetCum * dryFactor;
  final sum = mix.fold<double>(0, (s, v) => s + v);
  final cementCum = dry * mix[0] / sum;
  final cementKg = cementCum * kCementDensity;
  final bags = cementKg / kCementBagKg;
  final rows = <CalcRow>[
    CalcRow('Cement', '${q(bags, 2)} bags', note: '${q(cementKg, 1)} kg', emphasis: true),
    CalcRow('Sand', '${q(dry * mix[1] / sum, 3)} m³',
        note: '${q(Units.cumToCft(dry * mix[1] / sum), 2)} cft'),
  ];
  if (mix.length > 2 && mix[2] > 0) {
    final agg = dry * mix[2] / sum;
    rows.add(CalcRow('Aggregate', '${q(agg, 3)} m³', note: '${q(Units.cumToCft(agg), 2)} cft'));
  }
  rows.add(CalcRow('Dry volume', '${q(dry, 3)} m³', note: '× ${q(dryFactor, 2)} of wet volume'));
  return rows;
}

/// Rate rows appended when the user supplies material rates.
List<CalcRow> _costRows(CalcInputs i, {required double bags, required double sand, double agg = 0}) {
  final cr = i.n('rateCement'), sr = i.n('rateSand'), ar = i.n('rateAgg');
  if (cr <= 0 && sr <= 0 && ar <= 0) return const [];
  final total = bags * cr + sand * sr + agg * ar;
  return [
    if (cr > 0) CalcRow('Cement cost', rs(bags * cr), note: '${q(bags, 2)} bags × ${rs(cr)}'),
    if (sr > 0) CalcRow('Sand cost', rs(sand * sr), note: '${q(sand, 3)} m³ × ${rs(sr)}'),
    if (ar > 0 && agg > 0) CalcRow('Aggregate cost', rs(agg * ar), note: '${q(agg, 3)} m³ × ${rs(ar)}'),
    CalcRow('Material cost', rs(total), emphasis: true),
  ];
}

const _rateFields = [
  CalcField('rateCement', 'Cement rate per bag', unit: '₹', initial: 0, optional: true),
  CalcField('rateSand', 'Sand rate per m³', unit: '₹', initial: 0, optional: true),
  CalcField('rateAgg', 'Aggregate rate per m³', unit: '₹', initial: 0, optional: true),
];

final List<CalcDef> calcDefsConcrete = [
  CalcDef(
    id: 'concrete_mix',
    name: 'Concrete Quantity (mix)',
    group: CalcGroup.concrete,
    blurb: 'Cement bags, sand and aggregate for any volume of concrete.',
    formula: 'Dry volume = wet × 1.54, split by the mix ratio',
    tags: const ['concrete', 'cement bags', 'sand', 'aggregate', 'm20', 'm25', 'mix ratio', 'pcc', 'rcc'],
    fields: [
      const CalcField('l', 'Length', initial: 5),
      const CalcField('w', 'Width', initial: 3),
      const CalcField('d', 'Thickness / depth', initial: 0.15),
      const CalcField('nos', 'Number of such members', initial: 1),
      unitField(),
      CalcField.choice('grade', 'Grade / mix', options: kConcreteMixes.keys.toList(), initialOption: 'M20 — 1:1.5:3'),
      const CalcField('wastage', 'Wastage', unit: '%', initial: 3, optional: true),
      ..._rateFields,
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final l = toMetres(i.n('l'), u), w = toMetres(i.n('w'), u), d = toMetres(i.n('d'), u);
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (l <= 0 || w <= 0 || d <= 0) return const CalcResult.failed('Enter length, width and thickness.');
      final wet = l * w * d * nos * (1 + i.n('wastage') / 100);
      final mix = kConcreteMixes[i.c('grade', 'M20 — 1:1.5:3')] ?? const [1, 1.5, 3];
      final sum = mix[0] + mix[1] + mix[2];
      final dry = wet * kConcreteDryFactor;
      final bags = dry * mix[0] / sum * kCementDensity / kCementBagKg;
      final sand = dry * mix[1] / sum;
      final agg = dry * mix[2] / sum;
      return CalcResult([
        CalcRow('Wet volume', '${q(wet, 4)} m³', note: '${q(Units.cumToCft(wet), 2)} cft'),
        ..._mixRows(wet, mix),
        CalcRow('Water (approx.)', '${q(bags * kCementBagKg * 0.5, 1)} L', note: 'w/c 0.50'),
        ..._costRows(i, bags: bags, sand: sand, agg: agg),
      ], note: 'Wastage of ${q(i.n('wastage'))}% included. Verify the mix against the site mix design.');
    },
  ),
  CalcDef(
    id: 'concrete_from_volume',
    name: 'Concrete from Known Volume',
    group: CalcGroup.concrete,
    blurb: 'Already know the m³ or cft? Get the material split directly.',
    formula: 'Dry volume = wet × 1.54',
    tags: const ['concrete', 'volume', 'cum', 'cft', 'material split'],
    fields: [
      const CalcField('vol', 'Concrete volume', initial: 10),
      CalcField.choice('volUnit', 'Volume unit', options: const ['m³', 'cft', 'brass'], initialOption: 'm³'),
      CalcField.choice('grade', 'Grade / mix', options: kConcreteMixes.keys.toList(), initialOption: 'M25 — 1:1:2'),
      ..._rateFields,
    ],
    run: (i) {
      final v = i.n('vol');
      if (v <= 0) return const CalcResult.failed('Enter a volume greater than zero.');
      final wet = switch (i.c('volUnit', 'm³')) {
        'cft' => Units.cftToCum(v),
        'brass' => v * 2.8316846592,
        _ => v,
      };
      final mix = kConcreteMixes[i.c('grade', 'M25 — 1:1:2')] ?? const [1, 1, 2];
      final sum = mix[0] + mix[1] + mix[2];
      final dry = wet * kConcreteDryFactor;
      final bags = dry * mix[0] / sum * kCementDensity / kCementBagKg;
      return CalcResult([
        CalcRow('Wet volume', '${q(wet, 4)} m³'),
        ..._mixRows(wet, mix),
        ..._costRows(i, bags: bags, sand: dry * mix[1] / sum, agg: dry * mix[2] / sum),
      ]);
    },
  ),
  CalcDef(
    id: 'concrete_footing',
    name: 'Footing Concrete',
    group: CalcGroup.concrete,
    blurb: 'PCC bed plus the footing pad, for a set of identical footings.',
    formula: 'V = L × W × D per footing × number',
    tags: const ['footing', 'foundation', 'pcc bed', 'pad', 'isolated footing'],
    fields: [
      const CalcField('nos', 'Number of footings', initial: 8, integer: true),
      const CalcField('l', 'Footing length', unit: 'm', initial: 1.5),
      const CalcField('w', 'Footing width', unit: 'm', initial: 1.5),
      const CalcField('d', 'Footing thickness', unit: 'm', initial: 0.3),
      const CalcField('pcc', 'PCC bed thickness', unit: 'm', initial: 0.1, optional: true),
      const CalcField('offset', 'PCC offset each side', unit: 'm', initial: 0.1, optional: true),
      CalcField.choice('grade', 'Footing grade', options: kConcreteMixes.keys.toList(), initialOption: 'M20 — 1:1.5:3'),
    ],
    run: (i) {
      final n = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      final l = i.n('l'), w = i.n('w'), d = i.n('d');
      if (l <= 0 || w <= 0 || d <= 0) return const CalcResult.failed('Enter footing length, width and thickness.');
      final rcc = l * w * d * n;
      final pccT = i.n('pcc'), off = i.n('offset');
      final pcc = pccT > 0 ? (l + 2 * off) * (w + 2 * off) * pccT * n : 0.0;
      final mix = kConcreteMixes[i.c('grade', 'M20 — 1:1.5:3')] ?? const [1, 1.5, 3];
      final rows = <CalcRow>[
        CalcRow('RCC concrete', '${q(rcc, 3)} m³', note: '${q(Units.cumToCft(rcc), 1)} cft', emphasis: true),
        if (pcc > 0) CalcRow('PCC bed (1:4:8)', '${q(pcc, 3)} m³', note: '${q(Units.cumToCft(pcc), 1)} cft'),
        CalcRow('Excavation (approx.)', '${q((l + 2 * off + 0.6) * (w + 2 * off + 0.6) * (d + pccT) * n, 3)} m³',
            note: '300 mm working space each side'),
        CalcRow('Shuttering area', '${q(2 * (l + w) * d * n, 3)} m²'),
        ..._mixRows(rcc, mix),
      ];
      if (pcc > 0) {
        final pm = kConcreteMixes['M7.5 — 1:4:8']!;
        final pdry = pcc * kConcreteDryFactor;
        rows.add(CalcRow('PCC cement', '${q(pdry * pm[0] / 13 * kCementDensity / kCementBagKg, 2)} bags'));
      }
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'concrete_column',
    name: 'Column Concrete',
    group: CalcGroup.concrete,
    blurb: 'Rectangular or circular columns, with shuttering area.',
    formula: 'V = section area × height × number',
    tags: const ['column', 'pillar', 'concrete', 'shuttering', 'circular column'],
    fields: [
      CalcField.choice('shape', 'Section', options: const ['Rectangular', 'Circular'], initialOption: 'Rectangular'),
      const CalcField('nos', 'Number of columns', initial: 12, integer: true),
      const CalcField('a', 'Width / diameter', unit: 'mm', initial: 300),
      const CalcField('b', 'Depth (rectangular)', unit: 'mm', initial: 450, optional: true),
      const CalcField('h', 'Height', unit: 'm', initial: 3),
      CalcField.choice('grade', 'Grade', options: kConcreteMixes.keys.toList(), initialOption: 'M25 — 1:1:2'),
    ],
    run: (i) {
      final circular = i.c('shape', 'Rectangular') == 'Circular';
      final n = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      final a = i.n('a') / 1000, b = i.n('b') / 1000, h = i.n('h');
      if (a <= 0 || h <= 0 || (!circular && b <= 0)) {
        return const CalcResult.failed('Enter the section size and the height.');
      }
      final area = circular ? kPi * math.pow(a / 2, 2).toDouble() : a * b;
      final vol = area * h * n;
      final shutter = (circular ? kPi * a : 2 * (a + b)) * h * n;
      final mix = kConcreteMixes[i.c('grade', 'M25 — 1:1:2')] ?? const [1, 1, 2];
      return CalcResult([
        CalcRow('Concrete', '${q(vol, 3)} m³', note: '${q(Units.cumToCft(vol), 1)} cft', emphasis: true),
        CalcRow('Section area', '${q(area * 1e6, 0)} mm²'),
        CalcRow('Shuttering area', '${q(shutter, 2)} m²'),
        ..._mixRows(vol, mix),
      ]);
    },
  ),
  CalcDef(
    id: 'concrete_beam',
    name: 'Beam Concrete',
    group: CalcGroup.concrete,
    blurb: 'Beam volume, shuttering and cement for a run of identical beams.',
    formula: 'V = width × depth × length × number',
    tags: const ['beam', 'plinth beam', 'lintel', 'concrete', 'shuttering'],
    fields: [
      const CalcField('nos', 'Number of beams', initial: 6, integer: true),
      const CalcField('w', 'Width', unit: 'mm', initial: 230),
      const CalcField('d', 'Depth', unit: 'mm', initial: 450),
      const CalcField('len', 'Length', unit: 'm', initial: 4),
      CalcField.choice('grade', 'Grade', options: kConcreteMixes.keys.toList(), initialOption: 'M25 — 1:1:2'),
    ],
    run: (i) {
      final n = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      final w = i.n('w') / 1000, d = i.n('d') / 1000, len = i.n('len');
      if (w <= 0 || d <= 0 || len <= 0) return const CalcResult.failed('Enter width, depth and length.');
      final vol = w * d * len * n;
      final mix = kConcreteMixes[i.c('grade', 'M25 — 1:1:2')] ?? const [1, 1, 2];
      return CalcResult([
        CalcRow('Concrete', '${q(vol, 3)} m³', note: '${q(Units.cumToCft(vol), 1)} cft', emphasis: true),
        CalcRow('Total beam length', '${q(len * n, 2)} m'),
        CalcRow('Shuttering (2 sides + soffit)', '${q((2 * d + w) * len * n, 2)} m²'),
        ..._mixRows(vol, mix),
      ]);
    },
  ),
  CalcDef(
    id: 'concrete_slab',
    name: 'Slab Concrete',
    group: CalcGroup.concrete,
    blurb: 'Slab volume with shuttering, props and cement bags.',
    formula: 'V = area × thickness',
    tags: const ['slab', 'roof', 'rcc slab', 'thickness', 'centering', 'props'],
    fields: [
      const CalcField('l', 'Slab length', initial: 9),
      const CalcField('w', 'Slab width', initial: 6),
      const CalcField('t', 'Thickness', unit: 'mm', initial: 125),
      unitField(),
      CalcField.choice('grade', 'Grade', options: kConcreteMixes.keys.toList(), initialOption: 'M25 — 1:1:2'),
      const CalcField('rateCement', 'Cement rate per bag', unit: '₹', initial: 0, optional: true),
      const CalcField('rateSand', 'Sand rate per m³', unit: '₹', initial: 0, optional: true),
      const CalcField('rateAgg', 'Aggregate rate per m³', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final l = toMetres(i.n('l'), u), w = toMetres(i.n('w'), u);
      final t = i.n('t') / 1000;
      if (l <= 0 || w <= 0 || t <= 0) return const CalcResult.failed('Enter slab size and thickness.');
      final area = l * w;
      final vol = area * t;
      final mix = kConcreteMixes[i.c('grade', 'M25 — 1:1:2')] ?? const [1, 1, 2];
      final dry = vol * kConcreteDryFactor;
      final sum = mix[0] + mix[1] + mix[2];
      final bags = dry * mix[0] / sum * kCementDensity / kCementBagKg;
      return CalcResult([
        CalcRow('Concrete', '${q(vol, 3)} m³', note: '${q(Units.cumToCft(vol), 1)} cft', emphasis: true),
        CalcRow('Slab area', '${q(area, 2)} m² / ${q(Units.sqmToSqft(area), 1)} ft²'),
        CalcRow('Centering area', '${q(area, 2)} m²'),
        CalcRow('Props @ 1 per m²', '${(area).ceil()} nos'),
        ..._mixRows(vol, mix),
        CalcRow('Steel (thumb rule 80 kg/m³)', '${q(vol * 80, 1)} kg'),
        ..._costRows(i, bags: bags, sand: dry * mix[1] / sum, agg: dry * mix[2] / sum),
      ], note: 'Steel figure is a budgeting thumb rule only — use the bar schedule for ordering.');
    },
  ),
  CalcDef(
    id: 'mortar_mix',
    name: 'Mortar Quantity',
    group: CalcGroup.concrete,
    blurb: 'Cement and sand for a mortar volume, any ratio.',
    formula: 'Dry volume = wet × 1.33',
    tags: const ['mortar', 'masala', 'cement sand', '1:6', '1:4', 'bedding'],
    fields: [
      const CalcField('vol', 'Wet mortar volume', unit: 'm³', initial: 1),
      CalcField.choice('ratio', 'Cement : sand', options: kMortarMixes.keys.toList(), initialOption: '1:6'),
      const CalcField('rateCement', 'Cement rate per bag', unit: '₹', initial: 0, optional: true),
      const CalcField('rateSand', 'Sand rate per m³', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final v = i.n('vol');
      if (v <= 0) return const CalcResult.failed('Enter a mortar volume greater than zero.');
      final mix = kMortarMixes[i.c('ratio', '1:6')] ?? const [1, 6];
      final dry = v * kMortarDryFactor;
      final sum = mix[0] + mix[1];
      final bags = dry * mix[0] / sum * kCementDensity / kCementBagKg;
      final sand = dry * mix[1] / sum;
      return CalcResult([
        CalcRow('Cement', '${q(bags, 2)} bags', note: '${q(bags * kCementBagKg, 1)} kg', emphasis: true),
        CalcRow('Sand', '${q(sand, 3)} m³', note: '${q(Units.cumToCft(sand), 2)} cft'),
        CalcRow('Dry volume', '${q(dry, 3)} m³'),
        CalcRow('Water (approx.)', '${q(bags * kCementBagKg * 0.5, 1)} L'),
        ..._costRows(i, bags: bags, sand: sand),
      ]);
    },
  ),
  CalcDef(
    id: 'water_cement',
    name: 'Water–Cement Ratio',
    group: CalcGroup.concrete,
    blurb: 'Mixing water from cement weight, adjusted for aggregate moisture.',
    formula: 'water = w/c × cement weight',
    tags: const ['water cement ratio', 'w/c', 'mixing water', 'workability', 'slump'],
    fields: const [
      CalcField('bags', 'Cement bags', initial: 10),
      CalcField('wc', 'Water–cement ratio', initial: 0.45),
      CalcField('moisture', 'Free moisture in aggregate', unit: '%', initial: 0, optional: true),
      CalcField('aggKg', 'Total aggregate weight', unit: 'kg', initial: 0, optional: true),
    ],
    run: (i) {
      final bags = i.n('bags');
      final wc = i.n('wc');
      if (bags <= 0 || wc <= 0) return const CalcResult.failed('Enter cement bags and the w/c ratio.');
      final cementKg = bags * kCementBagKg;
      final total = cementKg * wc;
      final surplus = i.n('aggKg') * i.n('moisture') / 100;
      final add = (total - surplus).clamp(0, total);
      return CalcResult([
        CalcRow('Total water needed', '${q(total, 1)} L', emphasis: true),
        CalcRow('Cement weight', '${q(cementKg, 0)} kg'),
        if (surplus > 0) CalcRow('Water already in aggregate', '${q(surplus, 1)} L'),
        if (surplus > 0) CalcRow('Water to add at mixer', '${q(add, 1)} L'),
        CalcRow('Per bag', '${q(total / bags, 2)} L'),
      ], note: wc > 0.6
          ? 'w/c above 0.60 badly reduces strength — reduce water or add a plasticiser.'
          : 'Typical: 0.40–0.45 for RCC, 0.50–0.55 for PCC.');
    },
  ),
  CalcDef(
    id: 'cement_bags_area',
    name: 'Cement Bags per Area',
    group: CalcGroup.concrete,
    blurb: 'Quick bag count for slab, plaster, flooring or brickwork by area.',
    formula: 'bags = area × standard consumption',
    tags: const ['cement bags', 'consumption', 'per sqft', 'thumb rule', 'estimate'],
    fields: [
      const CalcField('area', 'Area', initial: 100),
      CalcField.choice('areaUnit', 'Area unit', options: const ['m²', 'ft²'], initialOption: 'm²'),
      CalcField.choice('work', 'Work type', options: const [
        'RCC slab 125 mm (M25)',
        'PCC 100 mm (1:4:8)',
        'Plaster 12 mm (1:6)',
        'Plaster 20 mm (1:6)',
        'Brickwork 230 mm (1:6)',
        'Flooring bed 25 mm (1:4)',
        'Tile adhesive bed',
      ], initialOption: 'RCC slab 125 mm (M25)'),
    ],
    run: (i) {
      final a = i.n('area');
      if (a <= 0) return const CalcResult.failed('Enter an area greater than zero.');
      final sqm = i.c('areaUnit', 'm²') == 'ft²' ? Units.sqftToSqm(a) : a;
      // bags per m² for each work type
      final perSqm = switch (i.c('work', 'RCC slab 125 mm (M25)')) {
        'RCC slab 125 mm (M25)' => 1.74,
        'PCC 100 mm (1:4:8)' => 0.63,
        'Plaster 12 mm (1:6)' => 0.093,
        'Plaster 20 mm (1:6)' => 0.155,
        'Brickwork 230 mm (1:6)' => 0.62,
        'Flooring bed 25 mm (1:4)' => 0.28,
        'Tile adhesive bed' => 0.10,
        _ => 1.0,
      };
      final bags = sqm * perSqm;
      return CalcResult([
        CalcRow('Cement', '${q(bags, 2)} bags', note: '${q(bags * kCementBagKg, 0)} kg', emphasis: true),
        CalcRow('Rounded order', '${bags.ceil()} bags'),
        CalcRow('Area', '${q(sqm, 2)} m² / ${q(Units.sqmToSqft(sqm), 1)} ft²'),
        CalcRow('Rate used', '${q(perSqm, 3)} bags per m²'),
      ], note: 'Thumb-rule consumption for budgeting. Use the detailed calculator before ordering.');
    },
  ),
  CalcDef(
    id: 'curing_water',
    name: 'Curing Water',
    group: CalcGroup.concrete,
    blurb: 'Water and tanker count for curing a surface over N days.',
    formula: 'litres = area × 5 L/m²/day × days',
    tags: const ['curing', 'water', 'tanker', 'ponding', 'days'],
    fields: const [
      CalcField('area', 'Surface area', unit: 'm²', initial: 200),
      CalcField('days', 'Curing days', initial: 14, integer: true),
      CalcField('rate', 'Water per m² per day', unit: 'L', initial: 5),
      CalcField('tanker', 'Tanker capacity', unit: 'L', initial: 5000, optional: true),
    ],
    run: (i) {
      final a = i.n('area'), d = i.n('days'), r = i.n('rate', 5);
      if (a <= 0 || d <= 0) return const CalcResult.failed('Enter the area and the number of curing days.');
      final litres = a * d * r;
      final cap = i.n('tanker', 5000) <= 0 ? 5000.0 : i.n('tanker', 5000);
      return CalcResult([
        CalcRow('Total water', '${q(litres, 0)} L', emphasis: true),
        CalcRow('In m³', '${q(litres / 1000, 2)} m³'),
        CalcRow('Per day', '${q(a * r, 0)} L'),
        CalcRow('Tankers of ${q(cap, 0)} L', '${(litres / cap).ceil()} nos'),
      ]);
    },
  ),
  CalcDef(
    id: 'ready_mix_compare',
    name: 'RMC vs Site Mix',
    group: CalcGroup.concrete,
    blurb: 'Compare a ready-mix rate against your own site-mix cost.',
    formula: 'site cost = materials + labour + plant, per m³',
    tags: const ['rmc', 'ready mix', 'site mix', 'compare', 'cost per cum', 'transit mixer'],
    fields: [
      const CalcField('vol', 'Concrete volume', unit: 'm³', initial: 50),
      CalcField.choice('grade', 'Grade', options: kConcreteMixes.keys.toList(), initialOption: 'M25 — 1:1:2'),
      const CalcField('rmcRate', 'RMC rate per m³', unit: '₹', initial: 5200),
      const CalcField('pumpCharge', 'Pumping / delivery per m³', unit: '₹', initial: 400, optional: true),
      const CalcField('rateCement', 'Cement rate per bag', unit: '₹', initial: 400),
      const CalcField('rateSand', 'Sand rate per m³', unit: '₹', initial: 1800),
      const CalcField('rateAgg', 'Aggregate rate per m³', unit: '₹', initial: 1400),
      const CalcField('labour', 'Labour + plant per m³', unit: '₹', initial: 700, optional: true),
    ],
    run: (i) {
      final v = i.n('vol');
      if (v <= 0) return const CalcResult.failed('Enter the concrete volume.');
      final mix = kConcreteMixes[i.c('grade', 'M25 — 1:1:2')] ?? const [1, 1, 2];
      final sum = mix[0] + mix[1] + mix[2];
      final dry = v * kConcreteDryFactor;
      final bags = dry * mix[0] / sum * kCementDensity / kCementBagKg;
      final sand = dry * mix[1] / sum;
      final agg = dry * mix[2] / sum;
      final siteMat = bags * i.n('rateCement') + sand * i.n('rateSand') + agg * i.n('rateAgg');
      final site = siteMat + v * i.n('labour');
      final rmc = v * (i.n('rmcRate') + i.n('pumpCharge'));
      final diff = site - rmc;
      return CalcResult([
        CalcRow(diff > 0 ? 'RMC is cheaper by' : 'Site mix is cheaper by', rs(diff.abs()), emphasis: true),
        CalcRow('Site mix total', rs(site), note: '${rs(site / v)} per m³'),
        CalcRow('RMC total', rs(rmc), note: '${rs(rmc / v)} per m³'),
        CalcRow('Site materials', rs(siteMat)),
        CalcRow('Site labour + plant', rs(v * i.n('labour'))),
        CalcRow('Cement needed (site mix)', '${q(bags, 1)} bags'),
        CalcRow('Transit mixers (6 m³)', '${(v / 6).ceil()} trips'),
      ], note: 'RMC also saves storage, wastage and testing effort — weigh that against the rate.');
    },
  ),
  CalcDef(
    id: 'concrete_strength',
    name: 'Cube Test Strength',
    group: CalcGroup.concrete,
    blurb: 'Compressive strength from a cube crushing load, with pass check.',
    formula: 'strength = load ÷ area',
    tags: const ['cube test', 'compressive strength', '7 day', '28 day', 'quality', 'n/mm2'],
    fields: [
      const CalcField('load', 'Crushing load', unit: 'kN', initial: 600),
      CalcField.choice('size', 'Cube size', options: const ['150 mm', '100 mm'], initialOption: '150 mm'),
      CalcField.choice('grade', 'Design grade', options: const ['M10', 'M15', 'M20', 'M25', 'M30', 'M35', 'M40'],
          initialOption: 'M25'),
      CalcField.choice('age', 'Age at test', options: const ['7 days', '14 days', '28 days'], initialOption: '28 days'),
    ],
    run: (i) {
      final load = i.n('load');
      if (load <= 0) return const CalcResult.failed('Enter the crushing load in kN.');
      final side = i.c('size', '150 mm') == '100 mm' ? 100.0 : 150.0;
      final area = side * side; // mm²
      final strength = load * 1000 / area; // N/mm²
      final fck = double.tryParse(i.c('grade', 'M25').replaceAll('M', '')) ?? 25;
      final expectFactor = switch (i.c('age', '28 days')) {
        '7 days' => 0.65,
        '14 days' => 0.90,
        _ => 1.0,
      };
      final target = fck * expectFactor;
      final ok = strength >= target;
      return CalcResult([
        CalcRow('Compressive strength', '${q(strength, 2)} N/mm²', emphasis: true),
        CalcRow('In kg/cm²', q(strength / 0.0980665, 1)),
        CalcRow('Cube area', '${q(area, 0)} mm²'),
        CalcRow('Expected at ${i.c('age', '28 days')}', '${q(target, 2)} N/mm²',
            note: '${q(expectFactor * 100, 0)}% of ${i.c('grade', 'M25')}'),
        CalcRow('Result', ok ? 'PASS' : 'BELOW TARGET',
            note: ok ? 'Meets the expected strength' : 'Retest / review the mix and curing'),
      ], note: 'Average of three cubes decides acceptance under IS 456.');
    },
  ),
];
