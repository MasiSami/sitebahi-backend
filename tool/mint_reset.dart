/// Mints one password-reset code. **Runs on the owner's PC, never on a phone.**
///
///     dart run -DSITEBAHI_ACTIVATION_SECRET=<secret> tool/mint_reset.dart \
///         --email ramesh@example.com --days 1
///
/// Or just run `scripts\make_reset.bat`, which reads the secret out of
/// `secrets.properties` and asks for the address.
///
/// WHEN YOU NEED THIS
/// Somebody has forgotten their password and this build has no mail server of its
/// own, so the app cannot email them a code. They message you; you mint eight
/// characters and read them out. They type them into Forgot password along with
/// the new password they want, and they are back in.
///
/// It is bound to the one address, so it cannot be turned on anybody else's
/// account — check the address against what they signed up with before you mint,
/// because a code for the wrong address simply will not work and they will ring
/// back. It stops working at the end of the day you choose, and one day is
/// normally the right answer.
library;

import 'dart:io';

import 'package:sitebahi/services/password_reset.dart';

void main(List<String> argv) {
  final args = _parse(argv);
  if (args == null) return;

  // Refused, not warned about: a code signed with the public default from the
  // source is one that any reader of the repository can also mint, and a reset
  // code anybody can mint is a way into every account. If this fires, the secret
  // did not reach the tool — check secrets.properties.
  if (!PasswordReset.hasPrivateSecret) {
    stderr.writeln('''
  [X] This build has no private activation secret, so any reset code it mints
      could be minted by anyone who has read the source.

      Put your own secret in secrets.properties (activation_secret=...) and run
      this through scripts\\make_reset.bat, which passes it in for you.
''');
    exitCode = 2;
    return;
  }

  final lastDay = DateTime.now().add(Duration(days: args.days - 1));
  final String code;
  try {
    code = PasswordReset.issueOwnerCode(email: args.email, lastValidDay: lastDay);
  } on ArgumentError catch (e) {
    stderr.writeln('  [X] ${e.message}');
    exitCode = 2;
    return;
  }

  final until = '${lastDay.day.toString().padLeft(2, '0')}'
      '-${lastDay.month.toString().padLeft(2, '0')}-${lastDay.year}';

  stdout.writeln('''

  ============================================================
   RESET CODE  $code
  ============================================================

   For        ${args.email}
   Works to   $until  (end of day)

   Read this out to them. In the app: Log in -> Forgot password ->
   that address -> this code -> the new password they want.

   It works on that address and on no other, on any device, with
   or without internet. Once they set a password it is spent.
''');
}

typedef _Args = ({String email, int days});

/// Reads the flags and asks for whatever was left out — double-clicking the batch
/// file has to work, because that is how this gets run: mid-conversation with
/// somebody who cannot get into their account.
_Args? _parse(List<String> argv) {
  final flags = <String, String>{};
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    if (a == '-h' || a == '--help') {
      stdout.writeln('usage: mint_reset --email <address> --days <n>');
      stdout.writeln('       (anything left out is asked for; --days defaults to 1)');
      return null;
    }
    if (a.startsWith('--') && i + 1 < argv.length) {
      flags[a.substring(2).toLowerCase()] = argv[++i];
    }
  }

  var email = flags['email'];
  while (true) {
    if (email != null) {
      final problem = _looksLikeEmail(email);
      if (problem == null) break;
      stdout.writeln('  [!] $problem');
    }
    email = _ask('Email address on the account');
  }

  final days = flags['days'] ?? _ask('Good for how many days? [1]', allowBlank: true);
  final n = int.tryParse(days.trim());
  if (days.trim().isNotEmpty && (n == null || n < 1)) {
    stderr.writeln('  [X] "--days ${days.trim()}" is not a number of days.');
    exitCode = 2;
    return null;
  }

  return (email: email.trim(), days: n ?? 1);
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
  // Deliberately loose: the address only has to match what the account holds.
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) {
    return 'That does not look like an email address.';
  }
  return null;
}
