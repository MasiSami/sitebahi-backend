/// Rolled steel section tables — the sizes a fabricator actually orders.
///
/// The metal calculators in `defs_metal.dart` work from dimensions, which is
/// right when you are holding a piece of steel and a vernier. But nobody orders
/// steel that way: they order an ISMB 200 or an HEB 300. This file is the bridge
/// — a designation in, dimensions and the published mass out.
///
/// Only standards whose section tables are bundled here appear in the app. Where
/// a designation already states its own mass — the American `W12×26` is 26 lb/ft
/// by definition, `UB 203×133×25` is 25 kg/m, `HP 310×110` is 110 kg/m — no table
/// is needed and [massFromDesignation] reads it straight off the name.
///
/// These are nominal catalogue values. Rolled sections carry a mass tolerance
/// (±2.5% on a single length under IS 1852 and EN 10034), so a delivery weighed
/// on a weighbridge will not match to the gram. The UI says so.
library;

/// Which calculator a section should open in.
class SectionShape {
  static const beam = 'beam';
  static const channel = 'channel';
  static const angle = 'angle';

  const SectionShape._();
}

/// One row of a section table. All dimensions in mm, mass in kg/m.
///
/// For an angle, [h] and [b] are the two legs and [tf] is the leg thickness;
/// [tw] repeats it so the same record shape serves every profile.
class SteelSection {
  final String designation;
  final double h;
  final double b;
  final double tw;
  final double tf;
  final double r;
  final double kgPerM;

  const SteelSection(this.designation, this.h, this.b, this.tw, this.tf, this.r, this.kgPerM);
}

class SectionStandard {
  final String code;
  final String name;
  final String source;
  final String shape;
  final List<SteelSection> sections;

  const SectionStandard({
    required this.code,
    required this.name,
    required this.source,
    required this.shape,
    required this.sections,
  });
}

// ---------------------------------------------------------------------------
// India — IS 808
// ---------------------------------------------------------------------------

const _ismb = SectionStandard(
  code: 'ISMB',
  name: 'Indian Standard Medium Beam',
  source: 'IS 808 : 1989',
  shape: SectionShape.beam,
  sections: [
    SteelSection('ISMB 100', 100, 50, 4.7, 7.0, 9, 8.9),
    SteelSection('ISMB 125', 125, 70, 5.0, 7.6, 9, 13.0),
    SteelSection('ISMB 150', 150, 80, 5.0, 7.6, 9, 14.9),
    SteelSection('ISMB 175', 175, 90, 5.5, 8.6, 10, 19.3),
    SteelSection('ISMB 200', 200, 100, 5.7, 10.8, 11, 25.4),
    SteelSection('ISMB 225', 225, 110, 6.5, 11.8, 12, 31.2),
    SteelSection('ISMB 250', 250, 125, 6.9, 12.5, 13, 37.3),
    SteelSection('ISMB 300', 300, 140, 7.5, 12.4, 14, 44.2),
    SteelSection('ISMB 350', 350, 140, 8.1, 14.2, 14, 52.4),
    SteelSection('ISMB 400', 400, 140, 8.9, 16.0, 14, 61.6),
    SteelSection('ISMB 450', 450, 150, 9.4, 17.4, 15, 72.4),
    SteelSection('ISMB 500', 500, 180, 10.2, 17.2, 17, 86.9),
    SteelSection('ISMB 550', 550, 190, 11.2, 19.3, 18, 103.7),
    SteelSection('ISMB 600', 600, 210, 12.0, 20.8, 20, 122.6),
  ],
);

const _ismc = SectionStandard(
  code: 'ISMC',
  name: 'Indian Standard Medium Channel',
  source: 'IS 808 : 1989',
  shape: SectionShape.channel,
  sections: [
    SteelSection('ISMC 75', 75, 40, 4.4, 7.3, 8.5, 6.8),
    SteelSection('ISMC 100', 100, 50, 4.7, 7.5, 9, 9.56),
    SteelSection('ISMC 125', 125, 65, 5.0, 8.1, 9.5, 13.1),
    SteelSection('ISMC 150', 150, 75, 5.4, 9.0, 10, 16.4),
    SteelSection('ISMC 175', 175, 75, 5.7, 10.2, 10.5, 19.1),
    SteelSection('ISMC 200', 200, 75, 6.1, 11.4, 11, 22.1),
    SteelSection('ISMC 250', 250, 80, 7.1, 14.1, 12, 30.4),
    SteelSection('ISMC 300', 300, 90, 7.6, 13.6, 13, 35.8),
    SteelSection('ISMC 400', 400, 100, 8.6, 15.3, 14, 49.4),
  ],
);

const _isa = SectionStandard(
  code: 'ISA',
  name: 'Indian Standard Equal Angle',
  source: 'IS 808 : 1989',
  shape: SectionShape.angle,
  sections: [
    SteelSection('ISA 25×25×3', 25, 25, 3, 3, 4.5, 1.1),
    SteelSection('ISA 25×25×5', 25, 25, 5, 5, 4.5, 1.8),
    SteelSection('ISA 30×30×3', 30, 30, 3, 3, 5, 1.4),
    SteelSection('ISA 35×35×5', 35, 35, 5, 5, 5.5, 2.6),
    SteelSection('ISA 40×40×5', 40, 40, 5, 5, 6, 3.0),
    SteelSection('ISA 40×40×6', 40, 40, 6, 6, 6, 3.5),
    SteelSection('ISA 45×45×5', 45, 45, 5, 5, 6, 3.4),
    SteelSection('ISA 50×50×5', 50, 50, 5, 5, 6, 3.8),
    SteelSection('ISA 50×50×6', 50, 50, 6, 6, 6, 4.5),
    SteelSection('ISA 60×60×5', 60, 60, 5, 5, 8, 4.5),
    SteelSection('ISA 60×60×6', 60, 60, 6, 6, 8, 5.4),
    SteelSection('ISA 65×65×6', 65, 65, 6, 6, 8.5, 5.8),
    SteelSection('ISA 70×70×6', 70, 70, 6, 6, 9, 6.3),
    SteelSection('ISA 75×75×6', 75, 75, 6, 6, 10, 6.8),
    SteelSection('ISA 75×75×8', 75, 75, 8, 8, 10, 8.9),
    SteelSection('ISA 80×80×6', 80, 80, 6, 6, 10, 7.3),
    SteelSection('ISA 90×90×6', 90, 90, 6, 6, 11, 8.2),
    SteelSection('ISA 90×90×8', 90, 90, 8, 8, 11, 10.8),
    SteelSection('ISA 100×100×6', 100, 100, 6, 6, 12, 9.2),
    SteelSection('ISA 100×100×8', 100, 100, 8, 8, 12, 12.1),
    SteelSection('ISA 100×100×10', 100, 100, 10, 10, 12, 14.9),
    SteelSection('ISA 110×110×8', 110, 110, 8, 8, 12, 13.4),
    SteelSection('ISA 130×130×8', 130, 130, 8, 8, 13, 15.9),
    SteelSection('ISA 130×130×10', 130, 130, 10, 10, 13, 19.7),
    SteelSection('ISA 150×150×10', 150, 150, 10, 10, 16, 22.8),
    SteelSection('ISA 150×150×12', 150, 150, 12, 12, 16, 27.2),
    SteelSection('ISA 200×200×12', 200, 200, 12, 12, 18, 36.6),
    SteelSection('ISA 200×200×16', 200, 200, 16, 16, 18, 48.5),
    SteelSection('ISA 200×200×25', 200, 200, 25, 25, 18, 73.6),
  ],
);

// ---------------------------------------------------------------------------
// Europe — EN 10365 / DIN 1025
// ---------------------------------------------------------------------------

const _ipe = SectionStandard(
  code: 'IPE',
  name: 'European I-beam, parallel flange',
  source: 'EN 10365 (DIN 1025-5)',
  shape: SectionShape.beam,
  sections: [
    SteelSection('IPE 80', 80, 46, 3.8, 5.0, 5, 6.0),
    SteelSection('IPE 100', 100, 55, 4.1, 5.7, 7, 8.1),
    SteelSection('IPE 120', 120, 64, 4.4, 6.3, 7, 10.4),
    SteelSection('IPE 140', 140, 73, 4.7, 6.9, 7, 12.9),
    SteelSection('IPE 160', 160, 82, 5.0, 7.4, 9, 15.8),
    SteelSection('IPE 180', 180, 91, 5.3, 8.0, 9, 18.8),
    SteelSection('IPE 200', 200, 100, 5.6, 8.5, 12, 22.4),
    SteelSection('IPE 220', 220, 110, 5.9, 9.2, 12, 26.2),
    SteelSection('IPE 240', 240, 120, 6.2, 9.8, 15, 30.7),
    SteelSection('IPE 270', 270, 135, 6.6, 10.2, 15, 36.1),
    SteelSection('IPE 300', 300, 150, 7.1, 10.7, 15, 42.2),
    SteelSection('IPE 330', 330, 160, 7.5, 11.5, 18, 49.1),
    SteelSection('IPE 360', 360, 170, 8.0, 12.7, 18, 57.1),
    SteelSection('IPE 400', 400, 180, 8.6, 13.5, 21, 66.3),
    SteelSection('IPE 450', 450, 190, 9.4, 14.6, 21, 77.6),
    SteelSection('IPE 500', 500, 200, 10.2, 16.0, 21, 90.7),
    SteelSection('IPE 550', 550, 210, 11.1, 17.2, 24, 106.0),
    SteelSection('IPE 600', 600, 220, 12.0, 19.0, 24, 122.0),
  ],
);

const _ipn = SectionStandard(
  code: 'IPN',
  name: 'European I-beam, tapered flange',
  source: 'DIN 1025-1',
  shape: SectionShape.beam,
  sections: [
    SteelSection('IPN 80', 80, 42, 3.9, 5.9, 3.9, 5.94),
    SteelSection('IPN 100', 100, 50, 4.5, 6.8, 4.5, 8.34),
    SteelSection('IPN 120', 120, 58, 5.1, 7.7, 5.1, 11.1),
    SteelSection('IPN 140', 140, 66, 5.7, 8.6, 5.7, 14.3),
    SteelSection('IPN 160', 160, 74, 6.3, 9.5, 6.3, 17.9),
    SteelSection('IPN 180', 180, 82, 6.9, 10.4, 6.9, 21.9),
    SteelSection('IPN 200', 200, 90, 7.5, 11.3, 7.5, 26.2),
    SteelSection('IPN 220', 220, 98, 8.1, 12.2, 8.1, 31.1),
    SteelSection('IPN 240', 240, 106, 8.7, 13.1, 8.7, 36.2),
    SteelSection('IPN 260', 260, 113, 9.4, 14.1, 9.4, 41.9),
    SteelSection('IPN 280', 280, 119, 10.1, 15.2, 10.1, 47.9),
    SteelSection('IPN 300', 300, 125, 10.8, 16.2, 10.8, 54.2),
    SteelSection('IPN 320', 320, 131, 11.5, 17.3, 11.5, 61.0),
    SteelSection('IPN 340', 340, 137, 12.2, 18.3, 12.2, 68.0),
    SteelSection('IPN 360', 360, 143, 13.0, 19.5, 13.0, 76.1),
    SteelSection('IPN 400', 400, 155, 14.4, 21.6, 14.4, 92.4),
  ],
);

const _hea = SectionStandard(
  code: 'HEA',
  name: 'European wide-flange, light series',
  source: 'EN 10365 (DIN 1025-3)',
  shape: SectionShape.beam,
  sections: [
    SteelSection('HEA 100', 96, 100, 5.0, 8.0, 12, 16.7),
    SteelSection('HEA 120', 114, 120, 5.0, 8.0, 12, 19.9),
    SteelSection('HEA 140', 133, 140, 5.5, 8.5, 12, 24.7),
    SteelSection('HEA 160', 152, 160, 6.0, 9.0, 15, 30.4),
    SteelSection('HEA 180', 171, 180, 6.0, 9.5, 15, 35.5),
    SteelSection('HEA 200', 190, 200, 6.5, 10.0, 18, 42.3),
    SteelSection('HEA 220', 210, 220, 7.0, 11.0, 18, 50.5),
    SteelSection('HEA 240', 230, 240, 7.5, 12.0, 21, 60.3),
    SteelSection('HEA 260', 250, 260, 7.5, 12.5, 24, 68.2),
    SteelSection('HEA 280', 270, 280, 8.0, 13.0, 24, 76.4),
    SteelSection('HEA 300', 290, 300, 8.5, 14.0, 27, 88.3),
    SteelSection('HEA 320', 310, 300, 9.0, 15.5, 27, 97.6),
    SteelSection('HEA 360', 350, 300, 10.0, 17.5, 27, 112.0),
    SteelSection('HEA 400', 390, 300, 11.0, 19.0, 27, 125.0),
  ],
);

const _heb = SectionStandard(
  code: 'HEB',
  name: 'European wide-flange, standard series',
  source: 'EN 10365 (DIN 1025-2)',
  shape: SectionShape.beam,
  sections: [
    SteelSection('HEB 100', 100, 100, 6.0, 10.0, 12, 20.4),
    SteelSection('HEB 120', 120, 120, 6.5, 11.0, 12, 26.7),
    SteelSection('HEB 140', 140, 140, 7.0, 12.0, 12, 33.7),
    SteelSection('HEB 160', 160, 160, 8.0, 13.0, 15, 42.6),
    SteelSection('HEB 180', 180, 180, 8.5, 14.0, 15, 51.2),
    SteelSection('HEB 200', 200, 200, 9.0, 15.0, 18, 61.3),
    SteelSection('HEB 220', 220, 220, 9.5, 16.0, 18, 71.5),
    SteelSection('HEB 240', 240, 240, 10.0, 17.0, 21, 83.2),
    SteelSection('HEB 260', 260, 260, 10.0, 17.5, 24, 93.0),
    SteelSection('HEB 280', 280, 280, 10.5, 18.0, 24, 103.0),
    SteelSection('HEB 300', 300, 300, 11.0, 19.0, 27, 117.0),
    SteelSection('HEB 320', 320, 300, 11.5, 20.5, 27, 127.0),
    SteelSection('HEB 360', 360, 300, 12.5, 22.5, 27, 142.0),
    SteelSection('HEB 400', 400, 300, 13.5, 24.0, 27, 155.0),
  ],
);

const _hem = SectionStandard(
  code: 'HEM',
  name: 'European wide-flange, heavy series',
  source: 'EN 10365 (DIN 1025-4)',
  shape: SectionShape.beam,
  sections: [
    SteelSection('HEM 100', 120, 106, 12.0, 20.0, 12, 41.8),
    SteelSection('HEM 120', 140, 126, 12.5, 21.0, 12, 52.1),
    SteelSection('HEM 140', 160, 146, 13.0, 22.0, 12, 63.2),
    SteelSection('HEM 160', 180, 166, 14.0, 23.0, 15, 76.2),
    SteelSection('HEM 180', 200, 186, 14.5, 24.0, 15, 88.9),
    SteelSection('HEM 200', 220, 206, 15.0, 25.0, 18, 103.0),
    SteelSection('HEM 220', 240, 226, 15.5, 26.0, 18, 117.0),
    SteelSection('HEM 240', 270, 248, 18.0, 32.0, 21, 157.0),
    SteelSection('HEM 260', 290, 268, 18.0, 32.5, 24, 172.0),
    SteelSection('HEM 280', 310, 288, 18.5, 33.0, 24, 189.0),
    SteelSection('HEM 300', 340, 310, 21.0, 39.0, 27, 238.0),
  ],
);

// ---------------------------------------------------------------------------
// United Kingdom — BS 4-1
// ---------------------------------------------------------------------------

const _ub = SectionStandard(
  code: 'UB',
  name: 'Universal Beam',
  source: 'BS 4-1 : 2005',
  shape: SectionShape.beam,
  sections: [
    SteelSection('UB 203×133×25', 203.2, 133.2, 5.7, 7.8, 7.6, 25.1),
    SteelSection('UB 203×133×30', 206.8, 133.9, 6.4, 9.6, 7.6, 30.0),
    SteelSection('UB 254×146×31', 251.4, 146.1, 6.0, 8.6, 7.6, 31.1),
    SteelSection('UB 305×165×40', 303.4, 165.0, 6.0, 10.2, 8.9, 40.3),
    SteelSection('UB 356×171×51', 355.0, 171.5, 7.4, 11.5, 10.2, 51.0),
    SteelSection('UB 406×178×60', 406.4, 177.9, 7.9, 12.8, 10.2, 60.1),
    SteelSection('UB 457×191×74', 457.0, 190.4, 9.0, 14.5, 10.2, 74.3),
    SteelSection('UB 533×210×92', 533.1, 209.3, 10.1, 15.6, 12.7, 92.1),
    SteelSection('UB 610×229×113', 607.6, 228.2, 11.1, 17.3, 12.7, 113.0),
    SteelSection('UB 686×254×125', 677.9, 253.0, 11.7, 16.2, 15.2, 125.0),
  ],
);

// ---------------------------------------------------------------------------
// registry
// ---------------------------------------------------------------------------

class SectionLibrary {
  const SectionLibrary._();

  static const List<SectionStandard> all = [_ismb, _ismc, _isa, _ipe, _ipn, _hea, _heb, _hem, _ub];

  static int get count => all.fold(0, (n, s) => n + s.sections.length);

  static SectionStandard? standard(String code) {
    for (final s in all) {
      if (s.code == code) return s;
    }
    return null;
  }

  /// Matches on designation, standard code and standard name, so "wide flange",
  /// "heb" and "300" all find something sensible.
  static List<(SectionStandard, SteelSection)> search(String query) {
    final t = query.trim().toLowerCase();
    final out = <(SectionStandard, SteelSection)>[];
    for (final std in all) {
      final stdHit = std.code.toLowerCase().contains(t) ||
          std.name.toLowerCase().contains(t) ||
          std.source.toLowerCase().contains(t);
      for (final s in std.sections) {
        if (t.isEmpty || stdHit || s.designation.toLowerCase().contains(t)) {
          out.add((std, s));
        }
      }
    }
    return out;
  }

  /// The prefill map for the matching calculator in `defs_metal.dart`.
  static Map<String, String> prefill(SectionStandard std, SteelSection s, {double lengthM = 1, int qty = 1}) {
    final common = {
      'unit': 'mm',
      'lenUnit': 'm',
      'len': '$lengthM',
      'qty': '$qty',
      'material': 'Steel (mild)',
    };
    if (std.shape == SectionShape.angle) {
      return {
        ...common,
        'a': '${s.h}',
        'b': '${s.b}',
        't': '${s.tf}',
        'r': '${s.r}',
      };
    }
    return {
      ...common,
      'h': '${s.h}',
      'b': '${s.b}',
      'tf': '${s.tf}',
      'tw': '${s.tw}',
      'r': '${s.r}',
    };
  }

  /// The calculator id a section should open in.
  static String calcIdFor(String shape) => switch (shape) {
        SectionShape.channel => 'metal_channel',
        SectionShape.angle => 'metal_angle',
        _ => 'metal_beam',
      };
}

// ---------------------------------------------------------------------------
// designations that carry their own mass
// ---------------------------------------------------------------------------

/// Reads the mass out of a designation that states it.
///
/// Three families name themselves by mass, so no table is needed and none can be
/// out of date:
///  * American `W`, `S`, `M`, `HP`, `C`, `MC` shapes — the number after the ×
///    is pounds per foot (`W12×26` is 26 lb/ft = 38.7 kg/m).
///  * British `UB`, `UC`, `UBP` — the last number is kilograms per metre
///    (`UB 203×133×25` is 25 kg/m).
///  * Metric `HP` and `HD` piles — likewise (`HP 310×110` is 110 kg/m).
///
/// Returns null when the text is not one of those, rather than guessing.
({double kgPerM, double lbPerFt, String basis})? massFromDesignation(String text) {
  final t = text.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
  if (t.isEmpty) return null;

  // A prefix is required. Without one, "200×100" could be a mass, a flange or a
  // pipe size, and guessing would be worse than saying nothing.
  final m = RegExp(
    r'^([A-Z]{1,3}) ?(\d+(?:\.\d+)?) ?[X×*] ?(\d+(?:\.\d+)?)(?: ?[X×*] ?(\d+(?:\.\d+)?))?$',
  ).firstMatch(t);
  if (m == null) return null;

  final prefix = m.group(1)!;
  final first = double.parse(m.group(2)!);
  final third = m.group(4);

  ({double kgPerM, double lbPerFt, String basis}) metric(double kgPerM) =>
      (kgPerM: kgPerM, lbPerFt: kgPerM / 1.4881639, basis: '$prefix designations state kg/m');

  ({double kgPerM, double lbPerFt, String basis}) imperial(double lbPerFt) =>
      (kgPerM: lbPerFt * 1.4881639, lbPerFt: lbPerFt, basis: '$prefix designations state lb/ft');

  // Three numbers is the British form: depth × width × mass in kg/m.
  if (third != null) {
    if (!const ['UB', 'UC', 'UBP', 'HD', 'HL', 'HP'].contains(prefix)) return null;
    return metric(double.parse(third));
  }

  final second = double.parse(m.group(3)!);
  return switch (prefix) {
    'W' || 'S' || 'M' || 'C' || 'MC' => imperial(second),
    'UB' || 'UC' || 'UBP' || 'HD' || 'HL' => metric(second),
    // HP is used both ways. An American HP is named by depth in inches, a metric
    // one by depth in millimetres, and nothing sits between 30 and 60.
    'HP' => first >= 60 ? metric(second) : imperial(second),
    _ => null,
  };
}
