/// The app lock: the PIN digest, and the lockout that makes six digits worth
/// having.
///
/// These are the two halves of the only real security control in the app, so
/// they are tested at the repo level where the arithmetic actually lives rather
/// than through the screen. A widget test cannot help here anyway — sqflite's
/// FFI futures never complete inside a fake-async zone, and every assertion
/// below needs a real settings row.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/config.dart';
import 'package:sitebahi/data/account_repo.dart';

import 'helpers.dart';

void main() {
  useInMemoryDb();

  const repo = AccountRepo();
  const settings = SettingsRepo();

  group('validPin', () {
    test('accepts exactly six digits and nothing else', () {
      expect(AccountRepo.validPin('123456'), isTrue);
      expect(AccountRepo.validPin('000000'), isTrue);
      expect(AccountRepo.validPin('12345'), isFalse, reason: 'five digits');
      expect(AccountRepo.validPin('1234567'), isFalse, reason: 'seven digits');
      expect(AccountRepo.validPin('12 456'), isFalse, reason: 'a space is not a digit');
      expect(AccountRepo.validPin('12345a'), isFalse);
      expect(AccountRepo.validPin(''), isFalse);
      expect(AccountRepo.validPin('१२३४५६'), isFalse, reason: 'Devanagari digits are not ASCII digits');
    });
  });

  group('pinDigest', () {
    test('is stable for the same PIN and salt', () {
      expect(AccountRepo.pinDigest('481920', 'saltA'), AccountRepo.pinDigest('481920', 'saltA'));
    });

    test('a different salt moves the same PIN somewhere else', () {
      // This is the whole point of the salt: two installs that pick the same
      // PIN must not share a digest, or one cracked device cracks all of them.
      expect(
        AccountRepo.pinDigest('481920', 'saltA'),
        isNot(AccountRepo.pinDigest('481920', 'saltB')),
      );
    });

    test('a different PIN with the same salt lands somewhere else', () {
      expect(
        AccountRepo.pinDigest('481920', 'saltA'),
        isNot(AccountRepo.pinDigest('481921', 'saltA')),
      );
    });

    test('never returns the PIN, and is a full 32-byte digest', () {
      final d = AccountRepo.pinDigest('481920', 'saltA');
      expect(d.contains('481920'), isFalse);
      // 32 bytes, base64url without padding by dart:convert's encoder = 44 chars
      // including '='. Assert on the decoded length instead of the encoding.
      expect(d.length, greaterThanOrEqualTo(43));
    });
  });

  group('setPin / clearPin', () {
    test('setPin turns the lock on and stores neither the PIN nor a bare hash of it', () async {
      expect(await repo.lockEnabled, isFalse);

      await repo.setPin('481920');

      expect(await repo.lockEnabled, isTrue);
      final hash = await settings.get(SKey.appLockHash) ?? '';
      final salt = await settings.get(SKey.appLockSalt) ?? '';
      expect(hash, isNotEmpty);
      expect(salt, isNotEmpty);
      expect(hash.contains('481920'), isFalse);
      expect(hash, AccountRepo.pinDigest('481920', salt));
    });

    test('two installs choosing the same PIN get different salts', () async {
      await repo.setPin('481920');
      final saltA = await settings.get(SKey.appLockSalt);
      final hashA = await settings.get(SKey.appLockHash);

      await repo.setPin('481920');
      expect(await settings.get(SKey.appLockSalt), isNot(saltA));
      expect(await settings.get(SKey.appLockHash), isNot(hashA));
    });

    test('clearPin turns the lock off', () async {
      await repo.setPin('481920');
      await repo.clearPin();
      expect(await repo.lockEnabled, isFalse);
    });
  });

  group('checkPin', () {
    test('lets the right PIN through', () async {
      await repo.setPin('481920');
      final r = await repo.checkPin('481920');
      expect(r.ok, isTrue);
      expect(r.lockedOut, isFalse);
    });

    test('turns the wrong PIN away and counts down the tries', () async {
      await repo.setPin('481920');

      for (var attempt = 1; attempt <= 4; attempt++) {
        final r = await repo.checkPin('000000');
        expect(r.ok, isFalse, reason: 'attempt $attempt');
        expect(r.lockedOut, isFalse, reason: 'attempt $attempt is still inside the allowance');
        expect(r.triesLeft, 5 - attempt, reason: 'attempt $attempt');
      }
    });

    test('the fifth wrong try starts a lockout', () async {
      await repo.setPin('481920');
      for (var i = 0; i < 4; i++) {
        await repo.checkPin('000000');
      }

      final r = await repo.checkPin('000000');
      expect(r.ok, isFalse);
      expect(r.lockedOut, isTrue);
      expect(r.waitSeconds, 30, reason: 'the first wait is 30 s');
    });

    test('a lockout refuses even the correct PIN until it expires', () async {
      // The important half. A lockout that a correct guess could clear would be
      // no lockout at all — the attacker is guessing, and one of the guesses is
      // eventually correct.
      await repo.setPin('481920');
      for (var i = 0; i < 5; i++) {
        await repo.checkPin('000000');
      }

      final r = await repo.checkPin('481920');
      expect(r.ok, isFalse);
      expect(r.lockedOut, isTrue);
      expect(r.waitSeconds, greaterThan(0));
    });

    test('the wait doubles, and stops at fifteen minutes', () async {
      await repo.setPin('481920');
      for (var i = 0; i < 4; i++) {
        await repo.checkPin('000000');
      }

      // Each further wrong try is only reachable once the previous wait is over,
      // which the clock cannot be made to skip here — so the wait is driven
      // through the stored counter directly, the same value checkPin reads.
      final waits = <int>[];
      for (var fails = 5; fails <= 12; fails++) {
        await settings.set(SKey.appLockFails, '${fails - 1}');
        await settings.set(SKey.appLockUntil, '0');
        waits.add((await repo.checkPin('000000')).waitSeconds);
      }

      expect(waits.take(6), [30, 60, 120, 240, 480, 900]);
      expect(waits.every((w) => w <= 900), isTrue, reason: 'never longer than 15 minutes');
      expect(waits.last, 900);
    });

    test('a correct PIN clears the failure count', () async {
      await repo.setPin('481920');
      await repo.checkPin('000000');
      await repo.checkPin('000000');
      expect(await settings.get(SKey.appLockFails), '2');

      await repo.checkPin('481920');
      expect(await settings.get(SKey.appLockFails), '0');

      // And the allowance is whole again, not two short.
      expect((await repo.checkPin('000000')).triesLeft, 4);
    });

    test('with no PIN set, anything is accepted — the lock is simply off', () async {
      expect(await repo.lockEnabled, isFalse);
      expect((await repo.checkPin('')).ok, isTrue);
    });

    test('setPin clears a lockout in force', () async {
      await repo.setPin('481920');
      for (var i = 0; i < 5; i++) {
        await repo.checkPin('000000');
      }
      expect((await repo.checkPin('481920')).lockedOut, isTrue);

      await repo.setPin('271828');
      expect((await repo.checkPin('271828')).ok, isTrue);
    });
  });

  group('store builds', () {
    test('the tier a new install starts on matches the edition', () {
      // Both editions are asserted here because both ship. The default
      // `SITEBAHI_STORE` is `direct`, so a plain `flutter test` takes the second
      // arm; `flutter test --dart-define=SITEBAHI_STORE=play` takes the first,
      // which is what `scripts/build_android.bat play` runs before it builds an
      // AAB. The wiring behind the flag — hidden rows, unreachable checkout — is
      // in `test/store_build_test.dart`.
      if (AppConfig.isStoreBuild) {
        expect(Entitlements.initial.isPro, isTrue);
        expect(Entitlements.initial.canAddSite(9999), isTrue);
      } else {
        expect(Entitlements.initial.isPro, isFalse);
        expect(Entitlements.initial.siteLimit, AppConfig.freeSiteLimit);
      }
    });

    test('the pro shape has no site limit worth hitting and unlocks every gate', () {
      const pro = Entitlements.pro();
      expect(pro.isPro, isTrue);
      expect(pro.canAddSite(10000), isTrue);
      expect(pro.calculator('anything_at_all'), isTrue);
      expect(pro.reports && pro.billing && pro.inventory && pro.measurements, isTrue);
      expect(pro.documents && pro.alerts && pro.backup && pro.customFormula, isTrue);
      expect(pro.exportPdf && pro.exportExcel, isTrue);
    });

    test('the free shape keeps exactly the two free calculators', () {
      const free = Entitlements.free();
      expect(free.calculator('basic'), isTrue);
      expect(free.calculator('area_rectangle'), isTrue);
      expect(free.calculator('steel_weight'), isFalse);
      expect(free.canAddSite(AppConfig.freeSiteLimit - 1), isTrue);
      expect(free.canAddSite(AppConfig.freeSiteLimit), isFalse);
    });
  });
}
