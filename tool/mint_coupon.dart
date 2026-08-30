/// Mints one discount coupon. **Runs on the owner's PC, never on a phone.**
///
/// The four launch coupons this replaces were rows in every install, so anyone
/// who guessed "SITEBAHI100" got the paid tier for nothing and the owner never
/// found out. A minted code cannot be guessed — there is no list of valid codes
/// to guess against, only a signature the app recomputes — and it is bound to
/// one email address, so forwarding it to a friend gets the friend a refusal.
///
/// Run it through `scripts\make_coupon.bat`, which reads the secret out of
/// `secrets.properties` for you. By hand:
///
///     dart run -DSITEBAHI_ACTIVATION_SECRET=<secret> tool/mint_coupon.dart \
///         --email ramesh@example.com --percent 30 --days 30
///
/// The email has to be the one that account signs in with. That is the whole
/// mechanism: get it wrong by a character and the code will not work, and the
/// customer will tell you so rather than quietly getting somebody else's
/// discount.
library;

import 'dart:io';

import 'package:sitebahi/services/coupon_mint.dart';

void main(List<String> argv) {
  final args = _parse(argv);
  if (args == null) return;

  // Refused, not warned about. A code signed with the public default in the
  // source is one that anybody who has read the repository can also mint, so it
  // is not a discount you control — it is a discount everybody has. If this
  // fires, the secret did not reach the tool: check secrets.properties.
  if (!CouponMint.hasPrivateSecret) {
    stderr.writeln('''
  [X] This build has no private activation secret, so any code it mints could be
      minted by anyone else too.

      Put your own secret in secrets.properties (activation_secret=...) and run
      this through scripts\\make_coupon.bat, which passes it in for you.
''');
    exitCode = 2;
    return;
  }

  final expires = DateTime.now().add(Duration(days: args.days));
  final String code;
  try {
    code = CouponMint.issue(email: args.email, percent: args.percent, expires: expires);
  } on ArgumentError catch (e) {
    stderr.writeln('  [X] ${e.message}');
    exitCode = 2;
    return;
  }

  final until = '${expires.day.toString().padLeft(2, '0')}'
      '-${expires.month.toString().padLeft(2, '0')}-${expires.year}';

  stdout.writeln('''

  ============================================================
   COUPON  $code
  ============================================================

   Discount   ${args.percent}% off
   Only for   ${args.email}
   Valid to   $until  (end of day)

   Send this to that person. It works on their account and on no
   other one, on any device they sign in on, with or without
   internet. It can be redeemed once.
''');

  if (args.percent == 100) {
    stdout.writeln('''   NOTE  A 100% coupon makes the price zero, so Pro turns on the
         moment it is applied. No money arrives and there is no UTR
         for you to check — this is a giveaway, not a sale.
''');
  }
}

typedef _Args = ({String email, int percent, int days});

/// Reads the flags, and asks for whatever was left out. Double-clicking the
/// batch file with no arguments has to work: that is how this will usually be
/// run, in the middle of a WhatsApp conversation with the person asking for the
/// discount.
_Args? _parse(List<String> argv) {
  final flags = <String, String>{};
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    if (a == '-h' || a == '--help') {
      stdout.writeln('usage: mint_coupon --email <address> --percent <1-100> --days <n>');
      stdout.writeln('       (anything left out is asked for; --days defaults to 30)');
      return null;
    }
    if (a.startsWith('--') && i + 1 < argv.length) {
      flags[a.substring(2).toLowerCase()] = argv[++i];
    }
  }

  final email = _need(flags['email'], 'Email the person signs in with', _looksLikeEmail);
  final percent = _need(flags['percent'], 'Discount percent (1-100)', _percent);
  final days = flags['days'] ?? _ask('Valid for how many days? [30]', allowBlank: true);
  final dayCount = int.tryParse(days.trim());
  if (days.trim().isNotEmpty && (dayCount == null || dayCount < 1)) {
    stderr.writeln('  [X] "--days ${days.trim()}" is not a number of days.');
    exitCode = 2;
    return null;
  }

  return (email: email, percent: int.parse(percent), days: dayCount ?? 30);
}

String _need(String? given, String prompt, String? Function(String) validate) {
  var value = given;
  while (true) {
    if (value != null) {
      final problem = validate(value);
      if (problem == null) return value.trim();
      stdout.writeln('  [!] $problem');
    }
    value = _ask(prompt);
  }
}

String _ask(String prompt, {bool allowBlank = false}) {
  while (true) {
    stdout.write('  $prompt: ');
    final line = stdin.readLineSync() ?? '';
    if (allowBlank || line.trim().isNotEmpty) return line;
  }
}

String? _looksLikeEmail(String v) {
  final t = v.trim();
  if (t.isEmpty) return 'An email address is required.';
  // Deliberately loose. The address only has to match what the account holds;
  // this app is in no position to judge whether a domain is real.
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) return 'That does not look like an email address.';
  return null;
}

String? _percent(String v) {
  final n = int.tryParse(v.trim());
  if (n == null) return 'Enter a whole number.';
  if (n < 1 || n > 100) return 'A discount is between 1 and 100 percent.';
  return null;
}
