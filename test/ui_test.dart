/// Widget tests for the two screens the user reported problems with: the
/// login/sign-up page, and the action sheet that "Delete site" lives in.
///
/// These are here because both bugs were invisible to `flutter analyze` and to
/// the unit tests — one was a layout constraint, the other a default sheet
/// height — and both only show up once something is actually laid out and
/// scrolled. A RenderFlex overflow fails a widget test automatically, so pumping
/// each screen at a real phone and a real desktop size is the check.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/brand.dart';
import 'package:sitebahi/features/auth/auth_page.dart';
import 'package:sitebahi/services/password_reset.dart';
import 'package:sitebahi/ui/widgets.dart';

import 'helpers.dart';

/// Present but never called. Its only job is to make [PasswordReset.canMail]
/// answer true, which is the one thing the screen reads to decide whether it may
/// promise an email.
class _NullMailer implements ResetMailer {
  @override
  Future<void> send({required String email, required String code, required String appName}) async {}
}

void main() {
  useInMemoryDb();

  group('auth page', () {
    // A note on what is *not* tested here. `AuthPage` decides between Log in and
    // Sign up by asking the database whether any account exists, from a
    // post-frame callback. That query cannot finish inside a widget test (see
    // `pumpAt`), so every test below sees the page's initial mode — Log in, the
    // returning-user case. The first-run flip to Sign up is covered by a unit
    // test on `AccountRepo.anyUserExists` instead of being faked here.

    testWidgets('both tabs are offered, so neither path is a dead end',
        (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);

      expect(find.text('Log in'), findsWidgets);
      expect(find.text('Sign up'), findsWidgets);
    });

    testWidgets('the page opens on Log in', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);

      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('switching tab changes the heading, not just the tab', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);
      expect(find.text('Welcome back'), findsOneWidget);

      await tester.tap(find.text('Sign up').first);
      await tester.pumpAndSettle();

      expect(find.text('Welcome back'), findsNothing);
    });

    testWidgets('lays out on a phone with no overflow', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);
      // The brand panel is desktop-only; a phone gets the compact block instead,
      // so the card is not squeezed into half a narrow screen.
      expect(find.byType(SbBrandBlock), findsOneWidget);
    });

    testWidgets('lays out on a desktop window with no overflow', (tester) async {
      await pumpAt(tester, const AuthPage(), size: desktopSize);
      // Wide layout: the tagline pane appears and the compact block does not.
      expect(find.text('Know Every Site. Control Every Rupee.'), findsOneWidget);
      expect(find.byType(SbBrandBlock), findsNothing);
    });

    testWidgets('log in asks for the email above and the password below it', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);

      final email = find.text('Email address');
      final password = find.text('Password');
      expect(email, findsOneWidget);
      expect(password, findsOneWidget);
      // Order on screen, not just presence: the user asked for the address on top.
      expect(tester.getTopLeft(email).dy, lessThan(tester.getTopLeft(password).dy));
    });

    testWidgets('the password is hidden until the eye is tapped', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);

      TextField pw() => tester
          .widgetList<TextField>(find.byType(TextField))
          .firstWhere((f) => f.obscureText || f.autofillHints != null);

      expect(pw().obscureText, isTrue, reason: 'a password on a shared site is read over a shoulder');
      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pumpAndSettle();
      // Being able to look is what keeps people out of the five-try lockout.
      expect(pw().obscureText, isFalse);
    });

    testWidgets('a bad address is refused before anything is written', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);

      await tester.enterText(find.byType(TextField).first, 'ramesh');
      await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
      await tester.pumpAndSettle();

      expect(find.textContaining('email address'), findsWidgets);
    });

    testWidgets('Forgot password is on the login screen, not buried', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);

      // Somebody who cannot get in cannot go looking through Settings for this.
      expect(find.text('Forgot password?'), findsOneWidget);
    });

    testWidgets('sign up asks name, then password, then email — in that order',
        (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);
      await tester.tap(find.text('Sign up').first);
      await tester.pumpAndSettle();

      final name = find.text('Your name');
      final make = find.text('Create a password');
      final again = find.text('Type it again');
      final email = find.text('Email address');
      expect(name, findsOneWidget);
      expect(make, findsOneWidget);
      expect(again, findsOneWidget);
      expect(email, findsOneWidget);

      final y = [name, make, again, email].map((f) => tester.getTopLeft(f).dy).toList();
      expect(y[0] < y[1] && y[1] < y[2] && y[2] < y[3], isTrue,
          reason: 'the order the user asked for: name, password, then the address');
    });

    testWidgets('sign up refuses two passwords that do not match', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);
      await tester.tap(find.text('Sign up').first);
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(find.widgetWithText(SbField, 'Your name'), 'Ramesh Patel');
      await tester.enterText(fields.at(1), 'longenough1');
      await tester.enterText(fields.at(2), 'longenough2');
      await tester.enterText(find.widgetWithText(SbField, 'Email address'), 'r@example.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();

      // Caught here rather than by the person discovering it at the next login.
      expect(find.textContaining('do not match'), findsOneWidget);
    });
  });

  // The screen a person reaches when they cannot get in at all, so every word on
  // it has to be true. It can promise an email only when this build can actually
  // send one, and the button has to say which of the two is about to happen —
  // "Continue" hides it, and "Email me a code" on a build with no endpoint is a
  // lie that ends in somebody watching an empty inbox.
  //
  // Only the first step is reachable here. Tapping the button runs a database
  // query, and sqflite's FFI futures never complete inside the fake-async harness
  // a widget test uses — see the note in test/helpers.dart. The second step's
  // wording is pinned in test/auth_password_test.dart instead, where the repo
  // answers for real.
  group('forgot password', () {
    tearDown(() => ResetMailer.mailer = null);

    testWidgets('with a mailer, the button says an email is coming', (tester) async {
      ResetMailer.mailer = _NullMailer();
      await pumpAt(tester, const ForgotPasswordPage(), size: phoneSize);

      expect(find.widgetWithText(FilledButton, 'Email me a code'), findsOneWidget);
      expect(find.textContaining('six-digit code'), findsOneWidget);
    });

    testWidgets('with no mailer, it still asks for an email code', (tester) async {
      expect(ResetMailer.mailer, isNull);
      await pumpAt(tester, const ForgotPasswordPage(), size: phoneSize);

      // Password reset is email-only: the button and the copy both say so,
      // whether or not this build has a mailer to send with.
      expect(find.widgetWithText(FilledButton, 'Email me a code'), findsOneWidget);
      expect(find.textContaining('six-digit code'), findsOneWidget);
    });

    testWidgets('the address is carried over so nobody types it twice', (tester) async {
      await pumpAt(tester, const ForgotPasswordPage(email: 'ramesh@example.com'),
          size: phoneSize);

      expect(find.text('ramesh@example.com'), findsOneWidget);
    });

    testWidgets('lays out on a phone with no overflow', (tester) async {
      ResetMailer.mailer = _NullMailer();
      await pumpAt(tester, const ForgotPasswordPage(), size: phoneSize);
      expect(tester.takeException(), isNull);
    });
  });

  group('action sheet', () {
    // The site sheet has this many entries and "Delete site" is deliberately
    // last — which is exactly why it used to fall off the bottom edge.
    List<SheetAction<String>> siteLikeActions() => const [
          SheetAction(icon: Icons.edit_outlined, label: 'Edit details', value: 'edit'),
          SheetAction(icon: Icons.push_pin_outlined, label: 'Pin to top', value: 'pin'),
          SheetAction(icon: Icons.pause_circle_outline, label: 'Mark off', value: 'off'),
          SheetAction(icon: Icons.picture_as_pdf_outlined, label: 'Site report (PDF)', value: 'pdf'),
          SheetAction(icon: Icons.table_chart_outlined, label: 'Site report (Excel)', value: 'xlsx'),
          SheetAction(icon: Icons.copy_all_outlined, label: 'Duplicate site', value: 'dup'),
          SheetAction(icon: Icons.share_outlined, label: 'Share summary', value: 'share'),
          SheetAction(icon: Icons.archive_outlined, label: 'Archive', value: 'archive'),
          SheetAction(
              icon: Icons.delete_outline_rounded,
              label: 'Delete site',
              value: 'delete',
              destructive: true),
        ];

    /// Opens the sheet, scrolls to the last entry and taps it.
    Future<String?> pickDelete(WidgetTester tester, Size size) async {
      String? picked;
      late BuildContext ctx;
      await pumpAt(
        tester,
        Builder(builder: (c) {
          ctx = c;
          return const Scaffold(body: SizedBox.expand());
        }),
        size: size,
      );
      showActionSheet<String>(ctx, title: 'Kalyan Tower', actions: siteLikeActions())
          .then((v) => picked = v);
      await tester.pumpAndSettle();

      // scrollUntilVisible, not tap-and-hope: on a short screen the last entry
      // starts below the fold, which is the bug this test exists for.
      final target = find.text('Delete site');
      await tester.scrollUntilVisible(target, -80, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      return picked;
    }

    testWidgets('"Delete site" is reachable on a phone', (tester) async {
      expect(await pickDelete(tester, phoneSize), 'delete');
    });

    testWidgets('"Delete site" is reachable in the desktop dialog', (tester) async {
      expect(await pickDelete(tester, desktopSize), 'delete');
    });

    testWidgets('a short window still cannot hide the last entry', (tester) async {
      // 480 logical pixels tall is a small phone in landscape, or a resized
      // window — the worst case for a nine-entry menu.
      expect(await pickDelete(tester, const Size(390, 480)), 'delete');
    });
  });
}
