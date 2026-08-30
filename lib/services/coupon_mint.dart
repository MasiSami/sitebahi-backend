/// Discount codes the owner mints by hand, and the app can check with no
/// server and no internet.
///
/// WHY THE FOUR LAUNCH COUPONS HAD TO GO
/// SITEBAHI20, SITEBAHI50, SITEBAHI100 and WELCOME20 were rows seeded into every
/// install. A guessable name on a 100%-off coupon is not a discount, it is a
/// free copy of the app for anybody who types the obvious thing — and since a
/// ₹0 payable activates Pro without the owner being involved at all (there is no
/// gateway to refuse it and no UTR to check), the owner would never even learn
/// it had happened. They are deleted, and nothing is seeded in their place.
///
/// WHAT REPLACES THEM
/// A code that cannot be guessed and cannot be passed around:
///
///   * It is SIGNED. Twelve characters carry the percentage, the expiry date and
///     a 37-bit HMAC-SHA256 tag over both. There is no list of valid codes
///     anywhere — the app recomputes the tag and compares. That is what makes an
///     offline check possible: no lookup, therefore no server.
///   * It is BOUND TO ONE EMAIL. The signed message includes the recipient's
///     address, so a code minted for ramesh@… is refused on every other
///     account. Forwarding it to five friends gets five refusals. This is the
///     part a seeded row could never do.
///   * It EXPIRES, to the day, and the expiry is inside the signature — so it
///     cannot be edited without breaking the code.
///
/// Redemption is still capped at once per account, by `ux_redeem_once`, because
/// the first successful check writes the code into the local `coupons` table and
/// from there the existing redemption machinery does its job untouched.
///
/// THE HONEST LIMIT
/// The secret is compiled into the app, so someone who pulls it out of a binary
/// can mint their own codes. That is the same trade-off `activation.dart` already
/// documents and accepts: the alternative is a server, and the whole app is
/// built to need none. What the binding does guarantee is that a code LEAKED by
/// its recipient — the realistic case, and the one the seeded coupons lost to —
/// is worthless to whoever receives it.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A verified coupon, as read back out of the code itself.
class CouponGrant {
  const CouponGrant({required this.code, required this.percent, required this.expiresAt});

  final String code;
  final int percent;
  final DateTime expiresAt;

  bool get expired => DateTime.now().isAfter(expiresAt);
}

class CouponMint {
  CouponMint._();

  /// Shared with `activation.dart` on purpose: one secret to keep safe, not two.
  /// The message prefix below is what keeps the two uses apart, so a coupon code
  /// can never be replayed as an activation code or the other way round.
  static const _secret = String.fromEnvironment(
    'SITEBAHI_ACTIVATION_SECRET',
    defaultValue: 'sitebahi-offline-activation-v1',
  );

  /// Crockford base32: no I, L, O or U. Removes every pair a person can misread
  /// or mis-hear, which matters because these get read out over a phone call.
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static const _codeLength = 12; // 12 x 5 bits = 60
  static const _percentBits = 7; // 0..100
  static const _dayBits = 16; // days since epoch; runs out in 2149
  static const _sigBits = 37;

  /// True when the build was given the owner's own secret. A code minted by a
  /// build without it is valid only against other such builds, which is exactly
  /// what you want: a public-default code must not open a paid release.
  static bool get hasPrivateSecret => _secret != 'sitebahi-offline-activation-v1';

  /// Mints the code to hand to one person. [percent] is 1..100.
  ///
  /// Throws [ArgumentError] rather than returning something unusable — a mistyped
  /// percentage that silently became 0% would be discovered by the customer.
  static String issue({
    required String email,
    required int percent,
    required DateTime expires,
  }) {
    final who = normaliseEmail(email);
    if (who.isEmpty || !who.contains('@')) {
      throw ArgumentError.value(email, 'email', 'A coupon has to be bound to an email address');
    }
    if (percent < 1 || percent > 100) {
      throw ArgumentError.value(percent, 'percent', 'Must be between 1 and 100');
    }
    final days = _dayNumber(expires);
    if (days <= _dayNumber(DateTime.now())) {
      throw ArgumentError.value(expires, 'expires', 'The expiry date is already past');
    }
    if (days >= (1 << _dayBits)) {
      throw ArgumentError.value(expires, 'expires', 'Too far in the future to encode');
    }
    return _format(_encode(who: who, percent: percent, days: days));
  }

  /// Checks a code the user typed against the account they are typing it on.
  /// Returns null for anything that does not verify — a wrong code, a code for
  /// somebody else, or a code with a digit changed. Deliberately one answer for
  /// all three: telling a stranger "right code, wrong account" would confirm the
  /// code is real and invite them to hunt for the account it belongs to.
  static CouponGrant? verify({required String code, required String email}) {
    final raw = _clean(code);
    if (raw.length != _codeLength) return null;

    var value = 0;
    for (final ch in raw.codeUnits) {
      final i = _alphabet.indexOf(String.fromCharCode(ch));
      if (i < 0) return null;
      value = (value << 5) | i;
    }

    final sig = value & ((1 << _sigBits) - 1);
    final days = (value >> _sigBits) & ((1 << _dayBits) - 1);
    final percent = (value >> (_sigBits + _dayBits)) & ((1 << _percentBits) - 1);
    if (percent < 1 || percent > 100) return null;

    final who = normaliseEmail(email);
    if (_tag(who: who, percent: percent, days: days) != sig) return null;

    // The day number is a UTC count, but the expiry a person was told is a
    // calendar date. Converting the UTC midnight to local time would land on the
    // previous evening east of Greenwich and cut a day off every code, so the
    // calendar fields are carried across and the local end of that day is used.
    final onDay = DateTime.fromMillisecondsSinceEpoch(days * 86400000, isUtc: true);
    return CouponGrant(
      code: _format(raw),
      percent: percent,
      expiresAt: DateTime(onDay.year, onDay.month, onDay.day, 23, 59, 59),
    );
  }

  /// Lower-cased and trimmed. Gmail's dots and `+tags` are deliberately NOT
  /// normalised away: the address the owner types is the address that must
  /// match, and quietly treating two different strings as one would let a single
  /// coupon work on two accounts.
  static String normaliseEmail(String email) => email.trim().toLowerCase();

  /// The display form, in threes-and-fours groups people can read aloud.
  static String _format(String raw) {
    final b = StringBuffer();
    for (var i = 0; i < raw.length; i += 4) {
      if (i > 0) b.write('-');
      b.write(raw.substring(i, i + 4 > raw.length ? raw.length : i + 4));
    }
    return b.toString();
  }

  /// Strips whatever a person put between the groups, and folds the letters
  /// Crockford says are interchangeable. Somebody reading a code off a WhatsApp
  /// message will type O for 0 and l for 1; refusing that is refusing a paying
  /// customer over a font.
  static String _clean(String input) {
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

  static String _encode({required String who, required int percent, required int days}) {
    final value = (percent << (_sigBits + _dayBits)) |
        (days << _sigBits) |
        _tag(who: who, percent: percent, days: days);
    final out = StringBuffer();
    for (var i = 0; i < _codeLength; i++) {
      final shift = (_codeLength - 1 - i) * 5;
      out.write(_alphabet[(value >> shift) & 31]);
    }
    return out.toString();
  }

  /// The low [_sigBits] bits of HMAC-SHA256 over the whole grant. `coupon-v1`
  /// is domain separation: the same secret signs activation codes, and a tag
  /// computed over one must never validate as the other.
  static int _tag({required String who, required int percent, required int days}) {
    final mac = Hmac(sha256, utf8.encode(_secret))
        .convert(utf8.encode('coupon-v1|$who|$percent|$days'));
    var v = 0;
    for (var i = 0; i < 8; i++) {
      v = (v << 8) | mac.bytes[i];
    }
    return v & ((1 << _sigBits) - 1);
  }

  /// Whole days since the Unix epoch, in UTC so a timezone cannot shift a code's
  /// last valid day by one.
  static int _dayNumber(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;
}
