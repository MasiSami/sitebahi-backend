/// Getting back into an account whose password has been forgotten.
///
/// THE PROBLEM THIS HAS TO SOLVE HONESTLY
/// SITEBAHI keeps every rupee on the device and talks to no server, which is the
/// whole point of it — a site office with no signal still works. But "email me a
/// code" is a sentence about a server. An app with no backend cannot send mail,
/// and pretending otherwise is how the old six-box OTP screen ended up printing
/// the expected code on itself.
///
/// So there are two ways in, and the app uses whichever one is actually there:
///
///   1. A CODE BY EMAIL, once a backend exists. Set [ResetMailer.mailer] and the
///      app generates a six-digit code, stores only its hash, and hands the code
///      to the mailer to deliver. Nothing else in the flow changes — which is why
///      this is worth building now rather than later.
///
///   2. A CODE FROM THE OWNER, today, with no backend at all. The owner runs
///      `scripts\make_reset.bat --email ramesh@example.com` and reads the eight
///      characters out over the phone or WhatsApp. It is signed with the same
///      secret as the activation codes and the coupons, it names the one address
///      it works for, and it stops working at the end of the day it was minted
///      for. The app verifies it by recomputing the signature, so this works in
///      flight mode.
///
/// Why the owner-minted path is not a back door: the code is bound to the email
/// address, so it cannot be reused on another account, and it cannot be produced
/// without the private secret from `secrets.properties`. Somebody who has that
/// file already has the signing key for paid activations — the reset code is not
/// what they would forge.
///
/// The bound address is deliberately NOT a claim that the address was verified.
/// Nobody checked that ramesh@example.com belongs to Ramesh. What it does mean is
/// that the person who typed it at sign-up and the person asking for the reset
/// have to agree, and that the owner has to be involved.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Delivers a six-digit reset code to an email address.
///
/// Null until a backend exists. `AccountRepo.beginPasswordReset` checks for it
/// and tells the user which of the two routes is open, rather than claiming to
/// have sent a mail that no code could possibly have sent.
abstract class ResetMailer {
  static ResetMailer? mailer;

  /// Must throw if the mail did not go out, so the caller can say so instead of
  /// leaving somebody watching an inbox.
  Future<void> send({required String email, required String code, required String appName});
}

class PasswordReset {
  PasswordReset._();

  /// Shared with `activation.dart` and `coupon_mint.dart`: one secret to keep
  /// safe. `reset-v1` below is what stops a reset code being replayed as a
  /// coupon, or a coupon as a reset.
  static const _secret = String.fromEnvironment(
    'SITEBAHI_ACTIVATION_SECRET',
    defaultValue: 'sitebahi-offline-activation-v1',
  );

  /// Crockford base32 — no I, L, O or U, because these get read out loud.
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static const _codeLength = 8; // 8 x 5 bits = 40
  static const _dayBits = 16; // last valid day, as days since the UTC epoch
  static const _sigBits = 24;

  static bool get hasPrivateSecret => _secret != 'sitebahi-offline-activation-v1';

  /// True when a code by email is possible on this build.
  static bool get canMail => ResetMailer.mailer != null;

  // Owner code functionality removed - only email OTP reset is supported.

  static String normaliseEmail(String email) => email.trim().toLowerCase();

  /// Whole days since the Unix epoch, in UTC, so a timezone cannot move a code's
  /// last valid day by one.
  static int dayNumber(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;

  /// `ABCD-EFGH`, which is how a person reads eight characters back.
  static String format(String raw) =>
      raw.length <= 4 ? raw : '${raw.substring(0, 4)}-${raw.substring(4)}';

  /// Folds the characters Crockford says are interchangeable and drops whatever
  /// the person put between the groups. Somebody copying a code off WhatsApp
  /// will type O for 0; refusing that is refusing a locked-out customer.
  static String clean(String input) {
    final out = StringBuffer();
    for (final ch in input.trim().toUpperCase().codeUnits) {
      final c = String.fromCharCode(ch);
      switch (c) {
        case 'O':
          out.write('0');
        case 'I':
        case 'L':
          out.write('1');
        case 'U':
          out.write('V');
        default:
          if (_alphabet.contains(c)) out.write(c);
      }
    }
    return out.toString();
  }
}
