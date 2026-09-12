/// Delivering a password-reset code by email, through the owner's own script.
///
/// WHAT THIS CHANGES FOR SOMEBODY LOCKED OUT
/// Before this file, forgetting a password meant messaging the owner on WhatsApp
/// and waiting for them to run `scripts\make_reset.bat` and read eight characters
/// back. That path still exists and still works with no network at all — see
/// `password_reset.dart` — but it needs a human awake at the other end. With this
/// installed the flow is the one people expect: type the address, tap Get code,
/// read the six digits out of the inbox, choose a new password.
///
/// WHY IT IS A FILE OF ITS OWN, TWICE OVER
/// It cannot live in `password_reset.dart`, because that file must keep running
/// under a plain `dart run`: `tool/mint_reset.dart` imports it so the owner can
/// mint an offline code without a Flutter toolchain, and this file reaches for
/// `events_api.dart`, which pulls in sqflite through the ledger.
///
/// It also should not live in `events_api.dart`. What it sends is not an event —
/// it is a request that makes the owner's Google account send mail to a stranger,
/// which is the single most abusable thing this endpoint can be asked to do. It
/// gets its own signature prefix so that no signature made for any other purpose
/// can be replayed as "mail this text to this address", and its own vocabulary of
/// refusals, because "wait half an hour" and "the owner's daily quota is spent"
/// are different sentences to a foreman standing outside a locked app.
///
/// WHAT IS AND IS NOT TRUSTED HERE
/// The app decides the code, hashes it, and stores only the hash — the script
/// never learns whether an address has an account, and cannot reset anything. The
/// script decides whether to send at all, rate-limits per address and per day,
/// and writes the message body itself from the six digits. Neither side trusts
/// the other with more than it needs, which is why a stolen copy of this app
/// cannot be turned into a mail cannon: everything it could ask for is capped on
/// the far side, by a script it cannot edit.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

import '../core/config.dart';
import 'events_api.dart';
import 'password_reset.dart';

/// HMAC-SHA256 over `resetmail-v1|` + [body], hex.
///
/// The fifth and last thing the one shared secret signs, and the prefix is doing
/// real work rather than being tidy. The other four — activation codes, coupons,
/// `event-v1|` uploads, `pay-v1|` payment requests — are all signatures a device
/// or a sheet may legitimately hold. If any of them also verified here, holding
/// one would be permission to send mail from the owner's address. Each prefixes
/// its own message, and `Code.gs` refuses this action outright when the script
/// has no secret at all: an unsigned event costs a row somebody can delete, an
/// unsigned mailer costs a sending reputation nobody can get back.
String resetMailSignature(String body) =>
    Hmac(sha256, utf8.encode(AppConfig.activationSecret))
        .convert(utf8.encode('resetmail-v1|$body'))
        .toString();

/// Asks the owner's Apps Script endpoint to mail one six-digit code.
///
/// Installed into [ResetMailer.mailer] from `main` when an endpoint is compiled
/// in. When it is not, the field stays null, `AccountRepo.beginPasswordReset`
/// answers `ResetRoute.askOwner`, and the screen shows the WhatsApp route — which
/// is exactly how every build before this one behaved.
class EndpointResetMailer implements ResetMailer {
  const EndpointResetMailer();

  /// The same endpoint the events and the payment requests go to. One URL, one
  /// script, one deploy: an owner who has already set up event upload gets email
  /// reset with no extra configuration and no rebuild.
  static String get url => AppConfig.backendUrl.isNotEmpty
      ? '${AppConfig.backendUrl}/api/resetmail'
      : EventUpload.url;

  /// `https` only, and for a sharper reason than usual: this request body is
  /// somebody's email address next to a code that unlocks their account. On a
  /// shared site wifi, in the clear, that is the whole reset handed to anyone
  /// listening.
  static bool get isConfigured {
    if (url.isEmpty) return false;
    final u = Uri.tryParse(url);
    return u != null && u.isScheme('https') && u.host.isNotEmpty;
  }

  /// Longer than a screen tap wants, and deliberately so. `MailApp.sendEmail` is
  /// a synchronous send inside the script, so the reply does not come back until
  /// the mail has actually left. Giving up early would show a failure for a mail
  /// that then arrives, which is worse than a slow spinner: the person stops
  /// watching the inbox the code is sitting in.
  static const _timeout = Duration(seconds: 30);

  @override
  Future<void> send({
    required String email,
    required String code,
    required String appName,
  }) async {
    if (!isConfigured) throw const EventsApiError(notConfiguredMessage);
    // Three fields, no more. Nothing here reaches the message body — the script
    // writes that itself from `code` — and `app` is only so the owner can tell
    // which of their scripts asked, if they ever run two.
    final body = jsonEncode({'app': appName, 'email': email, 'code': code});
    final base = Uri.parse(url);
    final sig = resetMailSignature(body);
    final uri = base.replace(queryParameters: {
      ...base.queryParameters,
      'action': 'resetmail',
      'sig': sig,
    });
    checkReply(await httpPostText(uri, body, timeout: _timeout, signature: sig));
  }

  /// Throws unless the script says it sent the mail.
  ///
  /// Split out and pure for the same reason `PayGateway.parseStatus` is: this is
  /// the half where being wrong is visible to a locked-out user, and it can be
  /// tested exhaustively without a socket. The endpoint must be `https`, so a
  /// local test server cannot stand in for it.
  ///
  /// Silence is not consent. An Apps Script deployed to "Only myself" answers an
  /// HTML sign-in page with status 200, and a captive wifi portal answers its own
  /// login page; a build that read either as success would tell somebody to go and
  /// check an inbox that will stay empty. So only an explicit `ok:true` counts,
  /// and everything else raises the reason.
  @visibleForTesting
  static void checkReply(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const EventsApiError(_notJsonMessage);
    }
    if (decoded is! Map) throw const EventsApiError(_notJsonMessage);
    final m = decoded.cast<String, Object?>();
    if (m['ok'] == true) return;
    final err = '${m['error'] ?? 'refused'}';
    throw EventsApiError(switch (err) {
      // The two rate limits, which are the refusals a real person will actually
      // meet. Both name the wait, because "try again later" invites trying again
      // in ten seconds.
      'too-many' => 'Three codes have already been sent to that address. Wait '
          '${_minutes(m['retryMinutes'])} and ask again, or ask the owner for a '
          'code now.',
      'daily-cap' || 'quota' =>
        'The owner\'s email allowance for today is used up, so no code could be '
            'sent. Ask the owner for a code — they can give you one straight away.',
      // The address the script would not accept. Worth saying plainly: the usual
      // cause is a typo at sign-up that nobody has noticed until this moment.
      'bad-email' =>
        'The owner\'s endpoint would not accept that email address. Check it for '
            'a typo, or ask the owner for a code instead.',
      // Everything from here down is a fault in the setup rather than anything
      // the person at the screen did, so every message ends by pointing at the
      // route that still works.
      'bad signature' || 'bad-code' =>
        'This app and the owner\'s endpoint do not agree on how to prove a '
            'request, so no email was sent. Ask the owner for a code instead.',
      // Not reachable from a build that is working — the body is three short
      // fields — so this is here to be a sentence rather than a stack trace if it
      // ever is.
      'empty body' || 'body too large' =>
        'This app sent a request the owner\'s endpoint would not read, so no '
            'email was sent. Ask the owner for a code instead.',
      'unknown-action' =>
        'The owner\'s endpoint is an older version that cannot send email yet. '
            'Ask the owner for a code instead — that route works today.',
      'send-failed' =>
        'The owner\'s endpoint tried to send the email and could not. Ask the '
            'owner for a code instead.',
      // Separated from send-failed because it is the one failure with a remedy,
      // and the remedy belongs to the owner rather than to the person locked out.
      // Worded so that reading it down a phone line is enough to get it fixed.
      'not-authorized' =>
        'The owner has not switched on email sending yet, so no code could be '
            'sent. Ask the owner for a code now — and tell them to open their Apps '
            'Script editor, run any function once, and accept the permission that '
            'asks to send email. It is asked for once and never again.',
      _ => 'No email was sent ($err). Ask the owner for a code instead.',
    });
  }

  /// The script sends `retryMinutes`, but a message a person reads must not turn
  /// into "wait null minutes" because a field was missing or arrived as a string.
  /// Apps Script stringifies numbers about half the time.
  static String _minutes(Object? v) {
    final n = switch (v) {
      int i => i,
      num x => x.toInt(),
      String s => int.tryParse(s) ?? 0,
      _ => 0,
    };
    return n <= 0 ? 'half an hour' : '$n minutes';
  }

  static const notConfiguredMessage =
      'This build cannot send email. Ask the owner for a reset code instead.';

  static const _notJsonMessage =
      'The owner\'s endpoint answered with something that is not JSON, so no '
      'email was sent. Ask the owner for a code instead.';
}
