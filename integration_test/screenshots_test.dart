/// Store screenshots, taken from the real app.
///
/// Run it with scripts/shots.bat. It writes PNGs into
/// store/play/screenshots/ and store/appstore/screenshots/ at exactly the sizes
/// the two stores demand, and nothing else — the only thing it asserts is the
/// pixel size of what it wrote, because its output is the artefact.
///
/// WHY THIS IS AN INTEGRATION TEST AND NOT A WIDGET TEST
/// sqflite's FFI futures never complete inside the fake-async zone a widget test
/// runs in (see the note in test/helpers.dart), so every screen there is frozen
/// on its pre-query state: empty lists, zero totals, spinners. A listing full of
/// empty screens is worse than none. An integration test runs inside the real
/// app process with a real event loop, so the database answers and the screens
/// fill up.
///
/// WHY IT PUSHES ROUTES INSTEAD OF TAPPING
/// Tapping is what a user does, and a tour built out of taps breaks every time a
/// label or an icon moves. Every screen worth showing is reachable by name with
/// a plain string argument (see the router in lib/app/app.dart), so the tour is
/// a list of route names — which cannot drift out of step with the UI without
/// the route itself changing.
///
/// WHY IT DOES NOT USE binding.takeScreenshot
/// That call needs the integration_test plugin's native side, which exists on
/// Android and iOS only, and it captures at the device's own pixel ratio.
/// Rendering the app's own RepaintBoundary to an image works on every platform
/// and lets the pixel ratio be chosen — which is what produces an exact
/// 1290x2796 iPhone 16 Pro Max screenshot from a Windows machine, with no Mac
/// and no simulator. Apple checks the pixel size of an upload, not the machine
/// that drew it, and this is the same Flutter UI a real iPhone would draw.
///
/// WHY IT WRITES THE PNG BYTES ITSELF
/// ui.ImageByteFormat.png always encodes colour type 6 — RGBA — and App Store
/// Connect rejects a screenshot that carries an alpha channel even when every
/// pixel in it is opaque, which every pixel here is. Dropping the channel means
/// encoding the PNG by hand, and an uncompressed-filter, non-interlaced,
/// single-IDAT PNG is about fifty lines (see [_pngRgb]). The alternative was a
/// Pillow post-step in shots.bat — a second toolchain to install, on a machine
/// that already needs Flutter and Visual Studio — or the `image` package, a
/// dependency in the shipped app's pubspec for the sake of a test.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sitebahi/app/app.dart';
import 'package:sitebahi/app/routes.dart';
import 'package:sitebahi/app/state.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/core/format.dart';
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/data/master_repo.dart';
import 'package:sitebahi/data/site_repo.dart';

/// A store's phone screenshot format.
///
/// [logical] is what the app lays out against and [ratio] is what the capture
/// multiplies it by, so the PNG is exactly `logical * ratio` pixels. Play takes
/// 1080x2160 (16:9 — anything past 2:1 has been rejected as "not a phone
/// screenshot"), and Apple's only required iPhone size is the 6.9-inch
/// 1290x2796, which is an iPhone 16 Pro Max at its own 430x932 points.
class _Device {
  final String name;
  final String outDir;
  final Size logical;
  final double ratio;
  const _Device(this.name, this.outDir, this.logical, this.ratio);

  int get pxWidth => (logical.width * ratio).round();
  int get pxHeight => (logical.height * ratio).round();
}

const _devices = <_Device>[
  _Device('play', 'store/play/screenshots', Size(360, 720), 3),
  _Device('appstore', 'store/appstore/screenshots', Size(430, 932), 3),
];

/// One screenshot: the file stem, the route to push, and the route's argument.
///
/// A null [route] means "whatever the gate is already showing", which is the
/// signed-in shell — the only screen not reachable by name. [scrollBy] drags the
/// current screen up by that many logical pixels first, which is how the site
/// list gets photographed: on a phone the home screen leads with the money
/// rollup and the chart, so the list itself is below the fold.
class _Shot {
  final String file;
  final String? route;
  final Object? arg;
  final double scrollBy;
  const _Shot(this.file, this.route, [this.arg, this.scrollBy = 0]);
}

/// Where the demo database is put, so tearDown can delete it.
///
/// It is a throwaway file in the system temp directory and never the real one:
/// on Windows the app's own database lives in
/// %APPDATA%\SITEBAHI\SITEBAHI\data\sitebahi.db, and seeding demo sites into
/// the machine the app is developed on would put fake money in the owner's
/// ledger.
late String _dbPath;

/// Built after seeding, because two of the routes need the ids the repos
/// generated.
late List<_Shot> _shots;

// ---------------------------------------------------------------------------
// the demo ledger
// ---------------------------------------------------------------------------

/// Signs in, then writes a small but complete ledger — three sites, four days
/// of work on the first one, wages, materials with bills, machinery, fuel and a
/// payment received — through the same repositories the app uses, so every
/// rollup on screen is a real SUM over real rows rather than a mock.
Future<AppState> _seedDemoLedger() async {
  _dbPath = p.join(
    Directory.systemTemp.path,
    'sitebahi-shots-${DateTime.now().millisecondsSinceEpoch}.db',
  );
  // Opening before boot() is what makes boot() use this file: AppDb.open()
  // returns the already-open handle rather than resolving the real path.
  await AppDb.instance.open(overridePath: _dbPath);

  final app = AppState();
  await app.boot();

  // Any 10-digit Indian mobile number signs in; there is no OTP. The number
  // below is the one the reviewer notes give both stores.
  await app.signInWithPhone(phone: '9327198035', name: 'Ramesh Patel');
  await app.saveProfile(
    name: 'Ramesh Patel',
    companyName: 'Patel Construction Co.',
    companyPhone: '9327198035',
    companyEmail: 'office@patelconstruction.in',
    companyGstin: '24ABCDE1234F1Z5',
    companyAddress: 'Nikol Road, Ahmedabad, Gujarat 382350',
    markOnboarded: true,
  );

  final now = DateTime.now();
  int at(int daysAgo) => dayKey(now.subtract(Duration(days: daysAgo)));
  final t = nowMs();

  Site draft(String name, String client, String city, int value, int budget, double progress) => Site(
        id: newId(),
        name: name,
        clientName: client,
        city: city,
        state: 'Gujarat',
        projectValuePaise: value,
        budgetPaise: budget,
        startDate: at(40),
        progressPercent: progress,
        incharge: 'Ramesh Patel',
        contact: '9327198035',
        createdAt: t,
        updatedAt: t,
      );

  // Straight to the repository, not through AppState.createSite: that one is
  // gated on the free-tier site cap, which would refuse the third site in a
  // sideload build and leave the listing showing a half-empty screen.
  //
  // Contract values are in paise, and they are the size these jobs really are:
  // ₹85 lakh for a G+2 villa, ₹4.2 crore for one apartment wing. An inflated
  // figure makes every percentage on the home screen read 0%.
  final SiteRepo sites = app.sitesRepo;
  final villa = await sites.create(draft('Sharma Villa (G+2)', 'Rakesh Sharma', 'Ahmedabad', 850000000, 780000000, 62));
  final apts = await sites.create(draft('Akshar Apartments - B Wing', 'Akshar Developers', 'Surat', 4200000000, 3950000000, 28));
  await sites.create(draft('Patel Farmhouse', 'Jayesh Patel', 'Anand', 210000000, 195000000, 8));

  final DayRepo days = app.daysRepo;

  Future<void> add(
    SiteDay d,
    String kind,
    String title, {
    String category = '',
    double qty = 1,
    String unit = 'nos',
    int rate = 0,
    int? paid,
    int people = 0,
    double hours = 0,
    String? vendor,
    String? billNo,
  }) async {
    final amount = (qty * rate).round();
    await days.addEntry(DayEntry(
      id: '',
      siteDayId: d.id,
      siteId: d.siteId,
      date: d.date,
      kind: kind,
      category: category,
      title: title,
      qty: qty,
      unit: unit,
      ratePaise: rate,
      amountPaise: amount,
      paidPaise: paid ?? amount,
      people: people,
      hours: hours,
      vendor: vendor,
      billNo: billNo,
      createdAt: t,
      updatedAt: t,
    ));
  }

  // Four days on the villa, newest first on screen. Rates are the ones actually
  // quoted in Gujarat in 2026, in paise: a mistri is ₹900 a day, cement ₹390 a
  // bag, TMT ₹72 a kilo. Some rows are part-paid on purpose, because an
  // outstanding balance is the number a contractor opens this app for.
  final d0 = await days.addDay(villa.id, dateKey: at(0));
  await add(d0, EntryKind.labour, 'Mistri (mason)', qty: 6, unit: 'day', rate: 90000, people: 6, hours: 8);
  await add(d0, EntryKind.labour, 'Mazdoor (helper)', qty: 8, unit: 'day', rate: 60000, people: 8, hours: 8);
  await add(d0, EntryKind.material, 'Cement OPC 53 grade', category: 'Cement', qty: 40, unit: 'bag',
      rate: 39000, paid: 1000000, vendor: 'Shree Traders', billNo: 'ST-1184');
  await add(d0, EntryKind.machinery, 'Concrete mixer', qty: 1, unit: 'day', rate: 120000, hours: 8);

  final d1 = await days.addDay(villa.id, dateKey: at(1));
  await add(d1, EntryKind.material, 'TMT bar 12 mm', category: 'Steel', qty: 850, unit: 'kg',
      rate: 7200, paid: 0, vendor: 'Rathi Steel', billNo: 'RS-4471');
  await add(d1, EntryKind.labour, 'Bar bender', qty: 4, unit: 'day', rate: 85000, people: 4, hours: 8);
  await add(d1, EntryKind.fuel, 'Diesel for mixer', qty: 25, unit: 'ltr', rate: 9200);

  final d2 = await days.addDay(villa.id, dateKey: at(2));
  await add(d2, EntryKind.contractor, 'Iqbal Bhai - plaster', category: 'Plaster', qty: 1250,
      unit: 'sqft', rate: 2200, paid: 1500000);
  await add(d2, EntryKind.material, 'River sand', category: 'Sand', qty: 400, unit: 'cft',
      rate: 6000, vendor: 'Kalpesh Sand Supply', billNo: 'KS-92');
  await add(d2, EntryKind.transport, 'Tractor trip - sand', qty: 3, unit: 'trip', rate: 80000);

  final d3 = await days.addDay(villa.id, dateKey: at(3));
  await add(d3, EntryKind.received, 'Advance from client', qty: 1, rate: 30000000);
  await add(d3, EntryKind.labour, 'Mistri (mason)', qty: 5, unit: 'day', rate: 90000, people: 5, hours: 8);
  await add(d3, EntryKind.material, 'Wire-cut bricks', category: 'Bricks', qty: 5000, unit: 'nos',
      rate: 900, paid: 2000000, vendor: 'Ambica Bricks', billNo: 'AB-233');

  // The second site only needs enough for the home screen's rollup to be a real
  // number rather than a zero.
  final a0 = await days.addDay(apts.id, dateKey: at(0));
  await add(a0, EntryKind.labour, 'Mistri (mason)', qty: 12, unit: 'day', rate: 95000, people: 12, hours: 8);
  await add(a0, EntryKind.material, 'Ready-mix M25', category: 'Concrete', qty: 18, unit: 'cum',
      rate: 480000, paid: 5000000, vendor: 'UltraTech RMC', billNo: 'UT-77219');
  final a1 = await days.addDay(apts.id, dateKey: at(1));
  await add(a1, EntryKind.machinery, 'Boom placer', qty: 1, unit: 'day', rate: 1800000);
  await add(a1, EntryKind.received, 'Running bill payment', qty: 1, rate: 120000000);

  // Two agreed rates, so the thekedaar card on the site screen has something to
  // show paid-against-agreed for.
  final WorkRateRepo rates = app.ratesRepo;
  await rates.save(WorkRate(
    id: '',
    siteId: villa.id,
    partyName: 'Iqbal Bhai',
    work: 'Internal + external plaster',
    ratePaise: 2200,
    unit: 'sqft',
    qty: 12500,
    agreedOn: at(35),
    createdAt: t,
    updatedAt: t,
  ));
  await rates.save(WorkRate(
    id: '',
    siteId: villa.id,
    partyName: 'Suresh Thekedaar',
    work: 'Brickwork with material',
    ratePaise: 4500,
    unit: 'sqft',
    qty: 6800,
    agreedOn: at(38),
    createdAt: t,
    updatedAt: t,
  ));

  _shots = <_Shot>[
    const _Shot('01-money', null),
    const _Shot('02-sites', null, null, 980),
    _Shot('03-site', Routes.siteDetail, villa.id),
    _Shot('04-day', Routes.siteDay, d0.id),
    _Shot('05-total', Routes.siteTotal, villa.id),
    _Shot('06-report', Routes.siteReport, villa.id),
    const _Shot('07-calculators', Routes.calculators),
    const _Shot('08-calculator', Routes.calculator, 'concrete_mix'),
  ];

  await app.refreshSites();
  await app.refreshRates();
  await app.refreshAlerts();
  return app;
}

// ---------------------------------------------------------------------------
// capture
// ---------------------------------------------------------------------------

/// The project root, found by walking up from wherever the test binary started.
///
/// `flutter test -d windows` starts the built exe from the project directory,
/// but a runner invoked from elsewhere would put the PNGs somewhere surprising,
/// and a screenshot that lands outside the repo is a screenshot nobody uploads.
String _repoRoot() {
  final override = Platform.environment['SITEBAHI_SHOTS_ROOT'];
  if (override != null && override.trim().isNotEmpty) return override.trim();
  var dir = Directory.current;
  for (var i = 0; i < 6; i++) {
    if (File(p.join(dir.path, 'pubspec.yaml')).existsSync()) return dir.path;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return Directory.current.path;
}

/// Pumps real frames for [ms] of wall clock.
///
/// Deliberately not pumpAndSettle: that returns only once no frame is
/// scheduled, and a screen carrying a pulsing skeleton or an indeterminate
/// progress bar never reaches that state — it would hang for the ten-minute
/// default and then fail. A fixed span of frames both gives the database time to
/// answer and lets a route transition finish.
Future<void> _settle(WidgetTester tester, {int ms = 1400}) async {
  const step = Duration(milliseconds: 50);
  for (var elapsed = 0; elapsed < ms; elapsed += step.inMilliseconds) {
    await tester.pump(step);
  }
}

/// CRC32 of every PNG chunk, table built once.
final _crcTable = List<int>.unmodifiable(List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
}));

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

List<int> _be32(int v) =>
    <int>[(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];

void _chunk(BytesBuilder out, String type, List<int> data) {
  final body = <int>[...type.codeUnits, ...data];
  out
    ..add(_be32(data.length))
    ..add(body)
    ..add(_be32(_crc32(body)));
}

/// Encodes raw RGBA pixels as an opaque 8-bit truecolour PNG.
///
/// Colour type 2, filter 0 on every row, one IDAT, no interlacing — the plainest
/// PNG that exists, which is all a store screenshot needs. The alpha byte of
/// each pixel is dropped rather than composited: the app paints an opaque
/// scaffold, so it is 255 everywhere, and multiplying by it would only cost
/// time.
Uint8List _pngRgb(Uint8List rgba, int width, int height) {
  final raw = Uint8List(height * (1 + width * 3));
  var o = 0;
  for (var y = 0; y < height; y++) {
    raw[o++] = 0; // no filter on this scanline
    var i = y * width * 4;
    for (var x = 0; x < width; x++) {
      raw[o++] = rgba[i];
      raw[o++] = rgba[i + 1];
      raw[o++] = rgba[i + 2];
      i += 4;
    }
  }
  final out = BytesBuilder();
  out.add(const <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  // width, height, 8 bits per channel, colour type 2, deflate, filter 0, no
  // interlace.
  _chunk(out, 'IHDR', <int>[..._be32(width), ..._be32(height), 8, 2, 0, 0, 0]);
  _chunk(out, 'IDAT', zlib.encode(raw));
  _chunk(out, 'IEND', const <int>[]);
  return out.toBytes();
}

Future<void> _capture(GlobalKey key, _Device device, String stem) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: device.ratio);
  final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final width = image.width;
  final height = image.height;
  image.dispose();

  // The one assertion in the file. A screenshot one pixel off the required size
  // is rejected by the console at upload time, which is a slow way to find out.
  expect(width, device.pxWidth, reason: '$stem width for ${device.name}');
  expect(height, device.pxHeight, reason: '$stem height for ${device.name}');

  final dir = Directory(p.join(_repoRoot(), device.outDir));
  dir.createSync(recursive: true);
  final file = File(p.join(dir.path, '$stem.png'));
  file.writeAsBytesSync(_pngRgb(rgba!.buffer.asUint8List(), width, height), flush: true);
  debugPrint('shot: ${width}x$height RGB  ${file.path}');
}

// ---------------------------------------------------------------------------
// the tour
// ---------------------------------------------------------------------------

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late AppState app;

  setUpAll(() async => app = await _seedDemoLedger());

  tearDownAll(() async {
    await AppDb.instance.close();
    // Best effort: on Windows the file can still be held for a moment after
    // close(), and a leftover file in the temp directory is not worth failing a
    // run that has already written its PNGs.
    try {
      File(_dbPath).deleteSync();
      File('$_dbPath-wal').deleteSync();
      File('$_dbPath-shm').deleteSync();
    } catch (_) {}
  });

  for (final device in _devices) {
    testWidgets('${device.name}: ${device.pxWidth}x${device.pxHeight}', (tester) async {
      tester.view.physicalSize = device.logical * device.ratio;
      tester.view.devicePixelRatio = device.ratio;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final root = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: root,
        child: ChangeNotifierProvider<AppState>.value(
          value: app,
          child: const SiteBahiApp(),
        ),
      ));
      // Longer than the rest: the first frame also runs the theme, the fonts and
      // the gate's own decision about where to land.
      await _settle(tester, ms: 2500);

      final nav = tester.firstState<NavigatorState>(find.byType(Navigator));
      for (final shot in _shots) {
        final route = shot.route;
        if (route != null) {
          nav.pushNamed(route, arguments: shot.arg);
          await _settle(tester);
        }
        if (shot.scrollBy != 0) {
          await tester.drag(find.byType(Scrollable).first, Offset(0, -shot.scrollBy));
          await _settle(tester, ms: 900);
        }
        await _capture(root, device, shot.file);
        if (route != null) {
          nav.pop();
          await _settle(tester, ms: 700);
        }
      }
    });
  }
}
