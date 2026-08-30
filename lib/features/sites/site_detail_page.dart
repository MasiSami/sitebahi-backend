/// One site: the TOTAL card on top, then Day 1, Day 2, Day 3 … below it.
///
/// The TOTAL card is not computed here — it comes from the cached rollups on
/// `site_days`, which [DayRepo] rewrites inside the same transaction as every
/// line-item edit. So adding or editing any day updates this page's totals with
/// no extra work and no chance of drift.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'rates_section.dart';
import 'sites_page.dart' show siteMenu;

class SiteDetailPage extends StatefulWidget {
  final String siteId;
  const SiteDetailPage({super.key, required this.siteId});

  @override
  State<SiteDetailPage> createState() => _SiteDetailPageState();
}

class _SiteDetailPageState extends State<SiteDetailPage> {
  List<SiteDay> _days = const [];
  bool _loading = true;
  bool _ascending = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final days = await app.daysRepo.days(widget.siteId, ascending: _ascending);
    if (!mounted) return;
    setState(() {
      _days = days;
      _loading = false;
    });
  }

  Future<void> _reloadAll() async {
    final app = context.read<AppState>();
    await app.siteChanged(widget.siteId);
    await _load();
  }

  Future<void> _addDay() async {
    final app = context.read<AppState>();
    final choice = await showActionSheet<String>(
      context,
      title: 'Add a day',
      actions: const [
        SheetAction(icon: Icons.today_rounded, label: 'Next day', note: 'Continues from the last recorded date', value: 'next'),
        SheetAction(icon: Icons.event_rounded, label: 'Pick a date', note: 'Back-fill a day you missed', value: 'pick'),
      ],
    );
    if (choice == null || !mounted) return;

    int? date;
    if (choice == 'pick') {
      final picked = await showDatePicker(
        context: context,
        initialDate: DateTime.now(),
        firstDate: DateTime(DateTime.now().year - 8),
        lastDate: DateTime(DateTime.now().year + 3),
      );
      if (picked == null) return;
      date = dayKey(picked);
    }
    final day = await app.daysRepo.addDay(widget.siteId, dateKey: date);
    await _reloadAll();
    if (!mounted) return;
    await Navigator.pushNamed(context, Routes.siteDay, arguments: day.id);
    await _reloadAll();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final site = app.siteById(widget.siteId);
    if (site == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Site')),
        body: const EmptyState(
          icon: Icons.help_outline_rounded,
          title: 'This site is no longer here',
          message: 'It may have been deleted. Check Settings ▸ Recycle bin.',
        ),
      );
    }
    final totals = app.totalsFor(site.id);
    final tone = toneOf(site.status);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(site.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              site.location.isEmpty ? SiteStatus.label(site.status) : '${site.location} • ${SiteStatus.label(site.status)}',
              style: Theme.of(context).textTheme.labelSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Site records',
            onPressed: () async {
              await Navigator.pushNamed(context, Routes.modules, arguments: site.id);
              await _reloadAll();
            },
            icon: const Icon(Icons.folder_open_outlined),
          ),
          IconButton(
            tooltip: 'Reports & export',
            onPressed: () => Navigator.pushNamed(context, Routes.siteReport, arguments: site.id),
            icon: const Icon(Icons.summarize_outlined),
          ),
          IconButton(
            tooltip: 'Site options',
            onPressed: () => siteMenu(context, site),
            icon: const Icon(Icons.more_vert_rounded),
          ),
        ],
      ),
      body: RefreshWrap(
        onRefresh: _reloadAll,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            PageBody(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StatusPill(tone),
                  Gap.m,
                  _TotalCard(site: site, totals: totals),
                  Gap.m,
                  SbCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    onTap: () async {
                      await Navigator.pushNamed(context, Routes.modules, arguments: site.id);
                      await _reloadAll();
                    },
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: Tint.primary(context), borderRadius: R.rInput),
                          child: Icon(Icons.folder_open_rounded, size: 18, color: Tint.onPrimary(context)),
                        ),
                        Gap.m,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Site records', style: Theme.of(context).textTheme.titleSmall),
                              Text(
                                'Labour, material, machines, work items, bills, payments',
                                style: Theme.of(context).textTheme.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, size: 20, color: Tint.faint(context)),
                      ],
                    ),
                  ),
                  Gap.l,
                  // A contractor payment lands in the day ledger and may open a
                  // day that was not there before, so the list below is reloaded.
                  WorkRatesSection(siteId: site.id, siteName: site.name, onPaid: _reloadAll),
                  Gap.l,
                  SectionTitle(
                    'Daily record',
                    subtitle: _days.isEmpty
                        ? 'Nothing recorded yet'
                        : '${_days.length} day${_days.length == 1 ? '' : 's'} • tap a day to see what was spent',
                    icon: Icons.calendar_month_rounded,
                    padding: const EdgeInsets.only(bottom: 8),
                    trailing: _days.isEmpty
                        ? null
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_days.length > 1)
                                IconButton(
                                  tooltip: _ascending ? 'Newest first' : 'Day 1 first',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    setState(() => _ascending = !_ascending);
                                    _load();
                                  },
                                  icon: Icon(
                                      _ascending ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                      size: 18),
                                ),
                              IconButton(
                                tooltip: 'Remove a day',
                                visualDensity: VisualDensity.compact,
                                onPressed: _removeDayFlow,
                                icon: const Icon(Icons.playlist_remove_rounded, size: 20),
                              ),
                            ],
                          ),
                  ),
                  if (_loading)
                    const LoadingState()
                  else if (_days.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.playlist_add_rounded,
                      title: 'Day 1 is waiting',
                      message: 'Record the workers, material and expenses of a day. '
                          'The TOTAL above updates the moment you save.',
                      actionLabel: 'Add day 1',
                      onAction: _addDay,
                    )
                  else
                    for (final d in _days)
                      _DayRow(
                        day: d,
                        onTap: () async {
                          await Navigator.pushNamed(context, Routes.siteDay, arguments: d.id);
                          await _reloadAll();
                        },
                        onMenu: () => _dayMenu(d),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      // Two buttons, because a site page has two things worth starting: today's
      // record, and a rate agreed with a party. The rate button sits above the
      // day button rather than beside it so neither label has to be truncated on
      // a narrow phone.
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'rate-fab',
            onPressed: () => addRateFlow(context, siteId: site.id, siteName: site.name),
            backgroundColor: Theme.of(context).colorScheme.surface,
            foregroundColor: Tint.onPrimary(context),
            elevation: 2,
            icon: const Icon(Icons.handshake_outlined, size: 19),
            label: const Text('Work rate'),
          ),
          if (_days.isNotEmpty) ...[
            Gap.s,
            FloatingActionButton.extended(
              heroTag: 'day-fab',
              onPressed: _addDay,
              icon: const Icon(Icons.add_rounded),
              label: Text('Day ${_days.length + 1}'),
            ),
          ],
        ],
      ),
    );
  }

  /// "Remove a day" as an explicit choice, because the per-day menu is not
  /// somewhere a user thinks to look for a delete — and on a desktop there is no
  /// long-press to discover.
  Future<void> _removeDayFlow() async {
    if (_days.isEmpty) return;
    final byNumber = [..._days]..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
    final last = byNumber.last;
    final choice = await showActionSheet<String>(
      context,
      title: 'Remove a day',
      actions: [
        SheetAction(
          icon: Icons.undo_rounded,
          label: 'Remove day ${last.dayNumber}',
          note: '${Fmt.date(last.date)}'
              '${last.expensePaise > 0 ? ' • ${Fmt.money(last.expensePaise)} recorded' : ' • nothing recorded'}',
          value: 'last',
          destructive: true,
        ),
        const SheetAction(
          icon: Icons.list_alt_rounded,
          label: 'Pick which day to remove',
          note: 'Days after it are renumbered',
          value: 'pick',
        ),
        if (byNumber.any((d) => d.isEmpty))
          SheetAction(
            icon: Icons.cleaning_services_rounded,
            label: 'Remove all empty days',
            note: '${byNumber.where((d) => d.isEmpty).length} day(s) with nothing recorded',
            value: 'empty',
            destructive: true,
          ),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'last':
        await _deleteDay(last);
      case 'pick':
        final id = await showActionSheet<String>(
          context,
          title: 'Which day?',
          actions: [
            for (final d in byNumber)
              SheetAction(
                icon: Icons.event_busy_rounded,
                label: 'Day ${d.dayNumber} • ${Fmt.date(d.date)}',
                note: d.isEmpty ? 'nothing recorded' : Fmt.money(d.expensePaise),
                value: d.id,
                destructive: true,
              ),
          ],
        );
        if (id == null || !mounted) return;
        final day = byNumber.firstWhere((d) => d.id == id);
        await _deleteDay(day);
      case 'empty':
        final empties = byNumber.where((d) => d.isEmpty).toList();
        final ok = await confirm(
          context,
          title: 'Remove ${empties.length} empty day${empties.length == 1 ? '' : 's'}?',
          message: 'Only days with nothing recorded are removed. The rest are renumbered.',
          yes: 'Remove',
          destructive: true,
        );
        if (!ok || !mounted) return;
        final app = context.read<AppState>();
        for (final d in empties) {
          await app.daysRepo.deleteDay(d.id);
        }
        await _reloadAll();
        if (mounted) showSnack(context, '${empties.length} empty day(s) removed.');
    }
  }

  Future<void> _deleteDay(SiteDay d) async {
    final app = context.read<AppState>();
    final ok = await confirm(
      context,
      title: 'Remove day ${d.dayNumber}?',
      message: d.expensePaise == 0
          ? '${Fmt.date(d.date)} has nothing recorded. The remaining days are renumbered.'
          : '${Fmt.date(d.date)} • ${Fmt.money(d.expensePaise)} of expenses will be removed from the total. '
              'The remaining days are renumbered.',
      yes: 'Remove',
      destructive: true,
    );
    if (!ok) return;
    await app.daysRepo.deleteDay(d.id);
    await _reloadAll();
    if (mounted) showSnack(context, 'Day removed. Totals updated.');
  }

  Future<void> _dayMenu(SiteDay d) async {
    final app = context.read<AppState>();
    final choice = await showActionSheet<String>(
      context,
      title: 'Day ${d.dayNumber} • ${Fmt.date(d.date)}',
      actions: [
        const SheetAction(icon: Icons.open_in_new_rounded, label: 'Open day', value: 'open'),
        const SheetAction(
          icon: Icons.content_copy_rounded,
          label: 'Copy into a new day',
          note: 'Same crew and material, fresh date',
          value: 'copy',
        ),
        SheetAction(
          icon: d.locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
          label: d.locked ? 'Unlock day' : 'Lock day',
          note: d.locked ? 'Allow edits again' : 'Prevent accidental edits',
          value: 'lock',
        ),
        const SheetAction(icon: Icons.delete_outline_rounded, label: 'Delete day', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'open':
        await Navigator.pushNamed(context, Routes.siteDay, arguments: d.id);
        await _reloadAll();
      case 'copy':
        final target = await app.daysRepo.addDay(widget.siteId);
        final n = await app.daysRepo.copyEntries(fromDayId: d.id, toDayId: target.id);
        await _reloadAll();
        if (!mounted) return;
        showSnack(context, n == 0 ? 'Day ${d.dayNumber} had nothing to copy.' : '$n entries copied into a new day.');
        await Navigator.pushNamed(context, Routes.siteDay, arguments: target.id);
        await _reloadAll();
      case 'lock':
        await app.daysRepo.updateDay(d.copyWith(locked: !d.locked));
        await _load();
      case 'delete':
        await _deleteDay(d);
    }
  }
}

// ---------------------------------------------------------------------------
// TOTAL
// ---------------------------------------------------------------------------

class _TotalCard extends StatelessWidget {
  final Site site;
  final SiteTotals totals;
  const _TotalCard({required this.site, required this.totals});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final profit = totals.profitPaise;
    final contractor = totals.kind(EntryKind.contractor);
    return SbCard(
      onTap: () => Navigator.pushNamed(context, Routes.siteTotal, arguments: site.id),
      padding: const EdgeInsets.all(16),
      color: Tint.primary(context),
      borderColor: AppColor.primary.withValues(alpha: .25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.functions_rounded, size: 18, color: Tint.onPrimary(context)),
              Gap.s,
              Expanded(
                child: Text(
                  'TOTAL',
                  style: th.textTheme.titleSmall?.copyWith(letterSpacing: 1.6, color: Tint.onPrimary(context)),
                ),
              ),
              Text('${totals.dayCount} days', style: th.textTheme.labelSmall),
              const Icon(Icons.chevron_right_rounded, size: 18),
            ],
          ),
          Gap.m,
          Row(
            children: [
              Expanded(child: StatTile(label: 'Total invested', value: Fmt.money(totals.investedPaise), valueSize: 20)),
              Expanded(
                child: StatTile(
                  label: profit < 0 ? 'Yet to recover' : 'Total profit',
                  value: Fmt.money(profit.abs()),
                  valueColor: profit < 0 ? Tint.onDanger(context) : Tint.onSuccess(context),
                  valueSize: 20,
                  align: CrossAxisAlignment.end,
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          // What the invested figure above is made of. Shown only once contractor
          // money exists — on a site run with own labour the split would just
          // repeat the total back.
          if (contractor > 0) ...[
            MoneyRow(
              label: 'Paid to contractors',
              paise: contractor,
              note: 'Inside total invested',
              icon: Icons.handshake_outlined,
            ),
            MoneyRow(
              label: 'Site work & material',
              paise: totals.investedPaise - contractor,
              note: 'Labour, material, machinery, the rest',
              icon: Icons.construction_outlined,
            ),
          ],
          MoneyRow(label: 'Received from client', paise: totals.receivedPaise, icon: Icons.south_west_rounded),
          if (site.projectValuePaise > 0)
            MoneyRow(
              label: 'Still to be received',
              paise: totals.outstandingPaise,
              note: 'Contract ${Fmt.moneyShort(site.projectValuePaise)}',
              icon: Icons.hourglass_bottom_rounded,
            ),
          if (totals.unpaidPaise > 0)
            MoneyRow(
              label: 'Recorded but not paid out',
              paise: totals.unpaidPaise,
              note: 'Wages and vendor bills pending',
              icon: Icons.pending_actions_rounded,
              color: Tint.onWarning(context),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                Icon(Icons.groups_2_outlined, size: 15, color: th.textTheme.bodySmall?.color),
                Gap.s,
                Expanded(
                  child: Text('Worker-days', style: th.textTheme.bodyMedium?.copyWith(color: th.colorScheme.onSurface)),
                ),
                Text(
                  '${totals.workerDays}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: th.colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// one day row
// ---------------------------------------------------------------------------

class _DayRow extends StatelessWidget {
  final SiteDay day;
  final VoidCallback onTap;
  final VoidCallback onMenu;
  const _DayRow({required this.day, required this.onTap, required this.onMenu});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SbCard(
        onTap: onTap,
        onLongPress: onMenu,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: day.isEmpty ? th.colorScheme.surfaceContainerHighest : Tint.primary(context),
                borderRadius: R.rInput,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('DAY', style: th.textTheme.labelSmall?.copyWith(fontSize: 8, letterSpacing: 1)),
                  Text(
                    '${day.dayNumber}',
                    style: th.textTheme.titleMedium?.copyWith(
                      color: day.isEmpty ? th.textTheme.bodySmall?.color : Tint.onPrimary(context),
                      height: 1,
                    ),
                  ),
                ],
              ),
            ),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('${Fmt.dow(day.date)}, ${Fmt.date(day.date)}', style: th.textTheme.titleSmall),
                      if (day.locked)
                        Padding(
                          padding: const EdgeInsets.only(left: 5),
                          child: Icon(Icons.lock_rounded, size: 12, color: Tint.muted(context)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    day.isEmpty
                        ? 'Nothing recorded — tap to add'
                        : [
                            if (day.workerCount > 0) '${day.workerCount} workers',
                            if (day.labourPaise > 0) 'labour ${Fmt.moneyShort(day.labourPaise)}',
                            if (day.contractorPaise > 0) 'contractor ${Fmt.moneyShort(day.contractorPaise)}',
                            if (day.materialPaise > 0) 'material ${Fmt.moneyShort(day.materialPaise)}',
                            if (day.machineryPaise > 0) 'machinery ${Fmt.moneyShort(day.machineryPaise)}',
                            if (day.fuelPaise > 0) 'fuel ${Fmt.moneyShort(day.fuelPaise)}',
                            if (day.transportPaise > 0) 'transport ${Fmt.moneyShort(day.transportPaise)}',
                            if (day.managementPaise > 0) 'mgmt ${Fmt.moneyShort(day.managementPaise)}',
                            if (day.otherPaise > 0) 'other ${Fmt.moneyShort(day.otherPaise)}',
                          ].join(' • '),
                    style: th.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if ((day.workDone ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      day.workDone!.trim(),
                      style: th.textTheme.labelSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            Gap.s,
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  day.expensePaise == 0 ? '—' : Fmt.moneyShort(day.expensePaise),
                  style: th.textTheme.titleSmall?.copyWith(color: th.colorScheme.onSurface),
                ),
                if (day.receivedPaise > 0)
                  Text(
                    '+${Fmt.moneyShort(day.receivedPaise, symbol: false)}',
                    style: th.textTheme.labelSmall?.copyWith(color: Tint.onSuccess(context)),
                  )
                else
                  Text('spent', style: th.textTheme.labelSmall),
              ],
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: Tint.faint(context)),
            // A visible button, not only a long-press: on a desktop there is no
            // long-press gesture to find, and "remove this day" has to be
            // reachable with a mouse.
            IconButton(
              tooltip: 'Day options',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 34),
              onPressed: onMenu,
              icon: Icon(Icons.more_vert_rounded, size: 18, color: Tint.muted(context)),
            ),
          ],
        ),
      ),
    );
  }
}
