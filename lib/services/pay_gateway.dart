/// Automatic Pro activation — the payer pays, and Pro turns itself on.
///
/// WHY THIS FILE HAD TO EXIST
/// Until now a purchase ended with a human in the middle. The payer sent money
/// straight into the owner's UPI account, typed the 12-digit UTR, and waited for
/// the owner to check their bank statement and send back an activation code.
/// That was not a shortcut anybody chose — it is what UPI is. A transfer into a
/// personal VPA notifies exactly one party, the owner's own bank, and no app can
/// ask a bank "did ₹3,999 arrive from this person". So the app could either wait
/// for a human or grant Pro on the strength of "a payment app opened", and
/// granting it on that would mean giving the paid tier away to anyone who taps a
/// button and closes their UPI app.
///
/// A payment gateway is the piece that removes the human, because it will answer
/// that question. The flow becomes:
///
///   1. The app asks the owner's endpoint for a payment link for this exact
///      purchase, tagged with the `payments` row id as its reference.
///   2. The payer pays on the gateway's own hosted page — UPI, card, net
///      banking, wallet, whatever they have. No card number touches this app.
///   3. The app asks the endpoint "has reference X been paid?" The endpoint asks
///      the gateway, with the owner's key secret, and answers with the truth.
///   4. On `paid`, and only then, `AccountRepo.confirmPayment` runs — the one
///      place a paid transaction grants Pro — which also emits the
///      `paymentConfirmed` and `proActivated` events, so the sale appears on the
///      owner's Master admin screen without anybody typing anything.
///
/// WHY THE SECRET IS NOT IN HERE
/// The gateway's key secret can create refunds and read every transaction on the
/// account. It lives in the owner's Apps Script properties and never in an APK,
/// which is also why this file does not use the `razorpay_flutter` plugin: that
/// route needs a server to verify the checkout signature anyway, and this app is
/// built to need no server of its own. The endpoint the events already go to is
/// that server, and it costs nothing.
///
/// It is also why the *amount* is not sent from here as gospel. The device
/// proposes; the script recomputes the price from the month count and validates
/// any coupon itself. A patched app asking for a ₹1 link for twelve months gets
/// a refusal, not a cheap year.
///
/// WHAT REPLACES THE HUMAN, AND WHAT DOES NOT
/// The UTR path is untouched and still on the checkout screen underneath. It is
/// the fallback for a build with no endpoint, for an owner who has not connected
/// a gateway, and for a payer who pays by UPI out of habit. Nothing here removes
/// a way to pay; it adds the one that finishes by itself.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

import '../core/config.dart';
import 'events_api.dart';

/// Where a payment has got to, as the gateway sees it.
enum PayLinkState {
  /// Created, not paid. The ordinary answer while the payer is still typing
  /// their PIN, and the answer that means "keep polling".
  pending,

  /// Paid in full. This — and nothing else — is what grants Pro.
  paid,

  /// The payer cancelled, or the link was cancelled from the gateway dashboard.
  cancelled,

  /// The link timed out. A new one is made simply by tapping pay again.
  expired,

  /// This endpoint cannot do automatic activation: no gateway keys on the
  /// script, or a script too old to know the request. Not an error to show in
  /// red — it means "use the UTR path", which is still on screen.
  unsupported,

  /// The endpoint answered `paid` but could not sign its answer, because the
  /// owner never set SHARED_SECRET. Deliberately NOT treated as paid: an
  /// unsigned "yes, they paid" is a sentence anything on the network could have
  /// written, and Pro is not granted on it.
  unsigned,
}

/// The gateway's answer about one payment.
class PayLinkStatus {
  const PayLinkStatus(this.state, {this.gatewayPaymentId, this.paidPaise = 0, this.message});

  final PayLinkState state;

  /// The gateway's own id for the transaction, e.g. `pay_Nq8x...`. Stored on the
  /// `payments` row so a refund request can be matched to a purchase later.
  final String? gatewayPaymentId;
  final int paidPaise;

  /// Set when there is something a person needs to read. `pending` normally has
  /// none — "not paid yet" is not news.
  final String? message;

  bool get isPaid => state == PayLinkState.paid;

  /// True while it is worth asking again. Everything else is a final answer.
  bool get keepWaiting => state == PayLinkState.pending;
}

/// A hosted payment page for one purchase.
class PayLink {
  const PayLink({required this.url, required this.id, required this.paise});

  /// The gateway's page. Opened in the system browser, never in a webview: the
  /// payer's bank app has to be able to come back to it, and a webview inside
  /// this app is also exactly what a phishing screen would look like.
  final String url;

  /// The gateway's id for the link, kept on the `payments` row.
  final String id;

  /// What the endpoint decided the price is — recomputed there from the month
  /// count and the coupon, not taken from this device. Shown so a mismatch with
  /// the on-screen figure is visible rather than silent.
  final int paise;
}

/// Talks to the owner's endpoint about money. Two requests, both plain HTTPS.
class PayGateway {
  PayGateway._();

  /// The same endpoint the events go to — one URL, one script, one deploy. An
  /// owner who has already followed docs/OWNER-BACKEND.md turns automatic
  /// activation on by pasting two gateway keys into the script's properties,
  /// with no app rebuild at all.
  ///
  /// Read through [EventUpload.url] rather than [AppConfig.eventsUrl] so a test
  /// can point it at a local server, exactly as the event tests do.
  static String get url => EventUpload.url;

  /// Whether this build could possibly activate automatically. False means the
  /// checkout screen shows the UTR path alone, which is correct rather than
  /// broken: that is how every build before this one worked.
  ///
  /// `https` only, for the same reason the events insist on it — this request
  /// carries a name, an email address and an amount.
  static bool get isConfigured {
    if (url.isEmpty) return false;
    final u = Uri.tryParse(url);
    return u != null && u.isScheme('https') && u.host.isNotEmpty;
  }

  /// Cleared by tests, and by nothing else. See [ready].
  static bool? _readyCache;

  @visibleForTesting
  static void forgetReadyCache() => _readyCache = null;

  /// Whether the endpoint has a gateway behind it *right now*.
  ///
  /// [isConfigured] answers a different and weaker question — "was this build
  /// given a URL" — and the gap between the two is a screen the payer sees. The
  /// endpoint is one Apps Script the owner may add gateway keys to at any time,
  /// with no rebuild, so a build that has a URL may or may not be able to open a
  /// payment page. Deciding from the URL alone goes wrong in both directions:
  /// offer a card button that dies with `no-gateway`, or hide a gateway the owner
  /// has already paid to set up.
  ///
  /// The endpoint also refuses to call itself ready when it has a gateway but no
  /// shared secret, because that combination takes the money and cannot grant
  /// Pro — it could not sign the answer, and [parseStatus] would rightly refuse
  /// an unsigned one.
  ///
  /// A network failure answers `false`. That is not a guess: this request is the
  /// cheapest of the three the gateway route needs, so if it cannot be made, the
  /// payment page could not be fetched either, and the hand-typed UPI route is
  /// the one that still works offline.
  ///
  /// Cached for the process, deliberately. It is read every time the checkout
  /// screen opens, and the owner's configuration does not change between two
  /// screens of one session.
  static Future<bool> ready() async {
    if (!isConfigured) return false;
    final cached = _readyCache;
    if (cached != null) return cached;
    bool answer = false;
    try {
      final base = Uri.parse(url);
      final uri = base.replace(queryParameters: {
        ...base.queryParameters,
        'action': 'payready',
      });
      answer = parseReady(await httpGetText(uri, timeout: _probeTimeout));
    } on EventsApiError {
      answer = false;
    }
    _readyCache = answer;
    return answer;
  }

  /// Reads a `payready` reply. Anything that is not a clear yes is a no.
  ///
  /// Split out for the same reason [parseStatus] is: this is the half worth
  /// testing without a socket, and the probe cannot be tested with one — the
  /// endpoint must be `https`, and a local test server cannot present a
  /// certificate this app's HttpClient would accept.
  ///
  /// Defaulting to false is what makes the whole probe safe to add. An older
  /// deployment that predates `payready` answers with Google's own HTML error
  /// page; a captive wi-fi portal answers with a login page; a script mid-deploy
  /// answers with neither. All three mean "do not draw a card button", and all
  /// three land here. The only reply that opens the gateway route is the one that
  /// says so in the field this app asked about.
  @visibleForTesting
  static bool parseReady(String text) {
    try {
      final decoded = jsonDecode(text);
      return decoded is Map && decoded['gateway'] == true;
    } on FormatException {
      return false;
    }
  }

  /// Shorter than [_timeout]: this one runs while the payer waits for the
  /// checkout screen to draw, and a slow answer must not hold the screen. Failing
  /// it only costs the gateway button, which the UPI route replaces.
  static const _probeTimeout = Duration(seconds: 8);

  static const _timeout = Duration(seconds: 25);

  /// Asks for a payment page for one `payments` row.
  ///
  /// [reference] is the row id, and it is what ties the gateway's records to
  /// this app's: it goes to the gateway as the link's `reference_id`, comes back
  /// on the status query, and appears on the owner's dashboard beside the money.
  ///
  /// [payablePaise] is sent for one purpose only — so the endpoint can refuse a
  /// link whose price does not match what it computed, and the payer sees a
  /// refusal instead of paying an amount the app then disputes. The endpoint's
  /// own figure is the one that is charged.
  static Future<PayLink> createLink({
    required String reference,
    required String accountId,
    required int months,
    required int payablePaise,
    String? coupon,
    String? email,
    String? name,
  }) async {
    if (!isConfigured) throw const EventsApiError(notConfiguredMessage);
    final body = jsonEncode({
      'app': AppConfig.appName,
      'ref': reference,
      'account': accountId,
      'months': months,
      'paise': payablePaise,
      if (coupon != null && coupon.isNotEmpty) 'coupon': coupon,
      if (email != null && email.isNotEmpty) 'email': email,
      if (name != null && name.isNotEmpty) 'name': name,
    });
    final uri = Uri.parse(url).replace(queryParameters: {
      ...Uri.parse(url).queryParameters,
      'action': 'paylink',
      'sig': paySignature(body),
    });
    return parseLink(await httpPostText(uri, body, timeout: _timeout, signature: paySignature(body)));
  }

  /// Asks whether [reference] has been paid.
  ///
  /// Never throws for a network problem: a phone that loses signal mid-payment
  /// must not lose the purchase, and the caller polls. Anything that is not a
  /// clear final answer comes back as [PayLinkState.pending] with a message, so
  /// the screen keeps waiting instead of telling the payer their money is gone.
  static Future<PayLinkStatus> status(String reference) async {
    if (!isConfigured) {
      return const PayLinkStatus(PayLinkState.unsupported, message: notConfiguredMessage);
    }
    final String text;
    try {
      final base = Uri.parse(url);
      final uri = base.replace(queryParameters: {
        ...base.queryParameters,
        'action': 'paystatus',
        'ref': reference,
        'sig': paySignature(reference),
      });
      text = await httpGetText(uri, timeout: _timeout);
    } on EventsApiError catch (e) {
      return PayLinkStatus(PayLinkState.pending, message: e.message);
    }
    return parseStatus(text, reference: reference);
  }

  /// Reads a status reply, and checks that the endpoint really wrote it.
  ///
  /// Split out from [status] because this is the half worth testing without a
  /// socket, and the half where being wrong hands out Pro: a reply saying `paid`
  /// is only believed when the HMAC over its own fields verifies against the
  /// shared secret. A forged or edited reply reads as unsigned, and unsigned is
  /// not paid.
  static PayLinkStatus parseStatus(String text, {required String reference}) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      return const PayLinkStatus(PayLinkState.pending,
          message: 'The endpoint answered with something that is not JSON.');
    }
    if (decoded is! Map) {
      return const PayLinkStatus(PayLinkState.pending, message: _notJsonMessage);
    }
    final m = decoded.cast<String, Object?>();
    if (m['ok'] == false) {
      final err = '${m['error'] ?? 'refused'}';
      // "This script cannot do it" and "this payment went wrong" are different
      // sentences to a payer, and only the first one means "pay by UPI id below".
      if (err == 'no-gateway' || err == 'unknown-action') {
        return PayLinkStatus(PayLinkState.unsupported, message: _unsupportedMessage(err));
      }
      return PayLinkStatus(PayLinkState.pending, message: 'The endpoint refused: $err');
    }

    final state = switch ('${m['state'] ?? ''}') {
      'paid' => PayLinkState.paid,
      'cancelled' => PayLinkState.cancelled,
      'expired' => PayLinkState.expired,
      _ => PayLinkState.pending,
    };
    final paise = _asInt(m['paise']);
    final payId = (m['paymentId'] as String?) ?? '';

    // Only the answer that grants something has to be proved. A `pending` reply
    // costs nothing to believe, and demanding a signature on it would turn a
    // half-configured script into a payer staring at an error.
    if (state == PayLinkState.paid) {
      final sig = '${m['sig'] ?? ''}';
      final expected = paySignature('paystatus|$reference|paid|$paise|$payId');
      if (sig.isEmpty) {
        return const PayLinkStatus(PayLinkState.unsigned, message: unsignedMessage);
      }
      if (sig.toLowerCase() != expected) {
        // Not "your payment failed" — the payment may well be fine. What failed
        // is the proof, and the UTR path below can still finish the purchase.
        return const PayLinkStatus(PayLinkState.unsigned, message: mismatchMessage);
      }
    }
    return PayLinkStatus(state,
        gatewayPaymentId: payId.isEmpty ? null : payId,
        paidPaise: paise,
        message: m['message'] as String?);
  }

  /// Reads a link reply. Throws [EventsApiError] — unlike [status], a link that
  /// cannot be created has to stop the payer rather than be retried quietly,
  /// because the alternative is a payer waiting for a page that will not open.
  static PayLink parseLink(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const EventsApiError(_notJsonMessage);
    }
    if (decoded is! Map) throw const EventsApiError(_notJsonMessage);
    final m = decoded.cast<String, Object?>();
    if (m['ok'] == false) {
      final err = '${m['error'] ?? 'refused'}';
      throw EventsApiError(switch (err) {
        'no-gateway' || 'unknown-action' => _unsupportedMessage(err),
        'amount-mismatch' =>
          'The price this app shows and the price the owner\'s script computed do '
              'not agree, so nothing was charged. Pay by UPI below instead.',
        'bad-months' => 'That plan length is not one the owner sells.',
        'zero' => 'There is nothing to pay — this purchase is already free.',
        'bad signature' => 'The endpoint would not accept this build\'s signature.',
        // The coupon verified on this device but not on the owner's script. The
        // usual cause is a code minted with a different secret from the one the
        // script has, and charging full price instead would be worse than stopping.
        'coupon-refused' =>
          'The owner\'s script would not accept that coupon, so nothing was '
              'charged. Remove the coupon to pay full price, or pay by UPI below '
              'and the owner will apply the discount.',
        'coupon-needs-email' =>
          'A coupon can only be used on an account with an email address on it.',
        // Reached only when the page that already exists for this purchase is
        // cancelled or expired: a usable one is returned as a success. The gateway
        // will not issue a second page for the same reference, so the automatic
        // route is finished for this purchase and the honest answer is UPI.
        'ref-used' =>
          'This purchase already had a payment page and it can no longer be used, '
              'so nothing was charged. Pay by UPI below — the money reaches the '
              'same account and the owner turns Pro on for you.',
        _ => 'The payment page could not be created: $err',
      });
    }
    final link = '${m['url'] ?? ''}';
    final u = Uri.tryParse(link);
    // An http:// or javascript: URL from a compromised or misconfigured endpoint
    // must not be handed to the browser as a payment page.
    if (u == null || !u.isScheme('https') || u.host.isEmpty) {
      throw const EventsApiError('The endpoint did not answer with a payment page address.');
    }
    return PayLink(url: link, id: '${m['id'] ?? ''}', paise: _asInt(m['paise']));
  }

  /// HMAC-SHA256 over `pay-v1|` + [message], hex.
  ///
  /// `pay-v1` is domain separation, and here it does real work rather than being
  /// tidy: the same secret signs activation codes, coupon tags and event
  /// uploads, and a signature over one of those must never be replayable as
  /// "create a payment link" or "this reference is paid". Each of the four
  /// prefixes its own message.
  static String paySignature(String message) =>
      Hmac(sha256, utf8.encode(AppConfig.activationSecret))
          .convert(utf8.encode('pay-v1|$message'))
          .toString();

  static int _asInt(Object? v) => switch (v) {
        int i => i,
        num n => n.toInt(),
        String s => int.tryParse(s) ?? 0,
        _ => 0,
      };

  static const notConfiguredMessage =
      'Automatic activation is not switched on for this build. Pay by UPI below — '
      'the money reaches the same account, and the owner turns Pro on for you.';

  static const unsignedMessage =
      'The payment went through, but the owner\'s endpoint could not prove it — '
      'SHARED_SECRET is not set on it. Pro is not switched on from an unproven '
      'answer. Save the reference below and send it to the owner.';

  static const mismatchMessage =
      'The endpoint\'s answer did not verify against this build, so Pro has not '
      'been switched on. If you have paid, nothing is lost — save the reference '
      'below and send it to the owner.';

  static const _notJsonMessage = 'The endpoint answered with something that is not JSON.';

  static String _unsupportedMessage(String err) => err == 'no-gateway'
      ? 'The owner has not connected a payment gateway yet, so a card page cannot '
          'be opened. Pay by UPI below — it works right now.'
      : 'The owner\'s endpoint is an older version that does not know how to take '
          'a card payment. Pay by UPI below.';
}
