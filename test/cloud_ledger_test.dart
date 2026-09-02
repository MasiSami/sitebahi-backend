/// What the owner will see, and what they will not.
///
/// These tests are the specification of the only data that ever leaves a user's
/// device. They are written negatively as much as positively: the assertion that
/// no site name, no amount from the day ledger and no PIN hash appears in a
/// queued payload is the one that keeps the privacy declaration honest as the
/// app grows. A future event that leaks a rupee figure out of somebody's ledger
/// fails here before it reaches a build.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/data/site_repo.dart';
import 'package:sitebahi/services/cloud_ledger.dart';

import 'helpers.dart';

/// A sink that records what it was asked to send and, on demand, refuses.
class _SpySink implements CloudSink {
  _SpySink({this.failEvery = 0});

  final int failEvery;
  final List<CloudRecord> sent = [];
  int calls = 0;

  @override
  Future<void> send(CloudRecord record) async {
    calls++;
    if (failEvery > 0 && calls % failEvery == 0) {
      throw StateError('network down');
    }
    sent.add(record);
  }
}

void main() {
  useInMemoryDb();

  const repo = AccountRepo();

  tearDown(() => CloudLedger.sink = null);

  Future<List<CloudRecord>> queued() => CloudLedger.recent();

  test('signing up queues one signup event carrying the phone', () async {
    final r = await repo.upsertUser(phone: testPhone, name: 'Test');
    expect(r.ok, isTrue);

    final events = await queued();
    expect(events.map((e) => e.kind), ['signup']);
    expect(events.single.accountId, r.user!.id);
    expect(events.single.data['phone'], testPhone);
    expect(events.single.data['via'], 'phone');
  });

  test('signing in again is a login, not a second signup', () async {
    await repo.upsertUser(phone: testPhone, name: 'Test');
    await repo.upsertUser(phone: testPhone);

    final kinds = (await queued()).map((e) => e.kind).toList();
    expect(kinds, containsAll(['signup', 'login']));
    expect(kinds.where((k) => k == 'signup').length, 1);
  });

  test('a trial and a paid activation are told apart', () async {
    final u = (await repo.upsertUser(phone: testPhone)).user!;
    await repo.startTrial(u.id);

    final kinds = (await queued()).map((e) => e.kind).toList();
    expect(kinds, contains('trialStarted'));
    // A trial must NOT look like money arriving.
    expect(kinds, isNot(contains('paymentConfirmed')));

    final trial = (await queued()).firstWhere((e) => e.kind == 'trialStarted');
    expect(trial.data['until'], isA<int>());
  });

  test('nothing is sent while there is no sink, and nothing is lost either', () async {
    await repo.upsertUser(phone: testPhone);
    final before = await CloudLedger.status();
    expect(before.waiting, 1);
    expect(before.sent, 0);

    // The event was queued by a build with no backend at all. Attaching a sink
    // later has to drain it — that is what makes today's offline release worth
    // shipping instead of waiting for the server.
    final spy = _SpySink();
    CloudLedger.sink = spy;
    await CloudLedger.flush();

    expect(spy.sent.single.kind, 'signup');
    final after = await CloudLedger.status();
    expect(after.waiting, 0);
    expect(after.sent, 1);
  });

  test('a refused send is kept, counted, and retried — never dropped', () async {
    await repo.upsertUser(phone: testPhone);
    CloudLedger.sink = _SpySink(failEvery: 1);

    await CloudLedger.flush();
    var s = await CloudLedger.status();
    expect(s.sent, 0);
    expect(s.waiting, 1, reason: 'a failed send must leave the row pending');

    final row = (await queued()).single;
    expect(row.attempts, 1);

    CloudLedger.sink = _SpySink();
    await CloudLedger.flush();
    s = await CloudLedger.status();
    expect(s.sent, 1);
  });

  test('a permanently rejected event stops retrying instead of spinning forever', () async {
    await repo.upsertUser(phone: testPhone);
    CloudLedger.sink = _SpySink(failEvery: 1);
    for (var i = 0; i < CloudLedger.maxAttempts + 3; i++) {
      await CloudLedger.flush();
    }
    final s = await CloudLedger.status();
    expect(s.stuck, 1);
    expect(s.waiting, 0);
    expect((await queued()).single.attempts, CloudLedger.maxAttempts);
  });

  // The other half of the ceiling. `maxAttempts` is a guess that a rejection is
  // permanent, and the commonest way that guess is wrong is a web app deployed to
  // "Only myself": every send is refused until the owner changes one dropdown, and
  // without this the records from before the fix would sit there for good.
  test('given-up-on events can be put back, and then they go', () async {
    await repo.upsertUser(phone: testPhone);
    CloudLedger.sink = _SpySink(failEvery: 1);
    for (var i = 0; i < CloudLedger.maxAttempts + 3; i++) {
      await CloudLedger.flush();
    }
    expect((await CloudLedger.status()).stuck, 1);

    final good = _SpySink();
    CloudLedger.sink = good;
    // Nothing is retried until it is asked for — a flush on its own must not
    // quietly undo the ceiling.
    await CloudLedger.flush();
    expect(good.sent, isEmpty);
    expect((await CloudLedger.status()).stuck, 1);

    expect(await CloudLedger.retryStuck(), 1);
    await CloudLedger.flush();

    final s = await CloudLedger.status();
    expect(s.sent, 1);
    expect(s.stuck, 0);
    expect(s.waiting, 0);
    expect(good.sent.single.event, CloudEventKind.signup);
  });

  test('putting back nothing is not an error', () async {
    await repo.upsertUser(phone: testPhone);
    CloudLedger.sink = _SpySink();
    await CloudLedger.flush();
    // One row, already sent. There is nothing stuck, so nothing moves and the
    // delivered row is emphatically not sent a second time.
    expect(await CloudLedger.retryStuck(), 0);
    expect((await CloudLedger.status()).sent, 1);
  });

  group('the purchase trail the owner has to act on', () {
    test('a UTR submission queues the claim with the number to search the bank for', () async {
      final u = (await repo.upsertUser(phone: testPhone)).user!;
      final q = await repo.quote(userId: u.id, months: 1);
      final start = await repo.startPayment(userId: u.id, q: q, method: 'upi_intent');
      await repo.submitUtr(start.payment.id, '402512345678');

      final claim = (await queued()).firstWhere((e) => e.kind == 'paymentClaimed');
      expect(claim.data['utr'], '402512345678');
      expect(claim.data['phone'], testPhone, reason: 'the owner has to reply to someone');
      expect(claim.data['months'], 1);
      expect(claim.data['paise'], q.payablePaise);
    });

    test('confirming records both "money is real" and "plan is on"', () async {
      final u = (await repo.upsertUser(phone: testPhone)).user!;
      final q = await repo.quote(userId: u.id, months: 3);
      final start = await repo.startPayment(userId: u.id, q: q, method: 'upi_intent');
      await repo.submitUtr(start.payment.id, '402512345678');
      final done = await repo.confirmPayment(start.payment.id);
      expect(done.ok, isTrue, reason: done.message);

      final kinds = (await queued()).map((e) => e.kind).toList();
      expect(kinds, contains('paymentConfirmed'));
      expect(kinds, contains('proActivated'));

      final pro = (await queued()).firstWhere((e) => e.kind == 'proActivated');
      expect(pro.data['source'], 'payment');
      expect(pro.data['months'], 3);
      expect(pro.data['until'], isA<int>());
    });

    test('a second confirm of the same payment adds nothing', () async {
      final u = (await repo.upsertUser(phone: testPhone)).user!;
      final q = await repo.quote(userId: u.id, months: 1);
      final start = await repo.startPayment(userId: u.id, q: q, method: 'upi_intent');
      await repo.submitUtr(start.payment.id, '402512345678');
      await repo.confirmPayment(start.payment.id);
      final before = (await queued()).length;

      await repo.confirmPayment(start.payment.id);
      expect((await queued()).length, before,
          reason: 'the owner must not see one payment twice');
    });
  });

  group('what must never leave the device', () {
    /// Every key any event is allowed to carry. Adding a field to an event
    /// means adding it here, on purpose, with a reason — which is the point.
    /// Nothing in this list can identify a site, a labourer or a day's spend.
    ///
    /// `name` and `email` are on it deliberately, and that is a change of policy
    /// rather than a leak: a record of "somebody paid ₹3,999" that cannot say who
    /// is not a record of anything, and the owner has to be able to answer the
    /// person who writes in claiming they paid. The line has moved from "nothing
    /// identifies the account" to "the account is identified and nothing about
    /// their ledger is", which is what the tests below now pin down.
    const allowedKeys = {
      'kind', 'phone', 'email', 'name', 'via', 'source', 'months', 'until',
      'days', 'payment', 'utr', 'paise', 'coupon',
    };

    test('no event carries a key outside the allowlist', () async {
      final u = (await repo.upsertUser(phone: testPhone, name: 'Ramesh Contractor')).user!;
      await repo.setPin('123456');
      final q = await repo.quote(userId: u.id, months: 1);
      final start = await repo.startPayment(userId: u.id, q: q, method: 'upi_intent');
      await repo.submitUtr(start.payment.id, '402512345678');
      await repo.confirmPayment(start.payment.id);

      final rows = await AppDb.instance.db
          .query('outbox', columns: ['payload_json'], where: 'entity = ?', whereArgs: [CloudLedger.entity]);
      expect(rows, isNotEmpty);
      for (final r in rows) {
        final payload = jsonDecode(r['payload_json'] as String) as Map<String, Object?>;
        expect(payload.keys, everyElement(isIn(allowedKeys)),
            reason: 'a new field reached the owner without being reviewed: ${payload.keys}');
      }
    });

    /// The owner's list is only useful if a row can be matched to a person. This
    /// is the positive half of the pair: the identity is expected to be there.
    test('the owner can tell who an event is about', () async {
      final r = await repo.signUpWithEmail(
          name: 'Ramesh Contractor', email: 'ramesh@example.com', password: 'correct horse 9');
      expect(r.ok, isTrue, reason: r.message);

      final signup = (await queued()).firstWhere((e) => e.kind == 'signup');
      expect(signup.data['email'], 'ramesh@example.com');
      expect(signup.data['name'], 'Ramesh Contractor');
      expect(signup.who, 'ramesh@example.com');
    });

    test('no secret is ever queued — not the PIN hash, not the password hash', () async {
      final r = await repo.signUpWithEmail(
          name: 'Ramesh Contractor', email: 'ramesh@example.com', password: 'correct horse 9');
      await repo.setPin('123456');
      await repo.startTrial(r.user!.id);

      final rows = await AppDb.instance.db.query('outbox',
          columns: ['payload_json'], where: 'entity = ?', whereArgs: [CloudLedger.entity]);
      final all = rows.map((r) => r['payload_json'] as String).join('\n');

      // The password never leaves in any form, readable or hashed.
      expect(all, isNot(contains('correct horse 9')));
      final pw = await AppDb.instance.db
          .query('users', columns: ['pw_hash', 'pw_salt'], where: 'id = ?', whereArgs: [r.user!.id]);
      final pwHash = (pw.single['pw_hash'] as String?) ?? '';
      final pwSalt = (pw.single['pw_salt'] as String?) ?? '';
      expect(pwHash, isNotEmpty, reason: 'the password did not actually get stored');
      expect(all, isNot(contains(pwHash)));
      expect(all, isNot(contains(pwSalt)));

      // The stored PIN hash and salt are what an attacker would want; a telemetry
      // row that carried either would hand the app lock over for free.
      final hash = await const SettingsRepo().get('app_lock_hash') ?? '';
      final salt = await const SettingsRepo().get('app_lock_salt') ?? '';
      expect(hash, isNotEmpty, reason: 'the PIN did not actually get set');
      expect(all, isNot(contains(hash)));
      expect(all, isNot(contains(salt)));
    });

    /// The line that has NOT moved, and the one the privacy declaration rests on.
    /// A site, a client, a labourer and a day's spend all exist on the device
    /// throughout; not one of them may appear in anything queued for the owner.
    test('nothing out of the ledger is queued — not a site, a client or a rupee', () async {
      final u = (await repo.upsertUser(phone: testPhone, name: 'Ramesh Contractor')).user!;
      const sites = SiteRepo();
      final site = await sites.create(Site(
        id: '',
        name: 'Vasna Bungalow Phase 2',
        clientName: 'Hiteshbhai Patel',
        address: 'Off SG Highway, Ahmedabad',
        createdAt: 0,
        updatedAt: 0,
      ));
      const days = DayRepo();
      final day = await days.addDay(site.id);
      await days.addEntry(DayEntry(
        id: '',
        siteDayId: day.id,
        siteId: site.id,
        date: day.date,
        kind: EntryKind.labour,
        category: 'Mason',
        title: 'Kanti Mistry and two helpers',
        qty: 3,
        unit: 'day',
        ratePaise: 85000,
        amountPaise: 255000,
        paidPaise: 255000,
        people: 3,
        createdAt: 0,
        updatedAt: 0,
      ));

      // And an event, so this is not passing on an empty outbox.
      await repo.startTrial(u.id);

      final rows = await AppDb.instance.db.query('outbox',
          columns: ['payload_json'], where: 'entity = ?', whereArgs: [CloudLedger.entity]);
      final all = rows.map((r) => r['payload_json'] as String).join('\n');
      expect(all, isNotEmpty);
      for (final leak in [
        'Vasna', 'Bungalow', 'Hiteshbhai', 'SG Highway', 'Kanti', 'Mason',
        '255000', '85000', site.id, day.id,
      ]) {
        expect(all, isNot(contains(leak)),
            reason: '"$leak" came out of somebody\'s ledger and into the owner\'s list');
      }
    });

    test('deleting the account drops the queue and leaves one tombstone', () async {
      final u = (await repo.upsertUser(phone: testPhone)).user!;
      await repo.startTrial(u.id);
      expect((await queued()).length, greaterThan(1));

      await repo.deleteAccount(u.id);
      final after = await queued();
      expect(after.map((e) => e.kind), ['accountDeleted'],
          reason: 'a deletion that first uploads the history is not a deletion');
      expect(after.single.data['phone'], testPhone,
          reason: "the owner's copy cannot be purged without knowing which one it is");
    });
  });
}
