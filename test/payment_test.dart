/// The Pro purchase flow, and the two controls that stop it being replayed.
///
/// This is the only money path in the app, and it runs without a server: the
/// buyer pays by UPI, types the bank's 12-digit UTR, and the owner — after
/// reading their own bank statement — sends back a code minted by
/// `tool/mint_activation_code.dart`. Nothing here can see the money arrive, so
/// every guarantee has to come from the shape of the data instead.
///
/// The tests below exist because that shape was wrong once. An activation code
/// used to sign `(account, months, UTR)` — three values the *buyer* holds — so
/// keeping one code and re-entering one UTR renewed a subscription for ever, for
/// free, with nothing decompiled and nothing to notice. Two independent controls
/// closed it, and both are asserted here: the payment row is part of the signed
/// tuple, and `payments.utr` is unique.
///
/// Plain `test()` bodies, not `testWidgets`, so sqflite's FFI futures really
/// complete — see the note at the top of `account_test.dart`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/config.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/services/activation.dart';

import 'helpers.dart';

void main() {
  useInMemoryDb();

  const repo = AccountRepo();

  /// A signed-up account to buy against.
  Future<String> newUser([String phone = testPhone]) async {
    final r = await repo.upsertUser(phone: phone, name: 'Test Owner');
    expect(r.ok, isTrue, reason: r.failure.name);
    final u = await repo.byPhone(phone);
    return u!.id;
  }

  /// Starts a one-month Pro purchase and returns the row.
  Future<PaymentRecord> startOneMonth(String userId, {int months = 1}) async {
    final q = await repo.quote(userId: userId, months: months);
    final s = await repo.startPayment(userId: userId, q: q, method: 'upi_intent');
    return s.payment;
  }

  group('a UTR belongs to one payment', () {
    test('the same UTR cannot be attached to a second payment', () async {
      final user = await newUser();
      final first = await startOneMonth(user);

      final ok = await repo.submitUtr(first.id, '402512345678');
      expect(ok.ok, isTrue, reason: ok.message);

      // A second, genuinely separate purchase — different months, so the
      // idempotency key and the resume lookup both miss and a new row is made.
      final second = await startOneMonth(user, months: 3);
      expect(second.id, isNot(first.id));

      final replay = await repo.submitUtr(second.id, '402512345678');
      expect(replay.ok, isFalse);
      expect(replay.message, contains('already attached'));

      // The refusal has to leave the second payment untouched, not half-written.
      final fresh = await repo.payment(second.id);
      expect(fresh!.utr, isNull);
      expect(fresh.status, 'created');
    });

    test('a UTR already used to activate Pro says so, not "check the number"', () async {
      final user = await newUser();
      final paid = await startOneMonth(user);
      await repo.submitUtr(paid.id, '402512345678');
      final done = await repo.confirmPayment(paid.id);
      expect(done.ok, isTrue, reason: done.message);

      final next = await startOneMonth(user, months: 3);
      final replay = await repo.submitUtr(next.id, '402512345678');
      expect(replay.ok, isFalse);
      // Two different situations, two different sentences: "you already used
      // this payment" is not the same advice as "you mistyped a digit".
      expect(replay.message, contains('already been used'));
      expect(replay.message, contains('new payment'));
    });

    test('resubmitting the same UTR to its own payment is fine', () async {
      // Not a replay — the buyer tapped Save twice, or came back to a screen
      // that still had their number in it. Refusing that would be a bug.
      final user = await newUser();
      final p = await startOneMonth(user);
      expect((await repo.submitUtr(p.id, '402512345678')).ok, isTrue);
      final again = await repo.submitUtr(p.id, '402512345678');
      expect(again.ok, isTrue, reason: again.message);
    });

    test('the database refuses a duplicate even with the check bypassed', () async {
      // `ux_pay_utr` is the guarantee behind submitUtr's sentence. A future code
      // path that writes the column directly and forgets to ask must still fail,
      // which is the whole reason the index exists as well as the check.
      final user = await newUser();
      final a = await startOneMonth(user);
      final b = await startOneMonth(user, months: 6);
      final d = AppDb.instance.db;

      await d.update('payments', {'utr': '402512345678'}, where: 'id = ?', whereArgs: [a.id]);
      await expectLater(
        d.update('payments', {'utr': '402512345678'}, where: 'id = ?', whereArgs: [b.id]),
        throwsA(anything),
      );
    });

    test('several unpaid payments coexist, because the index is partial', () async {
      // `utr IS NULL` is the normal state of a row that has been created but not
      // paid, and there are always several of those. A non-partial unique index
      // would make the second one impossible.
      final user = await newUser();
      await startOneMonth(user, months: 1);
      await startOneMonth(user, months: 3);
      await startOneMonth(user, months: 6);
      final rows = await repo.paymentHistory(user);
      expect(rows.length, 3);
      expect(rows.every((p) => p.utr == null), isTrue);
    });

    test('an empty UTR is refused before anything is written', () async {
      final user = await newUser();
      final p = await startOneMonth(user);
      final r = await repo.submitUtr(p.id, '   ');
      expect(r.ok, isFalse);
      expect(r.message, contains('12-digit'));
      expect((await repo.payment(p.id))!.status, 'created');
    });
  });

  group('an activation code opens one payment', () {
    String code({
      String user = 'acc_1',
      int months = 1,
      String utr = '402512345678',
      String payment = 'pay_A',
    }) =>
        ActivationCode.codeFor(userId: user, months: months, reference: utr, paymentId: payment);

    test('the code for one payment does not open another', () async {
      // The replay that used to work: same account, same months, same UTR, and
      // only the payment row differs. Before `paymentId` joined the tuple these
      // two strings were identical.
      expect(code(payment: 'pay_A'), isNot(code(payment: 'pay_B')));

      expect(
        ActivationCode.verify(
          input: code(payment: 'pay_A'),
          userId: 'acc_1',
          months: 1,
          reference: '402512345678',
          paymentId: 'pay_B',
        ),
        isFalse,
      );
    });

    test('each of the four inputs is load-bearing', () async {
      final mine = code();
      expect(
        ActivationCode.verify(
            input: mine, userId: 'acc_1', months: 1, reference: '402512345678', paymentId: 'pay_A'),
        isTrue,
        reason: 'the code it was minted for',
      );
      // One changed input at a time, so a pass here cannot be an accident of two
      // errors cancelling.
      expect(code(user: 'acc_2'), isNot(mine), reason: 'passed to a friend');
      expect(code(months: 12), isNot(mine), reason: 'a 1-month code opening 12');
      expect(code(utr: '402512345679'), isNot(mine), reason: 'someone else\'s transfer');
      expect(code(payment: 'pay_B'), isNot(mine), reason: 'last month\'s purchase');
    });

    test('a code is read back the way a person types it', () async {
      // It travels by WhatsApp and gets retyped, so spacing, case and the dash
      // cannot matter. The Crockford-ish alphabet already keeps I/L/O/U out.
      final c = code();
      for (final typed in [c, c.toLowerCase(), c.replaceAll('-', ''), ' $c ', c.replaceAll('-', ' ')]) {
        expect(
          ActivationCode.verify(
              input: typed, userId: 'acc_1', months: 1, reference: '402512345678', paymentId: 'pay_A'),
          isTrue,
          reason: typed,
        );
      }
    });

    test('a UTR with spaces in it still matches', () async {
      // Banks print it in groups, and people paste what they were shown.
      expect(
        ActivationCode.verify(
            input: code(utr: '402512345678'),
            userId: 'acc_1',
            months: 1,
            reference: '4025 1234 5678',
            paymentId: 'pay_A'),
        isTrue,
      );
    });

    test('a guessed code of the right shape does not open anything', () async {
      for (final guess in ['AAAA-AAAA', '0000-0000', 'ZZZZ-ZZZZ', '1234-5678']) {
        final hit = ActivationCode.verify(
            input: guess, userId: 'acc_1', months: 1, reference: '402512345678', paymentId: 'pay_A');
        expect(hit, isFalse, reason: guess);
      }
    });

    test('the minting tool refuses to sign with the public default', () async {
      // Under `flutter test` no secret is defined, so this is the default — and
      // `tool/mint_activation_code.dart` exits rather than issue a code anyone
      // who has read the repository could also produce. If this ever reports
      // true in a plain test run, the tool has stopped refusing.
      expect(ActivationCode.hasPrivateSecret, isFalse);
    });
  });

  group('one purchase is one row', () {
    test('coming back to checkout resumes the payment, it does not add one', () async {
      // The offline flow waits on a human reading a bank statement, which takes
      // longer than the 10-minute idempotency bucket. Every later visit used to
      // mint a fresh row: the submitted UTR stayed on a row nobody would look at
      // again, and the buyer saw an empty box after they had already sent it.
      final user = await newUser();
      final first = await startOneMonth(user);
      final again = await startOneMonth(user);
      expect(again.id, first.id);
      expect((await repo.paymentHistory(user)).length, 1);
    });

    test('the row the owner is being asked about is the one that comes back', () async {
      final user = await newUser();
      final withUtr = await startOneMonth(user);
      await repo.submitUtr(withUtr.id, '402512345678');

      // A second `created` row for the same purchase, as an older build would
      // have left behind. The resume must prefer the one carrying the UTR.
      final d = AppDb.instance.db;
      final stray = await repo.payment(withUtr.id);
      await d.insert('payments', {
        'id': 'stray_row',
        'user_id': user,
        'plan': 'pro',
        'months': stray!.months,
        'gross_paise': stray.grossPaise,
        'discount_paise': 0,
        'payable_paise': stray.payablePaise,
        'method': 'upi_intent',
        'status': 'created',
        'gateway': 'upi_direct',
        'idempotency_key': 'stray_key',
        'created_at': nowMs() + 1000, // newer, so ordering by date alone loses
      });

      final resumed = await startOneMonth(user);
      expect(resumed.id, withUtr.id);
      expect(resumed.utr, '402512345678');
      expect(resumed.status, 'pending_verification');
    });

    test('buying the same thing again inside the bucket says it is already paid', () async {
      // Not a bug: within the 10-minute idempotency window this is a double tap,
      // and the row it finds is the one that succeeded. `alreadyPaid` is how
      // checkout knows to say so instead of asking for another transfer.
      final user = await newUser();
      final paid = await startOneMonth(user);
      await repo.submitUtr(paid.id, '402512345678');
      await repo.confirmPayment(paid.id);

      final q = await repo.quote(userId: user, months: 1);
      final again = await repo.startPayment(userId: user, q: q, method: 'upi_intent');
      expect(again.payment.id, paid.id);
      expect(again.alreadyPaid, isTrue);
      expect((await repo.paymentHistory(user)).length, 1, reason: 'and no second row was made');
    });

    test('a renewal after the bucket has passed is a new row', () async {
      final user = await newUser();
      final paid = await startOneMonth(user);
      await repo.submitUtr(paid.id, '402512345678');
      await repo.confirmPayment(paid.id);

      // Move the finished purchase out of the current 10-minute bucket, which is
      // what the clock does on its own between a purchase and a renewal. Only
      // the key is rewritten: the row still says `success`, so this tests the
      // resume lookup rather than the idempotency lookup.
      await AppDb.instance.db.update('payments', {'idempotency_key': 'older_bucket'},
          where: 'id = ?', whereArgs: [paid.id]);

      final renewal = await startOneMonth(user);
      expect(renewal.id, isNot(paid.id), reason: 'a successful payment must not be reopened');
      expect(renewal.status, 'created');
      expect(renewal.utr, isNull, reason: 'the new purchase needs its own transfer');
    });

    test('one person resuming does not pick up another person\'s payment', () async {
      final me = await newUser();
      final you = await newUser('9327198036');
      final mine = await startOneMonth(me);
      final yours = await startOneMonth(you);
      expect(yours.id, isNot(mine.id));
      expect((await repo.paymentHistory(me)).length, 1);
      expect((await repo.paymentHistory(you)).length, 1);
    });
  });

  // The paywall itself, and therefore only the direct edition. A Play or App
  // Store build has no paid tier at all — `AccountRepo.entitlements` returns Pro
  // to everyone before it looks at a subscription row — so "not Pro until it is
  // paid for" is false there by design, not by accident. What a store build does
  // instead is asserted in `test/store_build_test.dart`, which runs both ways.
  group('Pro is granted only once, and only while paid', () {
    test('submitting a UTR does not grant Pro', () async {
      // The money has left the buyer's account, but nothing here can see it
      // arrive. Granting on the strength of a typed number would mean any twelve
      // digits bought a subscription.
      final user = await newUser();
      final p = await startOneMonth(user);
      await repo.submitUtr(p.id, '402512345678');
      expect((await repo.entitlements(user)).isPro, isFalse);
      expect((await repo.payment(p.id))!.status, 'pending_verification');
    });

    test('confirming twice does not buy two months', () async {
      final user = await newUser();
      final p = await startOneMonth(user);
      await repo.submitUtr(p.id, '402512345678');

      final first = await repo.confirmPayment(p.id);
      expect(first.ok, isTrue);
      final expiry = (await repo.subscription(user)).expiresAt;

      final second = await repo.confirmPayment(p.id);
      expect(second.ok, isTrue, reason: 'idempotent, so a retry is not an error');
      expect(second.message, contains('Already'));
      expect((await repo.subscription(user)).expiresAt, expiry, reason: 'the window did not move');
    });

    test('nothing continues past the expiry date', () async {
      // "Paid entitlement expiry ke baad renewal confirm hone tak continue nahi
      // hona chahiye" — asserted against the database, not the UI, because
      // `_reconcile` runs on every read and is what makes it true everywhere.
      final user = await newUser();
      final p = await startOneMonth(user);
      await repo.submitUtr(p.id, '402512345678');
      await repo.confirmPayment(p.id);
      expect((await repo.entitlements(user)).isPro, isTrue);

      // Wind the paid window back into the past, as the calendar would.
      await AppDb.instance.db.update(
        'subscriptions',
        {'expires_at': nowMs() - 1000},
        where: 'user_id = ?',
        whereArgs: [user],
      );

      expect((await repo.entitlements(user)).isPro, isFalse);
      final s = await repo.subscription(user);
      expect(s.status, 'expired', reason: 'the row on disk agrees with the screen');
      expect(s.daysLeft, 0);
    });

    test('a renewal extends from the existing expiry, not from today', () async {
      final user = await newUser();
      final first = await startOneMonth(user);
      await repo.submitUtr(first.id, '402512345678');
      await repo.confirmPayment(first.id);
      final afterOne = (await repo.subscription(user)).expiresAt!;

      final second = await startOneMonth(user, months: 3);
      await repo.submitUtr(second.id, '402512345679');
      await repo.confirmPayment(second.id);
      final afterFour = (await repo.subscription(user)).expiresAt!;

      // Roughly three more months. Asserted as a range because the arithmetic is
      // calendar-based — month lengths differ — and an exact figure would be a
      // test of the clock rather than of the behaviour.
      final added = afterFour - afterOne;
      expect(added, greaterThan(85 * 86400000));
      expect(added, lessThan(95 * 86400000));
    });

    test('a failed payment cannot be revived by sending a UTR', () async {
      final user = await newUser();
      final p = await startOneMonth(user);
      await repo.failPayment(p.id, 'cancelled');
      final r = await repo.submitUtr(p.id, '402512345678');
      expect(r.ok, isFalse);
      expect(r.message, contains('no longer waiting'));
      expect((await repo.entitlements(user)).isPro, isFalse);
    });
  }, skip: AppConfig.isStoreBuild ? 'no paid tier in a "${AppConfig.store}" build' : null);

  /// The row that lets an abandoned gateway payment be found again.
  ///
  /// A payer can shut the browser, run the battery flat, or leave the phone on the
  /// gateway's page for an hour. The reference written here is the only thing that
  /// lets the next visit to checkout ask "was that one paid?" instead of starting a
  /// second purchase — so it is written *before* the payer leaves, not after they
  /// come back, and it survives everything except a completed purchase.
  group('a gateway page is remembered', () {
    test('the reference, the gateway and the method are all recorded', () async {
      final user = await newUser();
      final p = await startOneMonth(user);
      expect(p.gatewayOrderId, isNull);

      await repo.attachGatewayOrder(p.id, orderId: 'plink_abc123', method: 'payment_page');
      final again = await repo.payment(p.id);
      expect(again!.gatewayOrderId, 'plink_abc123');
      expect(again.gateway, 'auto_link');
      expect(again.method, 'payment_page',
          reason: 'a card payment reading "upi qr" in the buyer\'s own history is a support call');
      expect(again.status, p.status, reason: 'attaching a page charges nothing');
      expect(again.payablePaise, p.payablePaise);
    });

    test('a later reply cannot rewrite a purchase that is already done', () async {
      final user = await newUser();
      final p = await startOneMonth(user);
      await repo.attachGatewayOrder(p.id, orderId: 'plink_first');
      await repo.confirmPayment(p.id, gatewayPaymentId: 'pay_real');

      await repo.attachGatewayOrder(p.id, orderId: 'plink_second', gateway: 'somewhere-else');

      final done = await repo.payment(p.id);
      expect(done!.status, 'success');
      expect(done.gatewayOrderId, 'plink_first');
      expect(done.gateway, isNot('somewhere-else'));
      expect((await repo.entitlements(user)).isPro, isTrue);
    });

    test('the method is left alone unless one is given', () async {
      final user = await newUser();
      final p = await startOneMonth(user);
      await repo.attachGatewayOrder(p.id, orderId: 'plink_abc');
      expect((await repo.payment(p.id))!.method, p.method);
    });

    test('being asked twice about the same page changes nothing', () async {
      final user = await newUser();
      final p = await startOneMonth(user);
      await repo.attachGatewayOrder(p.id, orderId: 'plink_abc');
      await repo.attachGatewayOrder(p.id, orderId: 'plink_abc');
      expect((await repo.payment(p.id))!.gatewayOrderId, 'plink_abc');
    });

    // What the automatic route actually does when the endpoint says paid: the same
    // confirmPayment the owner's activation code has always called, with the
    // gateway's transaction id kept so a refund months later names the purchase.
    test('confirming from a gateway answer grants Pro and keeps the payment id', () async {
      final user = await newUser();
      final p = await startOneMonth(user, months: 12);
      await repo.attachGatewayOrder(p.id, orderId: 'plink_abc', method: 'payment_page');

      final r = await repo.confirmPayment(p.id,
          gatewayPaymentId: 'pay_Nq8xLive', gatewaySignature: 'auto-verified');
      expect(r.ok, isTrue, reason: r.message);

      final done = await repo.payment(p.id);
      expect(done!.status, 'success');
      expect(done.gatewayPaymentId, 'pay_Nq8xLive');
      expect((await repo.entitlements(user)).isPro, isTrue);
      expect((await repo.subscription(user)).expiresAt, isNotNull);
    });

    test('no UTR is needed on the automatic route', () async {
      final user = await newUser();
      final p = await startOneMonth(user);
      await repo.attachGatewayOrder(p.id, orderId: 'plink_abc');
      expect((await repo.confirmPayment(p.id, gatewayPaymentId: 'pay_1')).ok, isTrue);
      expect((await repo.payment(p.id))!.utr, isNull);
      expect((await repo.entitlements(user)).isPro, isTrue);
    });
  });
}
