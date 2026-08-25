/// Payment plumbing — UPI intents, QR payloads and the gateway seam.
///
/// Two routes exist, both driven by [PaySetup] which is read from the `settings`
/// table (Settings ▸ Payment Setup), never hard-coded into the binary:
///
///  * **UPI direct** — money moves from the payer's UPI app straight into your
///    bank account. No gateway, no commission, works with Google Pay, PhonePe,
///    Paytm, any other UPI app, or a scanned QR. The payer types the 12-digit
///    UTR afterwards and the payment sits at `pending_verification` until it is
///    confirmed. Pro is never granted on the strength of "I opened the app".
///  * **Razorpay** — needed for cards, net banking and automatic verification.
///    Requires a key id + a server that can verify the signature. Until those
///    exist, [RazorpayGateway.isConfigured] is false and the UI says so plainly
///    instead of pretending to charge.
///
/// ### About the payee name
/// UPI apps display the name the *bank* has registered against the VPA. The `pn`
/// parameter below is a request, not a guarantee — most apps overwrite it. So a
/// personal VPA will usually show the account holder's own name. The only
/// reliable ways to show a business name instead are a merchant VPA from your
/// bank (`yourbusiness@hdfcbank`) or a gateway checkout. That trade-off is
/// stated on the Payment Setup screen rather than hidden here.
library;

import 'dart:convert';
import 'dart:io' show Platform;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/models.dart';
import '../data/account_repo.dart';

/// Which UPI app to hand the intent to. `any` uses the generic `upi://` scheme
/// and lets the OS show the chooser.
enum UpiApp {
  any('any', 'Any UPI app', 'upi'),
  gpay('gpay', 'Google Pay', 'tez'),
  phonepe('phonepe', 'PhonePe', 'phonepe'),
  paytm('paytm', 'Paytm', 'paytmmp');

  final String id;
  final String label;
  final String scheme;
  const UpiApp(this.id, this.label, this.scheme);

  static UpiApp byId(String id) => values.firstWhere((e) => e.id == id, orElse: () => any);
}

/// Payment methods offered on checkout.
class PayMethod {
  static const upiIntent = 'upi_intent';
  static const upiQr = 'upi_qr';
  static const card = 'card';
  static const netbanking = 'netbanking';
  static const couponFull = 'coupon_full';

  static String label(String m) => switch (m) {
        upiIntent => 'UPI app',
        upiQr => 'Scan QR',
        card => 'Card',
        netbanking => 'Net banking',
        couponFull => 'Coupon (100%)',
        _ => m,
      };
}

/// Everything the payment screens need to know about how this install collects
/// money. Loaded once per checkout so a settings change takes effect at once.
@immutable
class PaySetup {
  final String vpa;
  final String payeeName;
  final String razorpayKeyId;

  /// `upi_direct` or `razorpay`.
  final String mode;

  const PaySetup({
    required this.vpa,
    required this.payeeName,
    required this.razorpayKeyId,
    required this.mode,
  });

  static Future<PaySetup> load([SettingsRepo repo = const SettingsRepo()]) async {
    final s = await repo.all();
    return PaySetup(
      vpa: _orDefault(s[SKey.upiVpa], AppConfig.defaultUpiVpa),
      payeeName: _orDefault(s[SKey.upiPayeeName], AppConfig.defaultUpiPayeeName),
      razorpayKeyId: _orDefault(s[SKey.razorpayKeyId], AppConfig.defaultRazorpayKeyId),
      mode: s[SKey.paymentMode] ?? 'upi_direct',
    );
  }

  /// A saved-but-blank setting must not shadow the shipped default. Clearing the
  /// UPI field in Settings writes an empty string, and `?? default` would then
  /// keep the empty string and leave checkout with nowhere to send money.
  static String _orDefault(String? saved, String fallback) {
    final v = (saved ?? '').trim();
    return v.isEmpty ? fallback.trim() : v;
  }

  bool get hasVpa => validVpa(vpa);
  bool get hasRazorpay => razorpayKeyId.isNotEmpty;

  /// `name@bank` — deliberately strict so a typo is caught before a payer sees it.
  static bool validVpa(String v) => RegExp(r'^[\w.\-]{2,64}@[A-Za-z]{2,32}$').hasMatch(v.trim());

  /// True when the device can hand a `upi://` intent to an installed app.
  /// Desktop cannot, so Windows falls back to the QR.
  static bool get canLaunchUpiApp {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }
}

/// The result of trying to hand a payment to an external app.
@immutable
class PayLaunch {
  final bool opened;
  final String? error;
  final Uri? uri;
  const PayLaunch.opened(this.uri) : opened = true, error = null;
  const PayLaunch.failed(this.error, {this.uri}) : opened = false;
}

// ---------------------------------------------------------------------------
// UPI
// ---------------------------------------------------------------------------

class UpiDirectGateway {
  final PaySetup setup;
  const UpiDirectGateway(this.setup);

  String get name => 'UPI direct';
  bool get isConfigured => setup.hasVpa;

  /// Builds the NPCI deep link. The reference id is the payment row id so a
  /// bank statement can be matched back to a row in `payments`.
  Uri uri({
    required int amountPaise,
    required String reference,
    required String note,
    UpiApp app = UpiApp.any,
  }) =>
      Uri(
        scheme: app.scheme,
        host: app == UpiApp.any ? 'pay' : (app == UpiApp.gpay ? 'upi' : 'pay'),
        path: app == UpiApp.gpay ? '/pay' : null,
        queryParameters: {
          'pa': setup.vpa,
          'pn': setup.payeeName.isEmpty ? AppConfig.appName : setup.payeeName,
          'am': (amountPaise / 100).toStringAsFixed(2),
          'cu': AppConfig.currency,
          'tn': note,
          'tr': reference,
        },
      );

  /// The string encoded into the QR. Always the generic scheme — a QR has to be
  /// readable by every UPI app, not just one.
  String qrPayload({required int amountPaise, required String reference, required String note}) =>
      uri(amountPaise: amountPaise, reference: reference, note: note).toString();

  Future<PayLaunch> open({
    required int amountPaise,
    required String reference,
    required String note,
    UpiApp app = UpiApp.any,
  }) async {
    if (!isConfigured) {
      return const PayLaunch.failed('No UPI id is set up yet. Settings ▸ Payment setup.');
    }
    if (!PaySetup.canLaunchUpiApp) {
      return const PayLaunch.failed(
          'A desktop cannot open a UPI app. Scan the QR with your phone instead.');
    }
    final u = uri(amountPaise: amountPaise, reference: reference, note: note, app: app);
    try {
      final ok = await launchUrl(u, mode: LaunchMode.externalApplication);
      return ok ? PayLaunch.opened(u) : PayLaunch.failed('${app.label} did not open.', uri: u);
    } on Object catch (e) {
      return PayLaunch.failed('${app.label} is not installed on this device. ($e)', uri: u);
    }
  }

  /// A UTR (Unique Transaction Reference) is always 12 digits.
  static bool validUtr(String raw) => RegExp(r'^\d{12}$').hasMatch(raw.trim());
}

// ---------------------------------------------------------------------------
// Razorpay
// ---------------------------------------------------------------------------

/// Cards and net banking need a gateway. This class exists so the rest of the
/// app can be written against it today; it reports itself unconfigured until a
/// key id and a verification endpoint are supplied, and it never fakes a
/// success. Wiring it up means adding the `razorpay_flutter` plugin and calling
/// [AccountRepo.confirmPayment] from the verified webhook — nothing else in the
/// app changes.
class RazorpayGateway {
  final PaySetup setup;
  const RazorpayGateway(this.setup);

  String get name => 'Razorpay';
  bool get isConfigured => setup.hasRazorpay;

  static const unavailableMessage =
      'Card and net-banking payments need a payment gateway account. '
      'Add your Razorpay key in Settings ▸ Payment Setup to switch them on. '
      'UPI works right now without one.';

  Future<PayLaunch> open({required PaymentRecord payment}) async {
    if (!isConfigured) return const PayLaunch.failed(unavailableMessage);
    // Deliberately not implemented against a live key that does not exist yet:
    // returning a fake success here would grant Pro without money moving.
    return const PayLaunch.failed(
        'Razorpay checkout is not enabled in this build. Pay by UPI or QR instead.');
  }
}

// ---------------------------------------------------------------------------
// Offline activation
// ---------------------------------------------------------------------------

/// Turns a paid-but-unverified UPI transfer into Pro without a server.
///
/// SITEBAHI is sideloaded and free, with no backend: money arrives in the
/// owner's bank account, and nothing in the app can see that. So the buyer
/// submits the 12-digit UTR, the owner checks their own bank statement, and
/// the owner replies with the code this class derives. The code only matches
/// that one account, that many months and that one UTR, so it cannot be passed
/// around or reused for a different purchase.
///
/// **Known limit, stated rather than hidden:** the secret ships inside the
/// binary, so someone who decompiles the APK can mint their own code. That is
/// unavoidable without a server. When you are ready to close that gap, move
/// [codeFor] behind an HTTPS endpoint (or a Razorpay webhook that calls
/// `AccountRepo.confirmPayment`) — the screens do not change.
class ActivationCode {
  const ActivationCode._();

  static const _secret = String.fromEnvironment(
    'SITEBAHI_ACTIVATION_SECRET',
    defaultValue: 'sitebahi-offline-activation-v1',
  );

  /// Crockford-style alphabet: no I, L, O or U, so a code read over the phone
  /// cannot be mistyped into a different valid code.
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static String codeFor({required String userId, required int months, required String reference}) {
    final norm = reference.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final digest = sha256.convert(utf8.encode('$_secret|$userId|$months|$norm')).bytes;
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
  }) {
    final clean = input.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
    final expect = codeFor(userId: userId, months: months, reference: reference).replaceAll('-', '');
    if (clean.length != expect.length) return false;
    // Constant-time-ish compare: no early exit on the first wrong character.
    var diff = 0;
    for (var i = 0; i < expect.length; i++) {
      diff |= clean.codeUnitAt(i) ^ expect.codeUnitAt(i);
    }
    return diff == 0;
  }
}

// ---------------------------------------------------------------------------

/// Chooses the route for a method and keeps the choice in one place.
class Payments {
  final PaySetup setup;
  const Payments(this.setup);

  UpiDirectGateway get upi => UpiDirectGateway(setup);
  RazorpayGateway get razorpay => RazorpayGateway(setup);

  /// Methods this install can actually complete right now.
  List<String> availableMethods() => [
        if (setup.hasVpa && PaySetup.canLaunchUpiApp) PayMethod.upiIntent,
        if (setup.hasVpa) PayMethod.upiQr,
        if (setup.hasRazorpay) PayMethod.card,
        if (setup.hasRazorpay) PayMethod.netbanking,
      ];

  /// Why a method is unavailable — shown next to the disabled option so the
  /// user is never left guessing.
  String? blockedReason(String method) => switch (method) {
        PayMethod.upiIntent when !setup.hasVpa => 'No UPI id set up yet.',
        PayMethod.upiIntent when !PaySetup.canLaunchUpiApp => 'Use the QR on a desktop.',
        PayMethod.upiQr when !setup.hasVpa => 'No UPI id set up yet.',
        PayMethod.card || PayMethod.netbanking => setup.hasRazorpay ? null : RazorpayGateway.unavailableMessage,
        _ => null,
      };

  String noteFor(int months) =>
      '${AppConfig.appName} Pro — $months month${months == 1 ? '' : 's'}';
}
