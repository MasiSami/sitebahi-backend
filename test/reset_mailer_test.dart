/// The half of email password-reset that decides what a locked-out person is
/// told.
///
/// No socket is touched here, and none needs to be. The endpoint must be `https`,
/// so a local test server cannot stand in for it — but the socket is not where
/// this goes wrong. It goes wrong in one function reading one JSON reply: believe
/// a reply that is not a success and somebody is sent to watch an inbox that will
/// stay empty forever, with the WhatsApp route hidden behind a message saying the
/// mail is on its way. Disbelieve a real one and they are pushed to the owner for
/// nothing. So the reply reader is tested exhaustively and the HTTP is not.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/services/events_api.dart';
import 'package:sitebahi/services/pay_gateway.dart';
import 'package:sitebahi/services/reset_mailer.dart';

void main() {
  /// What `checkReply` did, as one word, so a table of replies reads as a table.
  String outcome(String text) {
    try {
      EndpointResetMailer.checkReply(text);
      return 'sent';
    } on EventsApiError catch (e) {
      return e.message;
    }
  }

  group('checkReply — the reply that means a code is in the inbox', () {
    test('ok:true is a send', () {
      expect(outcome('{"ok":true}'), 'sent');
    });

    test('a success with fields this build has never heard of is still a send', () {
      expect(outcome('{"ok":true,"messageId":"x","quotaLeft":37}'), 'sent');
    });

    // Silence is not consent. Every one of these is something the network can
    // answer with, and none of them means a mail left Google's servers.
    test('a reply that never says ok is not a send', () {
      expect(outcome('{}'), isNot('sent'));
      expect(outcome('{"error":"none"}'), isNot('sent'));
    });

    test('the string "true" is not the boolean true', () {
      // Apps Script stringifies about half of what it sends, so this is not
      // hypothetical. Reading it loosely would report a send that never happened.
      expect(outcome('{"ok":"true"}'), isNot('sent'));
      expect(outcome('{"ok":1}'), isNot('sent'));
    });
  });

  group('checkReply — every refusal the script can send', () {
    // The contract with Code.gs, code for code. If a refusal is added there and
    // not here it falls to the default branch, which is honest but says less, so
    // this list is the reminder to write the better sentence.
    const codes = [
      'too-many',
      'daily-cap',
      'quota',
      'bad-email',
      'bad signature',
      'bad-code',
      'unknown-action',
      'send-failed',
      'not-authorized',
      'empty body',
      'body too large',
      'something-nobody-has-thought-of',
    ];

    test('each one is a sentence a locked-out person can act on', () {
      for (final code in codes) {
        final msg = outcome('{"ok":false,"error":"$code"}');
        expect(msg, isNot('sent'), reason: code);
        expect(msg.length, greaterThan(30), reason: '$code needs a real sentence');
        // Every failure has to leave a way in. The owner-minted code works with no
        // network at all, so it is the answer to all of them, and a message that
        // does not mention it strands somebody at a dead end.
        expect(msg.toLowerCase(), contains('owner'), reason: code);
        // The raw code is machine talk. Only the unrecognised case may show it,
        // because there the code is the only information there is.
        if (code != 'something-nobody-has-thought-of') {
          expect(msg, isNot(contains(code)), reason: code);
        }
      }
    });

    test('a refusal with no error field still reads as a refusal', () {
      expect(outcome('{"ok":false}'), isNot('sent'));
    });
  });

  group('checkReply — the wait, in words somebody will obey', () {
    // "Try again later" is how a person ends up tapping the button four more
    // times and invalidating their own code each time, so the wait is named.
    test('the minutes the script sent are the minutes shown', () {
      expect(outcome('{"ok":false,"error":"too-many","retryMinutes":30}'),
          contains('30 minutes'));
    });

    test('minutes sent as a JSON string still read as minutes', () {
      expect(outcome('{"ok":false,"error":"too-many","retryMinutes":"45"}'),
          contains('45 minutes'));
    });

    test('no minutes at all does not become "null minutes"', () {
      final msg = outcome('{"ok":false,"error":"too-many"}');
      expect(msg, contains('half an hour'));
      expect(msg, isNot(contains('null')));
      expect(msg, isNot(contains('0 minutes')));
    });
  });

  group('checkReply — replies that are not a reply', () {
    // An Apps Script deployed to "Only myself" answers Google's HTML sign-in page
    // at status 200, and a captive wifi portal answers its own login page. Both
    // arrive here looking like a success to anything that only checks the status.
    test('an HTML sign-in page is not a send', () {
      final msg = outcome('<html><body>Sign in</body></html>');
      expect(msg, isNot('sent'));
      expect(msg, contains('not JSON'));
      expect(msg.toLowerCase(), contains('owner'));
    });

    test('an empty answer is not a send', () {
      expect(outcome(''), isNot('sent'));
    });

    test('a JSON list is not a reply', () {
      expect(outcome('[true]'), isNot('sent'));
      expect(outcome('true'), isNot('sent'));
    });
  });

  group('resetMailSignature', () {
    test('is stable, and different per body', () {
      final a = resetMailSignature('{"email":"a@b.com","code":"123456"}');
      expect(resetMailSignature('{"email":"a@b.com","code":"123456"}'), a);
      expect(resetMailSignature('{"email":"c@d.com","code":"123456"}'), isNot(a));
      expect(a, hasLength(64));
      expect(a, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    // The reason the prefix exists. One secret signs five things: activation
    // codes, coupons, event uploads, payment requests, and this. A device or a
    // sheet may legitimately hold one of the others — if any of them verified
    // here, holding it would be permission to send mail from the owner's own
    // address to anyone. scripts/apps_script/selftest.js pins the same four
    // rejections on the script side, which is the half that actually sends.
    test('no other signature this secret makes can send mail', () {
      const body = '{"email":"a@b.com","code":"123456"}';
      expect(resetMailSignature(body), isNot(eventSignature(body)));
      expect(resetMailSignature(body), isNot(PayGateway.paySignature(body)));
      // And the prefix is inside the signed message, not merely prepended to the
      // result, so it cannot be peeled off and re-applied.
      expect(resetMailSignature(body), isNot(resetMailSignature('resetmail-v1|$body')));
    });
  });

  group('isConfigured', () {
    setUp(() => EventUpload.url = '');
    tearDown(() => EventUpload.url = '');

    test('no endpoint means no email route', () {
      expect(EndpointResetMailer.isConfigured, isFalse);
    });

    // This body is an email address next to the code that unlocks that account.
    // In the clear on a site wifi, that is the whole reset handed to anyone
    // listening, so http is refused rather than allowed with a warning.
    test('http is refused', () {
      EventUpload.url = 'http://script.google.com/macros/s/AK/exec';
      expect(EndpointResetMailer.isConfigured, isFalse);
    });

    test('an https endpoint is enough', () {
      EventUpload.url = 'https://script.google.com/macros/s/AK/exec';
      expect(EndpointResetMailer.isConfigured, isTrue);
    });

    test('a URL with no host is refused', () {
      EventUpload.url = 'https:///exec';
      expect(EndpointResetMailer.isConfigured, isFalse);
    });

    // A build with no endpoint must fail before the socket, not at it: the
    // message has to name the route that works, and it must arrive at once rather
    // than after a connection timeout somebody watches a spinner through.
    test('with no endpoint, send throws before it asks', () async {
      await expectLater(
        const EndpointResetMailer().send(email: 'a@b.com', code: '123456', appName: 'SITEBAHI'),
        throwsA(isA<EventsApiError>().having(
            (e) => e.message, 'message', EndpointResetMailer.notConfiguredMessage)),
      );
    });
  });
}
