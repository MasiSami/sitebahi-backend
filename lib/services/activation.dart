/// Offline activation codes — the one thing the owner has to send by hand.
///
/// Kept in its own file, importing nothing from Flutter, for a reason that is
/// easy to undo by accident: `tool/mint_activation_code.dart` runs under plain
/// `dart run` and imports this. Add a Flutter import here and that tool stops
/// working — at which point the owner has no way to answer a buyer who has
/// already paid, and the temptation is to hand-copy the derivation into the
/// script. Two copies of it is the worst outcome available: they agree until the
/// day one changes, and then codes stop matching for reasons nobody can see.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Turns a paid-but-unverified UPI transfer into Pro without a server.
///
/// SITEBAHI is sideloaded and free, with no backend: money arrives in the
/// owner's bank account, and nothing in the app can see that. So the buyer
/// submits the 12-digit UTR, the owner checks their own bank statement, and the
/// owner replies with the code this class derives.
///
/// The code is derived from four things, and needs all four to match:
///
///   * the account it was issued to, so it cannot be passed to a friend;
///   * the number of months, so a 1-month code cannot open 12;
///   * the bank reference, so it names one transfer;
///   * the payment row, so it opens *that* purchase and no later one.
///
/// The last of those is what stops a replay. Without it the signed tuple is three
/// values the buyer holds — their own account, the months they chose and the UTR
/// from their own bank app — so keeping last month's code and re-entering last
/// month's UTR would renew for nothing, for ever. Nothing would have to be
/// decompiled; the buyer would only have to not delete a message. `payments.utr`
/// is unique as well (`ux_pay_utr`), so the two controls have to be defeated
/// together rather than one at a time.
///
/// **Known limit, stated rather than hidden:** the secret ships inside the
/// binary, so someone who decompiles the APK can mint their own code. That is
/// unavoidable without a server, and it is why nothing in the app itself calls
/// [codeFor] — minting lives in a tool the owner runs, not in the copy every
/// buyer installs. When you are ready to close the gap properly, put [codeFor]
/// behind an HTTPS endpoint (or a Razorpay webhook that calls
/// `AccountRepo.confirmPayment`) — the screens do not change.
class ActivationCode {
  const ActivationCode._();

  static const _secret = String.fromEnvironment(
    'SITEBAHI_ACTIVATION_SECRET',
    defaultValue: 'sitebahi-offline-activation-v1',
  );

  /// True when the build carries a real secret rather than the constant printed
  /// in the repository. The minting tool refuses to issue codes without one,
  /// because a code signed with the public default is one anybody can forge.
  static bool get hasPrivateSecret => _secret != 'sitebahi-offline-activation-v1';

  /// Crockford-style alphabet: no I, L, O or U, so a code read over the phone
  /// cannot be mistyped into a different valid code.
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// The code to send a buyer. [paymentId] is the "Payment ref" line in the
  /// message the app asks them to send, so it arrives together with the UTR.
  static String codeFor({
    required String userId,
    required int months,
    required String reference,
    required String paymentId,
  }) {
    final norm = reference.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final digest = sha256.convert(utf8.encode('$_secret|$userId|$months|$norm|$paymentId')).bytes;
    final out = StringBuffer();
    for (var i = 0; i < 8; i++) {
      out.write(_alphabet[digest[i] % _alphabet.length]);
      if (i == 3) out.write('-');
    }
    return out.toString();
  }

  static bool verify({
    required String input,
    required String userId,
    required int months,
    required String reference,
    required String paymentId,
  }) {
    final clean = input.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
    final expect = codeFor(
      userId: userId,
      months: months,
      reference: reference,
      paymentId: paymentId,
    ).replaceAll('-', '');
    if (clean.length != expect.length) return false;
    // Constant-time-ish compare: no early exit on the first wrong character.
    var diff = 0;
    for (var i = 0; i < expect.length; i++) {
      diff |= clean.codeUnitAt(i) ^ expect.codeUnitAt(i);
    }
    return diff == 0;
  }
}
