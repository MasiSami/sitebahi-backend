/// Widget tests for the owner's screen.
///
/// It is a screen that only one person will ever open, on a phone that is
/// probably in the middle of a support call, so the thing worth proving is that
/// it lays out and says something useful in each of its states rather than
/// showing a blank card. A RenderFlex overflow fails a widget test by itself,
/// which is the other reason to pump it at both a phone and a laptop size.
///
/// WHY THESE PUMP INSTEAD OF SETTLING
/// The page opens on a spinner while it reads the queue. A spinner animates
/// forever, so `pumpAndSettle` can never return on this screen — and the
/// database read behind it does not finish inside a widget test either, the same
/// limitation the auth-page tests are written around. So these pump a fixed
/// number of frames and assert on what is on screen at that point, which is the
/// page in its opening state.
///
/// That is enough for the layout and for the wording of each state, and it is all
/// these are for. The reading and the arithmetic are covered by
/// events_api_test.dart and cloud_ledger_test.dart against a real database.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sitebahi/app/state.dart';
import 'package:sitebahi/core/theme.dart';
import 'package:sitebahi/features/admin/master_admin.dart';
import 'package:sitebahi/services/events_api.dart';
import 'package:sitebahi/ui/widgets.dart';

import 'helpers.dart';

/// Pumps the page without settling. See the library doc.
Future<void> pumpAdmin(WidgetTester tester, {required Size size}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: AppState(),
      child: MaterialApp(theme: AppTheme.light(), home: const MasterAdminPage()),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Taps and pumps a few frames, for the same reason.
Future<void> tapAndPump(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  useInMemoryDb();

  tearDown(() {
    EventUpload.url = '';
    EventUpload.state = UploadState.offline;
  });

  group('master admin', () {
    testWidgets('opens with both sources offered', (tester) async {
      await pumpAdmin(tester, size: phoneSize);

      expect(find.text('Master admin'), findsOneWidget);
      expect(find.text('This device'), findsWidgets);
      expect(find.text('Everyone'), findsWidgets);
    });

    testWidgets('lays out on a phone and on a laptop without overflowing', (tester) async {
      await pumpAdmin(tester, size: phoneSize);
      expect(find.byType(ChipRow<AdminSource>), findsOneWidget);

      await pumpAdmin(tester, size: desktopSize);
      expect(find.byType(ChipRow<AdminSource>), findsOneWidget);
    });

    testWidgets('opens on this device, which works with no backend at all', (tester) async {
      await pumpAdmin(tester, size: phoneSize);

      expect(
        find.textContaining('Works with no internet'),
        findsOneWidget,
        reason: 'the offline source has to explain itself, or it reads as broken',
      );
    });

    // An empty list here would read as "nobody has signed up", when the truth is
    // "nothing was ever sent anywhere". That difference is the whole point of the
    // card, so it is worth a test.
    testWidgets('asking for Everyone on a build with no endpoint says so, and why',
        (tester) async {
      EventUpload.url = '';
      await pumpAdmin(tester, size: phoneSize);

      await tapAndPump(tester, find.text('Everyone').last);

      expect(find.text('This build has no endpoint'), findsOneWidget);
      expect(find.textContaining('nothing has been lost'), findsOneWidget);
      expect(find.textContaining('uploads the backlog with its original dates'), findsOneWidget);
      expect(find.text('Show this device instead'), findsOneWidget);
    });

    testWidgets('that card leads back to the source that does work', (tester) async {
      EventUpload.url = '';
      await pumpAdmin(tester, size: phoneSize);
      await tapAndPump(tester, find.text('Everyone').last);

      await tapAndPump(tester, find.text('Show this device instead'));

      expect(find.text('This build has no endpoint'), findsNothing);
    });

    // The key is never on screen in a build that has nowhere to send events —
    // there would be nothing for it to unlock.
    testWidgets('the owner key is asked for only when there is an endpoint', (tester) async {
      EventUpload.url = '';
      await pumpAdmin(tester, size: phoneSize);
      await tapAndPump(tester, find.text('Everyone').last);
      expect(find.text('Owner key'), findsNothing);

      EventUpload.url = 'https://script.google.com/macros/s/AK/exec';
      await pumpAdmin(tester, size: phoneSize);
      await tapAndPump(tester, find.text('Everyone').last);
      expect(find.text('Owner key'), findsOneWidget);
      expect(find.text('Read the list'), findsOneWidget);
    });
  });
}
