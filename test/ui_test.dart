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
import 'package:sitebahi/ui/widgets.dart';

import 'helpers.dart';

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

    testWidgets('the mobile field takes typed digits and stops at ten', (tester) async {
      await pumpAt(tester, const AuthPage(), size: phoneSize);

      final field = find.byType(TextField).first;
      await tester.enterText(field, '93271980351234');
      await tester.pump();

      expect(tester.widget<TextField>(field).controller!.text, '9327198035',
          reason: 'an Indian mobile number is ten digits');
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
