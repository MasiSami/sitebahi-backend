/// Payment plumbing — UPI intents, the copy-the-id route, and the gateway seam.
///
/// Payment helpers for the legacy local checkout and UPI launcher.
///
///  * **Gateway checkout** ([AutoPayGateway]) — the owner's endpoint creates a
///    hosted payment page, the payer pays on it by card, UPI, net banking or
///    wallet, and the app then asks the endpoint whether that reference was
///    paid. A signed "yes" is the only thing in the app that grants Pro without
///    a human, because it is the only answer that comes from something that can
///    actually see the money. Available in any build that has an events
///    endpoint whose script has gateway keys; needs no rebuild to switch on.
///  * **UPI direct** — money moves from the payer's UPI app straight into the
///    owner's bank account. The active backend checkout submits the completed
///    payment for Telegram verification; it never asks the payer for a UTR.
///
/// Everything about the destination comes from [PaySetup], which is fixed when
/// the binary is built and cannot be edited from any screen.
///
/// ### About the payee name
/// UPI apps display the name the *bank* has registered against the VPA. The `pn`
/// parameter below is a request, not a guarantee — most apps overwrite it. So a
/// personal VPA will usually show the account holder's own name. The only
/// reliable ways to show a business name instead are a merchant VPA from your
/// bank (`yourbusiness@hdfcbank`) or a gateway checkout, which is one more
/// reason [AutoPayGateway] exists.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/models.dart';
import 'events_api.dart' show EventsApiError;
import 'pay_gateway.dart';

// ActivationCode used to live here and is still reached through this import by
// every screen. It moved to its own file so `tool/mint_activation_code.dart` can
// import it under plain `dart run`, which this library — with url_launcher and
// flutter/foundation in it — cannot be.
export 'activation.dart';
// Re-exported so a screen importing payments.dart gets the whole vocabulary of a
// purchase, gateway states included, from one import.
export 'pay_gateway.dart' show PayGateway, PayLink, PayLinkState, PayLinkStatus;
/// Which UPI app to hand the intent to. `any` uses the generic `upi://` scheme
/// and lets the OS show the chooser.
///
/// The `scheme` field is kept for the manifest's `<queries>` block and for
/// tests, but is no longer used to build the URI — see [UpiDirectGateway.uri].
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

  /// The UPI id is copied and pasted into the payer's own app by hand.
  ///
  /// This replaced the scan-a-QR route. A QR and a typed-in UPI id are the same
  /// payment to the same account, but a QR is worse in the one way that matters
  /// here: it is a picture of a payee, so it can be photographed and forwarded,
  /// and no app that reads one can be told what name to display. Both routes are
  /// now the fallback rather than the offer — see [PayGateway], which is what a
  /// payer sees when the owner's endpoint is configured.
  static const upiManual = 'upi_manual';

  /// Kept only so rows written by earlier versions still have a label. Nothing
  /// creates one any more; it is not in [Payments.availableMethods].
  static const upiQr = 'upi_qr';
  static const card = 'card';
  static const netbanking = 'netbanking';
  static const couponFull = 'coupon_full';

  /// Not offered as a choice — it is what a row becomes once a gateway page has
  /// been opened for it. The payer picks card or UPI on the gateway's own page, so
  /// this app never learns which, and claiming either would be a guess.
  static const paymentPage = 'payment_page';

  static String label(String m) => switch (m) {
        upiIntent => 'UPI app',
        upiManual => 'UPI id',
        upiQr => 'Scan QR',
        card => 'Card',
        netbanking => 'Net banking',
        couponFull => 'Coupon (100%)',
        paymentPage => 'Payment page',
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
  /// Desktop cannot, so Windows falls back to copying the id.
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
  ///
  /// Every app gets the same `upi://pay?...` URI. The per-app `tez://` and
  /// `phonepe://` schemes this used to carry are what put "No UPI app in this
  /// device" on a phone that had Google Pay installed: those schemes are the
  /// apps' own old package names, and a scheme an app does not register under
  /// is one the package manager will not resolve to it. The standard UPI
  /// intent is the same for all of them, and the chooser shows whichever the
  /// person has. Picking one scheme per app also made the "Any UPI app" button
  /// a duplicate of the Google Pay button rather than a third option.
  Uri uri({
    required int amountPaise,
    required String reference,
    required String note,
    UpiApp app = UpiApp.any,
  }) =>
      Uri(
        scheme: 'upi',
        host: 'pay',
        queryParameters: {
          'pa': setup.vpa,
          'pn': setup.payeeName.isEmpty ? AppConfig.appName : setup.payeeName,
          'am': (amountPaise / 100).toStringAsFixed(2),
          'cu': AppConfig.currency,
          'tn': note,
          'tr': reference,
        },
      );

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
          'A desktop cannot open a UPI app. Copy the UPI id and pay from your phone.');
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
          'copy the UPI id below and pay from any app you do have.',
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
// Gateway checkout — the route that activates Pro by itself
// ---------------------------------------------------------------------------

/// Opens a payment page created by the owner's own endpoint, and can then be
/// asked whether it was paid.
///
/// This is the only route on which Pro turns on without a human. The endpoint
/// holds the gateway's key secret and answers a signed yes-or-no about one
/// reference; see the library doc of `pay_gateway.dart` for why the secret is
/// there and not here, and why the amount is recomputed there too.
///
/// It replaces the old placeholder that reported itself permanently
/// unconfigured. That class existed so the rest of the app could be written
/// against something; this one actually charges.
///
/// It also, incidentally, fixes the one complaint UPI could never answer. A
/// `upi://` link carries a payee name, and every UPI app throws it away and
/// shows the name the *bank* has on the account instead — no app can change
/// that. A gateway page shows the name registered with the gateway.
class AutoPayGateway {
  const AutoPayGateway();

  String get name => 'Card / UPI / net banking';

  /// True when this build has an endpoint that could take a payment. Whether the
  /// owner has actually connected a gateway to it is only knowable by asking,
  /// which is why a refusal comes back as [PayLinkState.unsupported] rather than
  /// being predicted here.
  ///
  /// Cheap and synchronous, so it is the right guard for "may this route be
  /// attempted at all". It is the wrong thing to draw a screen from — use
  /// [ready] for that, which actually asks.
  bool get isConfigured => PayGateway.isConfigured;

  /// Whether the endpoint can open a payment page right now, asked over the wire.
  ///
  /// The checkout screen decides what to draw from this rather than from
  /// [isConfigured], because the two differ in exactly the case that reaches a
  /// customer: a build with a URL whose script has no gateway keys yet. See
  /// [PayGateway.ready].
  Future<bool> ready() => PayGateway.ready();

  /// Creates the page for [payment] and hands it to the system browser.
  ///
  /// Returns the link as well as the launch result so the caller can store the
  /// gateway's id on the row and, if the browser refused to open, show the payer
  /// a URL they can copy rather than a dead end.
  Future<({PayLaunch launch, PayLink? link})> open({
    required PaymentRecord payment,
    String? email,
    String? name,
  }) async {
    if (!isConfigured) {
      return (launch: const PayLaunch.failed(PayGateway.notConfiguredMessage), link: null);
    }
    // A ₹0 payable never reaches here — startPayment activates a full-discount
    // coupon on the spot and this screen is not shown — but a gateway call for
    // nothing would be refused by the gateway anyway, and the refusal would read
    // as a failed purchase.
    if (payment.payablePaise <= 0) {
      return (launch: const PayLaunch.failed('There is nothing to pay.'), link: null);
    }
    final PayLink link;
    try {
      link = await PayGateway.createLink(
        reference: payment.id,
        accountId: payment.userId,
        months: payment.months,
        payablePaise: payment.payablePaise,
        coupon: payment.couponCode,
        email: email,
        name: name,
      );
    } on EventsApiError catch (e) {
      return (launch: PayLaunch.failed(e.message), link: null);
    }
    final u = Uri.parse(link.url);
    try {
      final ok = await launchUrl(u, mode: LaunchMode.externalApplication);
      return (
        launch: ok
            ? PayLaunch.opened(u)
            : PayLaunch.failed('The payment page did not open. Copy this address into a browser: ${link.url}', uri: u),
        link: link,
      );
    } on Object catch (_) {
      // The link is real and was created — the payer can still finish in any
      // browser, so the address is part of the message rather than lost.
      return (
        launch: PayLaunch.failed('No browser opened. Copy this address: ${link.url}', uri: u),
        link: link,
      );
    }
  }

  /// Asks the endpoint whether that payment arrived. Never throws.
  Future<PayLinkStatus> check(String reference) => PayGateway.status(reference);
}

// ---------------------------------------------------------------------------

/// Chooses the route for a method and keeps the choice in one place.
class Payments {
  final PaySetup setup;
  const Payments(this.setup);

  UpiDirectGateway get upi => UpiDirectGateway(setup);
  AutoPayGateway get auto => const AutoPayGateway();
  PayPageGateway get payPage => PayPageGateway(setup);

  /// Methods this install can actually complete right now.
  ///
  /// "Can actually complete" is the whole point of this list: an option that
  /// cannot possibly succeed must not be offered. Card and net banking need
  /// either an endpoint that can create a payment page ([AutoPayGateway] — the
  /// route that also activates Pro by itself) or a hosted page URL compiled in.
  List<String> availableMethods() => [
        if (setup.hasVpa && PaySetup.canLaunchUpiApp) PayMethod.upiIntent,
        if (setup.hasVpa) PayMethod.upiManual,
        if (_canTakeCards) PayMethod.card,
        if (_canTakeCards) PayMethod.netbanking,
      ];

  bool get _canTakeCards => PayGateway.isConfigured || setup.hasPayPage;

  /// Why a method is unavailable — shown next to the disabled option so the
  /// user is never left guessing.
  String? blockedReason(String method) => switch (method) {
        PayMethod.upiIntent when !setup.hasVpa => 'No UPI id in this build.',
        PayMethod.upiIntent when !PaySetup.canLaunchUpiApp =>
          'A PC has no UPI app to open. Copy the UPI id and pay from your phone — '
              'it is the same payment to the same account.',
        PayMethod.upiManual when !setup.hasVpa => 'No UPI id in this build.',
        PayMethod.card || PayMethod.netbanking =>
          _canTakeCards ? null : PayPageGateway.unavailableMessage,
        _ => null,
      };

  String noteFor(int months) =>
      '${AppConfig.appName} Pro — $months month${months == 1 ? '' : 's'}';
}
