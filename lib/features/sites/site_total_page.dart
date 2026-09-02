/// The TOTAL page — the same shape as a day, but cumulative.
///
/// Instead of "what was spent today" it answers "where has all the money gone
/// on this site", bucket by bucket and category by category, over any date range.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'day_page.dart' show DayPage;

/// Named date windows offered above the totals.
enum _Range { all, thisMonth, last30, thisYear, custom }

String _rangeLabel(_Range r) => switch (r) {
      _Range.all => 'All time',
      _Range.thisMonth => 'This month',
      _Range.last30 => 'Last 30 days',
      _Range.thisYear => 'This year',
      _Range.custom => 'Custom',
    };

class SiteTotalPage extends StatefulWidget {
  final String siteId;
  const SiteTotalPage({super.key, required this.siteId});

  @override
  State<SiteTotalPage> createState() => _SiteTotalPageState();
}

class _SiteTotalPageState extends State<SiteTotalPage> {
  _Range _range = _Range.all;
  int? _from;
  int? _to;

  SiteTotals _totals = const SiteTotals();
  final Map<String, List<({String category, double qty, int amount, int count})>> _breakdown = {};
  List<SiteDay> _topDays = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _applyRange(_Range r) {
    final now = DateTime.now();
    switch (r) {
      case _Range.all:
        _from = null;
        _to = null;
      case _Range.thisMonth:
        _from = dayKey(DateTime(now.year, now.month, 1));
        _to = null;
      case _Range.last30:
        _from = dayKey(now.subtract(const Duration(days: 29)));
        _to = null;
      case _Range.thisYear:
        _from = dayKey(DateTime(now.year, 1, 1));
        _to = null;
      case _Range.custom:
        break;
    }
    setState(() => _range = r);
    _load();
  }

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 8),
      lastDate: DateTime(now.year + 2),
      initialDateRange: _from == null
          ? null
          : DateTimeRange(
              start: DateTime.fromMillisecondsSinceEpoch(_from!),
              end: DateTime.fromMillisecondsSinceEpoch(_to ?? DateTime.now().millisecondsSinceEpoch),
            ),
    );
    if (picked == null) return;
    _from = dayKey(picked.start);
    _to = dayKey(picked.end);
    setState(() => _range = _Range.custom);
    await _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final app = context.read<AppState>();
    // try/finally for the flag. This one runs a loop of reads — one per entry
    // kind that has a non-zero total — so it has more chances to throw than most,
    // and it is reached again from every change of date range. Left bare, one
    // unreadable row turned the whole totals page into a spinner with no end.
    try {
      final totals = await app.sitesRepo.totals(widget.siteId, fromDate: _from, toDate: _to);
      _breakdown.clear();
      for (final kind in EntryKind.all) {
        if (totals.kind(kind) == 0) continue;
        _breakdown[kind] = await app.daysRepo.categoryBreakdown(
          kind,
          siteId: widget.siteId,
          fromDate: _from,
          toDate: _to,
        );
      }
      final days = await app.daysRepo.days(widget.siteId, fromDate: _from, toDate: _to);
      days.sort((a, b) => b.expensePaise.compareTo(a.expensePaise));
      if (!mounted) return;
      setState(() {
        _totals = totals;
        _topDays = days.take(5).toList();
      });
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Could not work out the totals for that period. Try a '
            'different date range.', error: true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final site = app.siteById(widget.siteId);
    final th = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('TOTAL'),
            Text(
              site?.name ?? 'Site',
              style: th.textTheme.labelSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Reports & export',
            onPressed: () => Navigator.pushNamed(context, Routes.siteReport, arguments: widget.siteId),
            icon: const Icon(Icons.summarize_outlined),
          ),
        ],
      ),
      body: RefreshWrap(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            PageBody(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ChipRow<_Range>(
                    padding: const EdgeInsets.only(bottom: 10),
                    options: [for (final r in _Range.values) (r, _rangeLabel(r))],
                    value: _range,
                    onChanged: (r) => r == _Range.custom ? _pickCustom() : _applyRange(r),
                  ),
                  if (_from != null || _to != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '${Fmt.date(_from)} → ${_to == null ? 'today' : Fmt.date(_to)}',
                        style: th.textTheme.labelSmall,
                      ),
                    ),
                  if (_loading)
                    const LoadingState()
                  else if (_totals.dayCount == 0)
                    const EmptyState(
                      icon: Icons.query_stats_rounded,
                      title: 'Nothing in this period',
                      message: 'Pick a wider date range, or record a day on this site.',
                    )
                  else ...[
                    _HeadlineCard(site: site, totals: _totals),
                    Gap.l,
                    SectionTitle(
                      'Where the money went',
                      subtitle: '${_totals.dayCount} days • ${_totals.workerDays} worker-days',
                      icon: Icons.pie_chart_outline_rounded,
                      padding: const EdgeInsets.only(bottom: 8),
                    ),
                    _BucketBars(totals: _totals),
                    Gap.l,
                    for (final kind in EntryKind.all)
                      if (_totals.kind(kind) != 0)
                        _BucketCard(
                          kind: kind,
                          amount: _totals.kind(kind),
                          shareOf: kind == EntryKind.received ? _totals.receivedPaise : _totals.investedPaise,
                          rows: _breakdown[kind] ?? const [],
                        ),
                    if (_topDays.isNotEmpty) ...[
                      Gap.s,
                      SectionTitle(
                        'Heaviest days',
                        subtitle: 'The days that ate the most money',
                        icon: Icons.local_fire_department_outlined,
                        padding: const EdgeInsets.only(bottom: 8),
                      ),
                      SbCard(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: Column(
                          children: [
                            for (final d in _topDays)
                              MoneyRow(
                                label: 'Day ${d.dayNumber}',
                                note: '${Fmt.dow(d.date)}, ${Fmt.date(d.date)}'
                                    '${d.workerCount > 0 ? ' • ${d.workerCount} workers' : ''}',
                                paise: d.expensePaise,
                                onTap: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (c) => DayPage(dayId: d.id)),
                                  );
                                  await _load();
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _HeadlineCard extends StatelessWidget {
  final Site? site;
  final SiteTotals totals;
  const _HeadlineCard({required this.site, required this.totals});

  @override
  Widget build(BuildContext context) {
    final profit = totals.profitPaise;
    final projected = totals.projectedProfitPaise;
    return SbCard(
      padding: const EdgeInsets.all(16),
      color: Tint.primary(context),
      borderColor: AppColor.primary.withValues(alpha: .25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: StatTile(label: 'Total invested', value: Fmt.money(totals.investedPaise), valueSize: 22)),
              Expanded(
                child: StatTile(
                  label: profit < 0 ? 'Yet to recover' : 'Profit so far',
                  value: Fmt.money(profit.abs()),
                  valueColor: profit < 0 ? Tint.onDanger(context) : Tint.onSuccess(context),
                  valueSize: 22,
                  align: CrossAxisAlignment.end,
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          MoneyRow(label: 'Money received', paise: totals.receivedPaise, icon: Icons.south_west_rounded),
          MoneyRow(label: 'Money spent', paise: totals.investedPaise, negative: true, icon: Icons.north_east_rounded),
          if (totals.projectValuePaise > 0) ...[
            const Divider(height: 12),
            MoneyRow(label: 'Contract value', paise: totals.projectValuePaise, icon: Icons.handshake_outlined),
            MoneyRow(
              label: 'Still to be received',
              paise: totals.outstandingPaise,
              icon: Icons.hourglass_bottom_rounded,
            ),
            MoneyRow(
              label: projected < 0 ? 'Projected loss' : 'Projected profit',
              note: 'If the whole contract is billed at this burn rate',
              paise: projected.abs(),
              bold: true,
              color: projected < 0 ? Tint.onDanger(context) : Tint.onSuccess(context),
              icon: Icons.insights_rounded,
            ),
            Gap.xs,
            MiniProgress(
              totals.marginPercent.clamp(0, 100).toDouble(),
              showLabel: true,
              color: projected < 0 ? AppColor.danger : AppColor.success,
            ),
            Text('Margin on contract value', style: Theme.of(context).textTheme.labelSmall),
          ],
          if (totals.unpaidPaise > 0) ...[
            const Divider(height: 12),
            MoneyRow(
              label: 'Recorded but not paid out',
              note: 'Wages and vendor bills still pending',
              paise: totals.unpaidPaise,
              color: Tint.onWarning(context),
              icon: Icons.pending_actions_rounded,
            ),
          ],
        ],
      ),
    );
  }
}

/// Horizontal share bars — one per expense bucket.
class _BucketBars extends StatelessWidget {
  final SiteTotals totals;
  const _BucketBars({required this.totals});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final total = totals.investedPaise;
    if (total <= 0) return const SizedBox.shrink();
    final rows = [
      for (final k in EntryKind.expenses)
        if (totals.kind(k) > 0) (k, totals.kind(k)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));

    return SbCard(
      child: Column(
        children: [
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(EntryKind.label(k),
                            style: th.textTheme.bodySmall?.copyWith(color: th.colorScheme.onSurface)),
                      ),
                      Text(Fmt.pct(v / total * 100), style: th.textTheme.labelSmall),
                      Gap.s,
                      Text(
                        Fmt.moneyShort(v),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: th.colorScheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  MiniProgress(v / total * 100, height: 5),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BucketCard extends StatelessWidget {
  final String kind;
  final int amount;
  final int shareOf;
  final List<({String category, double qty, int amount, int count})> rows;
  const _BucketCard({required this.kind, required this.amount, required this.shareOf, required this.rows});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final income = kind == EntryKind.received;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SbCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(_iconFor(kind), size: 17, color: income ? Tint.onSuccess(context) : Tint.onPrimary(context)),
                Gap.s,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(EntryKind.label(kind), style: th.textTheme.titleSmall),
                      if (shareOf > 0)
                        Text('${Fmt.pct(amount / shareOf * 100)} of ${income ? 'all money in' : 'all spend'}',
                            style: th.textTheme.labelSmall),
                    ],
                  ),
                ),
                Text(
                  Fmt.money(amount),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: income ? Tint.onSuccess(context) : th.colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            if (rows.isNotEmpty) ...[
              const Divider(height: 12),
              for (final r in rows)
                MoneyRow(
                  label: r.category,
                  paise: r.amount,
                  note: '${r.count} entr${r.count == 1 ? 'y' : 'ies'}'
                      '${r.qty > 0 && kind != EntryKind.received ? ' • ${Fmt.qty(r.qty)} total qty' : ''}',
                ),
            ],
          ],
        ),
      ),
    );
  }

  static IconData _iconFor(String k) => switch (k) {
        EntryKind.labour => Icons.groups_2_outlined,
        EntryKind.contractor => Icons.handshake_outlined,
        EntryKind.material => Icons.inventory_2_outlined,
        EntryKind.machinery => Icons.precision_manufacturing_outlined,
        EntryKind.fuel => Icons.local_gas_station_outlined,
        EntryKind.transport => Icons.local_shipping_outlined,
        EntryKind.management => Icons.badge_outlined,
        EntryKind.other => Icons.more_horiz_rounded,
        EntryKind.received => Icons.savings_outlined,
        _ => Icons.circle_outlined,
      };
}
