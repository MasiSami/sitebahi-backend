/// Unit conversion tables, including the Indian trade units a contractor
/// actually quotes in (brass, cft, guntha, bigha, quintal).
///
/// Every family converts through one base unit, so a conversion is just
/// `value * factor(from) / factor(to)` — no lookup matrix to keep in sync.
library;

class UnitDef {
  final String id;
  final String label;
  final String symbol;

  /// How many base units one of this unit is worth.
  final double factor;
  const UnitDef(this.id, this.label, this.symbol, this.factor);
}

class UnitFamily {
  final String id;
  final String name;
  final String baseSymbol;
  final List<UnitDef> units;
  const UnitFamily(this.id, this.name, this.baseSymbol, this.units);

  UnitDef? unit(String id) {
    for (final u in units) {
      if (u.id == id) return u;
    }
    return null;
  }

  double convert(double value, String from, String to) {
    final f = unit(from), t = unit(to);
    if (f == null || t == null) return double.nan;
    return value * f.factor / t.factor;
  }
}

class Units {
  const Units._();

  // ---- length (base: metre) ----------------------------------------------
  static const length = UnitFamily('length', 'Length', 'm', [
    UnitDef('mm', 'Millimetre', 'mm', 0.001),
    UnitDef('cm', 'Centimetre', 'cm', 0.01),
    UnitDef('m', 'Metre', 'm', 1),
    UnitDef('km', 'Kilometre', 'km', 1000),
    UnitDef('in', 'Inch', 'in', 0.0254),
    UnitDef('ft', 'Foot', 'ft', 0.3048),
    UnitDef('yd', 'Yard', 'yd', 0.9144),
    UnitDef('mile', 'Mile', 'mi', 1609.344),
    UnitDef('rft', 'Running Foot', 'rft', 0.3048),
    UnitDef('rmt', 'Running Metre', 'rmt', 1),
    UnitDef('gaz', 'Gaz / Yard', 'gaz', 0.9144),
  ]);

  // ---- area (base: square metre) -----------------------------------------
  static const area = UnitFamily('area', 'Area', 'm²', [
    UnitDef('sqmm', 'Square Millimetre', 'mm²', 0.000001),
    UnitDef('sqcm', 'Square Centimetre', 'cm²', 0.0001),
    UnitDef('sqm', 'Square Metre', 'm²', 1),
    UnitDef('sqft', 'Square Foot', 'ft²', 0.09290304),
    UnitDef('sqin', 'Square Inch', 'in²', 0.00064516),
    UnitDef('sqyd', 'Square Yard', 'yd²', 0.83612736),
    UnitDef('guntha', 'Guntha', 'guntha', 101.171),
    UnitDef('cent', 'Cent', 'cent', 40.4686),
    UnitDef('are', 'Are', 'are', 100),
    UnitDef('bigha_g', 'Bigha (Gujarat)', 'bigha', 1618.74),
    UnitDef('bigha_up', 'Bigha (UP)', 'bigha', 2529.29),
    UnitDef('bigha_wb', 'Bigha (WB)', 'bigha', 1337.8),
    UnitDef('kanal', 'Kanal', 'kanal', 505.857),
    UnitDef('marla', 'Marla', 'marla', 25.2929),
    UnitDef('ground', 'Ground', 'ground', 222.967),
    UnitDef('acre', 'Acre', 'ac', 4046.8564224),
    UnitDef('hectare', 'Hectare', 'ha', 10000),
    UnitDef('sqkm', 'Square Kilometre', 'km²', 1000000),
  ]);

  // ---- volume (base: cubic metre) ----------------------------------------
  static const volume = UnitFamily('volume', 'Volume', 'm³', [
    UnitDef('cucm', 'Cubic Centimetre', 'cm³', 0.000001),
    UnitDef('ltr', 'Litre', 'L', 0.001),
    UnitDef('cum', 'Cubic Metre', 'm³', 1),
    UnitDef('cft', 'Cubic Foot', 'ft³', 0.028316846592),
    UnitDef('cuin', 'Cubic Inch', 'in³', 0.000016387064),
    UnitDef('cuyd', 'Cubic Yard', 'yd³', 0.764554857984),
    // 1 brass = 100 cft — the standard sand/aggregate trade unit in India
    UnitDef('brass', 'Brass (100 cft)', 'brass', 2.8316846592),
    UnitDef('gallon', 'Gallon (US)', 'gal', 0.003785411784),
    UnitDef('tanker', 'Water Tanker (5000 L)', 'tanker', 5),
  ]);

  // ---- mass (base: kilogram) ---------------------------------------------
  static const mass = UnitFamily('mass', 'Weight', 'kg', [
    UnitDef('g', 'Gram', 'g', 0.001),
    UnitDef('kg', 'Kilogram', 'kg', 1),
    UnitDef('quintal', 'Quintal', 'qtl', 100),
    UnitDef('ton', 'Metric Tonne', 't', 1000),
    UnitDef('lb', 'Pound', 'lb', 0.45359237),
    UnitDef('bag50', 'Cement Bag (50 kg)', 'bag', 50),
    UnitDef('bag25', 'Bag (25 kg)', 'bag', 25),
  ]);

  // ---- pressure / strength (base: N/mm² = MPa) ---------------------------
  static const pressure = UnitFamily('pressure', 'Strength / Pressure', 'N/mm²', [
    UnitDef('nmm2', 'Newton per mm²', 'N/mm²', 1),
    UnitDef('mpa', 'Megapascal', 'MPa', 1),
    UnitDef('kpa', 'Kilopascal', 'kPa', 0.001),
    UnitDef('kgcm2', 'kg per cm²', 'kg/cm²', 0.0980665),
    UnitDef('psi', 'Pound per inch²', 'psi', 0.00689476),
    UnitDef('bar', 'Bar', 'bar', 0.1),
  ]);

  // ---- time (base: hour) -------------------------------------------------
  static const time = UnitFamily('time', 'Time', 'hr', [
    UnitDef('min', 'Minute', 'min', 1 / 60),
    UnitDef('hr', 'Hour', 'hr', 1),
    UnitDef('shift', 'Shift (8 hr)', 'shift', 8),
    UnitDef('day', 'Day (24 hr)', 'day', 24),
    UnitDef('week', 'Week', 'wk', 168),
    UnitDef('month', 'Month (30 d)', 'mo', 720),
  ]);

  static const families = [length, area, volume, mass, pressure, time];

  static UnitFamily? family(String id) {
    for (final f in families) {
      if (f.id == id) return f;
    }
    return null;
  }

  /// Convenience shorthands used across the calculators.
  static double ftToM(double ft) => ft * 0.3048;
  static double mToFt(double m) => m / 0.3048;
  static double sqftToSqm(double v) => v * 0.09290304;
  static double sqmToSqft(double v) => v / 0.09290304;
  static double cftToCum(double v) => v * 0.028316846592;
  static double cumToCft(double v) => v / 0.028316846592;
  static double cumToBrass(double v) => v / 2.8316846592;
  static double inchToM(double v) => v * 0.0254;
  static double mmToM(double v) => v / 1000;
}
