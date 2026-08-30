/// The two figures at the top of the home screen.
///
/// Both read only from what is already in memory — the site list, the rollups and
/// the cached spend series — so scrolling home never waits on the database.
///
/// A gauge with no denominator is drawn empty and labelled with the reason. A
/// site with no contract value cannot have a "budget used" percentage, and
/// inventing one would be worse than saying so.
library;

import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/charts.dart';
import '../../ui/widgets.dart';

/// Fourth ring colour. The palette's own five are spoken for by status, and two
/// oranges side by side would read as one ring.
const _violet = Color(0xFF8B5CF6);

class HomeCharts extends StatelessWidget {
  /// Every live site. Only the money fields and the progress are read.
  final List<Site> sites;

  /// The company-wide rollup, i.e. `AppState.grandTotal`.
  final SiteTotals totals;

  /// How many of [sites] are running, i.e. `AppState.activeSiteCount`.
  final int activeCount;

  /// Daily spend for the window, i.e. `AppState.spendSeries`.
  final List<({int date, int paise})> series;

  /// Width of the spend window in days. Must match the query that built [series].
  final int days;

  /// Takes plain data rather than the [AppState] it comes from, so both the
  /// arithmetic and the layout can be tested without a database behind them.
  const HomeCharts({
    super.key,
    required this.sites,
    required this.totals,
    required this.activeCount,
    required this.series,
    this.days = 14,
  });

  /// The four gauges, in ring order: outermost first.
  static List<RingMetric> metricsFor({
    required List<Site> sites,
    required SiteTotals totals,
    required int activeCount,
  }) {
    final t = totals;

    // ---- 1. work progress ------------------------------------------------
    // Weighted by contract value where sites have one, because 5% of a crore
    // site is not the same amount of work as 5% of a boundary wall.
    var weight = 0.0, weighted = 0.0, plain = 0.0;
    for (final s in sites) {
      final w = _ceiling(s).toDouble();
      weight += w;
      weighted += s.progressPercent * w;
      plain += s.progressPercent;
    }
    final weighting = weight > 0;
    final progress = sites.isEmpty ? 0.0 : (weighting ? weighted / weight : plain / sites.length);

    // ---- 2. budget used --------------------------------------------------
    var ceiling = 0;
    for (final s in sites) {
      ceiling += _ceiling(s);
    }
    final used = ceiling == 0 ? 0.0 : t.investedPaise / ceiling * 100;
    final over = used > 100;

    // ---- 3. money collected ----------------------------------------------
    var contract = 0;
    for (final s in sites) {
      contract += s.projectValuePaise;
    }
    final collected = contract == 0 ? 0.0 : t.receivedPaise / contract * 100;

    // ---- 4. sites running ------------------------------------------------
    final live = sites.length;
    final active = activeCount;

    return [
      RingMetric(
        label: 'Work done',
        percent: progress,
        color: AppColor.primary,
        hasData: sites.isNotEmpty,
        detail: sites.isEmpty
            ? 'No sites yet'
            : weighting
                ? 'Weighted by contract value'
                : 'Average across $live site${live == 1 ? '' : 's'}',
      ),
      RingMetric(
        label: over ? 'Budget overrun' : 'Budget used',
        percent: used,
        color: over ? AppColor.danger : AppColor.info,
        hasData: ceiling > 0,
        detail: ceiling == 0
            ? 'Set a contract value or budget on a site'
            : '${Fmt.moneyShort(t.investedPaise)} of ${Fmt.moneyShort(ceiling)}',
      ),
      RingMetric(
        label: 'Payment received',
        percent: collected,
        color: AppColor.success,
        hasData: contract > 0,
        detail: contract == 0
            ? 'No contract value entered yet'
            : '${Fmt.moneyShort(t.receivedPaise)} of ${Fmt.moneyShort(contract)}',
      ),
      RingMetric(
        label: 'Sites running',
        percent: live == 0 ? 0 : active / live * 100,
        color: _violet,
        hasData: live > 0,
        detail: '$active of $live active • ${t.dayCount} day${t.dayCount == 1 ? '' : 's'} recorded',
      ),
    ];
  }

  /// What a site's spending is measured against: the contract if there is one,
  /// otherwise the budget. Zero when neither has been entered.
  static int _ceiling(Site s) => s.projectValuePaise > 0 ? s.projectValuePaise : s.budgetPaise;

  @override
  Widget build(BuildContext context) {
    final metrics = metricsFor(sites: sites, totals: totals, activeCount: activeCount);
    final rings = _RingCard(metrics: metrics);
    final trend = SbCard(child: SpendTrendChart(series: series, days: days));

    return LayoutBuilder(
      builder: (context, box) {
        // Side by side once there is room for the legend to stay readable; the
        // rings need about 300 px before the labels start wrapping badly.
        //
        // Deliberately not CrossAxisAlignment.stretch, tempting as equal-height
        // cards are: the home header lives in a SliverToBoxAdapter, so the
        // height here is unbounded, and stretching to an unbounded constraint
        // breaks the layout of everything below it — loudly in a debug build,
        // silently in a release one.
        if (box.maxWidth >= 700) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: box.maxWidth * .42 < 420 ? box.maxWidth * .42 : 420, child: rings),
              Gap.m,
              Expanded(child: trend),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [rings, Gap.m, trend],
        );
      },
    );
  }
}

class _RingCard extends StatelessWidget {
  final List<RingMetric> metrics;
  const _RingCard({required this.metrics});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final head = metrics.first;

    return SbCard(
      child: LayoutBuilder(
        builder: (context, box) {
          // Proportional, so the rings never crowd out the legend beside them.
          final size = (box.maxWidth * .42).clamp(112.0, 168.0);
          final chart = MultiRingChart(
            metrics: metrics,
            size: size,
            // Just the number. Four rings leave a small hole, and a caption in
            // there would shrink both to nothing — the legend's first row is the
            // same colour and the same figure, which is label enough.
            centre: Text(
              head.reading,
              style: th.textTheme.titleLarge?.copyWith(color: Tint.onPrimary(context)),
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Where the job stands', style: th.textTheme.titleSmall),
              Text('Four measures, one per ring', style: th.textTheme.bodySmall),
              Gap.m,
              // Under about 260 px the rings and the legend cannot share a row
              // without the numbers colliding, so they stack.
              if (box.maxWidth < 260)
                Column(children: [chart, Gap.m, RingLegend(metrics: metrics)])
              else
                Row(
                  children: [
                    chart,
                    Gap.m,
                    Expanded(child: RingLegend(metrics: metrics)),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
