/// What a Play / App Store edition must and must not contain.
///
/// Both stores require that anything unlocked inside an app is sold through their
/// own billing, and neither allows an app to take the money another way or point
/// the user at somewhere that does. SITEBAHI has no store billing yet, so the
/// store editions ship with no paid tier at all: every feature on, no price on any
/// screen, and the checkout screens unreachable. `store/play/app-content.md` and
/// `store/appstore/` state that to Google and to Apple in writing.
///
/// Until this file existed, that claim was enforced by six `if
/// (AppConfig.isStoreBuild)` branches and a comment above each one. Nothing ran
/// them: [AppConfig.store] is a `String.fromEnvironment`, so the plain `flutter
/// test` VM only ever sees `direct`, and a refactor could have deleted any of the
/// six without a single test going red.
///
/// So these tests are written to run **both ways** and assert whichever edition
/// they are compiled into:
///
///   flutter test                                        → the direct edition
///   flutter test --dart-define=SITEBAHI_STORE=play       → the Play edition
///   flutter test --dart-define=SITEBAHI_STORE=appstore   → the App Store edition
///
/// `scripts/build_android.bat play` and `scripts/build_ios.sh appstore` pass that
/// define to the test run as well as to the compiler, so the store branches are
/// proven on the way to the artefact that gets uploaded. Nothing here is skipped
/// in either mode — every test below has an arm for each edition, because "the
/// price row is hidden" and "the price row is shown" are both worth breaking a
/// build over.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/app/app.dart';
import 'package:sitebahi/app/routes.dart';
import 'package:sitebahi/core/config.dart';
import 'package:sitebahi/core/format.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/features/billing/plans_page.dart';
import 'package:sitebahi/features/settings/about_page.dart';
import 'package:sitebahi/features/settings/settings_page.dart';

import 'helpers.dart';

void main() {
  useInMemoryDb();

  // Reads once, at the top, so every test below says which edition it is talking
  // about instead of repeating the condition.
  final store = AppConfig.isStoreBuild;
  final edition = AppConfig.store;

  group('the edition this build is', () {
    test('names itself as one of the three the app knows', () {
      // A mistyped define is the failure this catches. `SITEBAHI_STORE=Play`
      // or `=googleplay` would not match either arm of `isStoreBuild`, so it
      // would quietly produce a direct build — a UPI paywall inside an AAB, and
      // a rejected listing — with nothing on screen to show for it.
      expect(const ['direct', 'play', 'appstore'], contains(edition),
          reason: 'unknown SITEBAHI_STORE value "$edition"');
      expect(store, edition == 'play' || edition == 'appstore');
    });
  });

  group('the paid tier', () {
    test('is ${store ? 'absent, so nothing starts locked' : 'present, so a new install starts free'}', () {
      expect(Entitlements.initial.isPro, store);
      if (store) {
        expect(Entitlements.initial.canAddSite(9999), isTrue,
            reason: 'a store build must not stop at the free site limit');
        expect(Entitlements.initial.calculator('anything_at_all'), isTrue);
        expect(Entitlements.initial.exportExcel && Entitlements.initial.reports, isTrue);
      } else {
        expect(Entitlements.initial.siteLimit, AppConfig.freeSiteLimit);
      }
    });

    // The second door on the same room. Fifteen screens ask the repo rather than
    // reading `Entitlements.initial`, so both have to agree; a store build with
    // one of them still on the free shape would lock a feature the listing says
    // is included.
    test('reads the same way from the repo, for an account that has never paid', () async {
      const repo = AccountRepo();
      final signup = await repo.signUpWithEmail(
          name: 'Ramesh Patel', email: 'ramesh@example.com', password: 'thekedaar-2026');
      expect(signup.user, isNotNull, reason: 'sign-up must work before the tier can be read');

      final e = await repo.entitlements(signup.user!.id);
      expect(e.isPro, store);
      expect(e.siteLimit == AppConfig.freeSiteLimit, !store);
    });
  });

  group('the checkout screens', () {
    // The route table is handed the name directly. Pumping the whole app would
    // mean booting it, and what is on trial here is the guard in the router, not
    // the boot sequence.
    Widget? screenAt(String name, {Object? args}) {
      final route = appRouteFor(RouteSettings(name: name, arguments: args));
      expect(route, isNotNull, reason: '$name resolved to nothing at all');
      return (route as MaterialPageRoute).builder(_FakeContext());
    }

    test('Plans is ${store ? 'replaced by "everything is included"' : 'the price list'}', () async {
      final w = screenAt(Routes.plans);
      if (store) {
        expect(w, isNot(isA<PlansPage>()),
            reason: 'a store build must not be able to reach a price');
      } else {
        expect(w, isA<PlansPage>());
      }
    });

    // Checkout with no quote is the interesting one: in a direct build that is a
    // programming error and lands on the "missing argument" screen, but in a
    // store build the guard has to come *first*, or a stale pushNamed would show
    // an error screen instead of an explanation.
    test('Checkout is ${store ? 'unreachable even with a quote' : 'reachable only with a quote'}', () {
      final bare = screenAt(Routes.checkout);
      expect(bare, isNotNull);
      if (store) {
        // Same screen either way — the guard does not look at the argument.
        final withArgs = screenAt(Routes.checkout, args: 'anything');
        expect(withArgs.runtimeType, bare.runtimeType);
        expect(bare.runtimeType.toString(), '_AllIncluded',
            reason: 'a store build must land on the no-paid-tier screen');
      } else {
        expect(bare.runtimeType.toString(), isNot('_AllIncluded'));
      }
    });

    testWidgets('the plan screen ${store ? 'names no price and no way to pay' : 'is the price list'}',
        (tester) async {
      await pumpAt(tester, Builder(builder: (c) => screenAt(Routes.plans)!), size: phoneSize);
      if (store) {
        expect(find.text('Everything is included'), findsOneWidget);
        expect(find.textContaining('₹'), findsNothing);
        for (final word in ['UPI', 'Pay', 'Buy', 'Upgrade', 'Subscribe']) {
          expect(find.textContaining(word), findsNothing,
              reason: '"$word" is on a store build\'s plan screen');
        }
      } else {
        expect(find.text('Everything is included'), findsNothing);
        expect(find.text('SITEBAHI Pro'), findsOneWidget,
            reason: 'the direct edition sells a plan, so the price list is the screen');
      }
    });
  });

  group('Settings', () {
    testWidgets('the upgrade row is ${store ? 'hidden' : 'shown, with the price on it'}',
        (tester) async {
      await pumpAt(tester, const SettingsPage(), size: phoneSize);
      final price = Fmt.money(AppConfig.proMonthlyPaise);
      if (store) {
        expect(find.text('Upgrade to Pro'), findsNothing);
        expect(find.text('Your Pro plan'), findsNothing);
        expect(find.text(price), findsNothing,
            reason: 'a store build showed the monthly price');
      } else {
        expect(find.text('Upgrade to Pro'), findsOneWidget);
        expect(find.text(price), findsOneWidget);
      }
      // Present in both, so a failure above means the row went missing rather
      // than the whole page failing to build.
      expect(find.text('Privacy policy'), findsOneWidget);
    });
  });

  group('About', () {
    testWidgets(
        store
            ? 'says everything is included'
            : 'explains offline activation and where the money goes',
        (tester) async {
      await pumpAt(tester, const AboutPage(), size: phoneSize);
      if (store) {
        expect(find.text('Offline activation'), findsNothing);
        expect(find.text('Payments'), findsNothing,
            reason: 'a store build must not describe a UPI subscription');
        expect(find.textContaining('bank account'), findsNothing);
      } else {
        expect(find.text('Offline activation'), findsOneWidget);
        expect(find.text('Payments'), findsOneWidget);
      }
    });
  });
}

/// A stand-in for the context a route builder is given.
///
/// Every builder in the route table ignores it — each one returns a `const`
/// widget or one built from the route argument — so the screens can be identified
/// without a Navigator, an AppState or a database behind them. If a builder ever
/// starts reading from it, this throws with the name of what it asked for, which
/// is a better failure than a silent one.
class _FakeContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError(
      'a route builder read ${i.memberName} off its context — '
      'pump the screen instead of building it');
}
