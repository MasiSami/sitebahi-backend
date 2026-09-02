/// The seam between "signed in" and "the screen changed".
///
/// This file exists because of a bug that made the app look completely broken
/// while being, underneath, entirely correct. Somebody typed their email and
/// password, pressed Log in, and the spinner turned for ever. Closing the app and
/// opening it again went straight to the home screen — signed in.
///
/// The sign-in had always worked. `AppState._afterSignIn` loaded the identity and
/// then awaited three more loads — sites, rates, the alert badge — before its
/// single `notifyListeners()`. Anything that threw in those three skipped the
/// notify, so the router never rebuilt, and `AuthPage` had nothing to react to
/// and no error to show. One bad row in a table that has nothing to do with
/// signing in was enough to make the front door of the app stop opening.
///
/// So what is pinned here is an ordering: the router learns who is signed in
/// before anything optional is loaded, and no failure in the optional part can
/// take that away. The assertions are deliberately about [AppState.landing] and
/// about listeners firing, because those two things are the whole of what the
/// router reads.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/app/state.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/data/account_repo.dart';

import 'helpers.dart';

void main() {
  useInMemoryDb();

  const repo = AccountRepo();
  const email = 'ramesh@example.com';
  const password = 'longenough1';

  /// A registered account, signed out again, ready to be logged into.
  Future<void> makeAccount() async {
    final r = await repo.signUpWithEmail(
        name: 'Ramesh Patel', email: email, password: password, phone: testPhone);
    expect(r.ok, isTrue, reason: 'the fixture itself must work');
    await repo.signOut();
  }

  test('a successful log in moves the router off the auth screen', () async {
    await makeAccount();
    final app = AppState();
    var notified = 0;
    app.addListener(() => notified++);

    expect(app.landing, Landing.auth);
    final r = await app.logInWithEmail(email: email, password: password);

    expect(r.ok, isTrue);
    expect(app.landing, isNot(Landing.auth), reason: 'this is the whole bug');
    expect(app.signedIn, isTrue);
    expect(notified, greaterThan(0), reason: 'the router only rebuilds on a notify');
  });

  test('a wrong password leaves the router where it was', () async {
    await makeAccount();
    final app = AppState();

    final r = await app.logInWithEmail(email: email, password: 'notthepassword');
    expect(r.ok, isFalse);
    expect(app.landing, Landing.auth);
  });

  // The regression itself. `site_days` is read by refreshSites and by nothing
  // that signing in depends on, so dropping it is a faithful stand-in for the
  // real causes — a row a query cannot read, a column a migration has not
  // reached yet — without pretending to know which one it was.
  test('a broken sites table cannot keep somebody out of their own app', () async {
    await makeAccount();
    await AppDb.instance.db.execute('DROP TABLE site_days');

    final app = AppState();
    var notified = 0;
    app.addListener(() => notified++);

    final r = await app.logInWithEmail(email: email, password: password);

    expect(r.ok, isTrue);
    expect(app.landing, isNot(Landing.auth),
        reason: 'before the fix this stayed on auth and the button span for ever');
    expect(notified, greaterThan(0));
    // And the sign-in must not report a failure it did not have. The person is
    // in; a screen inside can complain about its own empty list.
    expect(app.signedIn, isTrue);
  });

  test('a broken sites table does not leave the sites list spinning', () async {
    await makeAccount();
    final app = AppState();
    await app.logInWithEmail(email: email, password: password);

    await AppDb.instance.db.execute('DROP TABLE site_days');
    // Allowed to throw — the screen decides what to say. What is not allowed is
    // `sitesLoading` left true, which is a spinner with no end on the main screen.
    await expectLater(app.refreshSites(), throwsA(anything));
    expect(app.sitesLoading, isFalse);
  });

  test('signing out puts the router back on the auth screen', () async {
    await makeAccount();
    final app = AppState();
    await app.logInWithEmail(email: email, password: password);
    expect(app.landing, isNot(Landing.auth));

    await app.signOut();
    expect(app.landing, Landing.auth);
    expect(app.signedIn, isFalse);
  });
}
