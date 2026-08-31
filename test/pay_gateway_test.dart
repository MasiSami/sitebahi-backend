/// The half of automatic activation that decides whether Pro turns on.
///
/// No socket is touched here, and none needs to be: the security of the whole
/// feature is one function reading one JSON reply. If `parseStatus` believes an
/// unsigned or edited `paid`, anyone who can answer the app's request — or who
/// simply patches the endpoint URL — gets the paid tier for nothing. If it
/// disbelieves a real one, a customer who has paid ₹3,999 is told to go and find
/// the owner. Both failures are worse than any bug in the polling around it, so
/// the reply parsers are tested and the HTTP is not.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/services/events_api.dart';
import 'package:sitebahi/services/pay_gateway.dart';

void main() {
  const ref = 'pay_0001';

  /// The reply the owner's script sends for a real payment: `paid`, with an HMAC
  /// over the same fields the app recomputes. Built through paySignature itself,
  /// which is the point — this is the contract Code.gs's `_paySign` reproduces,
  /// and scripts/apps_script/selftest.js checks that it does, byte for byte.
  String signedPaid({
    String reference = ref,
    int paise = 399900,
    String payId = 'pay_Nq8xLive',
    String? sig,
  }) {
    final s = sig ?? PayGateway.paySignature('paystatus|$reference|paid|$paise|$payId');
    return '{"ok":true,"state":"paid","paise":$paise,"paymentId":"$payId","sig":"$s"}';
  }

  group('parseStatus — granting Pro', () {
    test('a signed paid is believed', () {
      final st = PayGateway.parseStatus(signedPaid(), reference: ref);
      expect(st.state, PayLinkState.paid);
      expect(st.isPaid, isTrue);
      expect(st.paidPaise, 399900);
      expect(st.gatewayPaymentId, 'pay_Nq8xLive');
      expect(st.keepWaiting, isFalse);
    });

    test('an upper-case signature is still a signature', () {
      final sig = PayGateway.paySignature('paystatus|$ref|paid|399900|pay_Nq8xLive').toUpperCase();
      expect(PayGateway.parseStatus(signedPaid(sig: sig), reference: ref).isPaid, isTrue);
    });

    test('paid with no signature does NOT grant', () {
      final st = PayGateway.parseStatus(
          '{"ok":true,"state":"paid","paise":399900,"paymentId":"pay_1"}',
          reference: ref);
      expect(st.state, PayLinkState.unsigned);
      expect(st.isPaid, isFalse);
      expect(st.message, PayGateway.unsignedMessage);
    });

    test('a signature that does not verify does NOT grant', () {
      final st = PayGateway.parseStatus(signedPaid(sig: 'deadbeef'), reference: ref);
      expect(st.state, PayLinkState.unsigned);
      expect(st.message, PayGateway.mismatchMessage);
    });

    // The replay that matters: a reply captured from somebody else's paid
    // purchase, forwarded as the answer to this one. The reference is inside the
    // signed message, so it does not verify here.
    test('a real reply for another reference is refused', () {
      final other = signedPaid(reference: 'pay_9999');
      expect(PayGateway.parseStatus(other, reference: ref).state, PayLinkState.unsigned);
    });

    test('the amount cannot be edited upwards', () {
      final honest = PayGateway.paySignature('paystatus|$ref|paid|100|pay_1');
      final edited = '{"ok":true,"state":"paid","paise":399900,"paymentId":"pay_1","sig":"$honest"}';
      expect(PayGateway.parseStatus(edited, reference: ref).state, PayLinkState.unsigned);
    });

    test('the payment id cannot be swapped', () {
      final honest = PayGateway.paySignature('paystatus|$ref|paid|399900|pay_real');
      final edited = '{"ok":true,"state":"paid","paise":399900,"paymentId":"pay_other","sig":"$honest"}';
      expect(PayGateway.parseStatus(edited, reference: ref).state, PayLinkState.unsigned);
    });

    test('an empty payment id is signed as an empty string, and verifies', () {
      final st = PayGateway.parseStatus(signedPaid(payId: ''), reference: ref);
      expect(st.state, PayLinkState.paid);
      expect(st.gatewayPaymentId, isNull, reason: 'nothing to store on the row');
    });

    test('a paise value sent as a JSON string still verifies', () {
      final sig = PayGateway.paySignature('paystatus|$ref|paid|399900|pay_1');
      final st = PayGateway.parseStatus(
          '{"ok":true,"state":"paid","paise":"399900","paymentId":"pay_1","sig":"$sig"}',
          reference: ref);
      expect(st.state, PayLinkState.paid, reason: 'Apps Script stringifies numbers about half the time');
    });
  });

  group('parseStatus — everything that is not paid', () {
    test('pending needs no signature, because it grants nothing', () {
      final st = PayGateway.parseStatus('{"ok":true,"state":"pending","paise":0}', reference: ref);
      expect(st.state, PayLinkState.pending);
      expect(st.keepWaiting, isTrue);
    });

    test('cancelled and expired are final answers', () {
      expect(PayGateway.parseStatus('{"ok":true,"state":"cancelled"}', reference: ref).state,
          PayLinkState.cancelled);
      expect(PayGateway.parseStatus('{"ok":true,"state":"expired"}', reference: ref).state,
          PayLinkState.expired);
      expect(PayGateway.parseStatus('{"ok":true,"state":"expired"}', reference: ref).keepWaiting,
          isFalse);
    });

    test('a state this build has never heard of waits rather than fails', () {
      expect(PayGateway.parseStatus('{"ok":true,"state":"in_review"}', reference: ref).state,
          PayLinkState.pending);
    });

    test('no gateway on the script means use the UTR path', () {
      final st = PayGateway.parseStatus('{"ok":false,"error":"no-gateway"}', reference: ref);
      expect(st.state, PayLinkState.unsupported);
      expect(st.message, contains('UPI'));
    });

    test('an older script that does not know the request means the same', () {
      expect(PayGateway.parseStatus('{"ok":false,"error":"unknown-action"}', reference: ref).state,
          PayLinkState.unsupported);
    });

    test('any other refusal keeps waiting and says why', () {
      final st = PayGateway.parseStatus('{"ok":false,"error":"bad signature"}', reference: ref);
      expect(st.state, PayLinkState.pending);
      expect(st.message, contains('bad signature'));
    });

    // An Apps Script deployed to "Only myself" answers an HTML sign-in page, and a
    // captive wi-fi portal answers its own. Neither must read as a payment failure.
    test('an HTML page is not a final answer', () {
      final st = PayGateway.parseStatus('<html><body>Sign in</body></html>', reference: ref);
      expect(st.state, PayLinkState.pending);
      expect(st.message, contains('not JSON'));
    });

    test('a JSON list is not a status', () {
      expect(PayGateway.parseStatus('[1,2,3]', reference: ref).state, PayLinkState.pending);
    });
  });

  group('parseLink', () {
    test('reads a payment page', () {
      final link = PayGateway.parseLink(
          '{"ok":true,"url":"https://rzp.io/i/abc123","id":"plink_1","paise":399900}');
      expect(link.url, 'https://rzp.io/i/abc123');
      expect(link.id, 'plink_1');
      expect(link.paise, 399900);
    });

    test('a re-used link is an ordinary success', () {
      final link = PayGateway.parseLink(
          '{"ok":true,"url":"https://rzp.io/i/abc123","id":"plink_1","paise":399900,"reused":true}');
      expect(link.id, 'plink_1');
    });

    // A compromised or mistyped endpoint answering with `http://` or a custom
    // scheme must not have that address handed to the system browser.
    test('a plain http page is refused', () {
      expect(() => PayGateway.parseLink('{"ok":true,"url":"http://rzp.io/i/abc"}'),
          throwsA(isA<EventsApiError>()));
    });

    test('a javascript: URL is refused', () {
      expect(() => PayGateway.parseLink('{"ok":true,"url":"javascript:alert(1)"}'),
          throwsA(isA<EventsApiError>()));
    });

    test('a success with no address at all is refused', () {
      expect(() => PayGateway.parseLink('{"ok":true,"id":"plink_1"}'),
          throwsA(isA<EventsApiError>()));
    });

    test('every refusal the script can send has a sentence a payer can act on', () {
      const codes = [
        'no-gateway',
        'unknown-action',
        'amount-mismatch',
        'bad-months',
        'zero',
        'bad signature',
        'coupon-refused',
        'coupon-needs-email',
        'ref-used',
        'something-nobody-has-thought-of',
      ];
      for (final code in codes) {
        try {
          PayGateway.parseLink('{"ok":false,"error":"$code"}');
          fail('$code should have thrown');
        } on EventsApiError catch (e) {
          expect(e.message, isNotEmpty, reason: code);
          expect(e.message.length, greaterThan(20), reason: '$code needs a real sentence');
          // The raw code is machine talk. Only the unrecognised case may show it,
          // because there the code is the only information there is.
          if (code != 'something-nobody-has-thought-of') {
            expect(e.message, isNot(contains(code)), reason: code);
          }
        }
      }
    });

    test('an HTML page is refused, not parsed', () {
      expect(() => PayGateway.parseLink('<html>Sign in</html>'), throwsA(isA<EventsApiError>()));
    });
  });

  group('paySignature', () {
    test('is stable, and different per message', () {
      final a = PayGateway.paySignature('paystatus|r1|paid|100|p1');
      expect(PayGateway.paySignature('paystatus|r1|paid|100|p1'), a);
      expect(PayGateway.paySignature('paystatus|r2|paid|100|p1'), isNot(a));
      expect(a, hasLength(64));
      expect(a, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    // The four things one secret signs. A signature over any of them must not
    // verify as another, which is what the `pay-v1|` prefix is for.
    test('the domain prefix is part of the message', () {
      expect(PayGateway.paySignature('x'), isNot(eventSignature('x')));
      expect(PayGateway.paySignature('x'), isNot(PayGateway.paySignature('pay-v1|x')));
    });
  });

  group('isConfigured', () {
    setUp(() => EventUpload.url = '');
    tearDown(() => EventUpload.url = '');

    test('no endpoint means no automatic activation', () {
      expect(PayGateway.isConfigured, isFalse);
    });

    test('http is not good enough for a name, an email and an amount', () {
      EventUpload.url = 'http://script.google.com/macros/s/AK/exec';
      expect(PayGateway.isConfigured, isFalse);
    });

    test('an https endpoint is enough to try', () {
      EventUpload.url = 'https://script.google.com/macros/s/AK/exec';
      expect(PayGateway.isConfigured, isTrue);
    });

    test('with no endpoint, status answers unsupported rather than throwing', () async {
      final st = await PayGateway.status('pay_1');
      expect(st.state, PayLinkState.unsupported);
      expect(st.message, PayGateway.notConfiguredMessage);
    });
  });
}
