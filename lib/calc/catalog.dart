/// The calculator catalog: every calculator is a data record, not a screen.
///
/// One generic form screen renders all of them, so adding a calculator means
/// adding a [CalcDef] to one of the `defs_*.dart` lists. Each definition owns
/// its inputs, its computation and its result rows, which keeps the UI free of
/// construction maths.
library;

import 'dart:math' as math;

import '../core/format.dart';
import 'defs_basic.dart';
import 'defs_concrete.dart';
import 'defs_finance.dart';
import 'defs_geometry.dart';
import 'defs_masonry.dart';
import 'defs_metal.dart';
import 'defs_site.dart';
import 'defs_steel.dart';
import 'defs_structural.dart';

/// A single numeric/choice input on a calculator form.
class CalcField {
  final String key;
  final String label;

  /// Unit suffix shown inside the field (`m`, `mm`, `kg`, `₹`, …).
  final String? unit;
  final double? initial;

  /// When set, the field renders as a dropdown of these values.
  final List<String>? options;
  final String? hint;
  final bool integer;

  /// Optional fields may stay blank without blocking the calculation.
  final bool optional;

  const CalcField(
    this.key,
    this.label, {
    this.unit,
    this.initial,
    this.options,
    this.hint,
    this.integer = false,
    this.optional = false,
  });

  const CalcField.choice(
    this.key,
    this.label, {
    required this.options,
    String? initialOption,
    this.hint,
  })  : unit = initialOption,
        initial = null,
        integer = false,
        optional = false;

  bool get isChoice => options != null;

  /// For choice fields the default selection is carried in [unit].
  String get defaultOption => unit ?? (options?.first ?? '');
}

/// One line of output. [emphasis] marks the headline answer.
class CalcRow {
  final String label;
  final String value;
  final String? note;
  final bool emphasis;
  const CalcRow(this.label, this.value, {this.note, this.emphasis = false});
}

class CalcResult {
  final List<CalcRow> rows;
  final String? error;

  /// Extra assumptions worth showing under the rows.
  final String? note;

  const CalcResult(this.rows, {this.note}) : error = null;
  const CalcResult.failed(String message)
      : rows = const [],
        note = null,
        error = message;

  bool get ok => error == null && rows.isNotEmpty;

  String get headline {
    for (final r in rows) {
      if (r.emphasis) return r.value;
    }
    return rows.isEmpty ? '' : rows.first.value;
  }

  String get summary => rows.map((r) => '${r.label}: ${r.value}').join('\n');
}

typedef CalcRun = CalcResult Function(CalcInputs i);

/// Inputs arrive as a map of key -> value. Choice fields arrive as strings.
class CalcInputs {
  final Map<String, double> nums;
  final Map<String, String> choices;
  const CalcInputs(this.nums, [this.choices = const {}]);

  double n(String k, [double fallback = 0]) {
    final v = nums[k];
    return (v == null || v.isNaN || v.isInfinite) ? fallback : v;
  }

  int i(String k, [int fallback = 0]) => n(k, fallback.toDouble()).round();
  String c(String k, [String fallback = '']) => choices[k] ?? fallback;
  bool positive(String k) => n(k) > 0;

  /// Every listed key must be > 0, else returns the first missing label.
  String? require(Map<String, String> keyToLabel) {
    for (final e in keyToLabel.entries) {
      if (n(e.key) <= 0) return e.value;
    }
    return null;
  }
}

class CalcGroup {
  static const basic = 'Basic';
  static const conversion = 'Unit Conversion';
  static const geometry = 'Area & Volume';
  static const concrete = 'Concrete & Mortar';
  static const steel = 'Steel & Reinforcement';
  static const metal = 'Metal Weight';
  static const masonry = 'Masonry & Finishing';
  static const site = 'Site, Labour & Machinery';
  static const structural = 'Structural / High-Level';
  static const industrial = 'Industrial & Utility';
  static const finance = 'Money, Rate & Billing';

  static const order = [
    basic,
    conversion,
    geometry,
    concrete,
    steel,
    metal,
    masonry,
    site,
    structural,
    industrial,
    finance,
  ];
}

class CalcDef {
  final String id;
  final String name;
  final String group;
  final String blurb;
  final List<CalcField> fields;
  final CalcRun run;

  /// The formula in plain text, shown as a reference under the inputs.
  final String? formula;

  /// Search keywords beyond the name.
  final List<String> tags;

  /// Calculators that need their own screen rather than the generic form.
  /// `basic` = keypad + expression, `units` = unit converter, `formula` =
  /// custom formula builder.
  final String? special;

  const CalcDef({
    required this.id,
    required this.name,
    required this.group,
    required this.blurb,
    required this.run,
    this.fields = const [],
    this.formula,
    this.tags = const [],
    this.special,
  });
}

// ---------------------------------------------------------------------------
// Shared construction maths — public so every defs_*.dart file uses one copy.
// ---------------------------------------------------------------------------

/// Trims trailing zeros: 12.0 -> "12", 12.50 -> "12.5".
String q(num v, [int max = 3]) => Fmt.qty(v, max: max);

/// Formats a rupee amount (not paise) for a result row.
String rs(double rupees) => Fmt.money(Money.fromRupees(rupees));

const double kPi = math.pi;

/// Wet -> dry volume allowance for concrete (54% bulking).
const double kConcreteDryFactor = 1.54;

/// Wet -> dry volume allowance for mortar / plaster (33%).
const double kMortarDryFactor = 1.33;

/// kg per m³ of loose cement.
const double kCementDensity = 1440;
const double kCementBagKg = 50;

/// One cement bag occupies 0.0347 m³ (1.226 cft).
const double kCementBagCum = 0.0347;

/// Nominal concrete mixes: grade -> [cement, sand, aggregate].
const Map<String, List<double>> kConcreteMixes = {
  'M5 — 1:5:10': [1, 5, 10],
  'M7.5 — 1:4:8': [1, 4, 8],
  'M10 — 1:3:6': [1, 3, 6],
  'M15 — 1:2:4': [1, 2, 4],
  'M20 — 1:1.5:3': [1, 1.5, 3],
  'M25 — 1:1:2': [1, 1, 2],
  'M30 — 1:0.75:1.5': [1, 0.75, 1.5],
};

/// Mortar / plaster mixes: ratio -> [cement, sand].
const Map<String, List<double>> kMortarMixes = {
  '1:3': [1, 3],
  '1:4': [1, 4],
  '1:5': [1, 5],
  '1:6': [1, 6],
  '1:8': [1, 8],
};

/// Bulk densities in kg/m³ for weight conversions.
const Map<String, double> kDensities = {
  'Cement': 1440,
  'Sand (dry)': 1600,
  'Sand (wet)': 1760,
  'Aggregate 20 mm': 1500,
  'Aggregate 40 mm': 1450,
  'Steel': 7850,
  'PCC': 2200,
  'RCC': 2500,
  'Brick masonry': 1920,
  'AAC block': 650,
  'Water': 1000,
  'Bitumen': 1040,
  'Soil (loose)': 1600,
  'Murum': 1750,
  'Teak wood': 650,
};

/// Unit weight of a round bar in kg per metre: d² / 162 (d in mm).
double barKgPerM(double diaMm) => diaMm * diaMm / 162.0;

/// Converts a length entered in [unit] to metres.
double toMetres(double v, String unit) => switch (unit) {
      'mm' => v / 1000,
      'cm' => v / 100,
      'inch' => v * 0.0254,
      'ft' => v * 0.3048,
      'yd' => v * 0.9144,
      _ => v,
    };

/// The length units offered wherever a dimension is entered.
const List<String> kLengthUnits = ['m', 'ft', 'inch', 'mm', 'cm'];

/// Standard field: a length with its own unit selector is overkill on every
/// row, so calculators share one `unit` dropdown built by this helper.
CalcField unitField([String initial = 'm']) =>
    CalcField.choice('unit', 'Dimension unit', options: kLengthUnits, initialOption: initial);

// ---------------------------------------------------------------------------
// registry
// ---------------------------------------------------------------------------

class CalcCatalog {
  const CalcCatalog._();

  static final List<CalcDef> all = [
    ...calcDefsBasic,
    ...calcDefsGeometry,
    ...calcDefsConcrete,
    ...calcDefsSteel,
    ...calcDefsMetal,
    ...calcDefsMasonry,
    ...calcDefsSite,
    ...calcDefsStructural,
    ...calcDefsFinance,
  ];

  static final Map<String, CalcDef> _byId = {for (final d in all) d.id: d};

  static CalcDef? byId(String id) => _byId[id];

  static List<CalcDef> group(String g) => all.where((d) => d.group == g).toList();

  /// Groups in display order, skipping any that ended up empty.
  static List<String> get groups => CalcGroup.order.where((g) => all.any((d) => d.group == g)).toList();

  static List<CalcDef> search(String query) {
    final t = query.trim().toLowerCase();
    if (t.isEmpty) return all;
    return all.where((d) {
      if (d.name.toLowerCase().contains(t)) return true;
      if (d.group.toLowerCase().contains(t)) return true;
      if (d.blurb.toLowerCase().contains(t)) return true;
      return d.tags.any((k) => k.toLowerCase().contains(t));
    }).toList();
  }

  static int get count => all.length;
}
