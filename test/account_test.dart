/// Repository tests for the account layer.
///
/// These are plain `test()` bodies, not `testWidgets`, and that is the whole
/// point: outside a widget test the real event loop runs, so sqflite's FFI
/// futures actually complete and a database assertion means something. The
/// widget tests in `ui_test.dart` deliberately do not touch the database for the
/// same reason.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/data/account_repo.dart';

import 'helpers.dart';

void main() {
  useInMemoryDb();

  const repo = AccountRepo();

  group('who is signed up', () {
    test('a fresh install has no account, so the auth page opens on Sign up', () async {
      expect(await repo.anyUserExists(), isFalse);
    });

    test('once an account exists the auth page opens on Log in', () async {
      final r = await repo.upsertUser(phone: testPhone, name: 'Test Owner');
      expect(r.ok, isTrue, reason: r.failure.name);
      expect(await repo.anyUserExists(), isTrue);
    });

    test('the same number twice is the same account, not a second one', () async {
      await repo.upsertUser(phone: testPhone, name: 'Test Owner');
      final again = await repo.upsertUser(phone: testPhone, name: 'Test Owner');
      expect(again.ok, isTrue);

      final found = await repo.byPhone(testPhone);
      expect(found, isNotNull);
      expect(found!.name, 'Test Owner');
    });

    test('a number typed with +91 and spaces finds the same account', () async {
      await repo.upsertUser(phone: testPhone, name: 'Test Owner');

      // A user does not type their number the same way twice. All of these are
      // one person, and `_normPhone` is what makes them one row.
      for (final typed in ['+91 $testPhone', '91$testPhone', '0$testPhone', ' $testPhone ']) {
        expect(await repo.byPhone(typed), isNotNull, reason: typed);
      }
    });
  });

  group('phone validation', () {
    test('accepts the ten digits an Indian mobile actually has', () {
      expect(AccountRepo.validPhone('9327198035'), isTrue);
      expect(AccountRepo.validPhone('6000000000'), isTrue);
    });

    test('rejects what a mistyped or hostile input looks like', () {
      expect(AccountRepo.validPhone(''), isFalse);
      expect(AccountRepo.validPhone('932719803'), isFalse, reason: 'nine digits');
      expect(AccountRepo.validPhone('93271980355'), isFalse, reason: 'eleven digits');
      expect(AccountRepo.validPhone('1234567890'), isFalse, reason: 'must start 6-9');
      expect(AccountRepo.validPhone('93271abcde'), isFalse);
      expect(AccountRepo.validPhone("9327198035' OR '1'='1"), isFalse);
    });
  });
}
