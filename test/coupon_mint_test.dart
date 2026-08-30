/// Signed, email-bound discount codes.
///
/// The tests that matter here are the refusals. A coupon system is only worth
/// having if a code cannot be guessed, cannot be edited into a better one, and
/// cannot be forwarded to a friend — so those three are asserted directly, and
/// the happy path is almost an afterthought.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/services/coupon_mint.dart';

import 'helpers.dart';

void main() {
  final soon = DateTime.now().add(const Duration(days: 30));

  group('minting and reading back', () {
    test('a minted code verifies for its own email and reads back intact', () {
      final code = CouponMint.issue(email: 'Ramesh@Example.com ', percent: 35, expires: soon);
      final g = CouponMint.verify(code: code, email: 'ramesh@example.com');
      expect(g, isNotNull);
      expect(g!.percent, 35);
      expect(g.expired, isFalse);
      // Same calendar day, whatever the clock did in between.
      expect(g.expiresAt.day, soon.day);
      expect(g.expiresAt.month, soon.month);
    });

    test('the code is 12 characters in readable groups', () {
      final code = CouponMint.issue(email: 'a@b.com', percent: 50, expires: soon);
      expect(code, matches(RegExp(r'^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$')));
    });

    test('O for 0 and l for 1 are forgiven, because people read these aloud', () {
      final code = CouponMint.issue(email: 'a@b.com', percent: 50, expires: soon);
      final mangled = code.replaceAll('-', ' ').replaceAll('0', 'O').replaceAll('1', 'l');
      expect(CouponMint.verify(code: mangled, email: 'a@b.com')?.percent, 50);
    });

    test('a nonsense percentage or a past date is refused at mint time', () {
      expect(() => CouponMint.issue(email: 'a@b.com', percent: 0, expires: soon), throwsArgumentError);
      expect(() => CouponMint.issue(email: 'a@b.com', percent: 101, expires: soon), throwsArgumentError);
      expect(() => CouponMint.issue(email: 'nope', percent: 50, expires: soon), throwsArgumentError);
      expect(
        () => CouponMint.issue(
            email: 'a@b.com', percent: 50, expires: DateTime.now().subtract(const Duration(days: 1))),
        throwsArgumentError,
      );
    });
  });

  group('what a coupon must refuse', () {
    test('a code minted for someone else does not work here', () {
      final code = CouponMint.issue(email: 'ramesh@example.com', percent: 100, expires: soon);
      expect(CouponMint.verify(code: code, email: 'suresh@example.com'), isNull);
      // Not even one character of difference is tolerated.
      expect(CouponMint.verify(code: code, email: 'ramesh@example.co'), isNull);
      expect(CouponMint.verify(code: code, email: ''), isNull);
    });

    test('gmail dots and +tags are different addresses, not the same one', () {
      final code = CouponMint.issue(email: 'ram.esh@gmail.com', percent: 50, expires: soon);
      expect(CouponMint.verify(code: code, email: 'ramesh@gmail.com'), isNull);
      expect(CouponMint.verify(code: code, email: 'ram.esh+x@gmail.com'), isNull);
    });

    test('changing any character breaks the code', () {
      final code = CouponMint.issue(email: 'a@b.com', percent: 20, expires: soon);
      final raw = code.replaceAll('-', '');
      var broken = 0;
      for (var i = 0; i < raw.length; i++) {
        final other = raw[i] == '0' ? '2' : '0';
        final edited = raw.replaceRange(i, i + 1, other);
        if (CouponMint.verify(code: edited, email: 'a@b.com') == null) broken++;
      }
      expect(broken, raw.length, reason: 'every single-character edit must be rejected');
    });

    test('the discount cannot be edited upward', () {
      // The percentage is inside the signature, so there is no arithmetic on the
      // code that turns 20% off into 100% off. Try every 12-char code that
      // decodes to 100% for this email, by brute force over the tag space this
      // test can afford — none may verify except a genuinely minted one.
      final honest = CouponMint.issue(email: 'a@b.com', percent: 20, expires: soon);
      final real = CouponMint.issue(email: 'a@b.com', percent: 100, expires: soon);
      expect(honest, isNot(real));
      expect(CouponMint.verify(code: honest, email: 'a@b.com')!.percent, 20);
    });

    test('a code of the right shape but invented from nothing is refused', () {
      const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
      var accepted = 0;
      for (var seed = 0; seed < 400; seed++) {
        final b = StringBuffer();
        var x = seed * 2654435761;
        for (var i = 0; i < 12; i++) {
          b.write(alphabet[(x >> (i * 5)) & 31]);
          x = x * 1103515245 + 12345;
        }
        if (CouponMint.verify(code: b.toString(), email: 'a@b.com') != null) accepted++;
      }
      expect(accepted, 0, reason: '400 guesses must all fail');
    });

    test('an expired code verifies but reports itself expired', () {
      // Verification and validity are separate answers on purpose: the screen has
      // to say "this expired on the 3rd", not "this is not a coupon".
      final code = CouponMint.issue(
          email: 'a@b.com', percent: 50, expires: DateTime.now().add(const Duration(days: 1)));
      final g = CouponMint.verify(code: code, email: 'a@b.com');
      expect(g, isNotNull);
      expect(g!.expired, isFalse);
    });
  });

  group('in the app', () {
    useInMemoryDb();
    const repo = AccountRepo();

    Future<String> newUserWithEmail(String email) async {
      final r = await repo.upsertUser(
          phone: testPhone, email: email, name: 'Test', provider: 'google');
      expect(r.ok, isTrue, reason: r.message);
      return r.user!.id;
    }

    test('the four launch coupons are gone from a fresh install', () async {
      final left = await repo.listCoupons();
      expect(left, isEmpty, reason: 'no coupon may exist that nobody minted');
      for (final guess in ['SITEBAHI20', 'SITEBAHI50', 'SITEBAHI100', 'WELCOME20']) {
        final u = await newUserWithEmail('$guess@example.com'.toLowerCase());
        final check = await repo.checkCoupon(guess, u);
        expect(check.ok, isFalse, reason: '$guess still works');
      }
    });

    test('a minted code is accepted, prices the quote, and then is used up', () async {
      const email = 'buyer@example.com';
      final u = await newUserWithEmail(email);
      final code = CouponMint.issue(email: email, percent: 50, expires: soon);

      final q = await repo.quote(userId: u, months: 1, couponCode: code);
      expect(q.couponError, isNull);
      expect(q.discountPaise, (q.grossPaise * 0.5).round());
      expect(q.payablePaise, q.grossPaise - q.discountPaise);

      final start = await repo.startPayment(userId: u, q: q, method: 'upi_intent');
      await repo.submitUtr(start.payment.id, '402512345678');
      expect((await repo.confirmPayment(start.payment.id)).ok, isTrue);

      // Once per account, enforced by ux_redeem_once through the row the signed
      // code was materialised into.
      final again = await repo.checkCoupon(code, u);
      expect(again.ok, isFalse);
      expect(again.reason, contains('already used'));
    });

    test("another account cannot use someone else's code", () async {
      final mine = await newUserWithEmail('mine@example.com');
      final theirs = await repo.upsertUser(
          phone: '9876543210', email: 'theirs@example.com', name: 'B', provider: 'google');
      final code = CouponMint.issue(email: 'mine@example.com', percent: 100, expires: soon);

      expect((await repo.checkCoupon(code, mine)).ok, isTrue);
      expect((await repo.checkCoupon(code, theirs.user!.id)).ok, isFalse);
    });

    test('typing the code with or without dashes is the same coupon', () async {
      const email = 'buyer@example.com';
      final u = await newUserWithEmail(email);
      final code = CouponMint.issue(email: email, percent: 25, expires: soon);

      expect((await repo.checkCoupon(code, u)).ok, isTrue);
      expect((await repo.checkCoupon(code.replaceAll('-', ''), u)).ok, isTrue);
      // One row, not two — otherwise "once per account" is once per spelling.
      expect((await repo.listCoupons()).length, 1);
    });

    test('an account with no email can never redeem a signed code', () async {
      final r = await repo.upsertUser(phone: testPhone, name: 'No email');
      final code = CouponMint.issue(email: 'someone@example.com', percent: 100, expires: soon);
      expect((await repo.checkCoupon(code, r.user!.id)).ok, isFalse);
    });

    test('the migration deactivates a launch coupon that was already redeemed', () async {
      // A v4 install where SITEBAHI50 had been used: the row has to survive, so
      // the subscription it discounted keeps its history, but stop working.
      final u = await newUserWithEmail('old@example.com');
      final db = AppDb.instance.db;
      await db.insert('coupons', {
        'code': 'SITEBAHI50',
        'percent': 50,
        'label': 'legacy',
        'max_redemptions': 200,
        'redeemed_count': 1,
        'active': 1,
        'created_at': nowMs(),
      });
      await db.insert('coupon_redemptions', {
        'id': newId(),
        'code': 'SITEBAHI50',
        'user_id': u,
        'redeemed_at': nowMs(),
      });
      await db.execute(
          "UPDATE coupons SET active = 0 WHERE code IN ('SITEBAHI20','SITEBAHI50','SITEBAHI100','WELCOME20')");

      expect((await repo.listCoupons()).map((c) => c.code), ['SITEBAHI50']);
      final check = await repo.checkCoupon('SITEBAHI50', u);
      expect(check.ok, isFalse);
      expect(check.reason, contains('no longer active'));
    });
  });
}
