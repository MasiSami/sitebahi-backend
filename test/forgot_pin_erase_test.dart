/// "Forgot PIN?" must be an exit, not a way in.
///
/// THE BUG
/// The app lock has exactly one escape, and the screen states it plainly: there
/// is no server to reset a PIN against and only a one-way fingerprint of it is
/// stored, so the way past a forgotten PIN is to erase this device's data and
/// start over. What the code did instead was clear the PIN and delete the
/// account row — and nothing in the ledger belongs to an account. There is no
/// `user_id` on `sites`, `site_days` or `day_entries`; one device holds one
/// account book, and the account is only the identity that opens it.
///
/// So the escape hatch deleted the sign-in, dropped the lock, and left every
/// site, day, entry, bill and photo exactly where it was. Whoever was holding
/// the locked phone tapped "Forgot PIN?", agreed twice, signed up with their own
/// email address, and read the whole ledger. The lock shipped with a documented
/// bypass, and the confirmation dialog promised the opposite in as many words:
/// "Every site, day, entry, bill and photo in this account goes."
///
/// WHAT IS PINNED HERE
///  * the erase actually erases — a new account made afterwards sees nothing;
///  * a failed erase leaves the screen LOCKED, because the data is still there,
///    and lifting the lock on a failure would be the same bypass by another
///    route;
///  * the sibling operation, Settings ▸ Erase all site data, does the opposite
///    trade deliberately: the ledger goes and the account stays.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/app/state.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/data/site_repo.dart';

import 'helpers.dart';

const _accounts = AccountRepo();
const _sites = SiteRepo();
const _days = DayRepo();

const _email = 'ramesh@example.com';
const _password = 'longenough1';
const _pin = '481902';

/// A signed-in account with a PIN set and a ledger worth losing.
Future<AppState> signedInWithData() async {
  final r = await _accounts.signUpWithEmail(
      name: 'Ramesh Patel', email: _email, password: _password, phone: testPhone);
  expect(r.ok, isTrue, reason: 'the fixture itself must work');

  final app = AppState();
  await app.boot();
  expect(app.signedIn, isTrue);

  final site = await _sites.create(
    Site(id: '', name: 'Sharma Residency', projectValuePaise: 4500000, createdAt: 0, updatedAt: 0),
  );
  final day = await _days.addDay(site.id);
  await _days.addEntry(DayEntry(
    id: '',
    siteDayId: day.id,
    siteId: site.id,
    date: day.date,
    kind: EntryKind.labour,
    category: 'Mistri',
    amountPaise: 90000,
    createdAt: 0,
    updatedAt: 0,
  ));

  await app.setAppLockPin(_pin);
  expect(app.lockEnabled, isTrue);
  return app;
}

Future<int> _count(String table) async {
  final rows = await AppDb.instance.db.rawQuery('SELECT COUNT(*) AS n FROM $table');
  return rows.first['n'] as int;
}

void main() {
  useInMemoryDb();
  // `wipe` deletes the photo, export and backup folders as well as the rows, and
  // filesDir asks path_provider for them, so the test needs a real throwaway
  // directory behind that channel.
  useTempFilesDir();

  group('forgetPinAndErase', () {
    test('erases the ledger, not just the sign-in', () async {
      final app = await signedInWithData();
      expect(await _count('sites'), 1, reason: 'the fixture must have data to lose');
      expect(await _count('day_entries'), 1);

      await app.forgetPinAndErase();

      expect(await _count('sites'), 0, reason: 'THE BUG: this used to stay at 1');
      expect(await _count('site_days'), 0);
      expect(await _count('day_entries'), 0);
      expect(await _count('users'), 0);
    });

    test('a new account made afterwards cannot see the old ledger', () async {
      final app = await signedInWithData();
      await app.forgetPinAndErase();

      // This is the bypass, written as the attacker would perform it: the phone
      // was locked, "Forgot PIN?" was pressed, and now a fresh account is made on
      // it. Before the fix, `sites` came back with Sharma Residency in it.
      final r = await _accounts.signUpWithEmail(
          name: 'Somebody Else', email: 'else@example.com', password: 'longenough2', phone: '9876543210');
      expect(r.ok, isTrue);

      final fresh = AppState();
      await fresh.boot();
      expect(fresh.signedIn, isTrue);
      expect(fresh.allSites, isEmpty, reason: 'the whole point of the erase');
      expect(fresh.lockEnabled, isFalse, reason: 'the old PIN went with the settings');
    });

    test('leaves the app unlocked and signed out when it works', () async {
      final app = await signedInWithData();
      app.locked = true;

      await app.forgetPinAndErase();

      expect(app.locked, isFalse, reason: 'the data is gone, so the lock has nothing to guard');
      expect(app.signedIn, isFalse);
      expect(app.user, isNull);
    });

    test('puts the seeded settings back so the next launch can read them', () async {
      final app = await signedInWithData();
      await app.forgetPinAndErase();

      // A wipe that emptied `settings` and left it empty would take theme,
      // currency and date format with it, and boot would read nulls out of prefs.
      expect(app.prefs['theme_mode'], isNotNull);
      expect(app.prefs['currency'], 'INR');
      expect(app.prefs['date_format'], isNotEmpty);
    });

    // The security boundary. If the erase fails, the ledger is still on the
    // device — so the lock must still be in front of it. `locked = false` sits
    // after the wipe in `forgetPinAndErase` for exactly this reason, and the
    // screen's catch tells the person to uninstall instead.
    test('a failed erase leaves the app LOCKED', () async {
      final app = await signedInWithData();
      app.locked = true;

      // A wipe with no database under it. Chosen because it fails before a single
      // row is deleted, which is the case that matters: the data survives, so the
      // lock must too.
      await AppDb.instance.close();
      await expectLater(app.forgetPinAndErase(), throwsA(anything));

      expect(app.locked, isTrue,
          reason: 'THE BYPASS: dropping the lock here opens an intact ledger to '
              'whoever is holding the phone');
    });
  });

  group('eraseSiteData', () {
    test('takes the ledger and keeps the account', () async {
      final app = await signedInWithData();

      await app.eraseSiteData();

      expect(await _count('sites'), 0);
      expect(await _count('day_entries'), 0);
      // The other half of the trade, and the reason this is a separate method:
      // Settings ▸ Erase all site data must not cost somebody their sign-in or
      // the plan they paid for.
      expect(await _count('users'), 1);
      expect(app.signedIn, isTrue);
      expect(app.user, isNotNull);
      expect(app.allSites, isEmpty, reason: 'the home screen cache is cleared too');
      expect(app.lockEnabled, isTrue, reason: 'the PIN is not site data');
    });
  });
}
