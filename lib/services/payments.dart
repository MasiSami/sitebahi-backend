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

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/models.dart';
import '../data/account_repo.dart';

// ActivationCode used to live here and is still reached through this import by
// every screen. It moved to its own file so `tool/mint_activation_code.dart` can
// import it under plain `dart run`, which this library — with url_launcher and
// flutter/foundation in it — cannot be.
export 'activation.dart';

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
/// money.
///
/// Every field comes from [AppConfig], which is fixed when the APK/EXE is built.
/// This used to read the `settings` table so the destination could be edited in
/// Settings, and that was a payment bypass: anyone who installed the app could
/// point the UPI id at their own handle, pay themselves ₹1, submit that UTR and
/// have Pro granted, because offline confirmation can only check that *a*
/// reference exists. Money destination is publisher config, so it lives in the
/// binary and no screen can change it.
@immutable
class PaySetup {
  final String vpa;
  final String payeeName;
  final String razorpayKeyId;

  /// A hosted payment page that can take a card. See [AppConfig.defaultPayPageUrl].
  final String payPageUrl;

  /// `upi_direct` or `razorpay`.
  final String mode;

  const PaySetup({
    required this.vpa,
    required this.payeeName,
    required this.razorpayKeyId,
    required this.mode,
    this.payPageUrl = '',
  });

  /// The one and only setup — whatever this build was compiled with.
  factory PaySetup.publisher() => PaySetup(
        vpa: AppConfig.defaultUpiVpa.trim(),
        payeeName: AppConfig.defaultUpiPayeeName.trim(),
        razorpayKeyId: AppConfig.defaultRazorpayKeyId.trim(),
        payPageUrl: AppConfig.defaultPayPageUrl.trim(),
        mode: AppConfig.defaultRazorpayKeyId.trim().isEmpty ? 'upi_direct' : 'razorpay',
      );

  bool get hasVpa => validVpa(vpa);
  bool get hasRazorpay => razorpayKeyId.isNotEmpty;

  /// Only an `https` page counts. An `http` link would put a card number on the
  /// wire in clear, and a custom scheme would be a way to send the payer into
  /// some other app entirely.
  bool get hasPayPage {
    final u = Uri.tryParse(payPageUrl);
    return u != null && u.scheme == 'https' && u.host.isNotEmpty;
  }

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
      // The platform exception itself is never shown: on Android a refused
      // intent reads as an ActivityNotFoundException naming our own package,
      // which tells a payer nothing and looks like the app broke rather than
      // like the app they picked is missing.
      debugPrint('UPI launch failed for ${app.label}: $e');
      return PayLaunch.failed(
          'No UPI app opened. ${app == UpiApp.any ? 'You may not have one installed' : '${app.label} may not be installed'} — '
          'scan the QR code below instead.',
          uri: u);
    }
  }

  /// A UTR (Unique Transaction Reference) is always 12 digits.
  static bool validUtr(String raw) => RegExp(r'^\d{12}$').hasMatch(raw.trim());
}

// ---------------------------------------------------------------------------
// Hosted payment page (cards, net banking, wallets — every platform)
// ---------------------------------------------------------------------------

/// Opens a hosted payment page in the system browser.
///
/// This is the route that makes Card and Net banking work at all, and the only
/// one that works on Windows as well as on a phone. The gateway's own page takes
/// the card details, so no card number ever touches this app and there is no
/// signature to verify client-side (which could be forged anyway). The payer
/// comes back and enters the reference the gateway gave them, exactly as with
/// UPI, and Pro is granted the same way.
class PayPageGateway {
  final PaySetup setup;
  const PayPageGateway(this.setup);

  String get name => 'Card / net banking';
  bool get isConfigured => setup.hasPayPage;

  /// The reference and amount are appended as query parameters, which every
  /// hosted page provider supports for prefill and reconciliation. Existing
  /// query parameters on the configured URL are preserved.
  Uri uri({required int amountPaise, required String reference}) {
    final base = Uri.parse(setup.payPageUrl);
    return base.replace(queryParameters: {
      ...base.queryParameters,
      'amount': (amountPaise / 100).toStringAsFixed(2),
      'reference': reference,
    });
  }

  Future<PayLaunch> open({required int amountPaise, required String reference}) async {
    if (!isConfigured) return const PayLaunch.failed(unavailableMessage);
    final u = uri(amountPaise: amountPaise, reference: reference);
    try {
      final ok = await launchUrl(u, mode: LaunchMode.externalApplication);
      return ok ? PayLaunch.opened(u) : PayLaunch.failed('The payment page did not open.', uri: u);
    } on Object catch (_) {
      return PayLaunch.failed('No browser could open the payment page.', uri: u);
    }
  }

  static const unavailableMessage =
      'Card and net banking need a payment gateway, which this build has not been '
      'given one of. UPI works right now and the money reaches the same account.';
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
///
/// For an in-app card form this is still the route. For cards *today*, with no
/// server and on every platform, use [PayPageGateway] instead.
class RazorpayGateway {
  final PaySetup setup;
  const RazorpayGateway(this.setup);

  String get name => 'Razorpay';
  bool get isConfigured => setup.hasRazorpay;

  static const unavailableMessage = PayPageGateway.unavailableMessage;

  Future<PayLaunch> open({required PaymentRecord payment}) async {
    if (!isConfigured) return const PayLaunch.failed(unavailableMessage);
    // Deliberately not implemented against a live key that does not exist yet:
    // returning a fake success here would grant Pro without money moving.
    return const PayLaunch.failed(
        'Razorpay checkout is not enabled in this build. Pay by UPI or QR instead.');
  }
}

// ---------------------------------------------------------------------------

/// Chooses the route for a method and keeps the choice in one place.
class Payments {
  final PaySetup setup;
  const Payments(this.setup);

  UpiDirectGateway get upi => UpiDirectGateway(setup);
  RazorpayGateway get razorpay => RazorpayGateway(setup);
  PayPageGateway get payPage => PayPageGateway(setup);

  /// Methods this install can actually complete right now.
  ///
  /// "Can actually complete" is the whole point of this list: an option that
  /// cannot possibly succeed must not be offered. A hosted payment page works on
  /// every platform, so it — not the Razorpay key — is what enables card here.
  List<String> availableMethods() => [
        if (setup.hasVpa && PaySetup.canLaunchUpiApp) PayMethod.upiIntent,
        if (setup.hasVpa) PayMethod.upiQr,
        if (setup.hasPayPage || setup.hasRazorpay) PayMethod.card,
        if (setup.hasPayPage || setup.hasRazorpay) PayMethod.netbanking,
      ];

  /// Why a method is unavailable — shown next to the disabled option so the
  /// user is never left guessing.
  String? blockedReason(String method) => switch (method) {
        PayMethod.upiIntent when !setup.hasVpa => 'No UPI id in this build.',
        PayMethod.upiIntent when !PaySetup.canLaunchUpiApp =>
          'A PC has no UPI app to open. Scan the QR with your phone instead — '
              'it is the same payment to the same account.',
        PayMethod.upiQr when !setup.hasVpa => 'No UPI id in this build.',
        PayMethod.card || PayMethod.netbanking =>
          (setup.hasPayPage || setup.hasRazorpay) ? null : PayPageGateway.unavailableMessage,
        _ => null,
      };

  String noteFor(int months) =>
      '${AppConfig.appName} Pro — $months month${months == 1 ? '' : 's'}';
}
