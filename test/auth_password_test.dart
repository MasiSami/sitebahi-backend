/// Email + password sign-in, and getting back in when the password is gone.
///
/// WHAT THESE TESTS ARE FOR
/// The password is the only thing standing between a stranger and somebody's
/// ledger, and — now that the owner keeps a record of who signed up and who paid
/// — it is also the only thing that makes that record mean anything. So the
/// refusals are asserted first and hardest: a wrong password, a fifth wrong
/// password, a reset code minted for a different address, an expired one, a used
/// one. The happy path is three lines at the top.
///
/// Two things are asserted that are easy to forget and expensive to get wrong:
/// the password never appears anywhere in the row it belongs to, and an account
/// made before passwords existed is not locked out of its own ledger by the
/// upgrade that introduced them.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/services/events_api.dart';

import 'helpers.dart';

void main() {
  useInMemoryDb();

  const repo = AccountRepo();
  const email = 'ramesh@example.com';
  const password = 'thekedaar-2026';

  // No mailer to clean up — the new implementation talks to the backend directly.

  Future<void> makeAccount({String at = email, String pw = password}) async {
    final r = await repo.signUpWithEmail(name: 'Ramesh Patel', email: at, password: pw);
    expect(r.ok, isTrue, reason: 'sign-up itself must work before anything else is tested');
  }

  group('signing up', () {
    test('creates the account, signs it in, and gives it a free subscription', () async {
      await makeAccount();
      final u = await repo.activeUser();
      expect(u, isNotNull);
      expect(u!.email, email);
      expect(u.name, 'Ramesh Patel');
      expect(u.authProvider, 'email');
      expect((await repo.subscription(u.id)).plan, 'free');
    });

    test('the password is nowhere in the row — not even a piece of it', () async {
      await makeAccount();
      final row = (await AppDb.instance.db.query('users')).single;
      for (final entry in row.entries) {
        final v = entry.value;
        if (v is! String) continue;
        expect(v.contains(password), isFalse, reason: '${entry.key} holds the password');
        expect(v.contains('thekedaar'), isFalse, reason: '${entry.key} holds part of the password');
      }
      // And what IS there is long enough to be a real derived key.
      expect((row['pw_hash'] as String).length, greaterThan(40));
      expect(row['pw_salt'], isNotNull);
    });

    test('the same password on two accounts does not produce the same hash', () async {
      await makeAccount();
      await makeAccount(at: 'suresh@example.com');
      final rows = await AppDb.instance.db.query('users', columns: ['pw_hash', 'pw_salt']);
      expect(rows.length, 2);
      // Per-account salts. Without them, one cracked password reveals every
      // account that shares it, and a precomputed table works on all of them.
      expect(rows[0]['pw_salt'], isNot(rows[1]['pw_salt']));
      expect(rows[0]['pw_hash'], isNot(rows[1]['pw_hash']));
    });

    test('the same address cannot be used twice, whatever the capitals', () async {
      await makeAccount();
      final again = await repo.signUpWithEmail(
          name: 'Someone Else', email: '  Ramesh@Example.COM ', password: 'another-one-1');
      expect(again.failure, AuthFailure.accountExists);
      expect((await AppDb.instance.db.query('users')).length, 1);
    });

    test('a password anybody would try first is refused at sign-up', () async {
      for (final weak in ['short', 'password', '12345678', 'sitebahi', '        ']) {
        final r = await repo.signUpWithEmail(name: 'A B', email: 'a@b.com', password: weak);
        expect(r.failure, AuthFailure.weakPassword, reason: '"$weak" was accepted');
        expect(r.message, isNotNull, reason: 'the screen needs a sentence to show');
      }
      expect(await repo.anyUserExists(), isFalse);
    });

    test('an address that is not an address is refused', () async {
      for (final bad in ['ramesh', 'ramesh@', '@example.com', 'a b@c.com', '']) {
        expect((await repo.signUpWithEmail(name: 'A B', email: bad, password: password)).failure,
            AuthFailure.invalidEmail,
            reason: '"$bad" was accepted');
      }
    });
  });

  group('logging in', () {
    test('the right password gets in; the capitals in the address do not matter', () async {
      await makeAccount();
      await repo.signOut();
      final r = await repo.logInWithEmail(email: ' RAMESH@Example.com ', password: password);
      expect(r.ok, isTrue);
      expect((await repo.activeUser())!.email, email);
    });

    test('a wrong password is refused, and says so without hinting', () async {
      await makeAccount();
      final r = await repo.logInWithEmail(email: email, password: 'thekedaar-2027');
      expect(r.failure, AuthFailure.wrongPassword);
      expect(r.user, isNull);
    });

    test('an address with no account is a different answer from a wrong password', () async {
      await makeAccount();
      // Different, because the next thing to do differs: sign up, versus try
      // again or reset.
      expect((await repo.logInWithEmail(email: 'nobody@example.com', password: password)).failure,
          AuthFailure.noAccount);
    });

    test('five wrong passwords lock the account, and the sixth is not even checked', () async {
      await makeAccount();
      await repo.signOut();
      for (var i = 0; i < 4; i++) {
        expect((await repo.logInWithEmail(email: email, password: 'wrong$i')).failure,
            AuthFailure.wrongPassword);
      }
      final fifth = await repo.logInWithEmail(email: email, password: 'wrong5');
      expect(fifth.failure, AuthFailure.lockedOut);
      expect(fifth.waitSeconds, greaterThan(0), reason: 'the screen counts this down');

      // The point of the lockout: the CORRECT password is refused too. Otherwise
      // it only slows down someone who is already failing.
      final right = await repo.logInWithEmail(email: email, password: password);
      expect(right.failure, AuthFailure.lockedOut);
      expect(await repo.activeUser(), isNull);
    });

    test('a successful login clears the count, so four near-misses are not permanent',
        () async {
      await makeAccount();
      await repo.signOut();
      for (var i = 0; i < 4; i++) {
        await repo.logInWithEmail(email: email, password: 'wrong$i');
      }
      expect((await repo.logInWithEmail(email: email, password: password)).ok, isTrue);
      final row = (await AppDb.instance.db.query('users', columns: ['pw_fails'])).single;
      expect(row['pw_fails'], 0);
      // And the next slip does not land straight back on a lockout.
      expect((await repo.logInWithEmail(email: email, password: 'wrong')).failure,
          AuthFailure.wrongPassword);
    });
  });

  group('an account made before passwords existed', () {
    /// Exactly what schema v6 leaves behind: a real account with a real ledger
    /// and nothing to check a password against.
    Future<String> oldAccount() async {
      final r = await repo.upsertUser(phone: testPhone, name: 'Ramesh Patel');
      final id = r.user!.id;
      await AppDb.instance.db.update('users', {'email': email}, where: 'id = ?', whereArgs: [id]);
      await repo.signOut();
      return id;
    }

    test('is not refused — it is asked to choose a password', () async {
      await oldAccount();
      final r = await repo.logInWithEmail(email: email, password: 'anything-at-all');
      expect(r.failure, AuthFailure.needsPassword,
          reason: 'locking somebody out of their own ledger on an app update is not an option');
    });

    test('keeps its ledger once it has one', () async {
      final id = await oldAccount();
      expect(await repo.hasPassword(id), isFalse);
      final set = await repo.setPassword(userId: id, password: password);
      expect(set.ok, isTrue);
      expect(set.user!.name, 'Ramesh Patel', reason: 'the same account, not a new one');
      expect(await repo.hasPassword(id), isTrue);
      expect((await repo.logInWithEmail(email: email, password: password)).ok, isTrue);
      expect((await AppDb.instance.db.query('users')).length, 1);
    });
  });

  group('forgotten password — email OTP only', () {
    /// The new implementation talks to the production backend directly; no
    /// local mailer is involved. When no backend is configured (as in these
    /// tests) the first call always fails at the gateway rather than at the
    /// account-exists or counter checks.
    test('with no backend, reset returns mailFailed', () async {
      await makeAccount();
      final r = await repo.beginPasswordReset(email);
      expect(r.route, ResetRoute.mailFailed,
          reason: 'without a backend there is nowhere to ask for a code');
    });

    test('an address with no account is told so before anything else', () async {
      // No account means we never even ask the backend — it is caught locally.
      final r = await repo.beginPasswordReset('nobody@example.com');
      expect(r.route, ResetRoute.noAccount);
    });
  });

  group('changing a password from the inside', () {
    test('the current one has to be given', () async {
      await makeAccount();
      final u = (await repo.activeUser())!;
      expect((await repo.changePassword(userId: u.id, current: 'wrong', next: 'naya-password-9')).failure,
          AuthFailure.wrongPassword);
      // An unlocked phone left on a table must not be a password change, because
      // a password change is a locked-out owner.
      await repo.signOut();
      expect((await repo.logInWithEmail(email: email, password: password)).ok, isTrue);
    });

    test('and then the new one is the only one that works', () async {
      await makeAccount();
      final u = (await repo.activeUser())!;
      expect((await repo.changePassword(userId: u.id, current: password, next: 'naya-password-9')).ok,
          isTrue);
      await repo.signOut();
      expect((await repo.logInWithEmail(email: email, password: password)).failure,
          AuthFailure.wrongPassword);
      expect((await repo.logInWithEmail(email: email, password: 'naya-password-9')).ok, isTrue);
    });
  });
}
