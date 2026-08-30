/// Home — every site as a card, with search, status filters and the money
/// rollup for the whole business across the top.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'home_charts.dart';
import 'site_form.dart';

class SitesPage extends StatelessWidget {
  const SitesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final sites = app.visibleSites;
    final hasAny = app.allSites.isNotEmpty;

    return Scaffold(
      body: RefreshWrap(
        onRefresh: () async {
          await app.refreshSites(silent: true);
          await app.runAlertRules();
        },
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _Header(app: app)),
            SliverToBoxAdapter(child: _SearchAndFilters(app: app)),
            if (app.sitesLoading && !hasAny)
              const SliverFillRemaining(hasScrollBody: false, child: LoadingState(message: 'Opening your ledger…'))
            else if (!hasAny)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.apartment_rounded,
                  title: 'No sites yet',
                  message: 'Add your first site and start recording day 1. '
                      'Every rupee you enter rolls up automatically.',
                  actionLabel: 'Add your first site',
                  onAction: () => addSiteFlow(context),
                ),
              )
            else if (sites.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Nothing matches that',
                  message: app.query.isEmpty
                      ? 'No site has the status "${SiteStatus.label(app.statusFilter)}".'
                      : 'No site name, city, client or code contains “${app.query}”.',
                  actionLabel: 'Clear filters',
                  onAction: () {
                    app.setQuery('');
                    app.setStatusFilter('all');
                  },
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(_pad(context), 4, _pad(context), 96),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: AutoGrid(
                        minTileWidth: 320,
                        children: [
                          for (final s in sites) SiteCard(site: s, totals: app.totalsFor(s.id)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: hasAny
          ? FloatingActionButton.extended(
              onPressed: () => addSiteFlow(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add site'),
            )
          : null,
    );
  }

  static double _pad(BuildContext c) => MediaQuery.sizeOf(c).width < Bp.compact ? 12 : 16;
}

// ---------------------------------------------------------------------------
// add-site flow (shared with the empty state and the FAB)
// ---------------------------------------------------------------------------

Future<void> addSiteFlow(BuildContext context) async {
  final app = context.read<AppState>();
  if (!app.canAddSite) {
    final go = await confirm(
      context,
      title: 'Free plan limit reached',
      message: '${Entitlements.lockedCopy['site']}\n\n'
          'You have ${app.liveSiteCount} sites. SITEBAHI Pro is '
          '${Fmt.money(AppConfig.proMonthlyPaise)} a month for unlimited sites, '
          'every calculator and all reports.',
      yes: 'See Pro',
      no: 'Not now',
    );
    if (go && context.mounted) Navigator.pushNamed(context, Routes.plans);
    return;
  }
  final draft = await showFormSheet<Site>(
    context,
    title: 'New site',
    maxWidth: 680,
    builder: (c) => const SiteForm(),
  );
  if (draft == null || !context.mounted) return;
  final r = await app.createSite(draft);
  if (!context.mounted) return;
  if (r.error != null) {
    showSnack(context, r.error!, error: true);
    return;
  }
  showSnack(context, '${draft.name} added. Record day 1 whenever you are ready.');
  final site = r.site;
  if (site != null) {
    Navigator.pushNamed(context, Routes.siteDetail, arguments: site.id);
  }
}

// ---------------------------------------------------------------------------
// header
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  final AppState app;
  const _Header({required this.app});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final t = app.grandTotal;
    final wide = MediaQuery.sizeOf(context).width >= Bp.medium;
    final pad = MediaQuery.sizeOf(context).width < Bp.compact ? 12.0 : 16.0;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: Padding(
          padding: EdgeInsets.fromLTRB(pad, wide ? 20 : 12, pad, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_greeting(app.user?.name), style: th.textTheme.bodySmall),
                        Text(
                          (app.user?.companyName ?? '').trim().isNotEmpty
                              ? app.user!.companyName.trim()
                              : 'Your sites',
                          style: th.textTheme.headlineSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  // On a wide window the shell already draws Go Pro in the bar
                  // above and Alerts in the rail beside this page, so drawing
                  // them here too showed the same two buttons twice.
                  if (!wide) ...[
                    if (!app.isPro)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pushNamed(context, Routes.plans),
                        icon: const Icon(Icons.workspace_premium_outlined, size: 17),
                        label: const Text('Go Pro'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Tint.onPrimary(context),
                          side: const BorderSide(color: AppColor.primary),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                      ),
                    IconButton(
                      onPressed: () => Navigator.pushNamed(context, Routes.alerts),
                      tooltip: 'Alerts',
                      icon: Badge(
                        isLabelVisible: app.unreadAlerts > 0,
                        label: Text('${app.unreadAlerts}'),
                        child: const Icon(Icons.notifications_none_rounded),
                      ),
                    ),
                  ],
                ],
              ),
              Gap.m,
              _TotalsStrip(totals: t, siteCount: app.liveSiteCount, activeCount: app.activeSiteCount),
              // The charts are worth nothing before there is a single site, and
              // an empty gauge above an empty-state message reads as a bug.
              if (app.allSites.isNotEmpty) ...[
                Gap.m,
                HomeCharts(
                  sites: app.allSites,
                  totals: t,
                  activeCount: app.activeSiteCount,
                  series: app.spendSeries,
                  days: AppState.spendWindowDays,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _greeting(String? name) {
    final h = DateTime.now().hour;
    final part = h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
    final first = (name ?? '').trim().split(' ').first;
    return first.isEmpty ? part : '$part, $first';
  }
}

class _TotalsStrip extends StatelessWidget {
  final SiteTotals totals;
  final int siteCount;
  final int activeCount;
  const _TotalsStrip({required this.totals, required this.siteCount, required this.activeCount});

  @override
  Widget build(BuildContext context) {
    final profit = totals.profitPaise;
    return SbCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      color: Tint.primary(context),
      borderColor: AppColor.primary.withValues(alpha: .22),
      child: LayoutBuilder(
        builder: (c, box) {
          final tiles = <Widget>[
            StatTile(label: 'Total invested', value: Fmt.moneyShort(totals.investedPaise), icon: Icons.south_west_rounded),
            StatTile(label: 'Total received', value: Fmt.moneyShort(totals.receivedPaise), icon: Icons.north_east_rounded),
            StatTile(
              label: profit < 0 ? 'Net outflow' : 'Net in hand',
              value: Fmt.moneyShort(profit.abs()),
              valueColor: profit < 0 ? Tint.onDanger(context) : Tint.onSuccess(context),
              icon: profit < 0 ? Icons.trending_down_rounded : Icons.trending_up_rounded,
            ),
            StatTile(
              label: 'Sites',
              value: '$siteCount',
              sub: '$activeCount active',
              icon: Icons.apartment_rounded,
            ),
          ];
          if (box.maxWidth < 420) {
            return Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Expanded(child: tiles[0]), Expanded(child: tiles[1])],
                ),
                const Divider(height: 20),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Expanded(child: tiles[2]), Expanded(child: tiles[3])],
                ),
              ],
            );
          }
          // Start-aligned, not centred: the Sites tile carries a second line, and
          // centring it lifted its label a whole line above the other three.
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final t in tiles) Expanded(child: t)],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// search + filters
// ---------------------------------------------------------------------------

class _SearchAndFilters extends StatelessWidget {
  final AppState app;
  const _SearchAndFilters({required this.app});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.sizeOf(context).width < Bp.compact ? 12.0 : 16.0;
    final counts = <String, int>{'all': app.allSites.length};
    for (final s in app.allSites) {
      counts[s.status] = (counts[s.status] ?? 0) + 1;
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: Padding(
          padding: EdgeInsets.fromLTRB(pad, 8, pad, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SearchBox(value: app.query, onChanged: app.setQuery),
              ChipRow<String>(
                padding: const EdgeInsets.symmetric(vertical: 10),
                value: app.statusFilter,
                onChanged: app.setStatusFilter,
                options: [
                  ('all', 'All (${counts['all']})'),
                  for (final s in SiteStatus.all)
                    if ((counts[s] ?? 0) > 0) (s, '${SiteStatus.label(s)} (${counts[s]})'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// the card
// ---------------------------------------------------------------------------

class SiteCard extends StatelessWidget {
  final Site site;
  final SiteTotals totals;
  const SiteCard({super.key, required this.site, required this.totals});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final tone = toneOf(site.status);
    final profit = totals.profitPaise;
    final ceiling = site.projectValuePaise > 0 ? site.projectValuePaise : site.budgetPaise;
    final burn = ceiling > 0 ? (totals.investedPaise / ceiling * 100).clamp(0, 999).toDouble() : 0.0;
    final over = ceiling > 0 && totals.investedPaise > ceiling;

    return SbCard(
      onTap: () => Navigator.pushNamed(context, Routes.siteDetail, arguments: site.id),
      onLongPress: () => siteMenu(context, site),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // name + status
          Row(
            children: [
              StatusDot(tone),
              Gap.s,
              Expanded(
                child: Text(
                  site.name,
                  style: th.textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (site.pinned)
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Icon(Icons.push_pin_rounded, size: 14, color: Tint.onPrimary(context)),
                ),
              IconButton(
                onPressed: () => siteMenu(context, site),
                icon: const Icon(Icons.more_vert_rounded, size: 18),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: 'Site options',
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Icon(Icons.place_outlined, size: 13, color: th.textTheme.bodySmall?.color),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(
                    [
                      if (site.location.isNotEmpty) site.location,
                      if (site.clientName?.trim().isNotEmpty == true) site.clientName!,
                    ].join('  •  ').ifEmpty('Location not set'),
                    style: th.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                StatusPill(tone, dense: true),
              ],
            ),
          ),
          Gap.m,
          // money
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: StatTile(
                    label: 'Invested',
                    value: Fmt.moneyShort(totals.investedPaise),
                    valueSize: 17,
                  ),
                ),
                Container(width: 1, height: 30, color: th.colorScheme.outline),
                Expanded(
                  child: StatTile(
                    label: profit < 0 ? 'Yet to recover' : 'Profit',
                    value: Fmt.moneyShort(profit.abs()),
                    valueColor: profit < 0 ? Tint.onDanger(context) : Tint.onSuccess(context),
                    valueSize: 17,
                    align: CrossAxisAlignment.center,
                  ),
                ),
                Container(width: 1, height: 30, color: th.colorScheme.outline),
                Expanded(
                  child: StatTile(
                    label: 'Contract',
                    value: site.projectValuePaise == 0 ? '—' : Fmt.moneyShort(site.projectValuePaise),
                    valueSize: 17,
                    align: CrossAxisAlignment.end,
                  ),
                ),
              ],
            ),
          ),
          Gap.m,
          if (ceiling > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MiniProgress(burn > 100 ? 100 : burn, color: over ? AppColor.danger : null),
                  const SizedBox(height: 4),
                  Text(
                    over
                        ? '${Fmt.pct(burn)} of ${site.projectValuePaise > 0 ? 'contract' : 'budget'} spent — over by ${Fmt.moneyShort(totals.investedPaise - ceiling)}'
                        : '${Fmt.pct(burn)} of ${site.projectValuePaise > 0 ? 'contract' : 'budget'} spent',
                    style: th.textTheme.labelSmall?.copyWith(color: over ? Tint.onDanger(context) : null),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Icon(Icons.event_outlined, size: 13, color: th.textTheme.labelSmall?.color),
                const SizedBox(width: 4),
                Text('Started ${Fmt.dateNum(site.startDate)}', style: th.textTheme.labelSmall),
                const Spacer(),
                Text(
                  totals.dayCount == 0
                      ? 'No days recorded'
                      : '${totals.dayCount} day${totals.dayCount == 1 ? '' : 's'} • ${totals.workerDays} worker-days',
                  style: th.textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

extension _IfEmpty on String {
  String ifEmpty(String fallback) => trim().isEmpty ? fallback : this;
}

// ---------------------------------------------------------------------------
// per-site menu — shared by the card, the detail page and the sidebar
// ---------------------------------------------------------------------------

Future<void> siteMenu(BuildContext context, Site site) async {
  final app = context.read<AppState>();
  final nextStatus = site.status == SiteStatus.active ? SiteStatus.inactive : SiteStatus.active;
  final choice = await showActionSheet<String>(
    context,
    title: site.name,
    actions: [
      const SheetAction(icon: Icons.open_in_new_rounded, label: 'Open site', value: 'open'),
      const SheetAction(icon: Icons.edit_outlined, label: 'Edit details', value: 'edit'),
      SheetAction(
        icon: nextStatus == SiteStatus.active ? Icons.play_circle_outline_rounded : Icons.pause_circle_outline_rounded,
        label: nextStatus == SiteStatus.active ? 'Mark active' : 'Mark inactive',
        note: 'The dot on the card turns ${nextStatus == SiteStatus.active ? 'green' : 'grey'}',
        value: 'status',
      ),
      if (site.status != SiteStatus.completed)
        const SheetAction(icon: Icons.verified_outlined, label: 'Mark completed', value: 'complete'),
      SheetAction(
        icon: site.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
        label: site.pinned ? 'Unpin from top' : 'Pin to top',
        value: 'pin',
      ),
      const SheetAction(icon: Icons.summarize_outlined, label: 'Reports & export', value: 'report'),
      const SheetAction(icon: Icons.delete_outline_rounded, label: 'Delete site', value: 'delete', destructive: true),
    ],
  );
  if (choice == null || !context.mounted) return;

  switch (choice) {
    case 'open':
      Navigator.pushNamed(context, Routes.siteDetail, arguments: site.id);
    case 'edit':
      final updated = await showFormSheet<Site>(
        context,
        title: 'Edit ${site.name}',
        maxWidth: 680,
        builder: (c) => SiteForm(existing: site),
      );
      if (updated != null && context.mounted) {
        await app.updateSite(updated);
        if (context.mounted) showSnack(context, 'Saved.');
      }
    case 'status':
      await app.setSiteStatus(site.id, nextStatus);
    case 'complete':
      await app.setSiteStatus(site.id, SiteStatus.completed);
      if (context.mounted) showSnack(context, '${site.name} marked completed.');
    case 'pin':
      await app.togglePin(site);
    case 'report':
      Navigator.pushNamed(context, Routes.siteReport, arguments: site.id);
    case 'delete':
      final ok = await confirm(
        context,
        title: 'Delete ${site.name}?',
        message: 'The site and its ${app.totalsFor(site.id).dayCount} recorded days move to the recycle bin. '
            'You can restore them from Settings ▸ Recycle bin.',
        yes: 'Delete',
        destructive: true,
      );
      if (ok) {
        await app.deleteSite(site.id);
        if (context.mounted) {
          showSnack(
            context,
            '${site.name} deleted.',
            action: SnackBarAction(label: 'Undo', onPressed: () => app.restoreSite(site.id)),
          );
        }
      }
  }
}
