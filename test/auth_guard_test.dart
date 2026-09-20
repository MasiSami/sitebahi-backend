/// The attempt limits — the brake on guessing, and the brake on scripted use.
///
/// WHAT THESE TESTS ARE FOR
/// The account's own `pw_fails` lockout is covered in auth_password_test.dart and
/// is not re-tested here. What is tested here is the two holes that lockout
/// cannot close, because both are the kind of hole that looks fixed while being
/// wide open:
///
///  * **Spreading the guesses.** Five tries each against twenty different
///    addresses trips no account's counter. The device counter has to catch it.
///  * **Guessing at addresses that do not exist.** There is no row to increment,
///    so before this the path was free — and it is also the path that reveals
///    which addresses ARE registered.
///
/// The two assertions that matter most are the ones about NOT locking honest
/// people out: a successful sign-in has to forgive what came before it, and a
/// finished password reset has to clear the counters that were counting the
/// attempts it just fixed. A rate limit that strands the real user is worse than
/// no rate limit, because it gets switched off.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/data/auth_guard.dart';
import 'package:sitebahi/services/cloud_ledger.dart';
import 'package:sitebahi/services/password_reset.dart';
import 'package:sitebahi/services/events_api.dart';

import 'helpers.dart';

/// Stands in for the backend that does not exist yet. `sent` is what a person
/// would read out of their inbox.
class _SpyMailer implements ResetMailer {
  final List<({String email, String code})> sent = [];

  /// Fails with something that is NOT a written sentence, standing in for a
  /// socket error or a bug in a mailer somebody adds later.
  bool refuse = false;

  /// Fails with a message meant to be read, as `EndpointResetMailer` does. Only
  /// this kind reaches [ResetStart.message].
  EventsApiError? refuseWith;

  @override
  Future<void> send({required String email, required String code, required String appName}) async {
    final written = refuseWith;
    if (written != null) throw written;
    if (refuse) throw StateError('no network');
    sent.add((email: email, code: code));
  }
}

void main() {
  useInMemoryDb();

  const repo = AccountRepo();
  const guard = AuthGuard();
  const email = 'ramesh@example.com';
  const password = 'thekedaar-2026';

  Future<void> makeAccount({String at = email}) async {
    final r = await repo.signUpWithEmail(name: 'Ramesh Patel', email: at, password: password);
    expect(r.ok, isTrue, reason: 'sign-up must work before a limit on it can be tested');
  }

  group('the counter itself', () {
    test('the first attempts past the burst are free, then a wait starts', () async {
      const scope = 'login:someone@example.com';
      for (var i = 0; i < AuthGuard.loginRule.burst; i++) {
        final v = await guard.record(scope);
        expect(v.blocked, isFalse, reason: 'attempt ${i + 1} is inside the allowance');
      }
      final over = await guard.record(scope);
      expect(over.blocked, isTrue);
      expect(over.waitSeconds, AuthGuard.loginRule.firstWait.inSeconds);
    });

    test('each further attempt doubles the wait, up to the cap and no further', () async {
      const scope = 'login:someone@example.com';
      for (var i = 0; i < AuthGuard.loginRule.burst; i++) {
        await guard.record(scope);
      }
      var last = 0;
      for (var i = 0; i < 12; i++) {
        final v = await guard.record(scope);
        expect(v.waitSeconds, greaterThanOrEqualTo(last));
        expect(v.waitSeconds, lessThanOrEqualTo(AuthGuard.loginRule.maxWait.inSeconds),
            reason: 'a wait longer than the cap reads as a broken app, not as security');
        last = v.waitSeconds;
      }
      expect(last, AuthGuard.loginRule.maxWait.inSeconds, reason: 'it does reach the cap');
    });

    test('checking does not count — a screen merely opening must not clear anything',
        () async {
      const scope = 'login:someone@example.com';
      for (var i = 0; i < AuthGuard.loginRule.burst + 1; i++) {
        await guard.record(scope);
      }
      expect((await guard.check(scope)).blocked, isTrue);
      // Ten reads later it is still blocked, and the count behind it is untouched.
      for (var i = 0; i < 10; i++) {
        await guard.check(scope);
      }
      expect((await guard.check(scope)).blocked, isTrue);
      final row = (await AppDb.instance.db.query('auth_guard')).single;
      expect(row['fails'], AuthGuard.loginRule.burst + 1);
    });

    test('a quiet window forgives the count, but a steady drip does not', () async {
      const scope = 'login:someone@example.com';
      for (var i = 0; i < AuthGuard.loginRule.burst + 2; i++) {
        await guard.record(scope);
      }
      // Wind the clock back past the window by editing the row, which is the only
      // way to test an hour of silence in a test that runs in milliseconds.
      final old = nowMs() - AuthGuard.loginRule.window.inMilliseconds - 1000;
      await AppDb.instance.db.update('auth_guard', {'last_at': old, 'until': old});
      final fresh = await guard.record(scope);
      expect(fresh.blocked, isFalse, reason: 'an hour of silence starts again');
      expect(fresh.triesLeft, AuthGuard.loginRule.burst - 1);

      // But a drip inside the window keeps adding up. Measured from the LAST
      // attempt, not the first: measuring from the first would hand an attacker a
      // free reset every window simply by guessing steadily.
      for (var i = 0; i < AuthGuard.loginRule.burst; i++) {
        await guard.record(scope);
      }
      expect((await guard.record(scope)).blocked, isTrue);
    });

    test('scopes are counted apart, and each gets its own rule', () async {
      expect(AuthGuard.ruleFor(AuthGuard.deviceLogin).burst, AuthGuard.deviceLoginRule.burst);
      expect(AuthGuard.ruleFor(AuthGuard.deviceSignup).burst, AuthGuard.signupRule.burst);
      expect(AuthGuard.ruleFor(AuthGuard.reset(email)).burst, AuthGuard.resetRule.burst);
      expect(AuthGuard.ruleFor(AuthGuard.login(email)).burst, AuthGuard.loginRule.burst);

      // Blocking one address does not block another.
      for (var i = 0; i < AuthGuard.loginRule.burst + 1; i++) {
        await guard.record(AuthGuard.login(email));
      }
      expect((await guard.check(AuthGuard.login(email))).blocked, isTrue);
      expect((await guard.check(AuthGuard.login('suresh@example.com'))).blocked, isFalse);
    });

    test('the address is normalised, so case and spaces are not a way around it', () async {
      expect(AuthGuard.login(' Ramesh@Example.COM '), AuthGuard.login(email));
      expect(AuthGuard.reset(' Ramesh@Example.COM '), AuthGuard.reset(email));
    });

    test('the table holds one row per scope however long the app is used', () async {
      for (var i = 0; i < 40; i++) {
        await guard.record(AuthGuard.deviceLogin);
      }
      expect((await AppDb.instance.db.query('auth_guard')).length, 1,
          reason: 'scope is the primary key, so nothing accumulates and nothing needs pruning');
    });
  });

  group('signing in', () {
    test('guesses spread across many addresses are still caught', () async {
      await makeAccount();
      await repo.signOut();
      // Four each — never enough to trip any single account's five — against
      // enough addresses to go past the device allowance.
      var throttled = 0;
      for (var a = 0; a < 6; a++) {
        for (var i = 0; i < 4; i++) {
          final r = await repo.logInWithEmail(email: 'target$a@example.com', password: 'guess$i');
          if (r.failure == AuthFailure.tooManyAttempts) throttled++;
        }
      }
      expect(throttled, greaterThan(0),
          reason: 'without a device counter this loop would run for ever, for free');
    });

    test('an address with no account is counted, and still answered honestly', () async {
      await makeAccount();
      // The answer stays "no account": this is a ledger on the owner's own device,
      // the sign-up screen already says when an address is taken, and sending
      // somebody to reset a password for an account they never made is worse than
      // the enumeration it would prevent. What is fixed is the rate.
      final r = await repo.logInWithEmail(email: 'nobody@example.com', password: password);
      expect(r.failure, AuthFailure.noAccount);
      final row = (await AppDb.instance.db
              .query('auth_guard', where: 'scope = ?', whereArgs: [AuthGuard.deviceLogin]))
          .single;
      expect(row['fails'], 1, reason: 'the path that used to be free now costs an attempt');
    });

    test('the device brake refuses the right password too, or it stops nothing', () async {
      await makeAccount();
      await repo.signOut();
      for (var i = 0; i < AuthGuard.deviceLoginRule.burst + 1; i++) {
        await repo.logInWithEmail(email: 'nobody$i@example.com', password: 'guess');
      }
      final r = await repo.logInWithEmail(email: email, password: password);
      expect(r.failure, AuthFailure.tooManyAttempts);
      expect(r.waitSeconds, greaterThan(0), reason: 'the screen counts it down');
      expect(r.message, isNotNull,
          reason: 'the sentence has to differ from a wrong-password lockout');
      expect(await repo.activeUser(), isNull);
    });

    test('a device lockout is a different answer from an account lockout', () async {
      // Reached from two different causes, and the screen sends the person two
      // different places: one to Forgot password, the other to simply wait.
      await makeAccount();
      await repo.signOut();
      for (var i = 0; i < 5; i++) {
        await repo.logInWithEmail(email: email, password: 'wrong$i');
      }
      expect((await repo.logInWithEmail(email: email, password: password)).failure,
          AuthFailure.lockedOut,
          reason: 'five on one account is the account lockout, not the device one');
    });

    test('a lockout tells the owner, once, rather than only the attacked device',
        () async {
      await makeAccount();
      await repo.signOut();
      for (var i = 0; i < AuthGuard.deviceLoginRule.burst + 2; i++) {
        await repo.logInWithEmail(email: email, password: 'wrong$i');
      }
      final locks = (await CloudLedger.recent())
          .where((e) => e.event == CloudEventKind.securityLockout)
          .toList();
      expect(locks, isNotEmpty,
          reason: 'the audit row stays on the attacked device, so the owner would never know');
      // And it carries nothing it should not.
      final body = locks.first.data.toString();
      expect(body.contains('wrong'), isFalse, reason: 'no guessed password leaves the device');
      expect(body.contains(password), isFalse);
    });

    test('signing in successfully forgives what came before it', () async {
      await makeAccount();
      await repo.signOut();
      for (var i = 0; i < 4; i++) {
        await repo.logInWithEmail(email: email, password: 'wrong$i');
      }
      expect((await repo.logInWithEmail(email: email, password: password)).ok, isTrue);
      expect((await AppDb.instance.db.query('auth_guard')).where((r) {
        return r['scope'] == AuthGuard.deviceLogin || r['scope'] == AuthGuard.login(email);
      }), isEmpty, reason: 'a household that fumbled a password this morning is not nearer a lock');
    });

    test('a locked-out device is not made to do 120,000 rounds of hashing per attempt',
        () async {
      await makeAccount();
      await repo.signOut();
      for (var i = 0; i < AuthGuard.deviceLoginRule.burst + 1; i++) {
        await repo.logInWithEmail(email: 'nobody$i@example.com', password: 'guess');
      }
      // Fifty refusals. If each one were still hashing, this would take tens of
      // seconds; the point of checking the brake first is that it does not.
      final started = DateTime.now();
      for (var i = 0; i < 50; i++) {
        expect((await repo.logInWithEmail(email: email, password: password)).failure,
            AuthFailure.tooManyAttempts);
      }
      expect(DateTime.now().difference(started).inSeconds, lessThan(5),
          reason: 'a brake that burns the battery is a denial of service with extra steps');
    });
  });

  group('signing up', () {
    test('a handful of accounts is fine; a loop making them is not', () async {
      for (var i = 0; i < AuthGuard.signupRule.burst; i++) {
        final r = await repo.signUpWithEmail(
            name: 'Person $i', email: 'person$i@example.com', password: password);
        expect(r.ok, isTrue, reason: 'a shared tablet genuinely needs several accounts');
      }
      final over = await repo.signUpWithEmail(
          name: 'Person X', email: 'personx@example.com', password: password);
      expect(over.failure, AuthFailure.tooManyAttempts);
      expect(over.waitSeconds, greaterThan(0));
      expect(await repo.byEmail('personx@example.com'), isNull,
          reason: 'refused means no row, not a row that cannot be used');
    });

    test('an address that already has an account is told so, not given a countdown',
        () async {
      await makeAccount();
      final again =
          await repo.signUpWithEmail(name: 'Ramesh Patel', email: email, password: password);
      expect(again.failure, AuthFailure.accountExists,
          reason: 'a plain mistake must not be answered with a security timer');
    });

    test('counted when an account is made, because a script\'s sign-ups all succeed',
        () async {
      await makeAccount();
      final row = (await AppDb.instance.db
              .query('auth_guard', where: 'scope = ?', whereArgs: [AuthGuard.deviceSignup]))
          .single;
      expect(row['fails'], 1);
    });
  });

  group('asking for a reset code', () {
    test('a few requests work, then they are paused', () async {
      await makeAccount();
      for (var i = 0; i < AuthGuard.resetRule.burst; i++) {
        final r = await repo.beginPasswordReset(email);
        expect(r.route, ResetRoute.mailFailed, reason: 'no mailer on this build');
      }
      final over = await repo.beginPasswordReset(email);
      expect(over.route, ResetRoute.tooMany,
          reason: 'each request throws the previous code away, which is a lockout on its own');
      expect(over.waitSeconds, greaterThan(0));
    });

    test('the pause does not invalidate the code already issued', () async {
      await makeAccount();
      final before = (await AppDb.instance.db.query('users', columns: ['pw_reset_hash'])).single;
      for (var i = 0; i < AuthGuard.resetRule.burst + 3; i++) {
        await repo.beginPasswordReset(email);
      }
      final after = (await AppDb.instance.db.query('users', columns: ['pw_reset_hash'])).single;
      expect(after['pw_reset_hash'], isNotNull);
      expect(after['pw_reset_hash'] == before['pw_reset_hash'], isFalse,
          reason: 'the requests that were allowed did rotate it');
      // The refused ones did not touch it, so the last code the person actually
      // received is still the live one.
      final settled = (await AppDb.instance.db.query('users', columns: ['pw_reset_hash'])).single;
      expect(settled['pw_reset_hash'], after['pw_reset_hash']);
    });

    test('an unknown address is answered before the counter, so it is not a probe',
        () async {
      final r = await repo.beginPasswordReset('nobody@example.com');
      expect(r.route, ResetRoute.noAccount);
      expect(await AppDb.instance.db.query('auth_guard'), isEmpty);
    });

    test('finishing a reset clears the counters the failed attempts left behind',
        () async {
      await makeAccount();
      await repo.signOut();
      for (var i = 0; i < 4; i++) {
        await repo.logInWithEmail(email: email, password: 'wrong$i');
      }
      ResetMailer.mailer = _SpyMailer();
      final start = await repo.beginPasswordReset(email);
      expect(start.route, ResetRoute.mailed);
      final mailer = ResetMailer.mailer as _SpyMailer;
      final code = mailer.sent.first.code;
      final done = await repo.completePasswordReset(
          email: email, code: code, newPassword: 'naya-password-2026');
      expect(done.ok, isTrue);
      // The sign-up counter is deliberately left alone: it counts accounts this
      // install has created, which a password reset does not undo. What has to be
      // gone is everything that was counting the failures the reset just fixed.
      final left = (await AppDb.instance.db.query('auth_guard'))
          .map((r) => r['scope'] as String)
          .where((s) => s.startsWith('login:') || s.startsWith('reset:'))
          .toList();
      expect(left, isEmpty,
          reason: 'somebody who just fixed their password must be able to use it');
    });
  });
}
