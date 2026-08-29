/// Checks the metal weight calculators against values a fabricator would know.
///
/// These are plain `test()` bodies with no database and no widget tree: a
/// [CalcDef] is a pure function of its inputs, so the arithmetic can be checked
/// directly. That matters here more than in most of the app — a wrong density or
/// a dropped factor of a thousand turns into a wrong steel order.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/calc/catalog.dart';
import 'package:sitebahi/calc/defs_metal.dart';

void main() {
  CalcDef def(String id) {
    final d = CalcCatalog.byId(id);
    expect(d, isNotNull, reason: '$id is not registered in the catalog');
    return d!;
  }

  CalcResult run(String id, Map<String, double> nums, [Map<String, String> choices = const {}]) =>
      def(id).run(CalcInputs(nums, choices));

  /// The mode dropdown's second option, read from the definition so the test
  /// does not hard-code a label that is private to the defs file.
  String byWeightOption(String id) => def(id).fields.firstWhere((f) => f.key == 'mode').options![1];

  // Expected values are derived here from first principles rather than pasted in
  // as decimals, so a rounding change in the formatter cannot make a wrong answer
  // look right.
  double areaCircle(double d) => kPi * d * d / 4;
  double kgm(double areaMm2, [double rho = 7850]) => areaMm2 / 1e6 * rho;
  final round25 = kgm(areaCircle(25)); // kg/m, 25 mm mild steel round bar

  String row(CalcResult r, String label) {
    final hit = r.rows.where((x) => x.label == label);
    expect(hit, isNotEmpty, reason: 'no "$label" row in:\n${r.summary}\nerror=${r.error}');
    return hit.first.value;
  }

  // -------------------------------------------------------------------------
  // registration
  // -------------------------------------------------------------------------

  group('catalog wiring', () {
    test('every metal profile is reachable', () {
      // 13 profile calculators plus the section library, which has its own screen.
      expect(calcDefsMetal.length, 14);
      expect(calcDefsMetal.where((d) => d.special != null).map((d) => d.id), ['metal_sections']);
      for (final d in calcDefsMetal) {
        expect(CalcCatalog.byId(d.id), same(d), reason: '${d.id} missing from CalcCatalog.all');
        expect(d.group, CalcGroup.metal);
        expect(d.fields.map((f) => f.key).toSet().length, d.fields.length,
            reason: '${d.id} has a duplicate field key');
      }
    });

    test('the metal group shows up in display order', () {
      expect(CalcGroup.order, contains(CalcGroup.metal));
      expect(CalcCatalog.groups, contains(CalcGroup.metal));
      expect(CalcCatalog.group(CalcGroup.metal).length, calcDefsMetal.length);
    });

    test('searching for a trade word finds the profile', () {
      expect(CalcCatalog.search('shs').map((d) => d.id), contains('metal_square_tube'));
      expect(CalcCatalog.search('chadar').map((d) => d.id), contains('metal_plate'));
      expect(CalcCatalog.search('ismc').map((d) => d.id), contains('metal_channel'));
    });
  });

  // -------------------------------------------------------------------------
  // solid sections
  // -------------------------------------------------------------------------

  group('solid bars', () {
    test('25 mm steel round bar is 3.85 kg per metre', () {
      // The trade rule of thumb is d²/162 = 3.858. The exact figure from
      // π/4·d²·7850 is 3.853, so agreeing to two decimals is the real check.
      final r = run('metal_round_bar', {'dia': 25, 'len': 1});
      expect(r.ok, isTrue, reason: r.error);
      expect(row(r, 'Weight per metre'), '${q(round25, 4)} kg/m');
      expect(row(r, 'Total weight'), '${q(round25, 3)} kg');
    });

    test('a 6 m bar in tens weighs ten times as much', () {
      final one = run('metal_round_bar', {'dia': 16, 'len': 6, 'qty': 1});
      final ten = run('metal_round_bar', {'dia': 16, 'len': 6, 'qty': 10});
      expect(row(one, 'Weight of one piece'), row(ten, 'Weight of one piece'));
      expect(row(ten, 'Total length'), '${q(60, 3)} m');
      expect(row(ten, 'Total weight'), '${q(kgm(areaCircle(16)) * 60, 3)} kg');
    });

    test('square bar is 4/π heavier than the round bar of the same size', () {
      final round = run('metal_round_bar', {'dia': 25, 'len': 1});
      final square = run('metal_square_bar', {'a': 25, 'len': 1});
      expect(row(square, 'Total weight'), '${q(kgm(625), 3)} kg');
      expect(round.ok && square.ok, isTrue);
    });

    test('hexagon and octagon use the across-flats measurement', () {
      expect(row(run('metal_hexagon_bar', {'s': 25, 'len': 1}), 'Cross-section area'), '${q(541.2659, 2)} mm²');
      expect(row(run('metal_octagon_bar', {'s': 25, 'len': 1}), 'Cross-section area'), '${q(517.767, 2)} mm²');
    });

    test('flat bar 50 × 6 is 2.355 kg per metre', () {
      expect(row(run('metal_flat_bar', {'w': 50, 't': 6, 'len': 1}), 'Weight per metre'), '${q(2.355, 4)} kg/m');
    });

    test('a 1220 × 2440 × 3 mm sheet weighs about 70 kg', () {
      final r = run('metal_plate', {'w': 1220, 't': 3, 'len': 2.44});
      // 1.22 × 2.44 × 0.003 m³ × 7850 = 70.09 kg
      expect(row(r, 'Total weight'), '${q(1.22 * 2.44 * 0.003 * 7850, 3)} kg');
      // Both faces of the sheet get painted.
      expect(row(r, 'Paintable area'), '${q(2 * 1.22 * 2.44, 3)} m²');
    });
  });

  // -------------------------------------------------------------------------
  // hollow sections
  // -------------------------------------------------------------------------

  group('hollow sections', () {
    test('50 NB pipe with a 3 mm wall', () {
      final r = run('metal_pipe', {'od': 50, 't': 3, 'len': 1});
      final area = kPi / 4 * (50 * 50 - 44 * 44);
      expect(row(r, 'Cross-section area'), '${q(area, 2)} mm²');
      expect(row(r, 'Weight per metre'), '${q(area / 1e6 * 7850, 4)} kg/m');
      // Only the outside is painted, so the ring's area does not appear here.
      expect(row(r, 'Paintable area'), '${q(kPi * 0.05, 3)} m²');
    });

    test('square tube is the outer square less the inner square', () {
      final r = run('metal_square_tube', {'a': 50, 't': 3, 'len': 1});
      expect(row(r, 'Cross-section area'), '${q(50 * 50 - 44 * 44, 2)} mm²');
    });

    test('rectangular tube 50 × 25 × 3', () {
      final r = run('metal_rect_tube', {'b': 50, 'h': 25, 't': 3, 'len': 1});
      expect(row(r, 'Cross-section area'), '${q(50 * 25 - 44 * 19, 2)} mm²');
    });

    test('a wall thicker than the section is refused, not silently negative', () {
      for (final r in [
        run('metal_pipe', {'od': 20, 't': 12, 'len': 1}),
        run('metal_square_tube', {'a': 20, 't': 12, 'len': 1}),
        run('metal_rect_tube', {'b': 40, 'h': 20, 't': 12, 'len': 1}),
      ]) {
        expect(r.ok, isFalse);
        expect(r.error, contains('wall thickness'));
      }
    });
  });

  // -------------------------------------------------------------------------
  // rolled structural shapes
  // -------------------------------------------------------------------------

  group('rolled shapes', () {
    test('ISA 50×50×6 angle is within 1% of the 4.5 kg/m table value', () {
      final r = run('metal_angle', {'a': 50, 'b': 50, 't': 6, 'r': 5, 'len': 1});
      final kg = double.parse(row(r, 'Weight per metre').split(' ').first);
      expect(kg, closeTo(4.5, 0.05));
    });

    test('ISMB 200 lands within 2% of the 25.4 kg/m table value', () {
      // Real dimensions from IS 808: d 200, bf 100, tf 10.8, tw 5.7, r 11.
      // The remaining gap is the flange taper, which this calculator does not
      // model — hence the tolerance rather than an equality.
      final r = run('metal_beam', {'h': 200, 'b': 100, 'tf': 10.8, 'tw': 5.7, 'r': 11, 'len': 1});
      final kg = double.parse(row(r, 'Weight per metre').split(' ').first);
      expect(kg, closeTo(25.4, 0.52));
    });

    test('ISMC 100 lands within 5% of the 9.56 kg/m table value', () {
      // IS 808: d 100, bf 50, tf 7.5, tw 5, r 9.
      final r = run('metal_channel', {'h': 100, 'b': 50, 'tf': 7.5, 'tw': 5, 'r': 9, 'len': 1});
      final kg = double.parse(row(r, 'Weight per metre').split(' ').first);
      expect(kg, closeTo(9.56, 0.48));
    });

    test('the root radius only ever adds metal', () {
      final without = run('metal_beam', {'h': 200, 'b': 100, 'tf': 10, 'tw': 6, 'len': 1});
      final with_ = run('metal_beam', {'h': 200, 'b': 100, 'tf': 10, 'tw': 6, 'r': 12, 'len': 1});
      final a = double.parse(row(without, 'Cross-section area').split(' ').first);
      final b = double.parse(row(with_, 'Cross-section area').split(' ').first);
      expect(b, greaterThan(a));
      expect(b - a, closeTo(4 * 144 * (1 - kPi / 4), 0.01));
    });

    test('a tee is the flange plus the web below it', () {
      final r = run('metal_tee', {'b': 50, 'h': 50, 'tf': 6, 'tw': 6, 'len': 1});
      expect(row(r, 'Cross-section area'), '${q(50 * 6 + 44 * 6, 2)} mm²');
    });

    test('flanges deeper than the beam are refused', () {
      final r = run('metal_beam', {'h': 20, 'b': 100, 'tf': 15, 'tw': 6, 'len': 1});
      expect(r.ok, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // materials, units, modes, money
  // -------------------------------------------------------------------------

  group('materials', () {
    test('aluminium is roughly a third of steel', () {
      final steel = run('metal_round_bar', {'dia': 25, 'len': 1});
      final alu = run('metal_round_bar', {'dia': 25, 'len': 1}, {'material': 'Aluminium'});
      expect(row(alu, 'Total weight'), '${q(kgm(areaCircle(25), 2700), 3)} kg');
      expect(steel.ok, isTrue);
    });

    test('every listed material has a usable density', () {
      final options = def('metal_round_bar').fields.firstWhere((f) => f.key == 'material').options!;
      for (final m in options) {
        expect(kMetalDensities.containsKey(m), isTrue, reason: '$m has no density');
        final r = run('metal_round_bar', {'dia': 25, 'len': 1, 'density': 5000}, {'material': m});
        expect(r.ok, isTrue, reason: '$m failed: ${r.error}');
      }
    });

    test('custom without a density is refused', () {
      final r = run('metal_round_bar', {'dia': 25, 'len': 1}, {'material': 'Custom'});
      expect(r.ok, isFalse);
      expect(r.error, contains('density'));
    });

    test('custom with a density is honoured', () {
      final r = run('metal_round_bar', {'dia': 25, 'len': 1, 'density': 7850}, {'material': 'Custom'});
      expect(row(r, 'Total weight'), '${q(round25, 3)} kg');
    });
  });

  group('units and modes', () {
    test('a 1 inch bar is treated as 25.4 mm', () {
      final r = run('metal_round_bar', {'dia': 1, 'len': 1}, {'unit': 'inch'});
      expect(row(r, 'Cross-section area'), '${q(kPi / 4 * 25.4 * 25.4, 2)} mm²');
    });

    test('a length given in feet converts to metres', () {
      final r = run('metal_round_bar', {'dia': 25, 'len': 20}, {'lenUnit': 'ft'});
      expect(row(r, 'Total length'), '${q(20 * 0.3048, 3)} m');
    });

    test('by weight gives back the length that by length consumed', () {
      final fwd = run('metal_pipe', {'od': 50, 't': 3, 'len': 10, 'qty': 1});
      final kg = double.parse(row(fwd, 'Total weight').split(' ').first);
      final back = run('metal_pipe', {'od': 50, 't': 3, 'wt': kg, 'qty': 1},
          {'mode': byWeightOption('metal_pipe')});
      expect(back.ok, isTrue, reason: back.error);
      expect(double.parse(row(back, 'Total length').split(' ').first), closeTo(10, 0.01));
      // The headline in this direction is the length, not the weight.
      expect(back.headline, row(back, 'Total length'));
    });

    test('by weight splits the run across the pieces', () {
      final r = run('metal_round_bar', {'dia': 25, 'wt': round25 * 12, 'qty': 4},
          {'mode': byWeightOption('metal_round_bar')});
      expect(row(r, 'Total length'), '${q(12, 3)} m');
      expect(row(r, 'Weight of one piece'), '${q(round25 * 3, 3)} kg');
    });

    test('each mode asks for the figure it needs', () {
      final noLen = run('metal_round_bar', {'dia': 25});
      expect(noLen.ok, isFalse);
      expect(noLen.error, contains('length'));

      final noWt = run('metal_round_bar', {'dia': 25}, {'mode': byWeightOption('metal_round_bar')});
      expect(noWt.ok, isFalse);
      expect(noWt.error, contains('weight'));
    });

    test('a missing dimension names itself in the error', () {
      final r = run('metal_rect_tube', {'b': 50, 't': 3, 'len': 1});
      expect(r.ok, isFalse);
      expect(r.error, contains('Outside height'));
    });
  });

  group('money', () {
    test('a rate per kg produces a total price', () {
      final r = run('metal_round_bar', {'dia': 25, 'len': 6, 'qty': 10, 'rate': 62});
      final price = row(r, 'Total price');
      expect(price, contains('₹'));
      // 3.853 kg/m × 60 m × ₹62 ≈ ₹14,336.
      final digits = price.replaceAll(RegExp(r'[^0-9.]'), '');
      expect(double.parse(digits), closeTo(round25 * 60 * 62, 2));
    });

    test('no rate means no price row', () {
      final r = run('metal_round_bar', {'dia': 25, 'len': 6});
      expect(r.rows.any((x) => x.label == 'Total price'), isFalse);
    });
  });
}
