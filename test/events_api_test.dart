/// The reader half of the owner's list.
///
/// None of this touches a socket. What is worth testing here is the parsing —
/// the sheet is edited by a person, an Apps Script returns numbers as strings
/// about half the time, and a build newer than this reader will add columns. All
/// three of those have to arrive as a readable row rather than as a crash on the
/// one screen the owner opens when a customer says they have paid.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/services/cloud_ledger.dart';
import 'package:sitebahi/services/events_api.dart';

void main() {
  group('parseEvents', () {
    test('reads a bare JSON list', () {
      final list = EventsApi.parseEvents('''
        [
          {"id":"a","event":"signup","account":"u1","at":1700000000000,
           "email":"one@example.com","name":"One"},
          {"id":"b","event":"login","account":"u1","at":1700000100000}
        ]
      ''');
      expect(list.length, 2);
      expect(list.first.event, CloudEventKind.signup);
      expect(list.first.who, 'one@example.com');
      expect(list.last.event, CloudEventKind.login);
    });

    test('reads a list wrapped in {"events": [...]}', () {
      final list = EventsApi.parseEvents('{"events":[{"event":"login","account":"u9"}]}');
      expect(list.single.accountId, 'u9');
    });

    test('an empty list is a valid answer, not an error', () {
      expect(EventsApi.parseEvents('[]'), isEmpty);
      expect(EventsApi.parseEvents('{"events":[]}'), isEmpty);
    });

    // An Apps Script deployed to "Only myself" answers an HTML sign-in page. The
    // message has to say that, because the owner's next move is a settings change
    // in the script and not a retry.
    test('an HTML page says how to fix the deployment', () {
      expect(
        () => EventsApi.parseEvents('<!DOCTYPE html><html>Sign in</html>'),
        throwsA(isA<EventsApiError>()
            .having((e) => e.message, 'message', contains('not JSON'))),
      );
    });

    test('valid JSON that is not a list of events explains itself', () {
      expect(
        () => EventsApi.parseEvents('{"nothing":"here"}'),
        throwsA(isA<EventsApiError>()
            .having((e) => e.message, 'message', contains('Anyone'))),
      );
    });

    // An Apps Script cannot set an HTTP status code, so a refused key comes back
    // as a 200 with a body. "Wrong key" and "nobody has signed up yet" must never
    // read the same on the owner's screen.
    test('a refusal in the body is reported as a refused key, not as an empty list', () {
      expect(
        () => EventsApi.parseEvents('{"ok":false,"error":"refused"}'),
        throwsA(isA<EventsApiError>()
            .having((e) => e.message, 'message', 'That owner key was refused.')),
      );
    });

    test('any other refusal carries the reason through', () {
      expect(
        () => EventsApi.parseEvents('{"ok":false,"error":"OWNER_KEY is not set on this script."}'),
        throwsA(isA<EventsApiError>()
            .having((e) => e.message, 'message', contains('OWNER_KEY is not set'))),
      );
    });

    test('a row that is not an object is skipped rather than fatal', () {
      final list = EventsApi.parseEvents('[{"event":"login","account":"u1"},"junk",7,null]');
      expect(list.length, 1);
    });
  });

  group('recordFromJson', () {
    test('a sheet that returns numbers as strings still sorts and shows money', () {
      final r = EventsApi.recordFromJson({
        'id': 'x',
        'event': 'paymentConfirmed',
        'account': 'u2',
        'at': '1700000000000',
        'paise': 399900,
      });
      expect(r.createdAt, 1700000000000);
      expect(r.paise, 399900);
      expect(r.event, CloudEventKind.paymentConfirmed);
    });

    test('a missing timestamp is 0 and not a crash', () {
      expect(EventsApi.recordFromJson({'event': 'login'}).createdAt, 0);
    });

    // The five wire keys are the record's own fields; everything else is payload.
    // A column the owner's script starts sending tomorrow has to survive a reader
    // written today.
    test('unknown columns are kept in data, wire keys are not duplicated', () {
      final r = EventsApi.recordFromJson({
        'app': 'SITEBAHI',
        'id': 'x',
        'event': 'paymentClaimed',
        'account': 'u3',
        'at': 1,
        'utr': '123456789012',
        'somethingNew': 'keep me',
      });
      expect(r.data['utr'], '123456789012');
      expect(r.data['somethingNew'], 'keep me');
      expect(r.data.containsKey('event'), isFalse);
      expect(r.data.containsKey('account'), isFalse);
      expect(r.data.containsKey('at'), isFalse);
      expect(r.data.containsKey('app'), isFalse);
    });

    test('a kind this build has never heard of reads as null, not as an error', () {
      final r = EventsApi.recordFromJson({'event': 'refundIssued', 'account': 'u4'});
      expect(r.event, isNull);
      expect(r.kind, 'refundIssued');
    });
  });

  group('CloudRecord reading', () {
    CloudRecord rec(Map<String, Object?> data, {String kind = 'signup', String account = 'u1'}) =>
        CloudRecord(id: 'i', kind: kind, accountId: account, data: data, createdAt: 5, attempts: 0);

    test('who prefers the email, then the phone, then the name', () {
      expect(rec({'email': 'a@b.com', 'phone': '9327198035', 'name': 'A'}).who, 'a@b.com');
      expect(rec({'phone': '9327198035', 'name': 'A'}).who, '9327198035');
      expect(rec({'name': 'A'}).who, 'A');
    });

    // A row must never be anonymous on screen: the owner has to be able to match
    // it against the person who wrote in.
    test('who falls back to the account id', () {
      expect(rec(const {}, account: 'acct-7').who, 'acct-7');
    });

    test('blank and whitespace fields are treated as absent', () {
      expect(rec({'email': '', 'phone': '   ', 'name': 'A'}).who, 'A');
      expect(rec({'email': ' a@b.com '}).email, 'a@b.com');
    });

    test('a non-string in a string field does not throw', () {
      expect(rec({'email': 42}).email, isNull);
      expect(rec({'email': 42}, account: 'acct-9').who, 'acct-9');
    });

    test('paise accepts a double and refuses a string', () {
      expect(rec({'paise': 399900.0}).paise, 399900);
      expect(rec({'paise': '399900'}).paise, isNull);
      expect(rec(const {}).paise, isNull);
    });

    test('when is the moment on the user device', () {
      expect(rec(const {}).when.millisecondsSinceEpoch, 5);
    });

    test('toWire carries the payload alongside the three wire keys', () {
      final w = rec({'email': 'a@b.com', 'paise': 1}, kind: 'paymentConfirmed').toWire();
      expect(w['event'], 'paymentConfirmed');
      expect(w['account'], 'u1');
      expect(w['at'], 5);
      expect(w['email'], 'a@b.com');
      expect(w['paise'], 1);
    });
  });

  group('eventSignature', () {
    test('is stable, 64 hex characters, and body-dependent', () {
      final a = eventSignature('{"event":"login"}');
      expect(a, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(eventSignature('{"event":"login"}'), a);
      expect(eventSignature('{"event":"signup"}'), isNot(a));
    });

    // Four things share one secret and are kept apart by the prefix inside the
    // signed message. A signature over the bare body would be interchangeable
    // with a coupon tag over the same bytes.
    test('is domain-separated from the other users of the secret', () {
      expect(eventSignature('x'), isNot(eventSignature('event-v1|x')));
    });
  });

  group('EventUpload.install', () {
    tearDown(() {
      EventUpload.url = '';
      EventUpload.state = UploadState.offline;
      CloudLedger.sink = null;
    });

    test('no endpoint is a working build, not a broken one', () {
      EventUpload.url = '';
      EventUpload.install();
      expect(EventUpload.state, UploadState.offline);
      expect(CloudLedger.sink, isNull);
    });

    // These events name people and say what they paid. http:// is refused rather
    // than allowed with a warning.
    test('http and nonsense are refused, https is installed', () {
      EventUpload.url = 'http://example.com/exec';
      EventUpload.install();
      expect(EventUpload.state, UploadState.offline);
      expect(CloudLedger.sink, isNull);

      EventUpload.url = 'not a url at all';
      EventUpload.install();
      expect(CloudLedger.sink, isNull);

      EventUpload.url = 'https://script.google.com/macros/s/AK/exec';
      EventUpload.install();
      expect(EventUpload.state, UploadState.live);
      expect(CloudLedger.sink, isA<HttpEventSink>());
    });
  });

  // The half that decides whether a queued row may be forgotten.
  //
  // Worth its own group because the failure it guards against is silent and total:
  // an Apps Script web app cannot set a status code, so a refusal and a sign-in
  // page both arrive as HTML at status 200. Read as success, every event a device
  // would ever record is marked synced and dropped, and the owner's screen is
  // simply empty with no error on it anywhere.
  group('HttpEventSink.checkReply', () {
    String outcome(String text) {
      try {
        HttpEventSink.checkReply(text);
        return 'saved';
      } on EventsApiError catch (e) {
        return e.message;
      }
    }

    test('ok:true is a write', () {
      expect(outcome('{"ok":true}'), 'saved');
    });

    test('a duplicate is a write, because the row is already up there', () {
      // The app resends anything it did not hear back about, so this is the
      // ordinary answer to a phone that lost a reply. Treating it as a failure
      // would keep a row that exists in the outbox until the attempt ceiling.
      expect(outcome('{"ok":true,"duplicate":true}'), 'saved');
    });

    test('fields this build has never heard of do not spoil a write', () {
      expect(outcome('{"ok":true,"row":41,"quota":{"left":183}}'), 'saved');
    });

    test('the sign-in page of a web app deployed to Only myself is not a write', () {
      // The exact shape of the disaster: status 200, no JSON, nothing recorded.
      final msg = outcome('<!DOCTYPE html><html><head><title>Sign in'
          '</title></head><body>Google Accounts</body></html>');
      expect(msg, isNot('saved'));
      expect(msg, contains('Anyone'), reason: 'the fix is a deploy setting, so name it');
    });

    test('an empty reply is not a write', () {
      expect(outcome(''), isNot('saved'));
    });

    test('a JSON list is not a write', () {
      // parseEvents accepts a bare list on the way in; that does not make one a
      // valid answer to a POST.
      expect(outcome('[true]'), isNot('saved'));
    });

    test('the string "true" is not true', () {
      // Apps Script sends this whenever a value has been through a sheet cell.
      // Accepting it would mean accepting whatever else a captive portal decides
      // to put in that field.
      expect(outcome('{"ok":"true"}'), isNot('saved'));
      expect(outcome('{"ok":1}'), isNot('saved'));
    });

    test('a silent refusal is not a write', () {
      expect(outcome('{}'), isNot('saved'));
      expect(outcome('{"error":"bad signature"}'), isNot('saved'));
    });

    test('throttled says later, and says the record is safe meanwhile', () {
      final msg = outcome('{"ok":false,"error":"throttled","retryMinutes":60}');
      expect(msg, isNot('saved'));
      // The whole point of throwing rather than returning: the row stays queued.
      // If this sentence ever stops promising that, a foreman reading it will
      // assume a sale was lost and enter it again.
      expect(msg.toLowerCase(), contains('this device'));
    });

    test('every refusal is a sentence, and none of them blames the user', () {
      const replies = [
        '{}',
        '{"ok":false,"error":"throttled"}',
        '{"ok":false,"error":"unknown-action"}',
        '{"ok":false,"error":"bad signature"}',
        '{"ok":false,"error":"empty body"}',
        '{"ok":false,"error":"body too large"}',
        '{"ok":false,"error":"something new in a later script"}',
        'not json at all',
      ];
      for (final r in replies) {
        final msg = outcome(r);
        expect(msg, isNot('saved'), reason: r);
        expect(msg.length, greaterThan(30), reason: r);
        expect(msg.endsWith('.'), isTrue, reason: r);
      }
    });
  });
}
