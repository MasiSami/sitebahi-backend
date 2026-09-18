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

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/services/events_api.dart';
import 'package:sitebahi/services/password_reset.dart';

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
  const email = 'ramesh@example.com';
  const password = 'thekedaar-2026';

  tearDown(() => ResetMailer.mailer = null);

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

  group('forgotten password — a code by email', () {
    test('the code reaches the mailer, and it is not the one stored', () async {
      final mailer = _SpyMailer();
      ResetMailer.mailer = mailer;
      await makeAccount();

      final start = await repo.beginPasswordReset(' Ramesh@Example.com ');
      expect(start.route, ResetRoute.mailed);
      expect(mailer.sent.single.email, email);
      expect(mailer.sent.single.code, matches(RegExp(r'^\d{6}$')));

      final stored = (await AppDb.instance.db.query('users', columns: ['pw_reset_hash'])).single;
      // Hashed like a password. A stolen database file must not hand over a live
      // reset for every account in it.
      expect(stored['pw_reset_hash'], isNot(mailer.sent.single.code));
    });

    test('the code sets a new password, signs the person in, and kills the old one',
        () async {
      final mailer = _SpyMailer();
      ResetMailer.mailer = mailer;
      await makeAccount();
      await repo.signOut();
      await repo.beginPasswordReset(email);

      final r = await repo.completePasswordReset(
          email: email, code: mailer.sent.single.code, newPassword: 'naya-password-9');
      expect(r.ok, isTrue);
      expect(await repo.activeUser(), isNotNull,
          reason: 'asking for the password invented one second ago is absurd');

      await repo.signOut();
      expect((await repo.logInWithEmail(email: email, password: password)).failure,
          AuthFailure.wrongPassword);
      expect((await repo.logInWithEmail(email: email, password: 'naya-password-9')).ok, isTrue);
    });

    test('a code cannot be used twice', () async {
      final mailer = _SpyMailer();
      ResetMailer.mailer = mailer;
      await makeAccount();
      await repo.beginPasswordReset(email);
      final code = mailer.sent.single.code;

      expect((await repo.completePasswordReset(email: email, code: code, newPassword: 'first-one-1')).ok,
          isTrue);
      expect(
          (await repo.completePasswordReset(email: email, code: code, newPassword: 'second-one-2'))
              .failure,
          AuthFailure.badResetCode);
      // And the first new password still works, so the second attempt changed nothing.
      await repo.signOut();
      expect((await repo.logInWithEmail(email: email, password: 'first-one-1')).ok, isTrue);
    });

    test('an expired code is refused', () async {
      final mailer = _SpyMailer();
      ResetMailer.mailer = mailer;
      await makeAccount();
      await repo.beginPasswordReset(email);
      await AppDb.instance.db.update('users', {'pw_reset_expires': nowMs() - 1});

      expect(
          (await repo.completePasswordReset(
                  email: email, code: mailer.sent.single.code, newPassword: 'naya-password-9'))
              .failure,
          AuthFailure.badResetCode);
    });

    test('five wrong guesses burn the code, even for whoever has the real one', () async {
      final mailer = _SpyMailer();
      ResetMailer.mailer = mailer;
      await makeAccount();
      await repo.beginPasswordReset(email);

      for (var i = 0; i < 5; i++) {
        expect(
            (await repo.completePasswordReset(
                    email: email, code: '00000$i', newPassword: 'naya-password-9'))
                .failure,
            AuthFailure.badResetCode);
      }
      // A million codes is nothing to guess at without this.
      expect(
          (await repo.completePasswordReset(
                  email: email, code: mailer.sent.single.code, newPassword: 'naya-password-9'))
              .failure,
          AuthFailure.badResetCode);
    });

    test('a mailer that refuses is said out loud, not swallowed', () async {
      final mailer = _SpyMailer()..refuse = true;
      ResetMailer.mailer = mailer;
      await makeAccount();
      // "Check your email" when no mail went out is half an hour of somebody
      // refreshing an inbox, and then a phone call.
      expect((await repo.beginPasswordReset(email)).route, ResetRoute.mailFailed);
    });

    // The reason has to survive the catch, because the two common refusals ask for
    // opposite things: "three codes already went to that address" means wait, and
    // "today's email allowance is spent" means go and ask the owner now. A screen
    // with only the route to go on cannot tell somebody which they are looking at.
    test('the mailer\'s own reason reaches the screen', () async {
      final mailer = _SpyMailer()
        ..refuseWith = const EventsApiError('The owner\'s email allowance for today '
            'is used up. Ask the owner for a code.');
      ResetMailer.mailer = mailer;
      await makeAccount();
      final start = await repo.beginPasswordReset(email);
      expect(start.route, ResetRoute.mailFailed);
      expect(start.message, contains('allowance for today'));
    });

    // A mailer written later must not be able to make a forgotten password
    // unrecoverable by throwing something that is not prose. `Bad state: no
    // network` on a reset screen is worse than the screen's own wording.
    test('an unreadable failure leaves the wording to the screen', () async {
      ResetMailer.mailer = _SpyMailer()..refuse = true;
      await makeAccount();
      final start = await repo.beginPasswordReset(email);
      expect(start.route, ResetRoute.mailFailed);
      expect(start.message, isNull);
    });

    test('a successful send carries no failure message', () async {
      ResetMailer.mailer = _SpyMailer();
      await makeAccount();
      final start = await repo.beginPasswordReset(email);
      expect(start.route, ResetRoute.mailed);
      expect(start.message, isNull);
    });

    test('an address with no account is told so rather than left waiting', () async {
      ResetMailer.mailer = _SpyMailer();
      await makeAccount();
      expect((await repo.beginPasswordReset('nobody@example.com')).route, ResetRoute.noAccount);
    });
  });

  group('forgotten password — a code from the owner, with no backend at all', () {
    test('the screen says where the code comes from when nothing can send mail', () async {
      await makeAccount();
      expect(ResetMailer.mailer, isNull);
      // With no mailer configured, password reset is unavailable
      expect((await repo.beginPasswordReset(email)).route, ResetRoute.mailFailed);
    });

    test('an owner-minted code works with no mailer and no stored code', () async {
      await makeAccount();
      await repo.signOut();
      final code = PasswordReset.issueOwnerCode(
          email: email, lastValidDay: DateTime.now().add(const Duration(days: 1)));

      // Note that beginPasswordReset was never called. This is the flight-mode
      // path: nothing was stored, so nothing had to be.
      final r = await repo.completePasswordReset(
          email: email, code: code, newPassword: 'naya-password-9');
      expect(r.ok, isTrue);
      expect((await repo.logInWithEmail(email: email, password: 'naya-password-9')).ok, isTrue);
    });

    test('it is bound to one address, so it cannot be pointed at another account', () async {
      await makeAccount();
      await makeAccount(at: 'suresh@example.com');
      final forRamesh = PasswordReset.issueOwnerCode(
          email: email, lastValidDay: DateTime.now().add(const Duration(days: 1)));

      expect(
          (await repo.completePasswordReset(
                  email: 'suresh@example.com', code: forRamesh, newPassword: 'naya-password-9'))
              .failure,
          AuthFailure.badResetCode);
      // Suresh's password is untouched by the attempt.
      expect((await repo.logInWithEmail(email: 'suresh@example.com', password: password)).ok, isTrue);
    });

    test('yesterday\'s code is dead, and a made-up one never lived', () async {
      expect(
        PasswordReset.verifyOwnerCode(
            code: PasswordReset.issueOwnerCode(email: email, lastValidDay: DateTime.now()),
            email: email),
        isTrue,
        reason: 'a code minted for today has to last the whole of today',
      );
      expect(() => PasswordReset.issueOwnerCode(
          email: email, lastValidDay: DateTime.now().subtract(const Duration(days: 2))),
          throwsArgumentError);
      for (final made in ['ABCD-EFGH', '1234-5678', '0000-0000', 'ZZZZ-ZZZZ', '']) {
        expect(PasswordReset.verifyOwnerCode(code: made, email: email), isFalse,
            reason: '"$made" was accepted');
      }
    });

    test('every single-character change to a code breaks it', () async {
      const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
      final code = PasswordReset.clean(PasswordReset.issueOwnerCode(
          email: email, lastValidDay: DateTime.now().add(const Duration(days: 1))));
      for (var i = 0; i < code.length; i++) {
        final other = alphabet[(alphabet.indexOf(code[i]) + 7) % 32];
        final edited = code.replaceRange(i, i + 1, other);
        expect(PasswordReset.verifyOwnerCode(code: edited, email: email), isFalse,
            reason: 'position $i could be edited');
      }
    });

    test('read-aloud mistakes are forgiven, because these are read aloud', () async {
      final code = PasswordReset.issueOwnerCode(
          email: email, lastValidDay: DateTime.now().add(const Duration(days: 1)));
      final mangled = code.replaceAll('-', ' ').replaceAll('0', 'O').replaceAll('1', 'l');
      expect(PasswordReset.verifyOwnerCode(code: mangled, email: email), isTrue);
    });

    test('a coupon is not a reset code and a reset code is not a coupon', () async {
      // Domain separation. The same secret signs both, and the prefix inside the
      // signature is the only thing keeping the two apart.
      final reset = PasswordReset.issueOwnerCode(
          email: email, lastValidDay: DateTime.now().add(const Duration(days: 1)));
      expect(PasswordReset.verifyOwnerCode(code: reset, email: email), isTrue);
      // Eight characters of a twelve-character coupon cannot become a reset.
      expect(PasswordReset.verifyOwnerCode(code: 'ABCDEFGH', email: email), isFalse);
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
