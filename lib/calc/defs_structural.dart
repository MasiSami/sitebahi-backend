/// Structural and high-level engineering calculators.
///
/// These are preliminary design aids. Every result carries a note saying so —
/// nothing here replaces a qualified structural engineer's stamped design.
library;

import 'dart:math' as math;

import 'catalog.dart';

const String _preliminary =
    'Preliminary sizing only — a qualified structural engineer must verify and stamp the final design.';

final List<CalcDef> calcDefsStructural = [
  CalcDef(
    id: 'beam_udl',
    name: 'Beam Moment & Shear (UDL)',
    group: CalcGroup.structural,
    blurb: 'Bending moment, shear and deflection for a uniformly loaded beam.',
    formula: 'Simply supported: M = wL²/8, V = wL/2',
    tags: const ['beam', 'bending moment', 'shear', 'udl', 'simply supported', 'cantilever', 'deflection'],
    fields: [
      const CalcField('w', 'Uniform load', unit: 'kN/m', initial: 25),
      const CalcField('span', 'Effective span', unit: 'm', initial: 5),
      CalcField.choice('support', 'Support condition', options: const [
        'Simply supported',
        'Both ends fixed',
        'Cantilever',
        'One end fixed, one simple',
      ], initialOption: 'Simply supported'),
      const CalcField('point', 'Extra central point load', unit: 'kN', initial: 0, optional: true),
    ],
    run: (i) {
      final w = i.n('w'), l = i.n('span');
      if (w <= 0 || l <= 0) return const CalcResult.failed('Enter the load and the span.');
      final p = i.n('point');
      final sup = i.c('support', 'Simply supported');
      // moment coefficient (mid / support), shear coefficient, deflection coefficient
      final (mMid, mSup, vc, dc) = switch (sup) {
        'Both ends fixed' => (1 / 24, 1 / 12, 0.5, 1 / 384),
        'Cantilever' => (0.0, 0.5, 1.0, 1 / 8),
        'One end fixed, one simple' => (9 / 128, 1 / 8, 0.625, 1 / 185),
        _ => (1 / 8, 0.0, 0.5, 5 / 384),
      };
      final mUdl = mMid * w * l * l;
      final mSupport = mSup * w * l * l;
      final pointM = switch (sup) {
        'Cantilever' => p * l,
        'Both ends fixed' => p * l / 8,
        _ => p * l / 4,
      };
      final shear = vc * w * l + (sup == 'Cantilever' ? p : p / 2);
      final total = w * l + p;
      return CalcResult([
        CalcRow('Design moment', '${q(math.max(mUdl + pointM, mSupport), 3)} kN·m', emphasis: true),
        if (mUdl > 0) CalcRow('Span moment (UDL)', '${q(mUdl, 3)} kN·m'),
        if (mSupport > 0) CalcRow('Support moment', '${q(mSupport, 3)} kN·m'),
        if (p > 0) CalcRow('Moment from point load', '${q(pointM, 3)} kN·m'),
        CalcRow('Maximum shear', '${q(shear, 3)} kN'),
        CalcRow('Total load on beam', '${q(total, 2)} kN', note: '${q(total / 9.81, 2)} tonne'),
        CalcRow('Reaction each support', '${q(sup == 'Cantilever' ? total : total / 2, 3)} kN'),
        CalcRow('Deflection coefficient', 'wL⁴ × ${q(dc, 5)} / EI'),
      ], note: _preliminary);
    },
  ),
  CalcDef(
    id: 'beam_depth',
    name: 'Beam / Slab Depth (span-depth)',
    group: CalcGroup.structural,
    blurb: 'First-cut depth from the IS 456 span-to-effective-depth limits.',
    formula: 'span / d ≤ 7 (cantilever), 20 (simple), 26 (continuous)',
    tags: const ['depth', 'span depth ratio', 'is 456', 'sizing', 'slab thickness', 'beam depth', 'deflection'],
    fields: [
      const CalcField('span', 'Effective span', unit: 'm', initial: 5),
      CalcField.choice('member', 'Member', options: const [
        'Beam — simply supported',
        'Beam — continuous',
        'Beam — cantilever',
        'Slab — one way simple',
        'Slab — one way continuous',
        'Slab — two way',
        'Slab — cantilever',
      ], initialOption: 'Beam — simply supported'),
      const CalcField('cover', 'Clear cover', unit: 'mm', initial: 25),
      const CalcField('barDia', 'Main bar diameter', unit: 'mm', initial: 16),
    ],
    run: (i) {
      final l = i.n('span');
      if (l <= 0) return const CalcResult.failed('Enter the effective span.');
      final ratio = switch (i.c('member', 'Beam — simply supported')) {
        'Beam — continuous' => 26.0,
        'Beam — cantilever' => 7.0,
        'Slab — one way simple' => 28.0,
        'Slab — one way continuous' => 32.0,
        'Slab — two way' => 35.0,
        'Slab — cantilever' => 10.0,
        _ => 20.0,
      };
      final d = l * 1000 / ratio;
      final overall = d + i.n('cover') + i.n('barDia') / 2;
      final round = (overall / 25).ceil() * 25;
      final slab = i.c('member', '').startsWith('Slab');
      return CalcResult([
        CalcRow('Overall depth', '$round mm', note: 'rounded up to 25 mm', emphasis: true),
        CalcRow('Effective depth required', '${q(d, 1)} mm', note: 'span/d limit = ${q(ratio)}'),
        CalcRow('Cover + half bar', '${q(i.n('cover') + i.n('barDia') / 2, 1)} mm'),
        if (!slab) CalcRow('Suggested width', '${((round / 1.75) / 25).ceil() * 25} mm', note: 'D/b ≈ 1.5–2'),
        if (slab) CalcRow('Self weight', '${q(round / 1000 * 25, 2)} kN/m²', note: 'RCC at 25 kN/m³'),
        if (!slab) CalcRow('Self weight', '${q(round / 1000 * ((round / 1.75) / 1000) * 25, 3)} kN/m'),
      ], note: '$_preliminary Modification factors for tension/compression steel can relax these limits.');
    },
  ),
  CalcDef(
    id: 'column_capacity',
    name: 'Column Axial Capacity',
    group: CalcGroup.structural,
    blurb: 'Short-column axial load capacity, and the load it can carry per floor.',
    formula: 'Pu = 0.4 fck Ac + 0.67 fy Asc  (IS 456 Cl. 39.3)',
    tags: const ['column', 'axial load', 'capacity', 'is 456', 'short column', 'pu', 'steel percentage'],
    fields: [
      const CalcField('b', 'Width', unit: 'mm', initial: 300),
      const CalcField('d', 'Depth', unit: 'mm', initial: 450),
      CalcField.choice('grade', 'Concrete grade', options: const ['M20', 'M25', 'M30', 'M35', 'M40'],
          initialOption: 'M25'),
      CalcField.choice('steel', 'Steel grade', options: const ['Fe415', 'Fe500'], initialOption: 'Fe500'),
      const CalcField('barDia', 'Main bar diameter', unit: 'mm', initial: 16),
      const CalcField('barNos', 'Number of bars', initial: 6, integer: true),
      const CalcField('height', 'Unsupported height', unit: 'm', initial: 3, optional: true),
    ],
    run: (i) {
      final b = i.n('b'), d = i.n('d');
      if (b <= 0 || d <= 0) return const CalcResult.failed('Enter the column width and depth.');
      final fck = double.tryParse(i.c('grade', 'M25').replaceAll('M', '')) ?? 25;
      final fy = double.tryParse(i.c('steel', 'Fe500').replaceAll('Fe', '')) ?? 500;
      final dia = i.n('barDia'), nos = i.n('barNos');
      final asc = kPi * dia * dia / 4 * nos;
      final ag = b * d;
      if (asc >= ag) return const CalcResult.failed('The bars do not fit in this section — check the inputs.');
      final ac = ag - asc;
      final pu = (0.4 * fck * ac + 0.67 * fy * asc) / 1000; // kN
      final service = pu / 1.5;
      final pct = asc / ag * 100;
      final h = i.n('height');
      final slender = h > 0 ? h * 1000 / math.min(b, d) : 0.0;
      return CalcResult([
        CalcRow('Ultimate capacity Pu', '${q(pu, 1)} kN', note: '${q(pu / 9.81, 1)} tonne', emphasis: true),
        CalcRow('Safe service load', '${q(service, 1)} kN', note: '${q(service / 9.81, 1)} tonne, Pu/1.5'),
        CalcRow('Steel area Asc', '${q(asc, 0)} mm²', note: '${q(pct, 2)}% of gross'),
        CalcRow('Gross area', '${q(ag, 0)} mm²'),
        CalcRow('Steel check', pct >= 0.8 && pct <= 6 ? 'OK (0.8%–6%)' : 'Outside IS 456 limits of 0.8%–6%'),
        if (h > 0) CalcRow('Slenderness ratio', q(slender, 1),
            note: slender <= 12 ? 'Short column — formula valid' : 'Slender column — reduce capacity, redesign'),
        CalcRow('Minimum ties', '${q(math.max(dia / 4, 6), 0)} mm @ ${q(math.min(math.min(b, d), 16 * dia), 0)} mm c/c'),
      ], note: _preliminary);
    },
  ),
  CalcDef(
    id: 'footing_size',
    name: 'Footing Size from SBC',
    group: CalcGroup.structural,
    blurb: 'Plan size of an isolated footing for a column load and soil bearing capacity.',
    formula: 'Area = 1.1 × service load ÷ SBC',
    tags: const ['footing', 'sbc', 'bearing capacity', 'foundation', 'isolated footing', 'soil', 'size'],
    fields: [
      const CalcField('load', 'Service load on column', unit: 'kN', initial: 800),
      const CalcField('sbc', 'Safe bearing capacity', unit: 'kN/m²', initial: 150),
      const CalcField('selfWt', 'Self weight allowance', unit: '%', initial: 10),
      const CalcField('colB', 'Column width', unit: 'mm', initial: 300, optional: true),
      const CalcField('colD', 'Column depth', unit: 'mm', initial: 450, optional: true),
      CalcField.choice('shape', 'Footing shape', options: const ['Square', 'Rectangular (match column)'],
          initialOption: 'Square'),
    ],
    run: (i) {
      final p = i.n('load'), sbc = i.n('sbc');
      if (p <= 0 || sbc <= 0) return const CalcResult.failed('Enter the column load and the SBC.');
      final total = p * (1 + i.n('selfWt') / 100);
      final area = total / sbc;
      double l, w;
      final rect = i.c('shape', 'Square').startsWith('Rectangular');
      final cb = i.n('colB'), cd = i.n('colD');
      if (rect && cb > 0 && cd > 0) {
        final ratio = math.max(cd, cb) / math.min(cd, cb);
        w = math.sqrt(area / ratio);
        l = w * ratio;
      } else {
        l = w = math.sqrt(area);
      }
      // Round up to the next 50 mm.
      final lr = (l * 1000 / 50).ceil() * 50 / 1000;
      final wr = (w * 1000 / 50).ceil() * 50 / 1000;
      final actual = total / (lr * wr);
      return CalcResult([
        CalcRow('Footing size', '${q(lr, 3)} × ${q(wr, 3)} m', emphasis: true),
        CalcRow('Required area', '${q(area, 3)} m²', note: 'provided ${q(lr * wr, 3)} m²'),
        CalcRow('Total load with self weight', '${q(total, 1)} kN', note: '${q(i.n('selfWt'))}% added'),
        CalcRow('Actual soil pressure', '${q(actual, 1)} kN/m²',
            note: actual <= sbc ? 'Within SBC' : 'Exceeds SBC — increase the size'),
        CalcRow('Projection beyond column',
            cb > 0 ? '${q((lr * 1000 - cd) / 2, 0)} × ${q((wr * 1000 - cb) / 2, 0)} mm' : '—'),
        CalcRow('Suggested thickness', '${math.max(((lr * 1000 - cd) / 2 / 2).ceil(), 300)} mm',
            note: 'minimum 300 mm at the pedestal'),
        CalcRow('Concrete volume (est.)', '${q(lr * wr * 0.4, 3)} m³', note: 'at 400 mm average thickness'),
      ], note: '$_preliminary SBC must come from a soil investigation report, not an assumption.');
    },
  ),
  CalcDef(
    id: 'steel_area_moment',
    name: 'Steel Area for a Moment',
    group: CalcGroup.structural,
    blurb: 'Tension steel required in a singly reinforced section.',
    formula: 'Mu = 0.87 fy Ast d (1 − 0.42 xu/d)',
    tags: const ['ast', 'steel area', 'limit state', 'singly reinforced', 'moment of resistance', 'design'],
    fields: [
      const CalcField('mu', 'Design moment Mu', unit: 'kN·m', initial: 80),
      const CalcField('b', 'Section width', unit: 'mm', initial: 300),
      const CalcField('d', 'Effective depth', unit: 'mm', initial: 400),
      CalcField.choice('grade', 'Concrete grade', options: const ['M20', 'M25', 'M30', 'M35'], initialOption: 'M25'),
      CalcField.choice('steel', 'Steel grade', options: const ['Fe415', 'Fe500'], initialOption: 'Fe500'),
      CalcField.choice('barDia', 'Bar diameter to use', options: const ['10', '12', '16', '20', '25', '32'],
          initialOption: '16'),
    ],
    run: (i) {
      final mu = i.n('mu') * 1e6; // N·mm
      final b = i.n('b'), d = i.n('d');
      if (mu <= 0 || b <= 0 || d <= 0) return const CalcResult.failed('Enter the moment, width and effective depth.');
      final fck = double.tryParse(i.c('grade', 'M25').replaceAll('M', '')) ?? 25;
      final fy = double.tryParse(i.c('steel', 'Fe500').replaceAll('Fe', '')) ?? 500;
      // Limiting xu/d: 0.48 for Fe415, 0.46 for Fe500.
      final xuLim = fy >= 500 ? 0.46 : 0.48;
      final muLim = 0.36 * fck * b * d * d * xuLim * (1 - 0.42 * xuLim);
      if (mu > muLim) {
        return CalcResult.failed(
            'Mu exceeds the singly reinforced limit of ${q(muLim / 1e6, 2)} kN·m — increase the depth or design a doubly reinforced section.');
      }
      // Solve 0.87 fy Ast d (1 - 0.42 xu/d) = Mu, with xu = 0.87 fy Ast / (0.36 fck b)
      // -> quadratic in Ast.
      final aQ = 0.87 * fy * 0.42 * 0.87 * fy / (0.36 * fck * b);
      final bQ = -0.87 * fy * d;
      final cQ = mu;
      final disc = bQ * bQ - 4 * aQ * cQ;
      if (disc < 0) return const CalcResult.failed('No solution for this section — increase the depth.');
      final ast = (-bQ - math.sqrt(disc)) / (2 * aQ);
      final dia = double.tryParse(i.c('barDia', '16')) ?? 16;
      final barArea = kPi * dia * dia / 4;
      final nos = (ast / barArea).ceil();
      final astMin = 0.85 * b * d / fy;
      final provided = nos * barArea;
      final xu = 0.87 * fy * provided / (0.36 * fck * b);
      return CalcResult([
        CalcRow('Steel required Ast', '${q(ast, 0)} mm²', emphasis: true),
        CalcRow('Bars', '$nos nos of ${q(dia, 0)} mm', note: 'provides ${q(provided, 0)} mm²'),
        CalcRow('Minimum steel', '${q(astMin, 0)} mm²',
            note: ast >= astMin ? 'Satisfied' : 'Use the minimum steel instead'),
        CalcRow('Steel percentage', '${q(provided / (b * d) * 100, 3)}%'),
        CalcRow('Neutral axis xu', '${q(xu, 1)} mm', note: 'xu/d = ${q(xu / d, 3)}, limit ${q(xuLim, 2)}'),
        CalcRow('Mu,lim of section', '${q(muLim / 1e6, 2)} kN·m'),
        CalcRow('Bar weight per metre', '${q(barKgPerM(dia) * nos, 3)} kg/m'),
      ], note: _preliminary);
    },
  ),
  CalcDef(
    id: 'load_takedown',
    name: 'Load Takedown',
    group: CalcGroup.structural,
    blurb: 'Dead + live load on a column from the floors it carries.',
    formula: 'P = (DL + LL) × tributary area × floors + self weight',
    tags: const ['load', 'dead load', 'live load', 'takedown', 'column load', 'tributary area', 'floors'],
    fields: [
      const CalcField('area', 'Tributary floor area per floor', unit: 'm²', initial: 20),
      const CalcField('floors', 'Number of floors carried', initial: 4, integer: true),
      const CalcField('slabT', 'Slab thickness', unit: 'mm', initial: 125),
      const CalcField('finish', 'Floor finish load', unit: 'kN/m²', initial: 1.5),
      CalcField.choice('use', 'Occupancy', options: const [
        'Residential (2.0)',
        'Office (2.5)',
        'Shop / assembly (4.0)',
        'Storage (5.0)',
        'Industrial (7.5)',
        'Roof accessible (1.5)',
      ], initialOption: 'Residential (2.0)'),
      const CalcField('wallLoad', 'Wall load per floor', unit: 'kN', initial: 40, optional: true),
      const CalcField('beamLoad', 'Beam self weight per floor', unit: 'kN', initial: 15, optional: true),
      const CalcField('colSelf', 'Column self weight per floor', unit: 'kN', initial: 10, optional: true),
    ],
    run: (i) {
      final a = i.n('area'), n = i.n('floors');
      if (a <= 0 || n <= 0) return const CalcResult.failed('Enter the tributary area and the number of floors.');
      final ll = double.tryParse(
              i.c('use', 'Residential (2.0)').replaceAll(RegExp(r'[^0-9.]'), '')) ??
          2.0;
      final slabDl = i.n('slabT') / 1000 * 25;
      final dl = slabDl + i.n('finish');
      final perFloor = (dl + ll) * a + i.n('wallLoad') + i.n('beamLoad') + i.n('colSelf');
      final service = perFloor * n;
      final factored = 1.5 * service;
      return CalcResult([
        CalcRow('Service load on column', '${q(service, 1)} kN', note: '${q(service / 9.81, 2)} tonne',
            emphasis: true),
        CalcRow('Factored load (1.5×)', '${q(factored, 1)} kN'),
        CalcRow('Per floor', '${q(perFloor, 2)} kN'),
        CalcRow('Slab dead load', '${q(slabDl, 2)} kN/m²'),
        CalcRow('Live load', '${q(ll, 2)} kN/m²'),
        CalcRow('Total DL + LL', '${q(dl + ll, 2)} kN/m²'),
        CalcRow('Load on floor area', '${q((dl + ll) * a, 1)} kN per floor'),
        CalcRow('Footing area at SBC 150', '${q(service * 1.1 / 150, 3)} m²'),
      ], note: '$_preliminary Live loads follow IS 875 Part 2 — confirm the value for the actual occupancy.');
    },
  ),
  CalcDef(
    id: 'wall_load',
    name: 'Wall Load per Metre',
    group: CalcGroup.structural,
    blurb: 'Load a masonry wall puts on the beam under it, including plaster.',
    formula: 'load = thickness × height × density + plaster',
    tags: const ['wall load', 'masonry load', 'kn per metre', 'beam load', 'plaster load', 'aac'],
    fields: [
      const CalcField('thk', 'Wall thickness', unit: 'mm', initial: 230),
      const CalcField('ht', 'Wall height', unit: 'm', initial: 3),
      CalcField.choice('material', 'Wall material', options: const [
        'Burnt clay brick (19 kN/m³)',
        'Fly ash brick (17 kN/m³)',
        'AAC block (6.5 kN/m³)',
        'Concrete block (20 kN/m³)',
        'Stone masonry (24 kN/m³)',
      ], initialOption: 'Burnt clay brick (19 kN/m³)'),
      const CalcField('plaster', 'Plaster thickness each face', unit: 'mm', initial: 12, optional: true),
      const CalcField('len', 'Wall length', unit: 'm', initial: 0, optional: true),
    ],
    run: (i) {
      final t = i.n('thk') / 1000, h = i.n('ht');
      if (t <= 0 || h <= 0) return const CalcResult.failed('Enter the wall thickness and height.');
      final density = double.tryParse(
              i.c('material', 'Burnt clay brick (19 kN/m³)').replaceAll(RegExp(r'[^0-9.]'), '')) ??
          19.0;
      final wall = t * h * density;
      final plasterT = i.n('plaster') / 1000;
      final plaster = plasterT > 0 ? 2 * plasterT * h * 20.4 : 0.0;
      final perM = wall + plaster;
      final len = i.n('len');
      return CalcResult([
        CalcRow('Load per metre', '${q(perM, 3)} kN/m', emphasis: true),
        CalcRow('Masonry', '${q(wall, 3)} kN/m', note: '${q(density, 1)} kN/m³'),
        if (plaster > 0) CalcRow('Plaster both faces', '${q(plaster, 3)} kN/m'),
        CalcRow('In kg per metre', '${q(perM * 1000 / 9.81, 1)} kg/m'),
        if (len > 0) CalcRow('Total wall load', '${q(perM * len, 2)} kN', note: '${q(len, 2)} m long'),
        if (len > 0) CalcRow('In tonnes', '${q(perM * len / 9.81, 3)} t'),
      ], note: _preliminary);
    },
  ),
  CalcDef(
    id: 'retaining_pressure',
    name: 'Retaining Wall Earth Pressure',
    group: CalcGroup.structural,
    blurb: 'Rankine active pressure, thrust and overturning moment.',
    formula: 'Ka = (1 − sinφ)/(1 + sinφ);  Pa = ½ Ka γ H²',
    tags: const ['retaining wall', 'earth pressure', 'rankine', 'active', 'overturning', 'surcharge', 'ka'],
    fields: const [
      CalcField('h', 'Retained height', unit: 'm', initial: 3),
      CalcField('gamma', 'Soil unit weight', unit: 'kN/m³', initial: 18),
      CalcField('phi', 'Angle of internal friction φ', unit: '°', initial: 30),
      CalcField('surcharge', 'Surcharge load', unit: 'kN/m²', initial: 0, optional: true),
      CalcField('water', 'Water table height from base', unit: 'm', initial: 0, optional: true),
    ],
    run: (i) {
      final h = i.n('h'), g = i.n('gamma'), phi = i.n('phi');
      if (h <= 0 || g <= 0 || phi <= 0) {
        return const CalcResult.failed('Enter the height, unit weight and friction angle.');
      }
      final sinPhi = math.sin(phi * kPi / 180);
      final ka = (1 - sinPhi) / (1 + sinPhi);
      final kp = (1 + sinPhi) / (1 - sinPhi);
      final pa = 0.5 * ka * g * h * h;
      final sur = i.n('surcharge') * ka * h;
      final hw = i.n('water');
      final water = hw > 0 ? 0.5 * 9.81 * hw * hw : 0.0;
      final totalThrust = pa + sur + water;
      final moment = pa * h / 3 + sur * h / 2 + (hw > 0 ? water * hw / 3 : 0);
      return CalcResult([
        CalcRow('Total thrust per metre', '${q(totalThrust, 3)} kN/m', emphasis: true),
        CalcRow('Ka (active)', q(ka, 4), note: 'Kp = ${q(kp, 3)}'),
        CalcRow('Earth pressure at base', '${q(ka * g * h, 3)} kN/m²'),
        CalcRow('Earth thrust Pa', '${q(pa, 3)} kN/m', note: 'acts at H/3 = ${q(h / 3, 3)} m'),
        if (sur > 0) CalcRow('Surcharge thrust', '${q(sur, 3)} kN/m', note: 'acts at H/2'),
        if (water > 0) CalcRow('Water thrust', '${q(water, 3)} kN/m'),
        CalcRow('Overturning moment', '${q(moment, 3)} kN·m per m'),
        CalcRow('Base width for stability', '${q(0.5 * h, 2)} – ${q(0.65 * h, 2)} m',
            note: 'typical 0.5H–0.65H for gravity walls'),
        CalcRow('Resisting weight needed', '${q(moment * 2 / (0.5 * h), 2)} kN/m',
            note: 'for a factor of safety of 2 about the toe'),
      ], note: '$_preliminary Always provide weep holes and a granular backfill drain.');
    },
  ),
  CalcDef(
    id: 'section_properties',
    name: 'Section Modulus & Inertia',
    group: CalcGroup.structural,
    blurb: 'I, Z and radius of gyration for common sections.',
    formula: 'Rectangle: I = bd³/12, Z = bd²/6',
    tags: const ['moment of inertia', 'section modulus', 'z', 'i', 'radius of gyration', 'stress', 'steel section'],
    fields: [
      CalcField.choice('shape', 'Section', options: const ['Rectangle', 'Circle', 'Hollow circle', 'Hollow rectangle'],
          initialOption: 'Rectangle'),
      const CalcField('b', 'Width / outer diameter', unit: 'mm', initial: 300),
      const CalcField('d', 'Depth', unit: 'mm', initial: 450),
      const CalcField('t', 'Wall thickness / inner dia', unit: 'mm', initial: 0, optional: true),
      const CalcField('moment', 'Applied moment (for stress)', unit: 'kN·m', initial: 0, optional: true),
    ],
    run: (i) {
      final b = i.n('b'), d = i.n('d'), t = i.n('t');
      if (b <= 0) return const CalcResult.failed('Enter the section width or diameter.');
      double area, ixx, ymax;
      switch (i.c('shape', 'Rectangle')) {
        case 'Circle':
          area = kPi * b * b / 4;
          ixx = kPi * math.pow(b, 4).toDouble() / 64;
          ymax = b / 2;
        case 'Hollow circle':
          if (t <= 0 || t >= b) return const CalcResult.failed('Enter an inner diameter smaller than the outer.');
          area = kPi * (b * b - t * t) / 4;
          ixx = kPi * (math.pow(b, 4).toDouble() - math.pow(t, 4).toDouble()) / 64;
          ymax = b / 2;
        case 'Hollow rectangle':
          if (d <= 0 || t <= 0) return const CalcResult.failed('Enter the depth and the wall thickness.');
          final bi = b - 2 * t, di = d - 2 * t;
          if (bi <= 0 || di <= 0) return const CalcResult.failed('Wall thickness is too large for this section.');
          area = b * d - bi * di;
          ixx = (b * math.pow(d, 3).toDouble() - bi * math.pow(di, 3).toDouble()) / 12;
          ymax = d / 2;
        default:
          if (d <= 0) return const CalcResult.failed('Enter the section depth.');
          area = b * d;
          ixx = b * math.pow(d, 3).toDouble() / 12;
          ymax = d / 2;
      }
      final z = ixx / ymax;
      final r = math.sqrt(ixx / area);
      final rows = <CalcRow>[
        CalcRow('Section modulus Z', '${q(z / 1000, 2)} × 10³ mm³', emphasis: true),
        CalcRow('Moment of inertia I', '${q(ixx / 1e6, 3)} × 10⁶ mm⁴'),
        CalcRow('Area', '${q(area, 0)} mm²'),
        CalcRow('Radius of gyration', '${q(r, 2)} mm'),
        CalcRow('Steel weight', '${q(area * 1e-6 * 7850, 2)} kg/m'),
      ];
      final m = i.n('moment');
      if (m > 0) {
        final stress = m * 1e6 / z;
        rows.add(CalcRow('Bending stress', '${q(stress, 2)} N/mm²',
            note: stress <= 165 ? 'Within 165 N/mm² for Fe410 steel' : 'Exceeds the usual allowable stress'));
      }
      return CalcResult(rows, note: _preliminary);
    },
  ),
  CalcDef(
    id: 'wind_load',
    name: 'Wind Load (IS 875 Part 3)',
    group: CalcGroup.structural,
    blurb: 'Design wind pressure and force on a face, by wind zone.',
    formula: 'Vz = Vb k1 k2 k3;  pz = 0.6 Vz²',
    tags: const ['wind load', 'is 875', 'wind zone', 'pressure', 'design wind speed', 'facade'],
    fields: [
      CalcField.choice('zone', 'Basic wind speed', options: const [
        '33 m/s',
        '39 m/s',
        '44 m/s',
        '47 m/s',
        '50 m/s',
        '55 m/s',
      ], initialOption: '39 m/s'),
      const CalcField('height', 'Height above ground', unit: 'm', initial: 15),
      CalcField.choice('terrain', 'Terrain category', options: const ['1', '2', '3', '4'], initialOption: '2'),
      const CalcField('k1', 'Risk coefficient k1', initial: 1.0),
      const CalcField('k3', 'Topography factor k3', initial: 1.0),
      const CalcField('area', 'Exposed face area', unit: 'm²', initial: 100, optional: true),
      const CalcField('cf', 'Force coefficient Cf', initial: 1.2, optional: true),
    ],
    run: (i) {
      final vb = double.tryParse(i.c('zone', '39 m/s').replaceAll(' m/s', '')) ?? 39;
      final h = i.n('height');
      if (h <= 0) return const CalcResult.failed('Enter the height above ground.');
      final cat = int.tryParse(i.c('terrain', '2')) ?? 2;
      final k2 = _k2(cat, h);
      final k1 = i.n('k1', 1) <= 0 ? 1.0 : i.n('k1', 1);
      final k3 = i.n('k3', 1) <= 0 ? 1.0 : i.n('k3', 1);
      final vz = vb * k1 * k2 * k3;
      final pz = 0.6 * vz * vz; // N/m²
      final area = i.n('area');
      final cf = i.n('cf', 1.2) <= 0 ? 1.2 : i.n('cf', 1.2);
      return CalcResult([
        CalcRow('Design wind pressure', '${q(pz / 1000, 3)} kN/m²', note: '${q(pz, 0)} N/m²', emphasis: true),
        CalcRow('Design wind speed Vz', '${q(vz, 2)} m/s'),
        CalcRow('k2 (terrain & height)', q(k2, 3), note: 'category $cat at ${q(h, 1)} m'),
        CalcRow('Basic wind speed Vb', '${q(vb)} m/s'),
        if (area > 0) CalcRow('Wind force on face', '${q(pz * cf * area / 1000, 2)} kN',
            note: 'Cf = ${q(cf, 2)}, area ${q(area, 1)} m²'),
        if (area > 0) CalcRow('In tonnes', '${q(pz * cf * area / 1000 / 9.81, 3)} t'),
      ], note: '$_preliminary Values are interpolated from the IS 875 Part 3 k2 table.');
    },
  ),
  CalcDef(
    id: 'base_shear',
    name: 'Seismic Base Shear (IS 1893)',
    group: CalcGroup.structural,
    blurb: 'Design base shear for a building from zone, soil and framing.',
    formula: 'Vb = Ah W,  Ah = Z I Sa/g ÷ 2R',
    tags: const ['seismic', 'earthquake', 'base shear', 'is 1893', 'zone factor', 'response reduction'],
    fields: [
      CalcField.choice('zone', 'Seismic zone', options: const ['II (0.10)', 'III (0.16)', 'IV (0.24)', 'V (0.36)'],
          initialOption: 'III (0.16)'),
      CalcField.choice('soil', 'Soil type', options: const ['Hard rock', 'Medium', 'Soft'], initialOption: 'Medium'),
      CalcField.choice('frame', 'Structural system', options: const [
        'OMRF (R = 3)',
        'SMRF (R = 5)',
        'Shear wall + SMRF (R = 5)',
        'Load bearing masonry (R = 1.5)',
      ], initialOption: 'SMRF (R = 5)'),
      const CalcField('importance', 'Importance factor I', initial: 1.0),
      const CalcField('height', 'Building height', unit: 'm', initial: 15),
      const CalcField('baseDim', 'Base dimension in the direction considered', unit: 'm', initial: 20),
      const CalcField('weight', 'Seismic weight W', unit: 'kN', initial: 12000),
      CalcField.choice('type', 'Frame infill', options: const ['RC frame with brick infill', 'Bare RC frame'],
          initialOption: 'RC frame with brick infill'),
    ],
    run: (i) {
      final z = switch (i.c('zone', 'III (0.16)')) {
        'II (0.10)' => 0.10,
        'IV (0.24)' => 0.24,
        'V (0.36)' => 0.36,
        _ => 0.16,
      };
      final r = switch (i.c('frame', 'SMRF (R = 5)')) {
        'OMRF (R = 3)' => 3.0,
        'Load bearing masonry (R = 1.5)' => 1.5,
        _ => 5.0,
      };
      final imp = i.n('importance', 1) <= 0 ? 1.0 : i.n('importance', 1);
      final h = i.n('height'), dBase = i.n('baseDim'), w = i.n('weight');
      if (h <= 0 || w <= 0) return const CalcResult.failed('Enter the building height and the seismic weight.');
      final infill = i.c('type', 'RC frame with brick infill').startsWith('RC frame with brick');
      final t = infill && dBase > 0 ? 0.09 * h / math.sqrt(dBase) : 0.075 * math.pow(h, 0.75).toDouble();
      final sa = _saByG(t, i.c('soil', 'Medium'));
      final ah = z * imp * sa / (2 * r);
      final vb = ah * w;
      return CalcResult([
        CalcRow('Design base shear Vb', '${q(vb, 1)} kN', note: '${q(vb / 9.81, 1)} tonne', emphasis: true),
        CalcRow('Ah (design coefficient)', q(ah, 5)),
        CalcRow('Fundamental period T', '${q(t, 3)} s', note: infill ? '0.09h/√d' : '0.075 h^0.75'),
        CalcRow('Sa/g', q(sa, 3), note: '${i.c('soil', 'Medium')} soil'),
        CalcRow('Z / I / R', '${q(z, 2)} / ${q(imp, 2)} / ${q(r, 1)}'),
        CalcRow('Base shear as % of W', '${q(ah * 100, 3)}%'),
      ], note: '$_preliminary Equivalent static method only; dynamic analysis is mandatory for irregular or tall buildings.');
    },
  ),
  CalcDef(
    id: 'crane_lift',
    name: 'Crane & Lifting Check',
    group: CalcGroup.industrial,
    blurb: 'Gross load, sling tension and required crane capacity for a lift.',
    formula: 'sling tension = load ÷ (n × sin θ)',
    tags: const ['crane', 'lifting', 'sling', 'rigging', 'capacity', 'radius', 'hoist', 'safety factor'],
    fields: const [
      CalcField('load', 'Load to lift', unit: 'kg', initial: 3000),
      CalcField('rigging', 'Rigging & hook block weight', unit: 'kg', initial: 150, optional: true),
      CalcField('slings', 'Number of slings', initial: 4, integer: true),
      CalcField('angle', 'Sling angle to horizontal', unit: '°', initial: 60),
      CalcField('dynamic', 'Dynamic allowance', unit: '%', initial: 25),
      CalcField('utilisation', 'Maximum crane utilisation', unit: '%', initial: 75),
    ],
    run: (i) {
      final load = i.n('load');
      if (load <= 0) return const CalcResult.failed('Enter the load to lift.');
      final gross = load + i.n('rigging');
      final dyn = gross * (1 + i.n('dynamic') / 100);
      final n = i.n('slings', 1) <= 0 ? 1.0 : i.n('slings', 1);
      final ang = i.n('angle', 60);
      if (ang <= 0 || ang > 90) return const CalcResult.failed('Sling angle must be between 0 and 90°.');
      final tension = dyn / (n * math.sin(ang * kPi / 180));
      final util = i.n('utilisation', 75) <= 0 ? 75.0 : i.n('utilisation', 75);
      final capacity = dyn / (util / 100);
      return CalcResult([
        CalcRow('Crane capacity needed', '${q(capacity, 0)} kg',
            note: '${q(capacity / 1000, 2)} tonne at the working radius', emphasis: true),
        CalcRow('Gross load', '${q(gross, 0)} kg'),
        CalcRow('With ${q(i.n('dynamic'))}% dynamic allowance', '${q(dyn, 0)} kg'),
        CalcRow('Tension per sling', '${q(tension, 0)} kg', note: '${q(n, 0)} slings at ${q(ang, 0)}°'),
        CalcRow('Sling SWL required (FoS 5)', '${q(tension * 5, 0)} kg'),
        CalcRow('Angle factor', q(1 / math.sin(ang * kPi / 180), 3),
            note: ang < 45 ? 'Angle below 45° — tension rises sharply' : 'Acceptable'),
      ], note: 'Read the crane load chart at the actual radius and boom length. A qualified rigger must approve the lift.');
    },
  ),
];

/// IS 875 Part 3 k2 factor, interpolated between the tabulated heights.
double _k2(int category, double height) {
  const heights = [10.0, 15.0, 20.0, 30.0, 50.0, 100.0];
  const table = {
    1: [1.05, 1.09, 1.12, 1.15, 1.20, 1.26],
    2: [1.00, 1.05, 1.07, 1.12, 1.17, 1.24],
    3: [0.91, 0.97, 1.01, 1.06, 1.12, 1.20],
    4: [0.80, 0.80, 0.80, 0.97, 1.10, 1.20],
  };
  final row = table[category] ?? table[2]!;
  if (height <= heights.first) return row.first;
  if (height >= heights.last) return row.last;
  for (var k = 0; k < heights.length - 1; k++) {
    if (height <= heights[k + 1]) {
      final f = (height - heights[k]) / (heights[k + 1] - heights[k]);
      return row[k] + f * (row[k + 1] - row[k]);
    }
  }
  return row.last;
}

/// IS 1893 average response acceleration coefficient Sa/g for 5% damping.
double _saByG(double t, String soil) {
  if (t <= 0) return 2.5;
  switch (soil) {
    case 'Soft':
      if (t < 0.10) return 1 + 15 * t;
      if (t <= 0.67) return 2.5;
      return math.min(1.67 / t, 2.5);
    case 'Hard rock':
      if (t < 0.10) return 1 + 15 * t;
      if (t <= 0.40) return 2.5;
      return math.min(1.00 / t, 2.5);
    default:
      if (t < 0.10) return 1 + 15 * t;
      if (t <= 0.55) return 2.5;
      return math.min(1.36 / t, 2.5);
  }
}
