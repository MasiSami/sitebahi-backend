/// Steel, reinforcement and bar-bending calculators.
library;

import 'dart:math' as math;

import 'catalog.dart';

/// Standard TMT bar diameters used on Indian sites.
const List<String> _dias = ['6', '8', '10', '12', '16', '20', '25', '28', '32', '36', '40'];

/// Nominal length of one bar as supplied.
const double _stockLength = 12.0;

final List<CalcDef> calcDefsSteel = [
  CalcDef(
    id: 'steel_bar_weight',
    name: 'Bar Weight',
    group: CalcGroup.steel,
    blurb: 'Weight of round bars from diameter, length and number.',
    formula: 'kg/m = d² ÷ 162   (d in mm)',
    tags: const ['steel', 'tmt', 'bar weight', 'd2/162', 'kg per metre', 'rod'],
    fields: [
      CalcField.choice('dia', 'Bar diameter', options: _dias, initialOption: '12'),
      const CalcField('len', 'Length of one bar', unit: 'm', initial: 12),
      const CalcField('nos', 'Number of bars', initial: 10, integer: true),
      const CalcField('rate', 'Steel rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final dia = double.tryParse(i.c('dia', '12')) ?? 12;
      final len = i.n('len');
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (len <= 0) return const CalcResult.failed('Enter the bar length.');
      final perM = barKgPerM(dia);
      final total = perM * len * nos;
      final rate = i.n('rate');
      return CalcResult([
        CalcRow('Total weight', '${q(total, 2)} kg', note: '${q(total / 1000, 4)} tonne', emphasis: true),
        CalcRow('Weight per metre', '${q(perM, 4)} kg/m'),
        CalcRow('Weight per bar', '${q(perM * len, 3)} kg'),
        CalcRow('Total length', '${q(len * nos, 2)} m'),
        if (rate > 0) CalcRow('Cost', rs(total * rate), note: '${q(total, 2)} kg × ${rs(rate)}'),
      ]);
    },
  ),
  CalcDef(
    id: 'steel_weight_from_kg',
    name: 'Steel Weight ⇄ Length',
    group: CalcGroup.steel,
    blurb: 'How many metres and how many 12 m bars a given weight buys.',
    formula: 'length = weight ÷ (d² ÷ 162)',
    tags: const ['steel', 'tonne', 'how many bars', 'bundle', 'length from weight'],
    fields: [
      const CalcField('kg', 'Weight available', unit: 'kg', initial: 1000),
      CalcField.choice('dia', 'Bar diameter', options: _dias, initialOption: '10'),
      const CalcField('stock', 'Supplied bar length', unit: 'm', initial: 12),
    ],
    run: (i) {
      final kg = i.n('kg');
      final dia = double.tryParse(i.c('dia', '10')) ?? 10;
      final stock = i.n('stock', _stockLength) <= 0 ? _stockLength : i.n('stock', _stockLength);
      if (kg <= 0) return const CalcResult.failed('Enter a weight greater than zero.');
      final perM = barKgPerM(dia);
      final metres = kg / perM;
      return CalcResult([
        CalcRow('Total length', '${q(metres, 2)} m', emphasis: true),
        CalcRow('Number of ${q(stock)} m bars', q(metres / stock, 2)),
        CalcRow('Full bars', '${(metres / stock).floor()} nos'),
        CalcRow('Weight per bar', '${q(perM * stock, 3)} kg'),
        CalcRow('Weight per metre', '${q(perM, 4)} kg/m'),
      ]);
    },
  ),
  CalcDef(
    id: 'steel_bbs_bar',
    name: 'Cutting Length (BBS)',
    group: CalcGroup.steel,
    blurb: 'Cutting length of a bar with bends and hooks, bend deductions applied.',
    formula: 'cutting = clear span − 2×cover + hooks + bends − bend deductions',
    tags: const ['bbs', 'bar bending schedule', 'cutting length', 'hook', 'bend deduction', 'crank'],
    fields: [
      CalcField.choice('dia', 'Bar diameter', options: _dias, initialOption: '12'),
      const CalcField('span', 'Member length (c/c or clear)', unit: 'mm', initial: 4000),
      const CalcField('cover', 'Cover each end', unit: 'mm', initial: 25),
      const CalcField('bend90', 'Number of 90° bends', initial: 2, integer: true, optional: true),
      const CalcField('bend45', 'Number of 45° bends', initial: 0, integer: true, optional: true),
      const CalcField('hookLen', 'Hook length each (0 = none)', unit: 'mm', initial: 0, optional: true),
      const CalcField('extra', 'Extra length (crank / development)', unit: 'mm', initial: 0, optional: true),
      const CalcField('nos', 'Number of bars', initial: 1, integer: true),
    ],
    run: (i) {
      final dia = double.tryParse(i.c('dia', '12')) ?? 12;
      final span = i.n('span');
      if (span <= 0) return const CalcResult.failed('Enter the member length.');
      final clear = span - 2 * i.n('cover');
      final n90 = i.n('bend90'), n45 = i.n('bend45');
      // IS bend deductions: 2d per 90°, 1d per 45°.
      final deduct = n90 * 2 * dia + n45 * dia;
      final hooks = i.n('hookLen') > 0 ? 2 * i.n('hookLen') : 0.0;
      final cutting = clear + hooks + i.n('extra') - deduct;
      if (cutting <= 0) return const CalcResult.failed('Cutting length works out to zero — check the inputs.');
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      final weight = barKgPerM(dia) * cutting / 1000 * nos;
      return CalcResult([
        CalcRow('Cutting length', '${q(cutting, 0)} mm', note: '${q(cutting / 1000, 3)} m', emphasis: true),
        CalcRow('Clear length after cover', '${q(clear, 0)} mm'),
        if (hooks > 0) CalcRow('Hooks added', '${q(hooks, 0)} mm', note: 'standard hook = 9d = ${q(9 * dia, 0)} mm'),
        CalcRow('Bend deduction', '−${q(deduct, 0)} mm', note: '2d per 90°, 1d per 45°'),
        CalcRow('Total weight (${nos.toStringAsFixed(0)} bars)', '${q(weight, 3)} kg'),
        CalcRow('12 m bars needed', '${(cutting * nos / 1000 / _stockLength).ceil()} nos'),
      ]);
    },
  ),
  CalcDef(
    id: 'steel_stirrup',
    name: 'Stirrup / Ring Schedule',
    group: CalcGroup.steel,
    blurb: 'Number of stirrups, cutting length per ring and total weight.',
    formula: 'ring = 2(a+b) + hooks − bend deductions',
    tags: const ['stirrup', 'ring', 'tie', 'links', 'spacing', 'bbs', 'column ties'],
    fields: [
      CalcField.choice('dia', 'Stirrup diameter', options: const ['6', '8', '10', '12'], initialOption: '8'),
      const CalcField('w', 'Member width', unit: 'mm', initial: 230),
      const CalcField('d', 'Member depth', unit: 'mm', initial: 450),
      const CalcField('cover', 'Clear cover', unit: 'mm', initial: 25),
      const CalcField('len', 'Member length', unit: 'mm', initial: 4000),
      const CalcField('spacing', 'Stirrup spacing c/c', unit: 'mm', initial: 150),
      const CalcField('nos', 'Number of members', initial: 1, integer: true),
      const CalcField('rate', 'Steel rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final dia = double.tryParse(i.c('dia', '8')) ?? 8;
      final a = i.n('w') - 2 * i.n('cover');
      final b = i.n('d') - 2 * i.n('cover');
      final len = i.n('len'), sp = i.n('spacing');
      if (a <= 0 || b <= 0) return const CalcResult.failed('Cover is larger than the section — check the inputs.');
      if (len <= 0 || sp <= 0) return const CalcResult.failed('Enter the member length and stirrup spacing.');
      // 2 hooks of 9d, deduct 3×2d for 90° bends + 2×3d for the 135° hook bends.
      final ring = 2 * (a + b) + 2 * (9 * dia) - (3 * 2 * dia + 2 * 3 * dia);
      final count = (len / sp).floor() + 1;
      final members = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      final totalCount = count * members;
      final weight = barKgPerM(dia) * ring / 1000 * totalCount;
      final rate = i.n('rate');
      return CalcResult([
        CalcRow('Stirrups per member', '$count nos', emphasis: true),
        CalcRow('Cutting length per ring', '${q(ring, 0)} mm', note: '${q(ring / 1000, 3)} m'),
        CalcRow('Total stirrups', '${totalCount.toStringAsFixed(0)} nos'),
        CalcRow('Total weight', '${q(weight, 2)} kg'),
        CalcRow('Total length of ${q(dia, 0)} mm bar', '${q(ring / 1000 * totalCount, 2)} m'),
        CalcRow('12 m bars needed', '${(ring / 1000 * totalCount / _stockLength).ceil()} nos'),
        if (rate > 0) CalcRow('Cost', rs(weight * rate)),
      ], note: 'Includes 2 hooks of 9d and standard bend deductions.');
    },
  ),
  CalcDef(
    id: 'steel_lap_dev',
    name: 'Lap & Development Length',
    group: CalcGroup.steel,
    blurb: 'Ld and lap length for a bar grade / concrete grade combination.',
    formula: 'Ld = φ σs ÷ (4 τbd)',
    tags: const ['lap length', 'development length', 'ld', 'anchorage', 'splice', '50d', 'is 456'],
    fields: [
      CalcField.choice('dia', 'Bar diameter', options: _dias, initialOption: '16'),
      CalcField.choice('grade', 'Concrete grade', options: const ['M15', 'M20', 'M25', 'M30', 'M35', 'M40'],
          initialOption: 'M25'),
      CalcField.choice('steel', 'Steel grade', options: const ['Fe415', 'Fe500', 'Fe550'], initialOption: 'Fe500'),
      CalcField.choice('zone', 'Bar in', options: const ['Tension', 'Compression'], initialOption: 'Tension'),
    ],
    run: (i) {
      final dia = double.tryParse(i.c('dia', '16')) ?? 16;
      // IS 456 Table: design bond stress for plain bars, ×1.6 for deformed.
      final tbdPlain = switch (i.c('grade', 'M25')) {
        'M15' => 1.0,
        'M20' => 1.2,
        'M25' => 1.4,
        'M30' => 1.5,
        'M35' => 1.7,
        'M40' => 1.9,
        _ => 1.4,
      };
      final fy = switch (i.c('steel', 'Fe500')) {
        'Fe415' => 415.0,
        'Fe550' => 550.0,
        _ => 500.0,
      };
      final compression = i.c('zone', 'Tension') == 'Compression';
      // Compression bond is 25% higher than tension bond.
      final tbd = tbdPlain * 1.6 * (compression ? 1.25 : 1.0);
      final sigma = 0.87 * fy;
      final ld = dia * sigma / (4 * tbd);
      return CalcResult([
        CalcRow('Development length Ld', '${q(ld, 0)} mm', note: '${q(ld / dia, 1)}d', emphasis: true),
        CalcRow('Lap length (tension)', '${q(ld, 0)} mm', note: 'not less than 30d = ${q(30 * dia, 0)} mm'),
        CalcRow('Lap length (compression)', '${q(dia * sigma / (4 * tbdPlain * 1.6 * 1.25), 0)} mm',
            note: 'not less than 24d = ${q(24 * dia, 0)} mm'),
        CalcRow('Design bond stress τbd', '${q(tbd, 3)} N/mm²', note: 'deformed bar factor 1.6 applied'),
        CalcRow('σs = 0.87 fy', '${q(sigma, 1)} N/mm²'),
        CalcRow('Practical site value', '${q(math.max(ld, 50 * dia), 0)} mm', note: '50d rule of thumb'),
      ], note: 'Stagger laps; do not lap more than 50% of bars at one section.');
    },
  ),
  CalcDef(
    id: 'steel_slab_mesh',
    name: 'Slab Reinforcement',
    group: CalcGroup.steel,
    blurb: 'Bar count, length and weight for a two-way slab mesh, both layers.',
    formula: 'bars = span ÷ spacing + 1, per direction per layer',
    tags: const ['slab steel', 'mesh', 'distribution bars', 'main bars', 'spacing', 'two way'],
    fields: [
      const CalcField('l', 'Slab length (long span)', unit: 'm', initial: 6),
      const CalcField('w', 'Slab width (short span)', unit: 'm', initial: 4),
      const CalcField('cover', 'Clear cover', unit: 'mm', initial: 25),
      CalcField.choice('mainDia', 'Main bar dia (short span)', options: _dias, initialOption: '10'),
      const CalcField('mainSp', 'Main bar spacing', unit: 'mm', initial: 150),
      CalcField.choice('distDia', 'Distribution bar dia', options: _dias, initialOption: '8'),
      const CalcField('distSp', 'Distribution spacing', unit: 'mm', initial: 200),
      CalcField.choice('layers', 'Layers', options: const ['1 (single mesh)', '2 (top + bottom)'],
          initialOption: '1 (single mesh)'),
      const CalcField('rate', 'Steel rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final l = i.n('l'), w = i.n('w');
      final mainSp = i.n('mainSp'), distSp = i.n('distSp');
      if (l <= 0 || w <= 0) return const CalcResult.failed('Enter both slab spans.');
      if (mainSp <= 0 || distSp <= 0) return const CalcResult.failed('Enter both bar spacings.');
      final cover = i.n('cover') / 1000;
      final mainDia = double.tryParse(i.c('mainDia', '10')) ?? 10;
      final distDia = double.tryParse(i.c('distDia', '8')) ?? 8;
      final layers = i.c('layers', '1 (single mesh)').startsWith('2') ? 2 : 1;

      // Main bars run along the short span, spaced along the long span.
      final mainCount = (l / (mainSp / 1000)).floor() + 1;
      final distCount = (w / (distSp / 1000)).floor() + 1;
      final mainLen = w - 2 * cover + 2 * (0.009 * mainDia); // + standard hooks 9d each end
      final distLen = l - 2 * cover + 2 * (0.009 * distDia);
      final mainTotal = mainLen * mainCount * layers;
      final distTotal = distLen * distCount * layers;
      final mainKg = barKgPerM(mainDia) * mainTotal;
      final distKg = barKgPerM(distDia) * distTotal;
      final kg = mainKg + distKg;
      final rate = i.n('rate');
      return CalcResult([
        CalcRow('Total steel', '${q(kg, 2)} kg', note: '${q(kg / 1000, 4)} tonne', emphasis: true),
        CalcRow('Main bars ${q(mainDia, 0)} mm', '$mainCount nos × $layers layer(s)',
            note: '${q(mainLen, 3)} m each, ${q(mainKg, 2)} kg'),
        CalcRow('Distribution ${q(distDia, 0)} mm', '$distCount nos × $layers layer(s)',
            note: '${q(distLen, 3)} m each, ${q(distKg, 2)} kg'),
        CalcRow('Total bar length', '${q(mainTotal + distTotal, 2)} m'),
        CalcRow('12 m bars — main', '${(mainTotal / _stockLength).ceil()} nos'),
        CalcRow('12 m bars — distribution', '${(distTotal / _stockLength).ceil()} nos'),
        CalcRow('Steel per m² of slab', '${q(kg / (l * w), 2)} kg/m²'),
        if (rate > 0) CalcRow('Cost', rs(kg * rate)),
      ], note: 'Hooks of 9d added at both ends of every bar. Add chairs and extra top steel separately.');
    },
  ),
  CalcDef(
    id: 'steel_column_cage',
    name: 'Column Cage Steel',
    group: CalcGroup.steel,
    blurb: 'Main bars plus ties for a column, including lap allowance.',
    formula: 'main steel = nos × (height + lap) × d²/162',
    tags: const ['column steel', 'cage', 'vertical bars', 'ties', 'lap', 'bbs'],
    fields: [
      const CalcField('cols', 'Number of columns', initial: 12, integer: true),
      const CalcField('h', 'Column height', unit: 'm', initial: 3),
      CalcField.choice('mainDia', 'Main bar dia', options: _dias, initialOption: '16'),
      const CalcField('mainNos', 'Main bars per column', initial: 6, integer: true),
      const CalcField('lap', 'Lap allowance per bar', unit: 'd', initial: 50, optional: true),
      const CalcField('w', 'Column width', unit: 'mm', initial: 300),
      const CalcField('d', 'Column depth', unit: 'mm', initial: 450),
      const CalcField('cover', 'Clear cover', unit: 'mm', initial: 40),
      CalcField.choice('tieDia', 'Tie dia', options: const ['6', '8', '10'], initialOption: '8'),
      const CalcField('tieSp', 'Tie spacing', unit: 'mm', initial: 150),
      const CalcField('rate', 'Steel rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final cols = i.n('cols', 1) <= 0 ? 1.0 : i.n('cols', 1);
      final h = i.n('h');
      final mainDia = double.tryParse(i.c('mainDia', '16')) ?? 16;
      final mainNos = i.n('mainNos');
      if (h <= 0 || mainNos <= 0) return const CalcResult.failed('Enter the column height and main bar count.');
      final lapM = i.n('lap') * mainDia / 1000;
      final mainLen = (h + lapM) * mainNos * cols;
      final mainKg = barKgPerM(mainDia) * mainLen;

      final tieDia = double.tryParse(i.c('tieDia', '8')) ?? 8;
      final a = i.n('w') - 2 * i.n('cover');
      final b = i.n('d') - 2 * i.n('cover');
      final tieSp = i.n('tieSp');
      var tieKg = 0.0, tieCount = 0.0, ringLen = 0.0;
      if (a > 0 && b > 0 && tieSp > 0) {
        ringLen = 2 * (a + b) + 2 * (9 * tieDia) - (3 * 2 * tieDia + 2 * 3 * tieDia);
        tieCount = ((h * 1000 / tieSp).floor() + 1) * cols;
        tieKg = barKgPerM(tieDia) * ringLen / 1000 * tieCount;
      }
      final kg = mainKg + tieKg;
      final rate = i.n('rate');
      return CalcResult([
        CalcRow('Total steel', '${q(kg, 2)} kg', note: '${q(kg / 1000, 4)} tonne', emphasis: true),
        CalcRow('Main bars ${q(mainDia, 0)} mm', '${q(mainLen, 2)} m', note: '${q(mainKg, 2)} kg'),
        CalcRow('Bar length per column', '${q(h + lapM, 3)} m', note: 'includes ${q(i.n('lap'), 0)}d lap'),
        if (tieKg > 0) CalcRow('Ties ${q(tieDia, 0)} mm', '${tieCount.toStringAsFixed(0)} nos',
            note: '${q(ringLen, 0)} mm each, ${q(tieKg, 2)} kg'),
        CalcRow('Steel per column', '${q(kg / cols, 2)} kg'),
        CalcRow('12 m bars — main', '${(mainLen / _stockLength).ceil()} nos'),
        if (rate > 0) CalcRow('Cost', rs(kg * rate)),
      ]);
    },
  ),
  CalcDef(
    id: 'steel_thumb_rule',
    name: 'Steel by Thumb Rule',
    group: CalcGroup.steel,
    blurb: 'Budget-stage steel weight from concrete volume, per member type.',
    formula: 'steel = concrete volume × kg per m³',
    tags: const ['thumb rule', 'steel estimate', 'kg per cum', 'budget', 'percentage of steel'],
    fields: [
      const CalcField('vol', 'Concrete volume', unit: 'm³', initial: 10),
      CalcField.choice('member', 'Member', options: const [
        'Footing (60–80)',
        'Column (150–200)',
        'Beam (140–180)',
        'Slab (70–90)',
        'Retaining wall (90–120)',
        'Raft (80–120)',
        'Staircase (80–100)',
        'Lintel (70–100)',
      ], initialOption: 'Slab (70–90)'),
      const CalcField('rate', 'Steel rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final v = i.n('vol');
      if (v <= 0) return const CalcResult.failed('Enter a concrete volume greater than zero.');
      final band = switch (i.c('member', 'Slab (70–90)')) {
        'Footing (60–80)' => [60.0, 80.0],
        'Column (150–200)' => [150.0, 200.0],
        'Beam (140–180)' => [140.0, 180.0],
        'Retaining wall (90–120)' => [90.0, 120.0],
        'Raft (80–120)' => [80.0, 120.0],
        'Staircase (80–100)' => [80.0, 100.0],
        'Lintel (70–100)' => [70.0, 100.0],
        _ => [70.0, 90.0],
      };
      final lo = v * band[0], hi = v * band[1];
      final mid = (lo + hi) / 2;
      final rate = i.n('rate');
      return CalcResult([
        CalcRow('Steel (mid estimate)', '${q(mid, 1)} kg', note: '${q(mid / 1000, 3)} tonne', emphasis: true),
        CalcRow('Range', '${q(lo, 1)} – ${q(hi, 1)} kg'),
        CalcRow('Rate used', '${q(band[0], 0)}–${q(band[1], 0)} kg per m³'),
        CalcRow('Steel as % of volume', '${q(mid / (v * 7850) * 100, 2)}%'),
        if (rate > 0) CalcRow('Budget cost', rs(mid * rate), note: '${rs(lo * rate)} – ${rs(hi * rate)}'),
      ], note: 'For budgeting only. Order against the bar bending schedule.');
    },
  ),
  CalcDef(
    id: 'steel_section_weight',
    name: 'Structural Steel Weight',
    group: CalcGroup.steel,
    blurb: 'Plate, flat, angle, square and round section weights from size.',
    formula: 'weight = volume × 7850 kg/m³',
    tags: const ['structural steel', 'plate', 'angle', 'flat', 'ms', 'fabrication', 'section weight'],
    fields: [
      CalcField.choice('shape', 'Section', options: const [
        'Plate / flat',
        'Square bar',
        'Round bar',
        'Equal angle',
        'Square hollow tube',
        'Round pipe',
      ], initialOption: 'Plate / flat'),
      const CalcField('a', 'Width / side / OD', unit: 'mm', initial: 100),
      const CalcField('b', 'Thickness / dia', unit: 'mm', initial: 8),
      const CalcField('len', 'Length', unit: 'm', initial: 6),
      const CalcField('nos', 'Number of pieces', initial: 1, integer: true),
      const CalcField('rate', 'Rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final shape = i.c('shape', 'Plate / flat');
      final a = i.n('a') / 1000, b = i.n('b') / 1000, len = i.n('len');
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (a <= 0 || len <= 0) return const CalcResult.failed('Enter the section size and length.');
      // Inner dimension can never go negative, whatever thickness is typed.
      final inner = math.max(a - 2 * b, 0.0);
      final double areaM2 = switch (shape) {
        'Plate / flat' => a * b,
        'Square bar' => a * a,
        'Round bar' => kPi * a * a / 4,
        'Equal angle' => (2 * a - b) * b,
        'Square hollow tube' => a * a - inner * inner,
        'Round pipe' => kPi * (a * a - inner * inner) / 4,
        _ => a * b,
      };
      if (areaM2 <= 0) return const CalcResult.failed('Thickness is too large for this section size.');
      final perM = areaM2 * 7850;
      final total = perM * len * nos;
      final rate = i.n('rate');
      return CalcResult([
        CalcRow('Total weight', '${q(total, 2)} kg', note: '${q(total / 1000, 4)} tonne', emphasis: true),
        CalcRow('Weight per metre', '${q(perM, 3)} kg/m'),
        CalcRow('Weight per piece', '${q(perM * len, 2)} kg'),
        CalcRow('Cross-section area', '${q(areaM2 * 1e6, 1)} mm²'),
        if (rate > 0) CalcRow('Cost', rs(total * rate)),
      ], note: 'Density taken as 7850 kg/m³ for mild steel.');
    },
  ),
  CalcDef(
    id: 'steel_wire_mesh',
    name: 'Welded Wire Mesh',
    group: CalcGroup.steel,
    blurb: 'Mesh weight and sheet count for a floor or wall area.',
    formula: 'weight = (wires both ways) × length × d²/162',
    tags: const ['wire mesh', 'welded mesh', 'flooring mesh', 'chicken mesh', 'sheet'],
    fields: [
      const CalcField('area', 'Area to cover', unit: 'm²', initial: 100),
      CalcField.choice('dia', 'Wire diameter', options: const ['3', '4', '5', '6', '8', '10'], initialOption: '6'),
      const CalcField('spacing', 'Mesh spacing (both ways)', unit: 'mm', initial: 150),
      const CalcField('lap', 'Lap wastage', unit: '%', initial: 8, optional: true),
      const CalcField('rate', 'Rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final area = i.n('area');
      final sp = i.n('spacing');
      if (area <= 0 || sp <= 0) return const CalcResult.failed('Enter the area and the mesh spacing.');
      final dia = double.tryParse(i.c('dia', '6')) ?? 6;
      // Per m²: 1/spacing wires each way, each 1 m long.
      final metresPerSqm = 2 * (1 / (sp / 1000));
      final gross = area * (1 + i.n('lap') / 100);
      final kg = metresPerSqm * gross * barKgPerM(dia);
      final rate = i.n('rate');
      return CalcResult([
        CalcRow('Mesh weight', '${q(kg, 2)} kg', emphasis: true),
        CalcRow('Wire length', '${q(metresPerSqm * gross, 1)} m'),
        CalcRow('Per m²', '${q(kg / gross, 3)} kg/m²'),
        CalcRow('Area with lap', '${q(gross, 2)} m²'),
        if (rate > 0) CalcRow('Cost', rs(kg * rate)),
      ]);
    },
  ),
  CalcDef(
    id: 'steel_binding_wire',
    name: 'Binding Wire',
    group: CalcGroup.steel,
    blurb: 'Binding wire from the reinforcement weight it has to tie.',
    formula: '≈ 9–13 kg per tonne of steel',
    tags: const ['binding wire', 'tar', 'per tonne', 'consumable'],
    fields: [
      const CalcField('kg', 'Reinforcement weight', unit: 'kg', initial: 1000),
      CalcField.choice('member', 'Work type', options: const [
        'Slab / mesh (9 kg/t)',
        'Beam / column (12 kg/t)',
        'Heavy congested (15 kg/t)',
      ], initialOption: 'Slab / mesh (9 kg/t)'),
      const CalcField('rate', 'Binding wire rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final kg = i.n('kg');
      if (kg <= 0) return const CalcResult.failed('Enter the reinforcement weight.');
      final perT = switch (i.c('member', 'Slab / mesh (9 kg/t)')) {
        'Beam / column (12 kg/t)' => 12.0,
        'Heavy congested (15 kg/t)' => 15.0,
        _ => 9.0,
      };
      final wire = kg / 1000 * perT;
      final rate = i.n('rate');
      return CalcResult([
        CalcRow('Binding wire', '${q(wire, 2)} kg', emphasis: true),
        CalcRow('Rate used', '${q(perT, 0)} kg per tonne'),
        CalcRow('Steel', '${q(kg / 1000, 3)} tonne'),
        if (rate > 0) CalcRow('Cost', rs(wire * rate)),
      ]);
    },
  ),
];
