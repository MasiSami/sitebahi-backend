/// SITEBAHI — formatting helpers.
///
/// All money in the app is stored as **paise (int)** so there is never a
/// floating point rounding error in a ledger. Convert only at the edges.
library;

import 'package:intl/intl.dart';

class Money {
  const Money._();

  /// ₹1,234.50 -> 123450
  static int fromRupees(num rupees) => (rupees * 100).round();

  /// 123450 -> 1234.50
  static double toRupees(int paise) => paise / 100.0;

  /// Parses loose user input: "1,25,000", "1.25 L", "2cr", "50k", "₹1200".
  static int? parse(String raw) {
    var s = raw.trim().toLowerCase().replaceAll('₹', '').replaceAll(',', '').replaceAll(' ', '');
    if (s.isEmpty) return null;
    double mult = 1;
    if (s.endsWith('cr')) {
      mult = 10000000;
      s = s.substring(0, s.length - 2);
    } else if (s.endsWith('lakh')) {
      mult = 100000;
      s = s.substring(0, s.length - 4);
    } else if (s.endsWith('l')) {
      mult = 100000;
      s = s.substring(0, s.length - 1);
    } else if (s.endsWith('k')) {
      mult = 1000;
      s = s.substring(0, s.length - 1);
    }
    final v = double.tryParse(s);
    if (v == null) return null;
    return (v * mult * 100).round();
  }
}

class Fmt {
  const Fmt._();

  /// Indian digit grouping: 12345678 -> "1,23,45,678"
  static String indianGroup(String digits) {
    if (digits.length <= 3) return digits;
    final last3 = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    return '${parts.join(',')},$last3';
  }

  /// 12543000 paise -> "₹1,25,430"
  static String money(int paise, {bool symbol = true, bool paisaDigits = false}) {
    final neg = paise < 0;
    final abs = paise.abs();
    final rupees = abs ~/ 100;
    final rem = abs % 100;
    var out = indianGroup(rupees.toString());
    if (paisaDigits || rem != 0) out = '$out.${rem.toString().padLeft(2, '0')}';
    return '${neg ? '-' : ''}${symbol ? '₹' : ''}$out';
  }

  /// 200000000 paise -> "₹2 Cr" (compact, for cards)
  static String moneyShort(int paise, {bool symbol = true}) {
    final neg = paise < 0;
    final r = paise.abs() / 100.0;
    String body;
    if (r >= 10000000) {
      body = '${_trim(r / 10000000)} Cr';
    } else if (r >= 100000) {
      body = '${_trim(r / 100000)} L';
    } else if (r >= 1000) {
      body = indianGroup(r.round().toString());
    } else {
      body = _trim(r);
    }
    return '${neg ? '-' : ''}${symbol ? '₹' : ''}$body';
  }

  static String _trim(double v) {
    final s = v.toStringAsFixed(2);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  /// Quantity: strips trailing zeros. 12.0 -> "12", 12.50 -> "12.5"
  static String qty(num v, {int max = 3}) {
    final s = v.toStringAsFixed(max);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  static String pct(num v) => '${qty(v, max: 1)}%';

  /// One or two letters for an avatar circle. "Rafiq bhai" -> "RB", "Rafiq" -> "R".
  ///
  /// A circle is 40 px wide, so it can hold two letters and nothing more; passing
  /// a whole name spills out of it.
  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }

  // ---- dates (epoch millis) ----
  static final _d = DateFormat('dd MMM yyyy');
  static final _dShort = DateFormat('dd MMM');
  static final _dNum = DateFormat('dd/MM/yyyy');
  static final _dow = DateFormat('EEE');
  static final _mon = DateFormat('MMM yyyy');
  static final _iso = DateFormat('yyyy-MM-dd');
  static final _t = DateFormat('hh:mm a');

  static String date(int? ms) => ms == null ? '—' : _d.format(DateTime.fromMillisecondsSinceEpoch(ms));
  static String dateShort(int? ms) => ms == null ? '—' : _dShort.format(DateTime.fromMillisecondsSinceEpoch(ms));
  static String dateNum(int? ms) => ms == null ? '—' : _dNum.format(DateTime.fromMillisecondsSinceEpoch(ms));
  static String dow(int ms) => _dow.format(DateTime.fromMillisecondsSinceEpoch(ms));
  static String month(int ms) => _mon.format(DateTime.fromMillisecondsSinceEpoch(ms));
  static String iso(int ms) => _iso.format(DateTime.fromMillisecondsSinceEpoch(ms));
  static String time(int ms) => _t.format(DateTime.fromMillisecondsSinceEpoch(ms));
  static String dateTime(int ms) => '${date(ms)}, ${time(ms)}';

  /// "2 days ago", "just now"
  static String ago(int ms, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final d = Duration(milliseconds: now - ms);
    if (d.inSeconds < 60) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours < 24) return '${d.inHours}h ago';
    if (d.inDays < 30) return '${d.inDays}d ago';
    return date(ms);
  }
}

/// Midnight-normalised epoch millis — day keys must be stable across timezones
/// within a device, and comparable with `=`.
int dayKey(DateTime d) => DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
int todayKey() => dayKey(DateTime.now());
