/// One day of a site: who worked, what was bought, what was spent, what came in.
///
/// Every save goes through [DayRepo], which recomputes this day's rollups inside
/// the same transaction — so the site TOTAL and the home grid are correct the
/// instant this screen pops.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'day_photos.dart';
import 'entry_form.dart';

const _weathers = ['Clear', 'Cloudy', 'Rain', 'Heavy rain', 'Very hot', 'Cold', 'Windy'];

class DayPage extends StatefulWidget {
  final String dayId;
  const DayPage({super.key, required this.dayId});

  @override
  State<DayPage> createState() => _DayPageState();
}

class _DayPageState extends State<DayPage> {
  SiteDay? _day;
  Map<String, List<DayEntry>> _byKind = const {};
  bool _loading = true;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final day = await app.daysRepo.day(widget.dayId);
    if (day == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final grouped = await app.daysRepo.entriesByKind(day.id);
    if (!mounted) return;
    setState(() {
      _day = day;
      _byKind = grouped;
      _loading = false;
    });
  }

  Future<void> _afterWrite() async {
    _dirty = true;
    final app = context.read<AppState>();
    await _load();
    final d = _day;
    if (d != null) await app.siteChanged(d.siteId);
  }

  // ---- entry CRUD ---------------------------------------------------------

  Future<void> _addEntry({String? kind}) async {
    final d = _day;
    if (d == null) return;
    if (d.locked) {
      showSnack(context, 'This day is locked. Unlock it to make changes.', error: true);
      return;
    }
    final app = context.read<AppState>();
    final draft = await showFormSheet<DayEntry>(
      context,
      title: 'Add to day ${d.dayNumber}',
      maxWidth: 640,
      builder: (c) => DayEntryForm(day: d, initialKind: kind ?? EntryKind.labour),
    );
    if (draft == null) return;
    if (!await _write(() => app.daysRepo.addEntry(draft))) return;
    if (mounted) showSnack(context, '${Fmt.money(draft.amountPaise)} added. Totals updated.');
  }

  /// Runs one write, reloads on success, and turns a refusal from the database
  /// into a sentence.
  ///
  /// `ux_entry_labour_day` is named here rather than left to [friendlyError]
  /// because this screen knows what that index means: one named worker cannot be
  /// marked twice on the same day. That index is what keeps the Labour ledger
  /// honest, so it must not be relaxed — but the person tapping Save deserves to
  /// be told which worker rule they hit, not the generic duplicate sentence.
  Future<bool> _write(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return false;
      final dup = e.toString().toLowerCase().contains('ux_entry_labour_day');
      showSnack(
        context,
        dup
            ? 'That worker is already marked for this day. Edit the existing row instead of adding a second one.'
            : friendlyError(e, 'Could not save that entry'),
        error: true,
      );
      return false;
    }
    await _afterWrite();
    return true;
  }

  Future<void> _editEntry(DayEntry e) async {
    final d = _day;
    if (d == null) return;
    if (d.locked) {
      showSnack(context, 'This day is locked. Unlock it to make changes.', error: true);
      return;
    }
    final app = context.read<AppState>();
    final choice = await showActionSheet<String>(
      context,
      title: e.displayTitle,
      actions: const [
        SheetAction(icon: Icons.edit_outlined, label: 'Edit this entry', value: 'edit'),
        SheetAction(icon: Icons.delete_outline_rounded, label: 'Delete entry', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    if (choice == 'edit') {
      final updated = await showFormSheet<DayEntry>(
        context,
        title: 'Edit entry',
        maxWidth: 640,
        builder: (c) => DayEntryForm(day: d, existing: e),
      );
      if (updated == null) return;
      await _write(() => app.daysRepo.updateEntry(updated));
    } else {
      final ok = await confirm(
        context,
        title: 'Delete this entry?',
        message: '${e.displayTitle} • ${Fmt.money(e.amountPaise)} will be removed from day ${d.dayNumber} '
            'and from the site total.',
        yes: 'Delete',
        destructive: true,
      );
      if (!ok) return;
      await app.daysRepo.deleteEntry(e.id);
      await _afterWrite();
      if (mounted) showSnack(context, 'Entry deleted.');
    }
  }

  // ---- day meta -----------------------------------------------------------

  Future<void> _editDay() async {
    final d = _day;
    if (d == null) return;
    final app = context.read<AppState>();
    final updated = await showFormSheet<SiteDay>(
      context,
      title: 'Day ${d.dayNumber} details',
      builder: (c) => _DayMetaForm(day: d),
    );
    if (updated == null) return;
    await app.daysRepo.updateDay(updated);
    await _afterWrite();
  }

  Future<void> _copyFromPrevious() async {
    final d = _day;
    if (d == null) return;
    final app = context.read<AppState>();
    final all = await app.daysRepo.days(d.siteId, ascending: true);
    final idx = all.indexWhere((x) => x.id == d.id);
    if (idx <= 0) {
      if (mounted) showSnack(context, 'There is no earlier day to copy from.', error: true);
      return;
    }
    final prev = all[idx - 1];
    final n = await app.daysRepo.copyEntries(fromDayId: prev.id, toDayId: d.id);
    await _afterWrite();
    if (!mounted) return;
    showSnack(context, n == 0 ? 'Day ${prev.dayNumber} had nothing to copy.' : '$n entries copied from day ${prev.dayNumber}.');
  }

  /// The whole crew in one pass. It writes the same tagged labour rows this
  /// screen writes one at a time, so on return the list and the totals are
  /// simply reloaded.
  Future<void> _markAttendance() async {
    final d = _day;
    if (d == null) return;
    if (d.locked) {
      showSnack(context, 'This day is locked. Unlock it to make changes.', error: true);
      return;
    }
    final saved = await Navigator.pushNamed(context, Routes.attendance, arguments: d.id);
    if (saved == true) await _afterWrite();
  }

  /// This day's photos and papers. Scoped to the day, so what is added here is
  /// filed against it rather than against the site at large.
  ///
  /// Gated the same way the module hub gates it — a shortcut must not hand out a
  /// paid feature the front door refuses.
  Future<void> _openDocs(SiteDay d) async {
    final app = context.read<AppState>();
    if (!app.allows('documents')) {
      showSnack(
        context,
        Entitlements.lockedCopy['documents']!,
        action: SnackBarAction(
          label: 'See plans',
          onPressed: () => Navigator.pushNamed(context, Routes.plans),
        ),
      );
      return;
    }
    await Navigator.pushNamed(context, Routes.documents,
        arguments: {'id': d.siteId, 'dayId': d.id});
  }

  Future<void> _toggleLock() async {
    final d = _day;
    if (d == null) return;
    await context.read<AppState>().daysRepo.updateDay(d.copyWith(locked: !d.locked));
    await _load();
  }

  // ---- ui -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final d = _day;
    if (_loading) {
      return const Scaffold(body: LoadingState(message: 'Opening the day…'));
    }
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Day')),
        body: const EmptyState(
          icon: Icons.help_outline_rounded,
          title: 'This day is no longer here',
          message: 'It may have been deleted from the site.',
        ),
      );
    }
    final app = context.watch<AppState>();
    final site = app.siteById(d.siteId);

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _dirty) app.refreshSites(silent: true);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Day ${d.dayNumber}'),
                  if (d.locked)
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: Icon(Icons.lock_rounded, size: 14),
                    ),
                ],
              ),
              Text(
                '${Fmt.dow(d.date)}, ${Fmt.date(d.date)}${site == null ? '' : ' • ${site.name}'}',
                style: Theme.of(context).textTheme.labelSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Mark attendance',
              onPressed: _markAttendance,
              icon: const Icon(Icons.how_to_reg_outlined),
            ),
            IconButton(tooltip: 'Day details', onPressed: _editDay, icon: const Icon(Icons.edit_calendar_outlined)),
            IconButton(
              tooltip: 'More',
              onPressed: () async {
                final c = await showActionSheet<String>(
                  context,
                  title: 'Day ${d.dayNumber}',
                  actions: [
                    const SheetAction(
                      icon: Icons.how_to_reg_outlined,
                      label: 'Mark attendance',
                      note: 'Tick the whole crew in one pass',
                      value: 'attendance',
                    ),
                    const SheetAction(
                      icon: Icons.photo_library_outlined,
                      label: 'Photos & documents of this day',
                      note: 'Attach what proves the work',
                      value: 'docs',
                    ),
                    const SheetAction(
                      icon: Icons.content_copy_rounded,
                      label: 'Copy entries from the previous day',
                      note: 'Same crew and material as yesterday',
                      value: 'copy',
                    ),
                    SheetAction(
                      icon: d.locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
                      label: d.locked ? 'Unlock this day' : 'Lock this day',
                      value: 'lock',
                    ),
                  ],
                );
                if (c == 'attendance') await _markAttendance();
                if (c == 'docs') await _openDocs(d);
                if (c == 'copy') await _copyFromPrevious();
                if (c == 'lock') await _toggleLock();
              },
              icon: const Icon(Icons.more_vert_rounded),
            ),
          ],
        ),
        body: RefreshWrap(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              PageBody(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DaySummary(day: d),
                    if ((d.workDone ?? '').trim().isNotEmpty || (d.weather ?? '').trim().isNotEmpty) ...[
                      Gap.m,
                      SbCard(
                        onTap: _editDay,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if ((d.weather ?? '').trim().isNotEmpty)
                              TagChip(d.weather!, icon: Icons.cloud_outlined),
                            if ((d.workDone ?? '').trim().isNotEmpty) ...[
                              Gap.s,
                              Text('Work done', style: Theme.of(context).textTheme.labelSmall),
                              Text(d.workDone!.trim(), style: Theme.of(context).textTheme.bodyMedium),
                            ],
                            if ((d.notes ?? '').trim().isNotEmpty) ...[
                              Gap.s,
                              Text('Notes', style: Theme.of(context).textTheme.labelSmall),
                              Text(d.notes!.trim(), style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ],
                        ),
                      ),
                    ],
                    Gap.l,
                    // Day-wise photos live here, with the day's money, because
                    // they are the same record: "this is what was done, this is
                    // what it cost".
                    DayPhotoStrip(
                      siteId: d.siteId,
                      dayId: d.id,
                      dayNumber: d.dayNumber,
                      locked: d.locked,
                    ),
                    Gap.l,
                    if (d.locked)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Container(
                          padding: const EdgeInsets.all(11),
                          decoration:
                              BoxDecoration(color: Tint.warning(context), borderRadius: R.rInput),
                          child: Row(
                            children: [
                              Icon(Icons.lock_rounded, size: 16, color: Tint.onWarning(context)),
                              Gap.s,
                              Expanded(
                                child: Text(
                                  'This day is locked so the figures cannot change by accident.',
                                  style: TextStyle(fontSize: 12.5, color: Tint.onWarning(context)),
                                ),
                              ),
                              TextButton(onPressed: _toggleLock, child: const Text('Unlock')),
                            ],
                          ),
                        ),
                      ),
                    if (_byKind.isEmpty)
                      EmptyState(
                        compact: true,
                        icon: Icons.playlist_add_rounded,
                        title: 'Nothing recorded on this day',
                        message: 'Add the workers who came, the material that arrived, machinery, fuel, '
                            'management spend — or money received from the client.',
                        actionLabel: 'Add the first entry',
                        onAction: _addEntry,
                      )
                    else
                      for (final kind in EntryKind.all)
                        if ((_byKind[kind] ?? const []).isNotEmpty)
                          _KindSection(
                            kind: kind,
                            entries: _byKind[kind]!,
                            onAdd: () => _addEntry(kind: kind),
                            onTapEntry: _editEntry,
                          ),
                    if (_byKind.isNotEmpty) ...[
                      Gap.m,
                      Text('Add something else', style: Theme.of(context).textTheme.labelMedium),
                      Gap.s,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final k in EntryKind.all)
                            if ((_byKind[k] ?? const []).isEmpty)
                              OutlinedButton.icon(
                                onPressed: () => _addEntry(kind: k),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: Text(EntryKind.shortLabel(k)),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  minimumSize: const Size(0, 36),
                                ),
                              ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        floatingActionButton: _byKind.isEmpty
            ? null
            : FloatingActionButton.extended(
                onPressed: _addEntry,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add entry'),
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _DaySummary extends StatelessWidget {
  final SiteDay day;
  const _DaySummary({required this.day});

  @override
  Widget build(BuildContext context) {
    final net = day.netPaise;
    return SbCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      color: Tint.primary(context),
      borderColor: AppColor.primary.withValues(alpha: .22),
      child: LayoutBuilder(
        builder: (c, box) {
          final tiles = <Widget>[
            StatTile(label: 'Spent today', value: Fmt.money(day.expensePaise), valueSize: 19),
            StatTile(label: 'Workers', value: '${day.workerCount}', icon: Icons.groups_2_outlined),
            StatTile(
              label: 'Received',
              value: Fmt.moneyShort(day.receivedPaise),
              valueColor: day.receivedPaise > 0 ? Tint.onSuccess(context) : null,
            ),
            StatTile(
              label: net < 0 ? 'Net out' : 'Net in',
              value: Fmt.moneyShort(net.abs()),
              valueColor: net < 0 ? Tint.onDanger(context) : Tint.onSuccess(context),
            ),
          ];
          if (box.maxWidth < 400) {
            return Column(
              children: [
                Row(children: [Expanded(child: tiles[0]), Expanded(child: tiles[1])]),
                const Divider(height: 18),
                Row(children: [Expanded(child: tiles[2]), Expanded(child: tiles[3])]),
              ],
            );
          }
          return Row(children: [for (final t in tiles) Expanded(child: t)]);
        },
      ),
    );
  }
}

class _KindSection extends StatelessWidget {
  final String kind;
  final List<DayEntry> entries;
  final VoidCallback onAdd;
  final void Function(DayEntry) onTapEntry;
  const _KindSection({required this.kind, required this.entries, required this.onAdd, required this.onTapEntry});

  static IconData iconFor(String k) => switch (k) {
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

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final total = entries.fold<int>(0, (a, e) => a + e.amountPaise);
    final income = kind == EntryKind.received;
    final heads = entries.fold<int>(0, (a, e) => a + e.people);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SbCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(iconFor(kind), size: 17, color: income ? Tint.onSuccess(context) : Tint.onPrimary(context)),
                Gap.s,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(EntryKind.label(kind), style: th.textTheme.titleSmall),
                      Text(
                        kind == EntryKind.labour && heads > 0
                            ? '$heads workers • ${entries.length} entr${entries.length == 1 ? 'y' : 'ies'}'
                            : '${entries.length} entr${entries.length == 1 ? 'y' : 'ies'}',
                        style: th.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                Text(
                  Fmt.money(total),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: income ? Tint.onSuccess(context) : th.colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                IconButton(
                  tooltip: 'Add another',
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const Divider(height: 12),
            for (final e in entries) _EntryRow(entry: e, onTap: () => onTapEntry(e)),
          ],
        ),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  final DayEntry entry;
  final VoidCallback onTap;
  const _EntryRow({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final e = entry;
    final sub = <String>[
      if (e.people > 0)
        '${e.people} × ${Fmt.money(e.ratePaise)}/head'
      else if (e.ratePaise > 0)
        '${Fmt.qty(e.qty)} ${e.unit} × ${Fmt.money(e.ratePaise)}',
      if (e.vendor?.trim().isNotEmpty == true) e.vendor!.trim(),
      if (e.billNo?.trim().isNotEmpty == true) '#${e.billNo!.trim()}',
    ];

    return InkWell(
      onTap: onTap,
      borderRadius: R.rInput,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.category.isNotEmpty && e.title.isNotEmpty ? '${e.category} — ${e.title}' : e.displayTitle,
                    style: th.textTheme.bodyMedium?.copyWith(color: th.colorScheme.onSurface),
                    maxLines: 2,
                  ),
                  if (sub.isNotEmpty) Text(sub.join('  •  '), style: th.textTheme.labelSmall),
                  if (e.remark?.trim().isNotEmpty == true)
                    Text(e.remark!.trim(), style: th.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            Gap.s,
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  Fmt.money(e.amountPaise),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: th.colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (e.kind != EntryKind.received && e.outstandingPaise > 0)
                  Text('${Fmt.moneyShort(e.outstandingPaise)} pending',
                      style: th.textTheme.labelSmall?.copyWith(color: Tint.onWarning(context))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _DayMetaForm extends StatefulWidget {
  final SiteDay day;
  const _DayMetaForm({required this.day});

  @override
  State<_DayMetaForm> createState() => _DayMetaFormState();
}

class _DayMetaFormState extends State<_DayMetaForm> {
  late final TextEditingController _work;
  late final TextEditingController _notes;
  late int _date;
  String? _weather;

  @override
  void initState() {
    super.initState();
    _work = TextEditingController(text: widget.day.workDone ?? '');
    _notes = TextEditingController(text: widget.day.notes ?? '');
    _date = widget.day.date;
    _weather = widget.day.weather;
  }

  @override
  void dispose() {
    _work.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DateField(
            label: 'Date of this day',
            value: _date,
            onChanged: (v) => setState(() => _date = v ?? _date),
          ),
          Gap.s,
          Text(
            'Changing the date re-orders the days — Day 1, Day 2, Day 3 always follow the calendar.',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          Gap.m,
          Text('Weather', style: Theme.of(context).textTheme.labelMedium),
          ChipRow<String>(
            options: [('', 'Not set'), for (final w in _weathers) (w, w)],
            value: _weather ?? '',
            onChanged: (v) => setState(() => _weather = v.isEmpty ? null : v),
          ),
          Gap.m,
          SbField(
            controller: _work,
            label: 'Work done today',
            hint: 'Second floor slab shuttering completed',
            maxLines: 3,
          ),
          Gap.m,
          SbField(controller: _notes, label: 'Notes', maxLines: 3),
          Gap.xl,
          FilledButton.icon(
            onPressed: () {
              final w = _work.text.trim();
              final n = _notes.text.trim();
              Navigator.pop(
                context,
                SiteDay(
                  id: widget.day.id,
                  siteId: widget.day.siteId,
                  dayNumber: widget.day.dayNumber,
                  date: _date,
                  weather: _weather,
                  workDone: w.isEmpty ? null : w,
                  notes: n.isEmpty ? null : n,
                  workerCount: widget.day.workerCount,
                  labourPaise: widget.day.labourPaise,
                  contractorPaise: widget.day.contractorPaise,
                  materialPaise: widget.day.materialPaise,
                  machineryPaise: widget.day.machineryPaise,
                  fuelPaise: widget.day.fuelPaise,
                  transportPaise: widget.day.transportPaise,
                  managementPaise: widget.day.managementPaise,
                  otherPaise: widget.day.otherPaise,
                  expensePaise: widget.day.expensePaise,
                  receivedPaise: widget.day.receivedPaise,
                  unpaidPaise: widget.day.unpaidPaise,
                  locked: widget.day.locked,
                  createdAt: widget.day.createdAt,
                  updatedAt: widget.day.updatedAt,
                ),
              );
            },
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('Save day details'),
          ),
        ],
      );
}
