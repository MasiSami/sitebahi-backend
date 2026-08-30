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

  /// Mints the code the owner reads out. Runs on the owner's PC.
  static String issueOwnerCode({required String email, required DateTime lastValidDay}) {
    final who = normaliseEmail(email);
    if (who.isEmpty || !who.contains('@')) {
      throw ArgumentError.value(email, 'email', 'A reset code has to be bound to an email address');
    }
    final day = dayNumber(lastValidDay);
    if (day < dayNumber(DateTime.now())) {
      throw ArgumentError.value(lastValidDay, 'lastValidDay', 'That day is already past');
    }
    if (day >= (1 << _dayBits)) {
      throw ArgumentError.value(lastValidDay, 'lastValidDay', 'Too far in the future to encode');
    }
    final value = (day << _sigBits) | _tag(who: who, day: day);
    final out = StringBuffer();
    for (var i = 0; i < _codeLength; i++) {
      out.write(_alphabet[(value >> ((_codeLength - 1 - i) * 5)) & 31]);
    }
    return format(out.toString());
  }

  /// True when [code] was minted for [email] and today is not past its last
  /// valid day. One answer for every kind of failure on purpose: telling a
  /// stranger "right code, wrong account" confirms the code is real.
  static bool verifyOwnerCode({required String code, required String email}) {
    final raw = clean(code);
    if (raw.length != _codeLength) return false;

    var value = 0;
    for (final ch in raw.codeUnits) {
      final i = _alphabet.indexOf(String.fromCharCode(ch));
      if (i < 0) return false;
      value = (value << 5) | i;
    }
    final sig = value & ((1 << _sigBits) - 1);
    final day = (value >> _sigBits) & ((1 << _dayBits) - 1);
    if (_tag(who: normaliseEmail(email), day: day) != sig) return false;
    return day >= dayNumber(DateTime.now());
  }

  static int _tag({required String who, required int day}) {
    final mac = Hmac(sha256, utf8.encode(_secret)).convert(utf8.encode('reset-v1|$who|$day'));
    var v = 0;
    for (var i = 0; i < 4; i++) {
      v = (v << 8) | mac.bytes[i];
    }
    return v & ((1 << _sigBits) - 1);
  }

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
