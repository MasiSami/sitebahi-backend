/// One site's reports.
///
/// Reached from the site screen and from the TOTAL page, so it opens with the
/// scope already narrowed to that site — no picker to get wrong. Above the
/// report list it shows a snapshot of where the site stands, because the first
/// question anyone asks before exporting is "is this the right site".
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../services/exporter.dart';
import '../../ui/widgets.dart';
import 'reports_page.dart';

class SiteReportPage extends StatelessWidget {
  final String siteId;
  const SiteReportPage({super.key, required this.siteId});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final site = app.siteById(siteId);
    final th = Theme.of(context);

    if (site == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Reports')),
        body: const Center(
          child: EmptyState(
            icon: Icons.link_off_rounded,
            title: 'Site not found',
            message: 'It may have been deleted. Check the recycle bin in Settings.',
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Reports'),
            Text(site.name, style: th.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Exports folder',
            onPressed: () async {
              final where = await Exporter.folder();
              final opened = await Exporter.reveal();
              if (!context.mounted || opened) return;
              showSnack(context, 'Exports are saved in $where');
            },
            icon: const Icon(Icons.folder_open_rounded),
          ),
        ],
      ),
      body: ReportsView(
        siteId: siteId,
        header: _Snapshot(site: site, totals: app.totalsFor(siteId)),
      ),
    );
  }
}

class _Snapshot extends StatelessWidget {
  final Site site;
  final SiteTotals totals;
  const _Snapshot({required this.site, required this.totals});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final tone = toneOf(site.status);
    final profit = totals.profitPaise;

    return SbCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StatusDot(tone),
              Gap.s,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(site.name, style: th.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      [
                        if ((site.city ?? '').trim().isNotEmpty) site.city!.trim(),
                        if (site.startDate != null) 'from ${Fmt.dateShort(site.startDate)}',
                        '${totals.dayCount} days',
                      ].join(' • '),
                      style: th.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              StatusPill(tone),
            ],
          ),
          const Divider(height: 22),
          AutoGrid(
            minTileWidth: 120,
            spacing: 10,
            children: [
              StatTile(label: 'Invested', value: Fmt.moneyShort(totals.investedPaise), valueSize: 16),
              StatTile(label: 'Received', value: Fmt.moneyShort(totals.receivedPaise), valueSize: 16),
              StatTile(
                label: profit < 0 ? 'Loss' : 'Profit',
                value: Fmt.moneyShort(profit.abs()),
                valueSize: 16,
                valueColor: profit < 0 ? Tint.onDanger(context) : Tint.onSuccess(context),
              ),
              StatTile(
                label: 'Progress',
                value: Fmt.pct(site.progressPercent),
                valueSize: 16,
                sub: '${totals.workerDays} worker-days',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
