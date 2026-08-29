/// Shared test scaffolding.
///
/// Everything in `lib/data` talks to `AppDb.instance`, so a test that touches a
/// repo — or any screen that reads one — needs a real SQLite database. Opening
/// an in-memory one per test gives the genuine schema, the genuine triggers and
/// the genuine SQL, at no cost and with no file left behind. That matters most
/// for the injection and replay tests: mocking the database away would test the
/// mock instead of the queries that ship.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sitebahi/app/state.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/core/theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Opens a fresh in-memory database before each test and closes it after, so no
/// test can see another's rows.
///
/// Call once at the top of a `group` or `main`.
void useInMemoryDb() {
  setUpAll(sqfliteFfiInit);

  setUp(() async {
    await AppDb.instance.close();
    await AppDb.instance.open(overridePath: inMemoryDatabasePath);
  });

  tearDown(() async {
    await AppDb.instance.close();
  });
}

/// A phone number that passes [AccountRepo.validPhone].
const testPhone = '9327198035';

/// Gives [AppDb.filesDir] a real, throwaway folder to copy attachments into.
///
/// `filesDir` asks path_provider for the app support directory, which on a test
/// VM has no plugin behind it, so the call would fail. Mocking the channel is
/// enough: the code under test then does its real copying, on a real disk, into a
/// directory that is removed afterwards. Returns that directory.
Directory useTempFilesDir() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final root = Directory.systemTemp.createTempSync('sitebahi_files_');
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => root.path);
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  return root;
}

/// Lays a widget out at a fixed logical size, the way a phone or a PC would.
///
/// devicePixelRatio is pinned to 1 so the sizes below are logical pixels and the
/// breakpoints (Bp.compact / Bp.medium) mean what they say.
///
/// A note on what this cannot do: sqflite's FFI futures do not complete inside
/// the fake-async zone a widget test runs in, and `tester.runAsync` deadlocks
/// here rather than letting them through. So a screen that queries the database
/// from a post-frame callback will still be showing its pre-query state when this
/// returns. Assert on that state, and cover the post-query behaviour with a unit
/// test on the repo instead of fighting the harness.
Future<AppState> pumpAt(
  WidgetTester tester,
  Widget child, {
  required Size size,
  AppState? state,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final app = state ?? AppState();
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(theme: AppTheme.light(), home: child),
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

const phoneSize = Size(390, 844); // iPhone-ish, below Bp.compact
const desktopSize = Size(1400, 900); // a normal laptop window, above Bp.medium
