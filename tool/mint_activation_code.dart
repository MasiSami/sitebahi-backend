/// Mints one Pro activation code. **Runs on the owner's PC, never on a phone.**
///
/// Do not call this from the app. The whole point of an offline activation is
/// that the code comes from somewhere the buyer cannot reach; a "generate code"
/// button inside the copy every buyer installs would hand them the answer to
/// their own question. That is why nothing under `lib/features/` imports
/// [ActivationCode.codeFor].
///
/// Run it through `scripts\mint_code.bat`, which reads the secret out of
/// `secrets.properties` for you. By hand:
///
///     dart run -DSITEBAHI_ACTIVATION_SECRET=<secret> tool/mint_activation_code.dart \
///         --account <account id> --months 1 --utr <12 digits> --ref <payment ref>
///
/// The four values are the ones the buyer sends: the app's "Send details" button
/// composes a message containing all of them.
library;

import 'dart:io';

import 'package:sitebahi/services/activation.dart';

void main(List<String> argv) {
  final args = _parse(argv);
  if (args == null) return;

  // Refused rather than warned about. A code signed with the public default in
  // the source is one anyone who has read the repository can also produce, so
  // issuing it would give a buyer something that looks like proof of purchase
  // and is not. If this fires, the secret did not reach the tool — check
  // secrets.properties and use scripts\mint_code.bat.
  if (!ActivationCode.hasPrivateSecret) {
    stderr.writeln('No private activation secret was passed in.');
    stderr.writeln('');
    stderr.writeln('Run scripts\\mint_code.bat instead of dart directly, or pass');
    stderr.writeln('  -DSITEBAHI_ACTIVATION_SECRET=<the value in secrets.properties>');
    stderr.writeln('');
    stderr.writeln('Refusing to sign with the public default: a code made with it');
    stderr.writeln('is one any reader of the source can forge.');
    exitCode = 2;
    return;
  }

  final code = ActivationCode.codeFor(
    userId: args.account,
    months: args.months,
    reference: args.utr,
    paymentId: args.ref,
  );

  stdout.writeln('');
  stdout.writeln('  Account : ${args.account}');
  stdout.writeln('  Months  : ${args.months}');
  stdout.writeln('  UTR     : ${args.utr}');
  stdout.writeln('  Ref     : ${args.ref}');
  stdout.writeln('');
  stdout.writeln('  Activation code:  $code');
  stdout.writeln('');
  stdout.writeln('  Send that to the buyer. It only opens this one payment — a');
  stdout.writeln('  different account, month count, UTR or ref gives a different');
  stdout.writeln('  code, and the same UTR cannot be used twice.');
  stdout.writeln('');
}

typedef _Args = ({String account, int months, String utr, String ref});

/// Reads `--flag value` pairs, and asks for anything missing.
///
/// Prompting matters more than it looks: the alternative is the owner pasting a
/// long command line into a terminal with a buyer waiting, and a typo in the UTR
/// produces a perfectly valid code for the wrong transfer — which fails on the
/// buyer's screen with nothing to say why.
_Args? _parse(List<String> argv) {
  final flags = <String, String>{};
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    if (a == '-h' || a == '--help') {
      stdout.writeln('usage: mint_activation_code --account <id> --months <n> '
          '--utr <12 digits> --ref <payment ref>');
      stdout.writeln('       (anything left out is asked for)');
      return null;
    }
    if (a.startsWith('--') && i + 1 < argv.length) {
      flags[a.substring(2).toLowerCase()] = argv[++i];
    }
  }

  final account = _need(flags['account'], 'Account id', _notEmpty);
  final utr = _need(flags['utr'], 'UTR (12 digits)', _twelveDigits);
  final ref = _need(flags['ref'] ?? flags['payment'], 'Payment ref', _notEmpty);
  final monthsRaw = _need(flags['months'], 'Months (1 / 3 / 6 / 12)', _positiveInt);

  return (account: account, months: int.parse(monthsRaw), utr: utr, ref: ref);
}

String _need(String? given, String label, String? Function(String) check) {
  var value = given?.trim() ?? '';
  while (true) {
    if (value.isNotEmpty) {
      final problem = check(value);
      if (problem == null) return value;
      stdout.writeln('  $problem');
    }
    stdout.write('$label: ');
    value = (stdin.readLineSync() ?? '').trim();
  }
}

String? _notEmpty(String v) => v.isEmpty ? 'Required.' : null;

String? _twelveDigits(String v) => RegExp(r'^\d{12}$').hasMatch(v)
    ? null
    : 'A UTR is exactly 12 digits — this has ${v.length}. It must match the '
        'buyer\'s message character for character.';

String? _positiveInt(String v) {
  final n = int.tryParse(v);
  return n != null && n > 0 ? null : 'A whole number of months.';
}
