/// Checks the bundled steel section tables against their own dimensions.
///
/// A section table typed by hand is a table with typos in it, and a typo here
/// becomes a wrong steel order. So every row is cross-checked: the dimensions are
/// pushed through the real profile calculator and the answer has to land near the
/// published mass. A transposed digit moves the result by far more than the few
/// percent that flange taper and toe radii honestly account for.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/calc/catalog.dart';
import 'package:sitebahi/calc/sections.dart';

void main() {
  /// Runs a section through the calculator it is meant to open in and returns
  /// kg/m as computed from its dimensions.
  double computedKgPerM(SectionStandard std, SteelSection s) {
    final def = CalcCatalog.byId(SectionLibrary.calcIdFor(std.shape))!;
    final prefill = SectionLibrary.prefill(std, s);
    final nums = <String, double>{};
    final choices = <String, String>{};
    for (final e in prefill.entries) {
      final v = double.tryParse(e.value);
      if (v == null) {
        choices[e.key] = e.value;
      } else {
        nums[e.key] = v;
      }
    }
    final r = def.run(CalcInputs(nums, choices));
    expect(r.ok, isTrue, reason: '${s.designation} failed: ${r.error}');
    return double.parse(r.rows.firstWhere((x) => x.label == 'Weight per metre').value.split(' ').first);
  }

  group('table integrity', () {
    test('every section reproduces its published mass from its dimensions', () {
      final offenders = <String>[];
      for (final std in SectionLibrary.all) {
        for (final s in std.sections) {
          final computed = computedKgPerM(std, s);
          final errPct = (computed - s.kgPerM).abs() / s.kgPerM * 100;
          // 5% covers flange taper (IPN, ISMB) and the toe radii of angles, which
          // the geometric calculator does not model. Anything worse is a typo.
          if (errPct > 5) {
            offenders.add('${s.designation}: table ${s.kgPerM}, '
                'dimensions give ${computed.toStringAsFixed(2)} (${errPct.toStringAsFixed(1)}%)');
          }
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });

    test('dimensions are physically sensible', () {
      for (final std in SectionLibrary.all) {
        for (final s in std.sections) {
          final where = '${std.code} ${s.designation}';
          expect(s.h, greaterThan(0), reason: where);
          expect(s.b, greaterThan(0), reason: where);
          expect(s.tw, greaterThan(0), reason: where);
          expect(s.tf, greaterThan(0), reason: where);
          expect(s.kgPerM, greaterThan(0), reason: where);
          expect(s.r, greaterThanOrEqualTo(0), reason: where);
          if (std.shape == SectionShape.angle) {
            // An angle's "web" field repeats the leg thickness.
            expect(s.tw, s.tf, reason: where);
          } else {
            // Flanges cannot swallow the depth, and the web cannot be thicker
            // than the flange in any rolled section here.
            expect(s.tf * 2, lessThan(s.h), reason: where);
            expect(s.tw, lessThanOrEqualTo(s.tf), reason: where);
          }
        }
      }
    });

    test('designations are unique and the tables run in published order', () {
      final seen = <String>{};
      for (final std in SectionLibrary.all) {
        expect(std.sections, isNotEmpty, reason: std.code);
        for (final s in std.sections) {
          expect(seen.add(s.designation), isTrue, reason: 'duplicate ${s.designation}');
          expect(s.designation.toUpperCase().startsWith(std.code), isTrue,
              reason: '${s.designation} is filed under ${std.code}');
        }
        for (var i = 1; i < std.sections.length; i++) {
          final prev = std.sections[i - 1];
          final s = std.sections[i];
          final where = '${std.code}: ${s.designation} after ${prev.designation}';
          if (std.shape == SectionShape.angle) {
            // Angle tables go by leg size, then by thickness within a leg — so a
            // 25×25×5 is heavier than the 30×30×3 that follows it. Mass rising
            // is only expected inside one leg size.
            expect(s.h, greaterThanOrEqualTo(prev.h), reason: where);
            if (s.h == prev.h) {
              expect(s.tf, greaterThan(prev.tf), reason: where);
              expect(s.kgPerM, greaterThan(prev.kgPerM), reason: where);
            }
          } else {
            // Beams and channels are listed by serial size, and mass rises with
            // it. A row out of order means something was pasted in the wrong place.
            expect(s.kgPerM, greaterThan(prev.kgPerM), reason: where);
          }
        }
      }
    });

    test('the library is not empty and every standard has a source', () {
      expect(SectionLibrary.all.length, 9);
      expect(SectionLibrary.count, greaterThan(100));
      for (final std in SectionLibrary.all) {
        expect(std.source.trim(), isNotEmpty, reason: std.code);
        expect(std.name.trim(), isNotEmpty, reason: std.code);
        expect(const [SectionShape.beam, SectionShape.channel, SectionShape.angle], contains(std.shape));
      }
    });
  });

  group('lookup', () {
    test('searching finds a size, a code and a standard name', () {
      expect(SectionLibrary.search('ismb 200').map((e) => e.$2.designation), contains('ISMB 200'));
      expect(SectionLibrary.search('heb').length, SectionLibrary.standard('HEB')!.sections.length);
      expect(SectionLibrary.search('wide-flange').map((e) => e.$1.code).toSet(), {'HEA', 'HEB', 'HEM'});
      expect(SectionLibrary.search('').length, SectionLibrary.count);
    });

    test('a section prefills the right calculator', () {
      expect(SectionLibrary.calcIdFor(SectionShape.beam), 'metal_beam');
      expect(SectionLibrary.calcIdFor(SectionShape.channel), 'metal_channel');
      expect(SectionLibrary.calcIdFor(SectionShape.angle), 'metal_angle');

      final ismb = SectionLibrary.standard('ISMB')!;
      final p = SectionLibrary.prefill(ismb, ismb.sections.first, lengthM: 6, qty: 4);
      expect(p['h'], '100.0');
      expect(p['unit'], 'mm');
      expect(p['len'], '6.0');
      expect(p['qty'], '4');

      final isa = SectionLibrary.standard('ISA')!;
      final pa = SectionLibrary.prefill(isa, isa.sections.first);
      expect(pa['a'], '25.0');
      expect(pa['t'], '3.0');
      expect(pa.containsKey('tw'), isFalse);
    });

    test('every prefill key exists on the target calculator', () {
      for (final std in SectionLibrary.all) {
        final keys = CalcCatalog.byId(SectionLibrary.calcIdFor(std.shape))!.fields.map((f) => f.key).toSet();
        for (final k in SectionLibrary.prefill(std, std.sections.first).keys) {
          expect(keys, contains(k), reason: '${std.code} prefills "$k", which the calculator has no field for');
        }
      }
    });
  });

  group('designations that state their own mass', () {
    test('American shapes are pounds per foot', () {
      final w = massFromDesignation('W12×26')!;
      expect(w.lbPerFt, 26);
      expect(w.kgPerM, closeTo(38.69, 0.01));
      expect(massFromDesignation('W 24 x 84')!.lbPerFt, 84);
      expect(massFromDesignation('S15×42.9')!.lbPerFt, 42.9);
      expect(massFromDesignation('MC18*42.7')!.lbPerFt, 42.7);
      expect(massFromDesignation('HP14×89')!.lbPerFt, 89, reason: 'an inch depth means the imperial series');
    });

    test('British and metric pile shapes are kilograms per metre', () {
      expect(massFromDesignation('UB 203×133×25')!.kgPerM, 25);
      expect(massFromDesignation('UC 305×305×97')!.kgPerM, 97);
      expect(massFromDesignation('UBP 254×254×85')!.kgPerM, 85);
      expect(massFromDesignation('HP 310×110')!.kgPerM, 110, reason: 'a mm depth means the metric series');
      expect(massFromDesignation('HD 400×187')!.kgPerM, 187);
    });

    test('a bundled UB row agrees with its own designation', () {
      for (final s in SectionLibrary.standard('UB')!.sections) {
        final fromName = massFromDesignation(s.designation);
        expect(fromName, isNotNull, reason: s.designation);
        expect(fromName!.kgPerM, closeTo(s.kgPerM, 0.6), reason: s.designation);
      }
    });

    test('lb/ft and kg/m round-trip', () {
      final a = massFromDesignation('W12×26')!;
      expect(a.lbPerFt * 1.4881639, closeTo(a.kgPerM, 1e-9));
      final b = massFromDesignation('UB 305×165×40')!;
      expect(b.kgPerM / 1.4881639, closeTo(b.lbPerFt, 1e-9));
    });

    test('anything ambiguous returns nothing rather than a guess', () {
      for (final bad in [
        '',
        '   ',
        '200×100', // could be a mass, a flange, a pipe size
        '200×100×6', // an angle: the 6 is a thickness, not a mass
        'ISMB 200', // in the tables, not self-describing
        'W12', // no mass at all
        'QQ12×26', // not a real prefix
        'W×26',
        'hello',
      ]) {
        expect(massFromDesignation(bad), isNull, reason: '"$bad" should not be read as a mass');
      }
    });
  });
}
