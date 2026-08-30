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
import 'package:sitebahi/data/account_repo.dart';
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
    const allowedKeys = {
      'kind', 'phone', 'via', 'source', 'months', 'until', 'days',
      'payment', 'utr', 'paise', 'coupon',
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

    test('neither the name nor the PIN hash is ever queued', () async {
      final u = (await repo.upsertUser(phone: testPhone, name: 'Ramesh Contractor')).user!;
      await repo.setPin('123456');
      await repo.startTrial(u.id);

      final rows = await AppDb.instance.db.query('outbox',
          columns: ['payload_json'], where: 'entity = ?', whereArgs: [CloudLedger.entity]);
      final all = rows.map((r) => r['payload_json'] as String).join('\n');
      expect(all, isNot(contains('Ramesh')));
      // The stored hash and salt are what an attacker would want; a telemetry
      // row that carried either would hand the app lock over for free.
      final hash = await const SettingsRepo().get('app_lock_hash') ?? '';
      final salt = await const SettingsRepo().get('app_lock_salt') ?? '';
      expect(hash, isNotEmpty, reason: 'the PIN did not actually get set');
      expect(all, isNot(contains(hash)));
      expect(all, isNot(contains(salt)));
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
