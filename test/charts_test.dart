/// Tests for the two home-screen figures.
///
/// The gauge arithmetic is tested as arithmetic — plain sites and plain rollups,
/// no database — because that is where a wrong percentage would come from. The
/// charts themselves are pumped at a phone and a desktop size, which is what
/// catches an overflow, and tapped, because the readout is the only way to get an
/// exact figure out of a bar.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/format.dart';
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/core/theme.dart';
import 'package:sitebahi/features/sites/home_charts.dart';
import 'package:sitebahi/ui/charts.dart';

import 'helpers.dart';

Site site({
  String id = 's1',
  String name = 'Site',
  int contract = 0,
  int budget = 0,
  double progress = 0,
  String status = SiteStatus.active,
}) =>
    Site(
      id: id,
      name: name,
      status: status,
      projectValuePaise: contract,
      budgetPaise: budget,
      progressPercent: progress,
      createdAt: 0,
      updatedAt: 0,
    );

/// Rupees as paise, so the tests read in the units a builder speaks.
int rs(num rupees) => (rupees * 100).round();

List<RingMetric> ring(
  List<Site> sites, {
  int invested = 0,
  int received = 0,
  int days = 0,
  int? active,
}) =>
    HomeCharts.metricsFor(
      sites: sites,
      totals: SiteTotals(investedPaise: invested, receivedPaise: received, dayCount: days),
      activeCount: active ?? sites.where((s) => s.status == SiteStatus.active).length,
    );

/// A spend series ending today, so the chart's own gap-filling lines up with it.
/// A zero in [paisePerDay] is a day with nothing recorded, and is left out of the
/// series exactly as the query would leave it out.
List<({int date, int paise})> daily(List<int> paisePerDay) {
  final now = DateTime.now();
  final n = paisePerDay.length;
  return [
    for (var i = 0; i < n; i++)
      if (paisePerDay[i] > 0)
        (date: dayKey(DateTime(now.year, now.month, now.day - (n - 1 - i))), paise: paisePerDay[i]),
  ];
}

void main() {
  useInMemoryDb();

  group('gauge arithmetic', () {
    test('there are four rings, each a different metric and a different colour', () {
      final m = ring([site(contract: rs(100000), progress: 40)], invested: rs(50000));

      expect(m.length, 4);
      expect(m.map((e) => e.label), ['Work done', 'Budget used', 'Payment received', 'Sites running']);
      expect(m.map((e) => e.color).toSet().length, 4, reason: 'two rings the same colour read as one ring');
    });

    test('progress is weighted by contract value, not averaged blindly', () {
      // A crore site at 10% and a two-lakh site at 90%. A plain average would say
      // 50%, which would be a lie about how much work is actually done.
      final m = ring([
        site(id: 'a', contract: rs(10000000), progress: 10),
        site(id: 'b', contract: rs(200000), progress: 90),
      ]);

      expect(m.first.percent, closeTo(11.57, 0.01));
      expect(m.first.detail, 'Weighted by contract value');
    });

    test('with no money entered anywhere, progress falls back to a plain average', () {
      final m = ring([
        site(id: 'a', progress: 20),
        site(id: 'b', progress: 60),
      ]);

      expect(m.first.percent, 40);
      expect(m.first.detail, 'Average across 2 sites');
    });

    test('a budget with no contract still gives the spending a ceiling', () {
      final m = ring([site(budget: rs(400000))], invested: rs(100000));

      expect(m[1].hasData, isTrue);
      expect(m[1].percent, 25);
      expect(m[1].detail, '${Fmt.moneyShort(rs(100000))} of ${Fmt.moneyShort(rs(400000))}');
    });

    test('an overrun says so, in red, with the true figure', () {
      final m = ring([site(contract: rs(100000))], invested: rs(112000));

      expect(m[1].label, 'Budget overrun');
      expect(m[1].color, AppColor.danger);
      expect(m[1].percent, closeTo(112, 0.001));
      expect(m[1].reading, '112%');
      // The arc cannot go past full, but the number is not softened to match it.
      expect(m[1].arc, 100);
    });

    test('a metric with no denominator is left empty and explains itself', () {
      final m = ring([site()], invested: rs(50000), received: rs(10000));

      expect(m[1].hasData, isFalse);
      expect(m[1].reading, '—');
      expect(m[1].arc, 0, reason: 'an empty ring must not draw a sweep');
      expect(m[1].detail, 'Set a contract value or budget on a site');

      expect(m[2].hasData, isFalse);
      expect(m[2].detail, 'No contract value entered yet');
    });

    test('payment received is money in against the contract', () {
      final m = ring([site(contract: rs(800000))], received: rs(200000));

      expect(m[2].percent, 25);
      expect(m[2].reading, '25%');
      expect(m[2].detail, '${Fmt.moneyShort(rs(200000))} of ${Fmt.moneyShort(rs(800000))}');
    });

    test('sites running counts the active ones and the days behind them', () {
      final m = ring(
        [
          site(id: 'a'),
          site(id: 'b', status: SiteStatus.completed),
          site(id: 'c', status: SiteStatus.inactive),
          site(id: 'd'),
        ],
        days: 37,
      );

      expect(m[3].percent, 50);
      expect(m[3].detail, '2 of 4 active • 37 days recorded');
    });

    test('no sites at all leaves every ring empty rather than reading 0%', () {
      final m = ring(const []);

      expect(m.every((e) => !e.hasData), isTrue);
      expect(m.map((e) => e.reading).toSet(), {'—'});
      expect(m.first.detail, 'No sites yet');
    });

    test('one day recorded is not "1 days"', () {
      expect(ring([site()], days: 1)[3].detail, endsWith('• 1 day recorded'));
    });
  });

  group('spend chart', () {
    testWidgets('the window total is the sum of the days in it', (tester) async {
      await pumpAt(
        tester,
        Scaffold(body: SpendTrendChart(series: daily([rs(1000), 0, rs(2500)]), days: 3)),
        size: phoneSize,
      );

      expect(find.text('Daily spend'), findsOneWidget);
      expect(find.textContaining('Last 3 days'), findsOneWidget);
      expect(find.textContaining(Fmt.moneyShort(rs(3500))), findsOneWidget);
    });

    testWidgets('the busiest day is named, not just drawn tallest', (tester) async {
      final now = DateTime.now();
      final peak = DateTime(now.year, now.month, now.day - 1);
      await pumpAt(
        tester,
        Scaffold(body: SpendTrendChart(series: daily([rs(100), rs(9000), rs(200)]), days: 3)),
        size: phoneSize,
      );

      expect(
        find.textContaining('Busiest ${Fmt.dateShort(dayKey(peak))}'),
        findsOneWidget,
      );
    });

    testWidgets('tapping a column reads out that day', (tester) async {
      await pumpAt(
        tester,
        Scaffold(body: SpendTrendChart(series: daily([rs(1000), rs(4000)]), days: 2)),
        size: phoneSize,
      );

      // The right half of the plot is today, the second and last column. The
      // gesture detector wrapping the canvas is the hit target, so measure that
      // rather than guessing at the card's padding.
      final box = tester.getRect(
        find.descendant(of: find.byType(SpendTrendChart), matching: find.byType(GestureDetector)),
      );
      await tester.tapAt(Offset(box.right - box.width * .2, box.center.dy));
      await tester.pumpAndSettle();

      expect(find.text('Daily spend'), findsNothing, reason: 'the heading becomes the date');
      expect(find.text(Fmt.date(dayKey(DateTime.now()))), findsOneWidget);
      expect(find.textContaining('${Fmt.moneyShort(rs(4000))} that day'), findsOneWidget);
      // A running total is a running total: today's includes the earlier day.
      expect(find.textContaining('${Fmt.moneyShort(rs(5000))} by then'), findsOneWidget);
    });

    testWidgets('an empty fortnight says so instead of drawing an empty box', (tester) async {
      await pumpAt(
        tester,
        const Scaffold(body: SpendTrendChart(series: [], days: 14)),
        size: phoneSize,
      );

      expect(find.textContaining('Nothing recorded in the last 14 days'), findsOneWidget);
    });

    testWidgets('lays out on a phone and on a laptop', (tester) async {
      final data = daily(List.generate(14, (i) => rs(500 * (i + 1))));
      for (final size in [phoneSize, desktopSize]) {
        await pumpAt(tester, Scaffold(body: SpendTrendChart(series: data)), size: size);
        expect(find.text('Per day'), findsOneWidget);
        expect(find.text('Running'), findsOneWidget);
      }
    });
  });

  group('ring chart', () {
    testWidgets('every reading reaches the legend', (tester) async {
      final metrics = ring(
        [site(contract: rs(1000000), progress: 30)],
        invested: rs(250000),
        received: rs(500000),
        days: 12,
      );

      await pumpAt(
        tester,
        Scaffold(
          body: Column(
            children: [
              MultiRingChart(metrics: metrics),
              RingLegend(metrics: metrics),
            ],
          ),
        ),
        size: phoneSize,
      );

      expect(find.text('Work done'), findsOneWidget);
      expect(find.text('30%'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget); // budget used
      expect(find.text('50%'), findsOneWidget); // payment received
      expect(find.text('100%'), findsOneWidget); // the only site is active
    });

    testWidgets('a ring with nothing behind it shows a dash', (tester) async {
      final metrics = ring([site()], invested: rs(5000));

      await pumpAt(tester, Scaffold(body: RingLegend(metrics: metrics)), size: phoneSize);

      // Money spent against nothing, and nothing collected against nothing.
      // Work done still reads, because a site's own progress needs no contract.
      expect(find.text('—'), findsNWidgets(2));
      expect(find.text('Set a contract value or budget on a site'), findsOneWidget);
      expect(find.text('No contract value entered yet'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('the headline stays inside the hole instead of over the rings', (tester) async {
      final metrics = ring([site(contract: rs(500000), progress: 64)], invested: rs(100000));

      await pumpAt(
        tester,
        Scaffold(
          body: Center(
            child: MultiRingChart(
              metrics: metrics,
              size: 142,
              // Deliberately too big to fit at its natural size: four rings leave
              // a small hole, and the release build printed the headline straight
              // over the innermost ring.
              centre: const Text('25.5%', style: TextStyle(fontSize: 26)),
            ),
          ),
        ),
        size: phoneSize,
      );

      final centre = tester.getRect(find.byType(MultiRingChart)).center;
      final label = tester.getRect(find.text('25.5%'));
      final hole = MultiRingChart.holeRadius(142, metrics.length);
      expect(hole, greaterThan(20), reason: 'a hole this small is not worth writing in');
      for (final corner in [label.topLeft, label.topRight, label.bottomLeft, label.bottomRight]) {
        expect((corner - centre).distance, lessThan(hole + 0.5),
            reason: 'the headline spills onto a ring');
      }
    });

    testWidgets('the centre carries the headline and survives a narrow phone', (tester) async {
      final metrics = ring([site(contract: rs(500000), progress: 64)], invested: rs(100000));

      await pumpAt(
        tester,
        Scaffold(
          body: MultiRingChart(
            metrics: metrics,
            size: 118,
            centre: const Text('64%'),
          ),
        ),
        size: const Size(320, 640),
      );

      expect(find.text('64%'), findsOneWidget);
    });
  });

  group('both charts where they actually live', () {
    // The home header sits in a SliverToBoxAdapter, so its children are laid out
    // with an unbounded height. The first version of this widget used a Row with
    // CrossAxisAlignment.stretch, which stretches to that unbounded constraint:
    // in the release build it drew the rings and the bars on top of each other
    // and pushed the search box and the whole site grid off the page, and neither
    // `flutter analyze` nor a test that pumped the charts on their own saw it.
    // These tests pump them in the same sliver the app does.
    Widget inHomeSliver(Widget child) => CustomScrollView(
          slivers: [SliverToBoxAdapter(child: child)],
        );

    HomeCharts charts() => HomeCharts(
          sites: [
            site(id: 'a', name: 'Sharma Residency', contract: rs(8500000), progress: 42),
            site(id: 'b', name: 'Riverfront Commercial Block', contract: rs(24000000), progress: 18),
            site(
              id: 'c',
              name: 'Boundary Wall — Kadi Plot',
              budget: rs(650000),
              progress: 88,
              status: SiteStatus.delayed,
            ),
          ],
          totals: SiteTotals(
            investedPaise: rs(3850000),
            receivedPaise: rs(8700000),
            dayCount: 86,
          ),
          activeCount: 2,
          series: daily(List.generate(14, (i) => i.isEven ? rs(40000 + i * 3000) : rs(18000))),
          days: 14,
        );

    for (final (label, size) in [('a phone', phoneSize), ('a laptop', desktopSize)]) {
      testWidgets('both cards lay out on $label', (tester) async {
        await pumpAt(tester, Scaffold(body: inHomeSliver(charts())), size: size);

        expect(tester.takeException(), isNull);
        expect(find.text('Where the job stands'), findsOneWidget);
        expect(find.text('Work done'), findsOneWidget);
        expect(find.text('Sites running'), findsOneWidget);
        expect(find.textContaining('Last 14 days'), findsOneWidget);
        expect(find.text('2 of 3 active • 86 days recorded'), findsOneWidget);
      });
    }

    testWidgets('the cards sit side by side on a laptop and stacked on a phone', (tester) async {
      await pumpAt(tester, Scaffold(body: inHomeSliver(charts())), size: desktopSize);
      final wideRings = tester.getRect(find.byType(MultiRingChart));
      final wideTrend = tester.getRect(find.byType(SpendTrendChart));
      expect(wideTrend.left, greaterThan(wideRings.right), reason: 'side by side');

      await pumpAt(tester, Scaffold(body: inHomeSliver(charts())), size: phoneSize);
      final tallRings = tester.getRect(find.byType(MultiRingChart));
      final tallTrend = tester.getRect(find.byType(SpendTrendChart));
      expect(tallTrend.top, greaterThan(tallRings.bottom), reason: 'stacked');
    });

    testWidgets('a site with a budget but no contract still counts toward the ceiling', (tester) async {
      await pumpAt(tester, Scaffold(body: inHomeSliver(charts())), size: desktopSize);

      // ₹38.5L spent against ₹85L + ₹240L contracts and one ₹6.5L budget.
      expect(find.text('Budget used'), findsOneWidget);
      expect(find.text('${Fmt.moneyShort(rs(3850000))} of ${Fmt.moneyShort(rs(33150000))}'), findsOneWidget);
    });
  });
}
