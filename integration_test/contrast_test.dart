/// Every screen, in both themes, checked for text nobody can read.
///
/// WHY THIS EXISTS
/// The app's tinted panels were written as light-mode constants — a cream card
/// with `colorScheme.onSurface` text on it. In light mode that is near-black on
/// cream; in dark mode the theme hands out near-white and the card stays cream,
/// so the money totals on the home, site and day screens were invisible. Neither
/// `flutter analyze` nor a widget test catches that: the layout is perfect, the
/// text is there, it just cannot be seen. Only a colour comparison finds it.
///
/// WHAT IT MEASURES
/// For every laid-out `RenderParagraph` on every screen it resolves the text
/// colour the way the painter will, walks up the render tree to the first opaque
/// painted surface behind it, and computes the WCAG 2.1 contrast ratio. The bar
/// is 4.5:1 for body text and 3:1 for large or semibold text, which is what the
/// guideline asks for; a pair under [_hardFloor] is treated as a failure that
/// blocks the build, because at that point the words are simply gone.
///
/// WHY AN INTEGRATION TEST
/// Same reason as screenshots_test.dart: sqflite's futures do not complete in a
/// widget test's fake-async zone, so every screen there is frozen empty and the
/// panels that hold the money never render. Here the app runs for real.
///
/// It prints a table of everything it found, worst first, so a regression names
/// the screen, the two colours and the ratio rather than just failing.
library;

import 'dart:math' as math;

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
import 'package:sitebahi/core/theme.dart';
import 'package:sitebahi/data/account_repo.dart';
import 'package:sitebahi/data/site_repo.dart';

import 'dart:io';

/// Below this, the text is not "low contrast", it is not there. Anything under
/// it fails the test outright.
///
/// Raised from 2.2 to 3.0 once the sweep landed: 3.0:1 is the WCAG bar for large
/// text and for the non-text parts of a control, so nothing in the app has an
/// excuse to sit below it. Keeping the floor here rather than at the full 4.5
/// leaves the handful of deliberately vivid accents (a progress fill, a chart
/// bar, a focus ring) as warnings instead of release blockers.
const _hardFloor = 3.0;

/// Everything between [_hardFloor] and the WCAG bar is printed as a warning.
/// Kept separate so a saturated accent that reads fine on screen does not block
/// a release, while a genuine disappearance does.
const _reportOnly = true;

// ---------------------------------------------------------------------------
// colour maths (WCAG 2.1)
// ---------------------------------------------------------------------------

double _linear(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _linear(c.r) + 0.7152 * _linear(c.g) + 0.0722 * _linear(c.b);

double _contrast(Color fg, Color bg) {
  final a = _luminance(fg);
  final b = _luminance(bg);
  final hi = math.max(a, b);
  final lo = math.min(a, b);
  return (hi + 0.05) / (lo + 0.05);
}

/// Paints [fg] over [bg]. Text is routinely drawn at partial alpha (a disabled
/// label, a `withValues(alpha: .7)` caption) and comparing the unblended colour
/// would report a contrast the eye never sees.
Color _over(Color fg, Color bg) {
  final a = fg.a;
  if (a >= 1) return fg;
  return Color.from(
    alpha: 1,
    red: fg.r * a + bg.r * (1 - a),
    green: fg.g * a + bg.g * (1 - a),
    blue: fg.b * a + bg.b * (1 - a),
  );
}

String _hex(Color c) {
  String h(double v) => (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${h(c.r)}${h(c.g)}${h(c.b)}'.toUpperCase();
}

/// The ratio this text has to clear. WCAG gives large text — 18pt, or 14pt bold
/// — a lower bar because thicker strokes stay legible further down.
double _required(TextStyle s) {
  final size = s.fontSize ?? 14;
  final bold = (s.fontWeight ?? FontWeight.w400).value >= 600;
  return (size >= 18 || (size >= 14 && bold)) ? 3.0 : 4.5;
}

// ---------------------------------------------------------------------------
// what is painted behind a piece of text
// ---------------------------------------------------------------------------

/// The colour this render object fills its own box with, if it fills one.
///
/// Covers the three things the app paints surfaces with: `Material` (every card,
/// sheet, scaffold and app bar — a physical model or shape), `Container` with a
/// `BoxDecoration` or `ShapeDecoration`, and `ColoredBox`. A gradient is reduced
/// to its first stop, which for the brand panels is the darkest end and so the
/// pessimistic choice.
Color? _fill(RenderObject o) {
  if (o is RenderPhysicalModel) return o.color;
  if (o is RenderPhysicalShape) return o.color;
  if (o is RenderDecoratedBox) {
    final d = o.decoration;
    if (d is BoxDecoration) {
      final g = d.gradient;
      if (g is LinearGradient && g.colors.isNotEmpty) return g.colors.first;
      if (g is RadialGradient && g.colors.isNotEmpty) return g.colors.first;
      return d.color;
    }
    if (d is ShapeDecoration) return d.color;
  }
  // ColoredBox's render object is private, so it is read through its widget.
  if (o.runtimeType.toString() == '_RenderColoredBox') {
    final w = (o.debugCreator as DebugCreator?)?.element.widget;
    if (w is ColoredBox) return w.color;
  }
  return null;
}

/// Walks up from [leaf] compositing every translucent surface onto the first
/// opaque one, ending at [fallback] (the scaffold colour) if nothing opaque is
/// found.
Color backgroundBehind(RenderObject leaf, Color fallback) {
  final stack = <Color>[];
  RenderObject? o = leaf.parent;
  while (o != null) {
    final c = _fill(o);
    if (c != null && c.a > 0) {
      stack.add(c);
      if (c.a >= 1) break;
    }
    o = o.parent;
  }
  var bg = fallback;
  for (final c in stack.reversed) {
    bg = _over(c, bg);
  }
  return bg;
}

/// Product of every `Opacity`/`AnimatedOpacity` between [leaf] and the root.
///
/// A faded row — `Opacity(opacity: 0.6)` on a resolved alert, a route mid-
/// transition — really is that much weaker against its background, and text
/// behind a zero opacity is not on screen at all and must not be reported.
double effectiveOpacity(RenderObject leaf) {
  var f = 1.0;
  RenderObject? o = leaf.parent;
  while (o != null) {
    if (o is RenderOpacity) f *= o.opacity;
    if (o is RenderAnimatedOpacity) f *= o.opacity.value;
    o = o.parent;
  }
  return f;
}

// ---------------------------------------------------------------------------
// findings
// ---------------------------------------------------------------------------

class Finding {
  final String screen;
  final String sample;
  final Color fg;
  final Color bg;
  final double ratio;
  final double need;
  final double size;
  final int weight;

  Finding(this.screen, this.sample, this.fg, this.bg, this.ratio, this.need, this.size, this.weight);

  bool get fatal => ratio < _hardFloor;

  String get key => '${_hex(fg)}|${_hex(bg)}|$size|$weight|$sample';

  @override
  String toString() =>
      '${ratio.toStringAsFixed(2).padLeft(5)} (need ${need.toStringAsFixed(1)})  '
      '${_hex(fg)} on ${_hex(bg)}  ${size.toStringAsFixed(1)}/$weight  '
      '$screen  "${sample.length > 34 ? '${sample.substring(0, 34)}…' : sample}"';
}

/// Every `(text, style)` pair a span tree paints, with parent styles merged down
/// the way the painter merges them.
void _spans(InlineSpan span, TextStyle? inherited, void Function(String, TextStyle) sink) {
  if (span is! TextSpan) return;
  final own = span.style;
  final style = inherited == null ? own : (own == null ? inherited : inherited.merge(own));
  final t = span.text;
  if (t != null && t.trim().isNotEmpty) sink(t, style ?? const TextStyle());
  for (final child in span.children ?? const <InlineSpan>[]) {
    _spans(child, style, sink);
  }
}

/// Audits every paragraph currently on screen.
void audit(WidgetTester tester, String screen, Color scaffold, Map<String, Finding> into) {
  final view = tester.view;
  final screenRect = Offset.zero & (view.physicalSize / view.devicePixelRatio);

  for (final element in tester.allElements) {
    final ro = element.renderObject;
    if (ro is! RenderParagraph) continue;
    if (!ro.attached || !ro.hasSize || ro.size.isEmpty) continue;

    // Off the visible surface — a list item scrolled away, or a page under a
    // pushed route. Not something the user can complain about.
    final origin = ro.localToGlobal(Offset.zero);
    if (!screenRect.overlaps(origin & ro.size)) continue;

    final alpha = effectiveOpacity(ro);
    if (alpha < 0.05) continue;

    final bg = backgroundBehind(ro, scaffold);

    _spans(ro.text, null, (text, style) {
      final raw = style.color;
      if (raw == null) return;
      final fg = _over(raw.withValues(alpha: raw.a * alpha), bg);
      final ratio = _contrast(fg, bg);
      final need = _required(style);
      if (ratio >= need) return;
      final f = Finding(
        screen,
        text.trim().replaceAll(RegExp(r'\s+'), ' '),
        fg,
        bg,
        ratio,
        need,
        style.fontSize ?? 14,
        (style.fontWeight ?? FontWeight.w400).value,
      );
      into.putIfAbsent(f.key, () => f);
    });
  }
}

// ---------------------------------------------------------------------------
// a ledger with something in every panel
// ---------------------------------------------------------------------------

late String _dbPath;
late String _siteId;
late String _dayId;

/// Small on purpose: one site, one day, one agreed rate. Enough that every
/// tinted panel on every screen has a number in it, which is all this test
/// needs — the totals themselves are asserted elsewhere.
Future<AppState> _seed() async {
  _dbPath = p.join(
    Directory.systemTemp.path,
    'sitebahi-contrast-${DateTime.now().millisecondsSinceEpoch}.db',
  );
  await AppDb.instance.open(overridePath: _dbPath);

  final app = AppState();
  await app.boot();
  await app.signInWithPhone(phone: '9327198035', name: 'Ramesh Patel');
  await app.saveProfile(name: 'Ramesh Patel', companyName: 'Patel Construction Co.', markOnboarded: true);

  final now = DateTime.now();
  final t = nowMs();
  final SiteRepo sites = app.sitesRepo;
  final site = await sites.create(Site(
    id: newId(),
    name: 'Sharma Villa (G+2)',
    clientName: 'Rakesh Sharma',
    city: 'Ahmedabad',
    state: 'Gujarat',
    projectValuePaise: 850000000,
    budgetPaise: 780000000,
    startDate: dayKey(now.subtract(const Duration(days: 40))),
    progressPercent: 62,
    incharge: 'Ramesh Patel',
    contact: '9327198035',
    createdAt: t,
    updatedAt: t,
  ));
  _siteId = site.id;

  final day = await app.daysRepo.addDay(site.id, dateKey: dayKey(now));
  _dayId = day.id;

  Future<void> add(String kind, String title, {double qty = 1, String unit = 'nos', int rate = 0, int? paid, int people = 0}) =>
      app.daysRepo.addEntry(DayEntry(
        id: '',
        siteDayId: day.id,
        siteId: site.id,
        date: day.date,
        kind: kind,
        title: title,
        qty: qty,
        unit: unit,
        ratePaise: rate,
        amountPaise: (qty * rate).round(),
        paidPaise: paid ?? (qty * rate).round(),
        people: people,
        createdAt: t,
        updatedAt: t,
      ));

  await add(EntryKind.labour, 'Mistri (mason)', qty: 6, unit: 'day', rate: 90000, people: 6);
  await add(EntryKind.material, 'Cement OPC 53 grade', qty: 40, unit: 'bag', rate: 39000, paid: 1000000);
  await add(EntryKind.received, 'Advance from client', rate: 30000000);

  await app.ratesRepo.save(WorkRate(
    id: '',
    siteId: site.id,
    partyName: 'Iqbal Bhai',
    work: 'Internal + external plaster',
    ratePaise: 2200,
    unit: 'sqft',
    qty: 12500,
    agreedOn: dayKey(now.subtract(const Duration(days: 35))),
    createdAt: t,
    updatedAt: t,
  ));

  await app.refreshSites();
  await app.refreshRates();
  await app.refreshAlerts();
  return app;
}

// ---------------------------------------------------------------------------
// the tour
// ---------------------------------------------------------------------------

/// One screen: the label used in the report, the route, and its argument.
/// A null route means "the signed-in shell", which is not reachable by name.
typedef _Screen = (String, String?, Object? Function()?);

List<_Screen> _screens() => <_Screen>[
      ('home', null, null),
      ('site', Routes.siteDetail, () => _siteId),
      ('day', Routes.siteDay, () => _dayId),
      ('attendance', Routes.attendance, () => _dayId),
      ('site-total', Routes.siteTotal, () => _siteId),
      ('site-report', Routes.siteReport, () => _siteId),
      ('records-hub', Routes.modules, () => _siteId),
      ('labour', Routes.labour, () => _siteId),
      ('materials', Routes.materials, () => _siteId),
      ('machinery', Routes.machinery, () => _siteId),
      ('work-items', Routes.workItems, () => _siteId),
      ('measurements', Routes.measurements, () => _siteId),
      ('bills', Routes.billing, () => _siteId),
      ('payments', Routes.payments, () => _siteId),
      ('issues', Routes.issues, () => _siteId),
      ('documents', Routes.documents, () => _siteId),
      ('reports', Routes.reports, () => _siteId),
      ('calculators', Routes.calculators, null),
      ('calculator', Routes.calculator, () => 'concrete_mix'),
      ('calc-history', Routes.calcHistory, null),
      ('sections', Routes.calculator, () => 'steel_sections'),
      ('unit-convert', Routes.calculator, () => 'unit_convert'),
      ('alerts', Routes.alerts, null),
      ('profile', Routes.profile, null),
      ('settings', Routes.settings, null),
      ('plans', Routes.plans, null),
      (
        'checkout',
        Routes.checkout,
        () => const PaymentQuote(months: 12, grossPaise: 4798800, discountPaise: 0, payablePaise: 4798800),
      ),
      ('recycle-bin', Routes.recycleBin, null),
      ('about', Routes.about, null),
      ('privacy', Routes.privacy, null),
    ];

/// Pumps real frames for [ms] of wall clock — see the note in
/// screenshots_test.dart on why this is not pumpAndSettle.
///
/// The default is a little over a route transition (300ms) plus a frame, which
/// is all these screens need: the DB reads they fire in `initState` land in
/// single-digit milliseconds against a local temp file.
Future<void> _settle(WidgetTester tester, {int ms = 450}) async {
  const step = Duration(milliseconds: 50);
  for (var elapsed = 0; elapsed < ms; elapsed += step.inMilliseconds) {
    await tester.pump(step);
  }
}

// ---------------------------------------------------------------------------
// the run
// ---------------------------------------------------------------------------

/// Phone and desktop. The complaint came from both, and the layouts are not the
/// same shape — a panel that only appears in the wide grid can be broken on its
/// own.
///
/// Both run at devicePixelRatio 1. Contrast is a property of the colours, and
/// the colours follow the *logical* size, so a phone here is a 390x844 raster
/// rather than 1170x2532. The first attempt used 3.0 like the screenshot test
/// does — nine times the pixels through a debug-mode Windows rasteriser, which
/// took it past the 25-minute test timeout a third of the way in.
const _viewports = <(String, Size)>[
  ('phone', Size(390, 844)),
  ('pc', Size(1400, 900)),
];

/// Worst first, so a failure names the screen and the two colours.
void _report(String device, Map<String, Finding> found) {
  final all = found.values.toList()..sort((a, b) => a.ratio.compareTo(b.ratio));
  final fatal = all.where((f) => f.fatal).length;
  debugPrint('');
  debugPrint('${'-' * 4} contrast: $device ${'-' * 44}');
  if (all.isEmpty) {
    debugPrint('   nothing below the WCAG bar.');
  } else {
    debugPrint('   ${all.length} pair(s) under the bar, $fatal under the $_hardFloor:1 floor:');
    for (final f in all) {
      debugPrint('   $f');
    }
  }
  debugPrint('-' * 62);
}

/// [audit], and a line for anything new it turned up.
///
/// The table at the end is the readable form, but a run this long can be cut
/// short — by a timeout, by a crash on a later screen — and a finding that was
/// only ever going to be printed at the end would be lost with it.
void _look(WidgetTester tester, String where, Color scaffold, Map<String, Finding> found) {
  final before = found.length;
  audit(tester, where, scaffold, found);
  for (final f in found.values.skip(before)) {
    debugPrint('      ! $f');
  }
}
// __MAIN__

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late AppState app;

  setUpAll(() async => app = await _seed());

  tearDownAll(() async {
    await AppDb.instance.close();
    // Best effort — a leftover temp file is not worth failing a green run.
    try {
      File(_dbPath).deleteSync();
      File('$_dbPath-wal').deleteSync();
      File('$_dbPath-shm').deleteSync();
    } catch (_) {}
  });

  // One test per viewport per theme rather than one big one: each gets its own
  // timeout budget, and a failure names the pair straight away.
  for (final (device, logical) in _viewports) {
    for (final mode in const [ThemeMode.dark, ThemeMode.light]) {
      final theme = mode == ThemeMode.dark ? 'dark' : 'light';

      testWidgets('$device/$theme: every screen readable', (tester) async {
        // This runs as a real desktop window, so a stray keystroke on the machine
        // — Alt on its own, from an Alt-Tab or a window activation — reaches the
        // engine with no modifier flags set and trips an assertion inside
        // RawKeyboard. It has nothing to do with what is being measured, and it
        // killed a whole run once, so it is filtered rather than left to fail.
        final onError = FlutterError.onError;
        FlutterError.onError = (details) {
          if (details.exceptionAsString().contains('keysPressed')) return;
          onError?.call(details);
        };
        addTearDown(() => FlutterError.onError = onError);

        tester.view.physicalSize = logical;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final found = <String, Finding>{};
        await app.setThemeMode(mode);

        await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
          value: app,
          child: const SiteBahiApp(),
        ));
        // Longer than the rest: the first frame also settles the theme, the
        // fonts and the gate's decision about where to land.
        await _settle(tester, ms: 1600);

        final nav = tester.firstState<NavigatorState>(find.byType(Navigator));
        // Taken from the theme object rather than a BuildContext: the app is
        // running the same two ThemeData instances, and reading it this way
        // needs no context to have survived the awaits above.
        final scaffold = (mode == ThemeMode.dark ? AppTheme.dark() : AppTheme.light()).scaffoldBackgroundColor;

        for (final (name, route, arg) in _screens()) {
          final where = '$device/$theme/$name';
          // Named before it is opened, so a hard crash in the app names the
          // screen that caused it as the last line in the log.
          debugPrint('   .. $where');
          if (route != null) {
            nav.pushNamed(route, arguments: arg?.call());
            await _settle(tester);
          }
          _look(tester, where, scaffold, found);

          // A second look further down: most of these pages are longer than the
          // window, and a panel below the fold is exactly the kind nobody
          // notices has gone blank.
          final scrollables = find.byType(Scrollable);
          if (scrollables.evaluate().isNotEmpty) {
            await tester.drag(scrollables.first, const Offset(0, -700), warnIfMissed: false);
            await _settle(tester, ms: 250);
            _look(tester, '$where (scrolled)', scaffold, found);
          }

          if (route != null) {
            nav.pop();
            await _settle(tester, ms: 350);
          }
        }

        _report('$device/$theme', found);
        final blocking = _reportOnly ? found.values.where((f) => f.fatal).toList() : found.values.toList();
        expect(blocking, isEmpty, reason: 'text nobody can read on $device/$theme:\n${blocking.join('\n')}');
      }, timeout: const Timeout(Duration(minutes: 20)));
    }
  }
}






