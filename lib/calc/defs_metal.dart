/// Metal weight calculators — one per rolled/extruded profile.
///
/// Every one of these answers the same trade question: "this section, this
/// material, this much length — what does it weigh and what will it cost?" So
/// they all share one engine: a cross-section area in mm², an outside perimeter
/// in mm, and a density. Each profile only has to say how its own area and
/// perimeter are worked out, which is why this file has thirteen calculators and
/// one page of arithmetic.
///
/// Both directions are supported. By length gives the weight; by weight gives
/// the length, which is how metal is actually bought — a bundle is sold by the
/// kilo and the buyer needs to know how many metres are in it.
library;

import 'dart:math' as math;

import 'catalog.dart';

// ---------------------------------------------------------------------------
// materials
// ---------------------------------------------------------------------------

/// Densities in kg/m³ at room temperature. Alloys vary by grade, so these are
/// the nominal values used on mill test certificates and in trade tables.
const Map<String, double> kMetalDensities = {
  'Steel (mild)': 7850,
  'Steel (stainless)': 8000,
  'Iron (cast)': 7200,
  'Aluminium': 2700,
  'Brass': 8500,
  'Copper': 8960,
  'Bronze': 8800,
  'Zinc': 7135,
  'Chromium': 7190,
  'Lead': 11340,
  'Nickel': 8900,
  'Titanium': 4500,
  'Tin': 7280,
  'Magnesium': 1738,
  'Gold': 19320,
  'Teflon (PTFE)': 2200,
  'Custom': 0,
};

const String _customMaterial = 'Custom';

/// Cross-section dimensions are entered in one of these; the engine converts to
/// mm before any arithmetic.
const List<String> _sectionUnits = ['mm', 'cm', 'inch', 'm', 'ft'];

/// Lengths are longer, so they get their own unit list with metres first.
const List<String> _runUnits = ['m', 'ft', 'inch', 'mm', 'cm', 'yd'];

const String _byLength = 'By length → weight';
const String _byWeight = 'By weight → length';

const double _kgToLb = 2.2046226218;
const double _m2ToFt2 = 10.763910417;

double _toMm(double v, String unit) => switch (unit) {
      'cm' => v * 10,
      'm' => v * 1000,
      'inch' => v * 25.4,
      'ft' => v * 304.8,
      'yd' => v * 914.4,
      _ => v,
    };

double _toM(double v, String unit) => _toMm(v, unit) / 1000;

/// Area of the fillet metal at a web/flange junction: the square corner minus
/// the quarter circle. Four of these on an I-beam are the difference between a
/// hand calculation and the section table.
double _fillet(double r) => r <= 0 ? 0 : r * r * (1 - kPi / 4);

// ---------------------------------------------------------------------------
// the shared engine
// ---------------------------------------------------------------------------

/// Fields every profile carries, in the order they are shown.
const List<CalcField> _leadFields = [
  CalcField.choice('mode', 'What do you know?', options: [_byLength, _byWeight], initialOption: _byLength),
  CalcField.choice('material', 'Material', options: [
    'Steel (mild)',
    'Steel (stainless)',
    'Iron (cast)',
    'Aluminium',
    'Brass',
    'Copper',
    'Bronze',
    'Zinc',
    'Chromium',
    'Lead',
    'Nickel',
    'Titanium',
    'Tin',
    'Magnesium',
    'Gold',
    'Teflon (PTFE)',
    _customMaterial,
  ], initialOption: 'Steel (mild)'),
  CalcField('density', 'Density (only for Custom)', unit: 'kg/m³', initial: 0, optional: true),
  CalcField.choice('unit', 'Section dimensions in', options: _sectionUnits, initialOption: 'mm'),
];

const List<CalcField> _tailFields = [
  CalcField.choice('lenUnit', 'Length in', options: _runUnits, initialOption: 'm'),
  CalcField('len', 'Length of one piece', unit: 'm', initial: 1, optional: true),
  CalcField('wt', 'Total weight you have', unit: 'kg', initial: 0, optional: true),
  CalcField('qty', 'Quantity', initial: 1, integer: true),
  CalcField('rate', 'Price per kg', unit: '₹', initial: 0, optional: true),
];

/// Builds one profile calculator.
///
/// [area] returns the cross-section area in mm² and [perimeter] the outside
/// perimeter in mm, both from dimensions already converted to mm. Anything a
/// profile does not use it simply ignores.
CalcDef _profile({
  required String id,
  required String name,
  required String blurb,
  required String formula,
  required List<String> tags,
  required List<CalcField> dims,
  required List<String> needs,
  required double Function(Map<String, double> d) area,
  required double Function(Map<String, double> d) perimeter,
  String? note,
}) {
  return CalcDef(
    id: id,
    name: name,
    group: CalcGroup.metal,
    blurb: blurb,
    formula: formula,
    tags: ['metal weight', 'weight', ...tags],
    fields: [..._leadFields, ...dims, ..._tailFields],
    run: (i) {
      // ---- material ----
      final material = i.c('material', 'Steel (mild)');
      final double density;
      if (material == _customMaterial) {
        density = i.n('density');
        if (density <= 0) {
          return const CalcResult.failed('Enter the density in kg/m³ for a custom material.');
        }
      } else {
        density = kMetalDensities[material] ?? 7850;
      }

      // ---- dimensions, all in mm ----
      final unit = i.c('unit', 'mm');
      final d = <String, double>{};
      for (final f in dims) {
        d[f.key] = _toMm(i.n(f.key), unit);
      }
      for (final key in needs) {
        if ((d[key] ?? 0) <= 0) {
          final label = dims.firstWhere((f) => f.key == key).label;
          return CalcResult.failed('Enter $label.');
        }
      }

      final aMm2 = area(d);
      if (aMm2 <= 0) {
        return const CalcResult.failed('Those dimensions give no metal — check the wall thickness.');
      }
      final pMm = perimeter(d);

      // area(mm²)/1e6 = m², × kg/m³ = kg per metre of run.
      final kgPerM = aMm2 / 1e6 * density;
      final m2PerM = pMm / 1000; // surface area of one metre of run

      final qty = i.n('qty', 1) < 1 ? 1.0 : i.n('qty', 1);
      final mode = i.c('mode', _byLength);

      final double lenM; // length of one piece, metres
      final double totalKg;
      if (mode == _byWeight) {
        final have = i.n('wt');
        if (have <= 0) {
          return const CalcResult.failed('Enter the weight you have.');
        }
        totalKg = have;
        lenM = have / kgPerM / qty;
      } else {
        final raw = i.n('len');
        if (raw <= 0) {
          return const CalcResult.failed('Enter the length of one piece.');
        }
        lenM = _toM(raw, i.c('lenUnit', 'm'));
        totalKg = kgPerM * lenM * qty;
      }

      final pieceKg = kgPerM * lenM;
      final totalM = lenM * qty;
      final paintM2 = m2PerM * totalM;
      final rate = i.n('rate');

      return CalcResult(
        [
          if (mode == _byWeight)
            CalcRow('Total length', '${q(totalM, 3)} m',
                note: '${q(totalM / 0.3048, 2)} ft • ${q(lenM, 3)} m per piece', emphasis: true)
          else
            CalcRow('Total weight', '${q(totalKg, 3)} kg',
                note: '${q(totalKg / 1000, 4)} tonne • ${q(totalKg * _kgToLb, 2)} lb', emphasis: true),
          CalcRow('Weight of one piece', '${q(pieceKg, 3)} kg', note: '${q(pieceKg * _kgToLb, 2)} lb'),
          CalcRow('Weight per metre', '${q(kgPerM, 4)} kg/m',
              note: '${q(kgPerM * _kgToLb / 3.2808399, 4)} lb/ft'),
          if (mode == _byWeight)
            CalcRow('Total weight', '${q(totalKg, 3)} kg', note: '${q(totalKg * _kgToLb, 2)} lb')
          else
            CalcRow('Total length', '${q(totalM, 3)} m', note: '${q(totalM / 0.3048, 2)} ft'),
          CalcRow('Cross-section area', '${q(aMm2, 2)} mm²', note: '${q(aMm2 / 100, 4)} cm²'),
          CalcRow('Paintable area', '${q(paintM2, 3)} m²',
              note: '${q(paintM2 * _m2ToFt2, 2)} ft² • outside surface, ends not counted'),
          if (rate > 0)
            CalcRow('Total price', rs(totalKg * rate), note: '${q(totalKg, 3)} kg × ${rs(rate)} per kg'),
        ],
        note: note ??
            '$material at ${q(density, 0)} kg/m³. '
                'Rolling tolerance means a mill section can differ by a few percent.',
      );
    },
  );
}

// ---------------------------------------------------------------------------
// the profiles
// ---------------------------------------------------------------------------

final List<CalcDef> calcDefsMetal = [
  // The section library is a screen of its own: a designation picker cannot be
  // built out of fixed form fields, and once a section is picked its dimensions
  // are handed to the profile calculators below.
  CalcDef(
    id: 'metal_sections',
    name: 'Steel Section Library',
    group: CalcGroup.metal,
    blurb: 'ISMB, ISMC, ISA, IPE, IPN, HEA, HEB, HEM and UB tables — mass per metre and every dimension.',
    special: 'sections',
    tags: const [
      'section',
      'standard',
      'table',
      'designation',
      'ismb',
      'ismc',
      'isa',
      'ipe',
      'ipn',
      'hea',
      'heb',
      'hem',
      'ub',
      'universal beam',
      'w shape',
      'astm',
      'is 808',
      'en 10365',
    ],
    run: (i) => const CalcResult([]),
  ),

  // ---- solid bars --------------------------------------------------------
  _profile(
    id: 'metal_round_bar',
    name: 'Round Bar',
    blurb: 'Weight of solid round bar, rod or shaft in any metal.',
    formula: 'area = π × d² ÷ 4',
    tags: const ['round bar', 'rod', 'shaft', 'circular', 'dia'],
    dims: const [CalcField('dia', 'Diameter', unit: 'mm', initial: 25)],
    needs: const ['dia'],
    area: (d) => kPi * d['dia']! * d['dia']! / 4,
    perimeter: (d) => kPi * d['dia']!,
  ),
  _profile(
    id: 'metal_square_bar',
    name: 'Square Bar',
    blurb: 'Weight of solid square bar.',
    formula: 'area = a²',
    tags: const ['square bar', 'solid square'],
    dims: const [CalcField('a', 'Side', unit: 'mm', initial: 25)],
    needs: const ['a'],
    area: (d) => d['a']! * d['a']!,
    perimeter: (d) => 4 * d['a']!,
  ),
  _profile(
    id: 'metal_flat_bar',
    name: 'Flat Bar',
    blurb: 'Weight of flat bar or strip — width × thickness.',
    formula: 'area = width × thickness',
    tags: const ['flat bar', 'strip', 'patti', 'bar'],
    dims: const [
      CalcField('w', 'Width', unit: 'mm', initial: 50),
      CalcField('t', 'Thickness', unit: 'mm', initial: 6),
    ],
    needs: const ['w', 't'],
    area: (d) => d['w']! * d['t']!,
    perimeter: (d) => 2 * (d['w']! + d['t']!),
  ),
  _profile(
    id: 'metal_plate',
    name: 'Plate / Sheet',
    blurb: 'Weight of a cut plate or sheet — length × width × thickness.',
    formula: 'weight = L × W × t × density',
    tags: const ['plate', 'sheet', 'ms plate', 'chadar', 'gi sheet'],
    dims: const [
      CalcField('w', 'Width of the sheet', unit: 'mm', initial: 1220),
      CalcField('t', 'Thickness', unit: 'mm', initial: 3),
    ],
    needs: const ['w', 't'],
    area: (d) => d['w']! * d['t']!,
    // A sheet is painted on both faces, and the two cut edges are negligible.
    perimeter: (d) => 2 * d['w']!,
    note: 'Enter the sheet width here and its length below. Paintable area counts both faces.',
  ),
  _profile(
    id: 'metal_hexagon_bar',
    name: 'Hexagon Bar',
    blurb: 'Weight of hexagonal bar, measured across the flats.',
    formula: 'area = 0.866 × s²   (s = across flats)',
    tags: const ['hexagon', 'hex bar', 'across flats', 'af'],
    dims: const [CalcField('s', 'Across flats', unit: 'mm', initial: 25)],
    needs: const ['s'],
    area: (d) => math.sqrt(3) / 2 * d['s']! * d['s']!,
    perimeter: (d) => 2 * math.sqrt(3) * d['s']!,
  ),
  _profile(
    id: 'metal_octagon_bar',
    name: 'Octagon Bar',
    blurb: 'Weight of octagonal bar, measured across the flats.',
    formula: 'area = 0.8284 × s²   (s = across flats)',
    tags: const ['octagon', 'octagonal bar', 'across flats'],
    dims: const [CalcField('s', 'Across flats', unit: 'mm', initial: 25)],
    needs: const ['s'],
    area: (d) => 2 * (math.sqrt(2) - 1) * d['s']! * d['s']!,
    perimeter: (d) => 8 * d['s']! * math.tan(kPi / 8),
  ),

  // ---- hollow sections --------------------------------------------------
  _profile(
    id: 'metal_pipe',
    name: 'Pipe / Round Tube',
    blurb: 'Weight of pipe from outside diameter and wall thickness.',
    formula: 'area = π ÷ 4 × (D² − (D − 2t)²)',
    tags: const ['pipe', 'tube', 'round tube', 'hollow', 'od', 'wall'],
    dims: const [
      CalcField('od', 'Outside diameter', unit: 'mm', initial: 50),
      CalcField('t', 'Wall thickness', unit: 'mm', initial: 3),
    ],
    needs: const ['od', 't'],
    area: (d) {
      final id = d['od']! - 2 * d['t']!;
      if (id <= 0) return 0;
      return kPi / 4 * (d['od']! * d['od']! - id * id);
    },
    perimeter: (d) => kPi * d['od']!,
  ),
  _profile(
    id: 'metal_square_tube',
    name: 'Square Tube',
    blurb: 'Weight of square hollow section (SHS).',
    formula: 'area = a² − (a − 2t)²',
    tags: const ['square tube', 'shs', 'hollow square', 'box section'],
    dims: const [
      CalcField('a', 'Outside side', unit: 'mm', initial: 50),
      CalcField('t', 'Wall thickness', unit: 'mm', initial: 3),
    ],
    needs: const ['a', 't'],
    area: (d) {
      final inner = d['a']! - 2 * d['t']!;
      if (inner <= 0) return 0;
      return d['a']! * d['a']! - inner * inner;
    },
    perimeter: (d) => 4 * d['a']!,
  ),
  _profile(
    id: 'metal_rect_tube',
    name: 'Rectangular Tube',
    blurb: 'Weight of rectangular hollow section (RHS).',
    formula: 'area = b×h − (b − 2t)(h − 2t)',
    tags: const ['rectangular tube', 'rhs', 'hollow rectangle', 'box'],
    dims: const [
      CalcField('b', 'Outside width', unit: 'mm', initial: 50),
      CalcField('h', 'Outside height', unit: 'mm', initial: 25),
      CalcField('t', 'Wall thickness', unit: 'mm', initial: 3),
    ],
    needs: const ['b', 'h', 't'],
    area: (d) {
      final bi = d['b']! - 2 * d['t']!;
      final hi = d['h']! - 2 * d['t']!;
      if (bi <= 0 || hi <= 0) return 0;
      return d['b']! * d['h']! - bi * hi;
    },
    perimeter: (d) => 2 * (d['b']! + d['h']!),
  ),

  // ---- rolled structural shapes -----------------------------------------
  _profile(
    id: 'metal_angle',
    name: 'Angle',
    blurb: 'Weight of equal or unequal angle from leg lengths and thickness.',
    formula: 'area = (a + b − t) × t + fillet',
    tags: const ['angle', 'l section', 'ismA', 'equal angle', 'unequal angle', 'kona'],
    dims: const [
      CalcField('a', 'Leg A', unit: 'mm', initial: 50),
      CalcField('b', 'Leg B', unit: 'mm', initial: 50),
      CalcField('t', 'Thickness', unit: 'mm', initial: 6),
      CalcField('r', 'Root radius (optional)', unit: 'mm', initial: 0, optional: true),
    ],
    needs: const ['a', 'b', 't'],
    area: (d) => (d['a']! + d['b']! - d['t']!) * d['t']! + _fillet(d['r'] ?? 0),
    perimeter: (d) => 2 * (d['a']! + d['b']!),
  ),
  _profile(
    id: 'metal_tee',
    name: 'T Bar',
    blurb: 'Weight of a tee section from flange, height and thicknesses.',
    formula: 'area = b×tf + (h − tf)×tw + 2 fillets',
    tags: const ['t bar', 'tee', 'tee section', 't section'],
    dims: const [
      CalcField('b', 'Flange width', unit: 'mm', initial: 50),
      CalcField('h', 'Overall height', unit: 'mm', initial: 50),
      CalcField('tf', 'Flange thickness', unit: 'mm', initial: 6),
      CalcField('tw', 'Web thickness', unit: 'mm', initial: 6),
      CalcField('r', 'Root radius (optional)', unit: 'mm', initial: 0, optional: true),
    ],
    needs: const ['b', 'h', 'tf', 'tw'],
    area: (d) => d['b']! * d['tf']! + (d['h']! - d['tf']!) * d['tw']! + 2 * _fillet(d['r'] ?? 0),
    perimeter: (d) => 2 * (d['b']! + d['h']!),
  ),
  _profile(
    id: 'metal_beam',
    name: 'Beam / I-Section',
    blurb: 'Weight of an I or H beam — ISMB, IPE, HEA, W shapes and the rest.',
    formula: 'area = 2×b×tf + (h − 2tf)×tw + 4 fillets',
    tags: const ['beam', 'i beam', 'h beam', 'ismb', 'ipe', 'hea', 'heb', 'w shape', 'joist', 'girder'],
    dims: const [
      CalcField('h', 'Overall depth', unit: 'mm', initial: 200),
      CalcField('b', 'Flange width', unit: 'mm', initial: 100),
      CalcField('tf', 'Flange thickness', unit: 'mm', initial: 10),
      CalcField('tw', 'Web thickness', unit: 'mm', initial: 5),
      CalcField('r', 'Root radius (optional)', unit: 'mm', initial: 0, optional: true),
    ],
    needs: const ['h', 'b', 'tf', 'tw'],
    area: (d) {
      final web = d['h']! - 2 * d['tf']!;
      if (web <= 0) return 0;
      return 2 * d['b']! * d['tf']! + web * d['tw']! + 4 * _fillet(d['r'] ?? 0);
    },
    perimeter: (d) => 4 * d['b']! + 2 * d['h']! - 2 * d['tw']!,
    note: 'Enter the root radius to land within a few tenths of a percent of the '
        'section table; leave it blank and the answer reads slightly light.',
  ),
  _profile(
    id: 'metal_channel',
    name: 'Channel',
    blurb: 'Weight of a channel — ISMC, UPN, C shapes.',
    formula: 'area = h×tw + 2×(b − tw)×tf + 2 fillets',
    tags: const ['channel', 'c section', 'ismc', 'upn', 'u channel'],
    dims: const [
      CalcField('h', 'Overall depth', unit: 'mm', initial: 100),
      CalcField('b', 'Flange width', unit: 'mm', initial: 50),
      CalcField('tf', 'Flange thickness', unit: 'mm', initial: 7.5),
      CalcField('tw', 'Web thickness', unit: 'mm', initial: 5),
      CalcField('r', 'Root radius (optional)', unit: 'mm', initial: 0, optional: true),
    ],
    needs: const ['h', 'b', 'tf', 'tw'],
    area: (d) => d['h']! * d['tw']! + 2 * (d['b']! - d['tw']!) * d['tf']! + 2 * _fillet(d['r'] ?? 0),
    perimeter: (d) => 4 * d['b']! + 2 * d['h']! - 2 * d['tw']!,
  ),
];
