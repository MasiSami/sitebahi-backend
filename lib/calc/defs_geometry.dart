/// Area, volume and site-geometry calculators.
library;

import 'dart:math' as math;

import 'catalog.dart';
import 'units.dart';

/// Adds the "also in" conversions every area result should carry.
List<CalcRow> _areaRows(double sqm, {String primaryLabel = 'Area'}) => [
      CalcRow(primaryLabel, '${q(sqm, 3)} m²', emphasis: true),
      CalcRow('In square feet', '${q(Units.sqmToSqft(sqm), 2)} ft²'),
      CalcRow('In square yards', '${q(sqm / 0.83612736, 2)} yd²'),
    ];

List<CalcRow> _volRows(double cum, {String primaryLabel = 'Volume'}) => [
      CalcRow(primaryLabel, '${q(cum, 4)} m³', emphasis: true),
      CalcRow('In cubic feet', '${q(Units.cumToCft(cum), 2)} cft'),
      CalcRow('In brass', '${q(Units.cumToBrass(cum), 3)} brass'),
      CalcRow('In litres', '${q(cum * 1000, 1)} L'),
    ];

final List<CalcDef> calcDefsGeometry = [
  // ---- FREE calculator ----------------------------------------------------
  CalcDef(
    id: 'area_rectangle',
    name: 'Rectangle Area',
    group: CalcGroup.geometry,
    blurb: 'Length × width, with perimeter and sqft conversion.',
    formula: 'Area = L × W   •   Perimeter = 2 (L + W)',
    tags: const ['area', 'rectangle', 'room', 'plot', 'sqft', 'free'],
    fields: [
      const CalcField('l', 'Length', initial: 10),
      const CalcField('w', 'Width', initial: 8),
      const CalcField('nos', 'Number of such areas', initial: 1),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final l = toMetres(i.n('l'), u);
      final w = toMetres(i.n('w'), u);
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (l <= 0 || w <= 0) return const CalcResult.failed('Enter length and width greater than zero.');
      final area = l * w * nos;
      return CalcResult([
        ..._areaRows(area),
        CalcRow('Perimeter (each)', '${q(2 * (l + w), 3)} m'),
        CalcRow('Diagonal (each)', '${q(math.sqrt(l * l + w * w), 3)} m'),
      ]);
    },
  ),
  CalcDef(
    id: 'area_square',
    name: 'Square Area',
    group: CalcGroup.geometry,
    blurb: 'Equal-sided area with perimeter and diagonal.',
    formula: 'Area = a²',
    tags: const ['square', 'area'],
    fields: [
      const CalcField('a', 'Side', initial: 5),
      const CalcField('nos', 'Number of such areas', initial: 1),
      unitField(),
    ],
    run: (i) {
      final a = toMetres(i.n('a'), i.c('unit', 'm'));
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (a <= 0) return const CalcResult.failed('Enter a side greater than zero.');
      return CalcResult([
        ..._areaRows(a * a * nos),
        CalcRow('Perimeter (each)', '${q(4 * a, 3)} m'),
        CalcRow('Diagonal (each)', '${q(a * math.sqrt2, 3)} m'),
      ]);
    },
  ),
  CalcDef(
    id: 'area_triangle',
    name: 'Triangle Area (base × height)',
    group: CalcGroup.geometry,
    blurb: 'Half base into height.',
    formula: 'Area = ½ × b × h',
    tags: const ['triangle', 'area', 'base', 'height'],
    fields: [
      const CalcField('b', 'Base', initial: 6),
      const CalcField('h', 'Height', initial: 4),
      const CalcField('nos', 'Number of such areas', initial: 1),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final b = toMetres(i.n('b'), u);
      final h = toMetres(i.n('h'), u);
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (b <= 0 || h <= 0) return const CalcResult.failed('Enter base and height greater than zero.');
      return CalcResult(_areaRows(0.5 * b * h * nos));
    },
  ),
  CalcDef(
    id: 'area_triangle_sides',
    name: 'Triangle Area (3 sides)',
    group: CalcGroup.geometry,
    blurb: "Heron's formula — use when only the three sides are measured.",
    formula: 's = (a+b+c)/2   •   Area = √(s(s−a)(s−b)(s−c))',
    tags: const ['heron', 'triangle', 'irregular plot', 'three sides'],
    fields: [
      const CalcField('a', 'Side A', initial: 5),
      const CalcField('b', 'Side B', initial: 6),
      const CalcField('c', 'Side C', initial: 7),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final a = toMetres(i.n('a'), u);
      final b = toMetres(i.n('b'), u);
      final c = toMetres(i.n('c'), u);
      if (a <= 0 || b <= 0 || c <= 0) return const CalcResult.failed('Enter all three sides.');
      if (a + b <= c || b + c <= a || a + c <= b) {
        return const CalcResult.failed('These three lengths cannot form a triangle.');
      }
      final s = (a + b + c) / 2;
      final area = math.sqrt(s * (s - a) * (s - b) * (s - c));
      return CalcResult([
        ..._areaRows(area),
        CalcRow('Perimeter', '${q(a + b + c, 3)} m'),
        CalcRow('Semi-perimeter (s)', q(s, 3)),
      ]);
    },
  ),
  CalcDef(
    id: 'area_circle',
    name: 'Circle Area',
    group: CalcGroup.geometry,
    blurb: 'Area and circumference from diameter or radius.',
    formula: 'Area = π r²   •   Circumference = 2 π r',
    tags: const ['circle', 'round', 'diameter', 'radius', 'circumference'],
    fields: [
      const CalcField('d', 'Diameter', initial: 3),
      const CalcField('nos', 'Number of circles', initial: 1),
      unitField(),
    ],
    run: (i) {
      final d = toMetres(i.n('d'), i.c('unit', 'm'));
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (d <= 0) return const CalcResult.failed('Enter a diameter greater than zero.');
      final r = d / 2;
      return CalcResult([
        ..._areaRows(kPi * r * r * nos),
        CalcRow('Radius', '${q(r, 3)} m'),
        CalcRow('Circumference (each)', '${q(2 * kPi * r, 3)} m'),
      ]);
    },
  ),
  CalcDef(
    id: 'area_ring',
    name: 'Ring / Annulus Area',
    group: CalcGroup.geometry,
    blurb: 'Area between two circles — pipe sections, circular walls, manholes.',
    formula: 'Area = π (R² − r²)',
    tags: const ['ring', 'annulus', 'pipe wall', 'manhole', 'hollow circle'],
    fields: [
      const CalcField('od', 'Outer diameter', initial: 1.2),
      const CalcField('id', 'Inner diameter', initial: 1),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final od = toMetres(i.n('od'), u);
      final id = toMetres(i.n('id'), u);
      if (od <= 0 || id < 0) return const CalcResult.failed('Enter valid diameters.');
      if (id >= od) return const CalcResult.failed('Inner diameter must be smaller than the outer diameter.');
      final area = kPi * ((od * od) - (id * id)) / 4;
      return CalcResult([
        ..._areaRows(area),
        CalcRow('Wall thickness', '${q((od - id) / 2 * 1000, 1)} mm'),
      ]);
    },
  ),
  CalcDef(
    id: 'area_trapezoid',
    name: 'Trapezoid Area',
    group: CalcGroup.geometry,
    blurb: 'Two parallel sides and the distance between them.',
    formula: 'Area = ½ (a + b) × h',
    tags: const ['trapezoid', 'trapezium', 'canal', 'embankment'],
    fields: [
      const CalcField('a', 'Parallel side A', initial: 6),
      const CalcField('b', 'Parallel side B', initial: 4),
      const CalcField('h', 'Distance between them', initial: 3),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final a = toMetres(i.n('a'), u);
      final b = toMetres(i.n('b'), u);
      final h = toMetres(i.n('h'), u);
      if (a <= 0 || b <= 0 || h <= 0) return const CalcResult.failed('Enter both parallel sides and the height.');
      return CalcResult(_areaRows(0.5 * (a + b) * h));
    },
  ),
  CalcDef(
    id: 'area_ellipse',
    name: 'Ellipse Area',
    group: CalcGroup.geometry,
    blurb: 'Oval slabs, arches and decorative shapes.',
    formula: 'Area = π × a × b (semi-axes)',
    tags: const ['ellipse', 'oval', 'arch'],
    fields: [
      const CalcField('a', 'Major axis (full length)', initial: 4),
      const CalcField('b', 'Minor axis (full width)', initial: 2.5),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final a = toMetres(i.n('a'), u) / 2;
      final b = toMetres(i.n('b'), u) / 2;
      if (a <= 0 || b <= 0) return const CalcResult.failed('Enter both axes.');
      final perim = kPi * (3 * (a + b) - math.sqrt((3 * a + b) * (a + 3 * b)));
      return CalcResult([
        ..._areaRows(kPi * a * b),
        CalcRow('Perimeter (approx.)', '${q(perim, 3)} m', note: 'Ramanujan approximation'),
      ]);
    },
  ),
  CalcDef(
    id: 'area_polygon',
    name: 'Regular Polygon Area',
    group: CalcGroup.geometry,
    blurb: 'Hexagonal columns, octagonal pits, decorative bases.',
    formula: 'Area = ¼ n a² cot(π/n)',
    tags: const ['polygon', 'hexagon', 'octagon', 'pentagon'],
    fields: [
      const CalcField('n', 'Number of sides', initial: 6, integer: true),
      const CalcField('a', 'Side length', initial: 1),
      unitField(),
    ],
    run: (i) {
      final n = i.i('n');
      final a = toMetres(i.n('a'), i.c('unit', 'm'));
      if (n < 3) return const CalcResult.failed('A polygon needs at least 3 sides.');
      if (a <= 0) return const CalcResult.failed('Enter a side length greater than zero.');
      final area = n * a * a / (4 * math.tan(kPi / n));
      final apothem = a / (2 * math.tan(kPi / n));
      return CalcResult([
        ..._areaRows(area),
        CalcRow('Perimeter', '${q(n * a, 3)} m'),
        CalcRow('Apothem (in-radius)', '${q(apothem, 3)} m'),
        CalcRow('Circum-radius', '${q(a / (2 * math.sin(kPi / n)), 3)} m'),
      ]);
    },
  ),
  CalcDef(
    id: 'area_lshape',
    name: 'L-Shape / Room Set Area',
    group: CalcGroup.geometry,
    blurb: 'Two rectangles minus openings — the fastest way to bill a real room.',
    formula: 'Area = (L1×W1) + (L2×W2) − deductions',
    tags: const ['l shape', 'room', 'irregular', 'deduction', 'opening'],
    fields: [
      const CalcField('l1', 'Part 1 length', initial: 6),
      const CalcField('w1', 'Part 1 width', initial: 4),
      const CalcField('l2', 'Part 2 length', initial: 3, optional: true),
      const CalcField('w2', 'Part 2 width', initial: 2, optional: true),
      const CalcField('deduct', 'Deduction area (same unit²)', initial: 0, optional: true),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final a1 = toMetres(i.n('l1'), u) * toMetres(i.n('w1'), u);
      final a2 = toMetres(i.n('l2'), u) * toMetres(i.n('w2'), u);
      final f = toMetres(1, u);
      final ded = i.n('deduct') * f * f;
      final net = a1 + a2 - ded;
      if (net <= 0) return const CalcResult.failed('Net area works out to zero or less — check the deduction.');
      return CalcResult([
        ..._areaRows(net, primaryLabel: 'Net area'),
        CalcRow('Part 1', '${q(a1, 3)} m²'),
        if (a2 > 0) CalcRow('Part 2', '${q(a2, 3)} m²'),
        if (ded > 0) CalcRow('Deduction', '${q(ded, 3)} m²'),
      ]);
    },
  ),
  CalcDef(
    id: 'land_area',
    name: 'Land / Plot Area',
    group: CalcGroup.geometry,
    blurb: 'Plot dimensions to guntha, bigha, acre, hectare and sq yd.',
    formula: 'Area = L × W, converted to local land units',
    tags: const ['land', 'plot', 'guntha', 'bigha', 'acre', 'hectare', 'gaz', 'survey'],
    fields: [
      const CalcField('l', 'Length', initial: 100),
      const CalcField('w', 'Width', initial: 80),
      unitField('ft'),
    ],
    run: (i) {
      final u = i.c('unit', 'ft');
      final l = toMetres(i.n('l'), u);
      final w = toMetres(i.n('w'), u);
      if (l <= 0 || w <= 0) return const CalcResult.failed('Enter both plot dimensions.');
      final sqm = l * w;
      return CalcResult([
        CalcRow('Area', '${q(Units.sqmToSqft(sqm), 2)} sq ft', emphasis: true),
        CalcRow('Square metre', '${q(sqm, 2)} m²'),
        CalcRow('Square yard (gaz)', '${q(sqm / 0.83612736, 2)} yd²'),
        CalcRow('Guntha', q(sqm / 101.171, 3)),
        CalcRow('Cent', q(sqm / 40.4686, 3)),
        CalcRow('Bigha (Gujarat)', q(sqm / 1618.74, 4)),
        CalcRow('Bigha (UP)', q(sqm / 2529.29, 4)),
        CalcRow('Acre', q(sqm / 4046.8564224, 4)),
        CalcRow('Hectare', q(sqm / 10000, 4)),
      ], note: 'Bigha varies by state — pick the row matching your revenue records.');
    },
  ),

  // ---- volumes ------------------------------------------------------------
  CalcDef(
    id: 'vol_cuboid',
    name: 'Cuboid Volume',
    group: CalcGroup.geometry,
    blurb: 'Length × width × depth, in m³, cft and brass.',
    formula: 'Volume = L × W × D',
    tags: const ['volume', 'cuboid', 'box', 'cft', 'brass', 'pit'],
    fields: [
      const CalcField('l', 'Length', initial: 5),
      const CalcField('w', 'Width', initial: 3),
      const CalcField('d', 'Depth / height', initial: 1.5),
      const CalcField('nos', 'Number of such volumes', initial: 1),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final l = toMetres(i.n('l'), u), w = toMetres(i.n('w'), u), d = toMetres(i.n('d'), u);
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (l <= 0 || w <= 0 || d <= 0) return const CalcResult.failed('Enter all three dimensions.');
      return CalcResult(_volRows(l * w * d * nos));
    },
  ),
  CalcDef(
    id: 'vol_cylinder',
    name: 'Cylinder Volume',
    group: CalcGroup.geometry,
    blurb: 'Circular columns, wells, water tanks and pipes.',
    formula: 'Volume = π r² h',
    tags: const ['cylinder', 'circular column', 'well', 'pipe', 'tank'],
    fields: [
      const CalcField('d', 'Diameter', initial: 0.45),
      const CalcField('h', 'Height / length', initial: 3),
      const CalcField('nos', 'Number', initial: 1),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final d = toMetres(i.n('d'), u), h = toMetres(i.n('h'), u);
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (d <= 0 || h <= 0) return const CalcResult.failed('Enter diameter and height.');
      final r = d / 2;
      return CalcResult([
        ..._volRows(kPi * r * r * h * nos),
        CalcRow('Curved surface (each)', '${q(2 * kPi * r * h, 3)} m²'),
        CalcRow('Total surface (each)', '${q(2 * kPi * r * (r + h), 3)} m²'),
      ]);
    },
  ),
  CalcDef(
    id: 'vol_cone',
    name: 'Cone Volume',
    group: CalcGroup.geometry,
    blurb: 'Stockpiles of sand and aggregate, conical roofs.',
    formula: 'Volume = ⅓ π r² h',
    tags: const ['cone', 'stockpile', 'heap', 'sand heap'],
    fields: [
      const CalcField('d', 'Base diameter', initial: 6),
      const CalcField('h', 'Height', initial: 2),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final d = toMetres(i.n('d'), u), h = toMetres(i.n('h'), u);
      if (d <= 0 || h <= 0) return const CalcResult.failed('Enter base diameter and height.');
      final r = d / 2;
      final slant = math.sqrt(r * r + h * h);
      return CalcResult([
        ..._volRows(kPi * r * r * h / 3),
        CalcRow('Slant height', '${q(slant, 3)} m'),
        CalcRow('Curved surface', '${q(kPi * r * slant, 3)} m²'),
      ]);
    },
  ),
  CalcDef(
    id: 'vol_sphere',
    name: 'Sphere / Dome Volume',
    group: CalcGroup.geometry,
    blurb: 'Domes, spherical tanks and half-dome roofs.',
    formula: 'Volume = ⁴⁄₃ π r³',
    tags: const ['sphere', 'dome', 'ball', 'hemisphere'],
    fields: [
      const CalcField('d', 'Diameter', initial: 2),
      unitField(),
    ],
    run: (i) {
      final d = toMetres(i.n('d'), i.c('unit', 'm'));
      if (d <= 0) return const CalcResult.failed('Enter a diameter greater than zero.');
      final r = d / 2;
      final full = 4 / 3 * kPi * r * r * r;
      return CalcResult([
        ..._volRows(full),
        CalcRow('Hemisphere (dome)', '${q(full / 2, 4)} m³'),
        CalcRow('Surface area', '${q(4 * kPi * r * r, 3)} m²'),
      ]);
    },
  ),
  CalcDef(
    id: 'vol_pyramid',
    name: 'Pyramid Volume',
    group: CalcGroup.geometry,
    blurb: 'Tapered footings and pyramidal caps.',
    formula: 'Volume = ⅓ × base area × h',
    tags: const ['pyramid', 'tapered footing', 'cap'],
    fields: [
      const CalcField('l', 'Base length', initial: 2),
      const CalcField('w', 'Base width', initial: 2),
      const CalcField('h', 'Height', initial: 1),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final l = toMetres(i.n('l'), u), w = toMetres(i.n('w'), u), h = toMetres(i.n('h'), u);
      if (l <= 0 || w <= 0 || h <= 0) return const CalcResult.failed('Enter base dimensions and height.');
      return CalcResult(_volRows(l * w * h / 3));
    },
  ),
  CalcDef(
    id: 'vol_frustum',
    name: 'Frustum Volume',
    group: CalcGroup.geometry,
    blurb: 'Sloped footings, hoppers, tapered pits — the classic trapezoidal footing.',
    formula: 'V = h/3 × (A₁ + A₂ + √(A₁A₂))',
    tags: const ['frustum', 'sloped footing', 'trapezoidal footing', 'hopper', 'prismoidal'],
    fields: [
      const CalcField('l1', 'Bottom length', initial: 2),
      const CalcField('w1', 'Bottom width', initial: 2),
      const CalcField('l2', 'Top length', initial: 1),
      const CalcField('w2', 'Top width', initial: 1),
      const CalcField('h', 'Height', initial: 0.6),
      const CalcField('nos', 'Number', initial: 1),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final a1 = toMetres(i.n('l1'), u) * toMetres(i.n('w1'), u);
      final a2 = toMetres(i.n('l2'), u) * toMetres(i.n('w2'), u);
      final h = toMetres(i.n('h'), u);
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (a1 <= 0 || a2 <= 0 || h <= 0) return const CalcResult.failed('Enter both faces and the height.');
      final v = h / 3 * (a1 + a2 + math.sqrt(a1 * a2)) * nos;
      return CalcResult([
        ..._volRows(v),
        CalcRow('Bottom area', '${q(a1, 3)} m²'),
        CalcRow('Top area', '${q(a2, 3)} m²'),
      ]);
    },
  ),
  CalcDef(
    id: 'vol_pipe',
    name: 'Pipe Volume & Capacity',
    group: CalcGroup.geometry,
    blurb: 'Water held in a pipe run, and the material of the pipe wall.',
    formula: 'Bore volume = π (d/2)² × L',
    tags: const ['pipe', 'water', 'capacity', 'plumbing', 'litre', 'drain'],
    fields: [
      const CalcField('id', 'Internal diameter', unit: 'mm', initial: 100),
      const CalcField('wall', 'Wall thickness', unit: 'mm', initial: 5, optional: true),
      const CalcField('len', 'Length', unit: 'm', initial: 10),
      const CalcField('nos', 'Number of pipes', initial: 1),
    ],
    run: (i) {
      final idm = i.n('id') / 1000;
      final wall = i.n('wall') / 1000;
      final len = i.n('len');
      final nos = i.n('nos', 1) <= 0 ? 1.0 : i.n('nos', 1);
      if (idm <= 0 || len <= 0) return const CalcResult.failed('Enter internal diameter and length.');
      final bore = kPi * math.pow(idm / 2, 2).toDouble() * len * nos;
      final od = idm + 2 * wall;
      final wallVol = wall <= 0 ? 0.0 : kPi * (od * od - idm * idm) / 4 * len * nos;
      return CalcResult([
        CalcRow('Water capacity', '${q(bore * 1000, 1)} L', emphasis: true),
        CalcRow('Bore volume', '${q(bore, 5)} m³'),
        if (wall > 0) CalcRow('Outer diameter', '${q(od * 1000, 1)} mm'),
        if (wall > 0) CalcRow('Pipe wall volume', '${q(wallVol, 5)} m³'),
        CalcRow('Total run', '${q(len * nos, 2)} m'),
      ]);
    },
  ),
  CalcDef(
    id: 'water_tank',
    name: 'Water Tank Capacity',
    group: CalcGroup.geometry,
    blurb: 'Litres held by a rectangular or circular tank, with freeboard.',
    formula: '1 m³ = 1000 litres',
    tags: const ['tank', 'water', 'sump', 'litre', 'capacity', 'underground'],
    fields: [
      CalcField.choice('shape', 'Tank shape', options: const ['Rectangular', 'Circular'], initialOption: 'Rectangular'),
      const CalcField('l', 'Length / diameter', unit: 'm', initial: 3),
      const CalcField('w', 'Width (rectangular only)', unit: 'm', initial: 2, optional: true),
      const CalcField('h', 'Depth', unit: 'm', initial: 1.5),
      const CalcField('free', 'Freeboard', unit: 'm', initial: 0.15, optional: true),
    ],
    run: (i) {
      final circular = i.c('shape', 'Rectangular') == 'Circular';
      final l = i.n('l'), w = i.n('w'), h = i.n('h'), fb = i.n('free');
      if (l <= 0 || h <= 0 || (!circular && w <= 0)) return const CalcResult.failed('Enter the tank dimensions.');
      final area = circular ? kPi * math.pow(l / 2, 2).toDouble() : l * w;
      final gross = area * h;
      final usable = area * (h - fb).clamp(0, h);
      return CalcResult([
        CalcRow('Usable capacity', '${q(usable * 1000, 0)} L', emphasis: true),
        CalcRow('Gross capacity', '${q(gross * 1000, 0)} L'),
        CalcRow('Gross volume', '${q(gross, 3)} m³'),
        CalcRow('Plan area', '${q(area, 3)} m²'),
        CalcRow('Water tankers (5000 L)', q(usable * 1000 / 5000, 2)),
      ], note: 'Freeboard is the empty height kept above the water line.');
    },
  ),
  CalcDef(
    id: 'septic_tank',
    name: 'Septic Tank Sizing',
    group: CalcGroup.geometry,
    blurb: 'Required capacity from users and detention period (IS 2470).',
    formula: 'V = users × litres/day × detention days + sludge allowance',
    tags: const ['septic', 'sanitary', 'sewage', 'is 2470', 'soak pit'],
    fields: const [
      CalcField('users', 'Number of users', initial: 10, integer: true),
      CalcField('lpcd', 'Sewage per person per day', unit: 'L', initial: 120),
      CalcField('days', 'Detention period', unit: 'days', initial: 1),
      CalcField('sludge', 'Sludge allowance per user', unit: 'L', initial: 30),
      CalcField('depth', 'Liquid depth', unit: 'm', initial: 1.2),
      CalcField('ratio', 'Length : width ratio', initial: 2.5),
    ],
    run: (i) {
      final users = i.n('users');
      final lpcd = i.n('lpcd');
      final days = i.n('days', 1);
      if (users <= 0 || lpcd <= 0) return const CalcResult.failed('Enter users and sewage per person.');
      final litres = users * lpcd * days + users * i.n('sludge');
      final vol = litres / 1000;
      final depth = i.n('depth', 1.2) <= 0 ? 1.2 : i.n('depth', 1.2);
      final ratio = i.n('ratio', 2.5) <= 0 ? 2.5 : i.n('ratio', 2.5);
      final area = vol / depth;
      final width = math.sqrt(area / ratio);
      return CalcResult([
        CalcRow('Required capacity', '${q(litres, 0)} L', emphasis: true),
        CalcRow('Volume', '${q(vol, 3)} m³'),
        CalcRow('Suggested size (L × W × D)',
            '${q(width * ratio, 2)} × ${q(width, 2)} × ${q(depth, 2)} m'),
        CalcRow('Liquid plan area', '${q(area, 3)} m²'),
      ], note: 'Add 300 mm free board above the liquid depth when building.');
    },
  ),

  // ---- site geometry ------------------------------------------------------
  CalcDef(
    id: 'pythagoras',
    name: 'Right Angle / Diagonal Check',
    group: CalcGroup.geometry,
    blurb: 'Set out a true 90° corner and verify diagonals before casting.',
    formula: 'c = √(a² + b²)',
    tags: const ['pythagoras', 'diagonal', '3 4 5', 'right angle', 'setting out', 'square check'],
    fields: [
      const CalcField('a', 'Side A', initial: 3),
      const CalcField('b', 'Side B', initial: 4),
      const CalcField('measured', 'Measured diagonal (optional)', initial: 0, optional: true),
      unitField(),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final a = toMetres(i.n('a'), u), b = toMetres(i.n('b'), u);
      if (a <= 0 || b <= 0) return const CalcResult.failed('Enter both sides.');
      final c = math.sqrt(a * a + b * b);
      final rows = <CalcRow>[
        CalcRow('Diagonal should be', '${q(c, 4)} m', emphasis: true),
        CalcRow('In feet', '${q(Units.mToFt(c), 3)} ft'),
      ];
      final m = toMetres(i.n('measured'), u);
      if (m > 0) {
        final err = m - c;
        rows.add(CalcRow('Your measurement', '${q(m, 4)} m'));
        rows.add(CalcRow('Out by', '${q(err * 1000, 1)} mm',
            note: err.abs() < 0.005 ? 'Square — within 5 mm' : 'Not square — adjust the corner'));
      }
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'slope_gradient',
    name: 'Slope / Gradient',
    group: CalcGroup.geometry,
    blurb: 'Ramps, drainage falls and road gradients in %, ratio and degrees.',
    formula: 'slope % = rise ÷ run × 100',
    tags: const ['slope', 'gradient', 'ramp', 'drainage', 'fall', 'camber', 'degree'],
    fields: const [
      CalcField('rise', 'Rise (vertical)', unit: 'm', initial: 0.6),
      CalcField('run', 'Run (horizontal)', unit: 'm', initial: 7.2),
    ],
    run: (i) {
      final rise = i.n('rise'), run = i.n('run');
      if (rise <= 0 || run <= 0) return const CalcResult.failed('Enter both rise and run.');
      final pct = rise / run * 100;
      return CalcResult([
        CalcRow('Slope', '${q(pct, 2)}%', emphasis: true),
        CalcRow('Ratio', '1 : ${q(run / rise, 2)}'),
        CalcRow('Angle', '${q(math.atan(rise / run) * 180 / kPi, 2)}°'),
        CalcRow('Sloped length', '${q(math.sqrt(rise * rise + run * run), 3)} m'),
      ], note: 'Accessible ramps are usually 1:12 (8.33%) or flatter.');
    },
  ),
  CalcDef(
    id: 'staircase',
    name: 'Staircase Riser & Tread',
    group: CalcGroup.geometry,
    blurb: 'Number of risers, tread width, going and comfort check.',
    formula: '2R + T ≈ 600 mm for a comfortable flight',
    tags: const ['staircase', 'stair', 'riser', 'tread', 'going', 'steps', 'landing'],
    fields: const [
      CalcField('rise', 'Floor to floor height', unit: 'mm', initial: 3000),
      CalcField('maxRiser', 'Preferred riser', unit: 'mm', initial: 165),
      CalcField('tread', 'Tread width', unit: 'mm', initial: 280),
      CalcField('width', 'Stair width', unit: 'mm', initial: 1000, optional: true),
    ],
    run: (i) {
      final total = i.n('rise');
      final pref = i.n('maxRiser', 165);
      final tread = i.n('tread', 280);
      if (total <= 0 || pref <= 0 || tread <= 0) return const CalcResult.failed('Enter height, riser and tread.');
      final n = (total / pref).ceil();
      final riser = total / n;
      final comfort = 2 * riser + tread;
      final going = (n - 1) * tread;
      final rows = <CalcRow>[
        CalcRow('Number of risers', '$n', emphasis: true),
        CalcRow('Actual riser', '${q(riser, 1)} mm'),
        CalcRow('Number of treads', '${n - 1}'),
        CalcRow('Total going (run)', '${q(going, 0)} mm'),
        CalcRow('2R + T', '${q(comfort, 0)} mm',
            note: comfort >= 550 && comfort <= 650 ? 'Comfortable' : 'Outside the comfortable 550–650 mm band'),
        CalcRow('Pitch angle', '${q(math.atan(riser / tread) * 180 / kPi, 1)}°'),
      ];
      final w = i.n('width');
      if (w > 0) {
        rows.add(CalcRow('Waist slab area (approx.)',
            '${q(math.sqrt(going * going + total * total) / 1000 * w / 1000, 3)} m²'));
      }
      return CalcResult(rows,
          note: riser > 190 ? 'Riser above 190 mm is steep for residential use.' : null);
    },
  ),
  CalcDef(
    id: 'arc_segment',
    name: 'Arc & Circular Segment',
    group: CalcGroup.geometry,
    blurb: 'Curved walls, arches and bent bar lengths.',
    formula: 'arc = 2πr × θ/360',
    tags: const ['arc', 'curve', 'segment', 'arch', 'bend', 'chord'],
    fields: const [
      CalcField('r', 'Radius', unit: 'm', initial: 2),
      CalcField('angle', 'Included angle', unit: '°', initial: 90),
    ],
    run: (i) {
      final r = i.n('r');
      final ang = i.n('angle');
      if (r <= 0 || ang <= 0 || ang > 360) return const CalcResult.failed('Enter a radius and an angle from 0 to 360°.');
      final rad = ang * kPi / 180;
      final arc = r * rad;
      final chord = 2 * r * math.sin(rad / 2);
      final sector = 0.5 * r * r * rad;
      final segment = 0.5 * r * r * (rad - math.sin(rad));
      return CalcResult([
        CalcRow('Arc length', '${q(arc, 4)} m', emphasis: true),
        CalcRow('Chord length', '${q(chord, 4)} m'),
        CalcRow('Sector area', '${q(sector, 4)} m²'),
        CalcRow('Segment area', '${q(segment, 4)} m²'),
        CalcRow('Rise of arch', '${q(r - math.sqrt((r * r - chord * chord / 4).clamp(0, r * r)), 4)} m'),
      ]);
    },
  ),
];
