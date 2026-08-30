/// The attendance register for one day.
///
/// Adding thirty workers one form at a time is the single most tedious thing a
/// site supervisor could be asked to do, so this screen does the whole crew in
/// one pass: tap the names who turned up, pick half day or overtime where it
/// applies, save once.
///
/// It writes the same `day_entries` rows the day screen writes — one row per
/// worker, tagged with `labour_id` — so the day total, the site TOTAL and each
/// worker's ledger all move together. Nothing here is a second set of figures.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/master_repo.dart';
import '../../ui/widgets.dart';

/// What a worker was marked as. `shift` is the multiple of their daily rate:
/// 0.5 half day, 1 full day, 1.5 a day plus overtime.
class _Mark {
  final double shift;
  final int ratePaise;
  const _Mark({required this.shift, required this.ratePaise});

  _Mark with_({double? shift, int? ratePaise}) =>
      _Mark(shift: shift ?? this.shift, ratePaise: ratePaise ?? this.ratePaise);
}

const _shifts = <(double, String)>[(0.5, '½ day'), (1, 'Full'), (1.5, 'OT')];

class AttendancePage extends StatefulWidget {
  final String dayId;
  const AttendancePage({super.key, required this.dayId});

  @override
  State<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends State<AttendancePage> {
  static const _labourRepo = LabourRepo();

  SiteDay? _day;
  List<Labour> _crew = const [];

  /// worker id -> mark. Absent workers are simply not in the map.
  final Map<String, _Mark> _marks = {};

  /// What the register looked like when it opened, so Save knows if anything
  /// actually changed.
  Map<String, _Mark> _opening = const {};

  String _query = '';
  bool _loading = true;
  bool _saving = false;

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
    final crew = await _labourRepo.list(siteId: day.siteId);
    final already = await app.daysRepo.attendance(day.id);
    if (!mounted) return;
    setState(() {
      _day = day;
      _crew = crew;
      _marks
        ..clear()
        ..addAll({
          for (final e in already.entries)
            e.key: _Mark(
              shift: e.value.qty <= 0 ? 1 : e.value.qty,
              ratePaise: e.value.ratePaise > 0
                  ? e.value.ratePaise
                  : crew.where((w) => w.id == e.key).map((w) => w.dailyRatePaise).firstOrNull ?? 0,
            ),
        });
      _opening = Map.of(_marks);
      _loading = false;
    });
  }

  // ---- derived ------------------------------------------------------------

  List<Labour> get _visible {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _crew;
    return _crew
        .where((w) =>
            w.name.toLowerCase().contains(q) ||
            w.category.toLowerCase().contains(q) ||
            (w.phone ?? '').contains(q))
        .toList();
  }

  int get _wagePaise {
    var total = 0;
    for (final w in _crew) {
      final m = _marks[w.id];
      if (m == null) continue;
      total += ((m.ratePaise > 0 ? m.ratePaise : w.dailyRatePaise) * m.shift).round();
    }
    return total;
  }

  /// Worker-days, not head count — two half days count as one.
  double get _workerDays => _marks.values.fold(0.0, (s, m) => s + m.shift);

  bool get _changed {
    if (_marks.length != _opening.length) return true;
    for (final e in _marks.entries) {
      final o = _opening[e.key];
      if (o == null || o.shift != e.value.shift || o.ratePaise != e.value.ratePaise) return true;
    }
    return false;
  }

  int _rateOf(Labour w) => _marks[w.id]?.ratePaise ?? w.dailyRatePaise;

  // ---- marking ------------------------------------------------------------

  void _toggle(Labour w) {
    setState(() {
      if (_marks.remove(w.id) != null) return;
      _marks[w.id] = _Mark(shift: 1, ratePaise: w.dailyRatePaise);
    });
  }

  void _setShift(Labour w, double shift) {
    setState(() => _marks[w.id] = (_marks[w.id] ?? _Mark(shift: shift, ratePaise: w.dailyRatePaise)).with_(shift: shift));
  }

  void _markAll(bool present) {
    setState(() {
      _marks.clear();
      if (!present) return;
      for (final w in _visible) {
        _marks[w.id] = _Mark(shift: 1, ratePaise: w.dailyRatePaise);
      }
    });
  }

  /// A worker's rate for this day only. The roll's own rate is left alone —
  /// today's overtime deal should not quietly rewrite the agreed daily rate.
  Future<void> _editRate(Labour w) async {
    final value = await showFormSheet<int>(
      context,
      title: w.name,
      builder: (_) => _RateForm(worker: w, ratePaise: _rateOf(w)),
    );
    if (value == null) return;
    setState(() {
      _marks[w.id] = (_marks[w.id] ?? const _Mark(shift: 1, ratePaise: 0)).with_(ratePaise: value);
    });
  }

  Future<void> _save() async {
    final d = _day;
    if (d == null || _saving) return;
    setState(() => _saving = true);
    final app = context.read<AppState>();
    try {
      final result = await app.daysRepo.markAttendance(
        dayId: d.id,
        marks: [
          for (final w in _crew)
            if (_marks[w.id] != null)
              (worker: w, shift: _marks[w.id]!.shift, ratePaise: _marks[w.id]!.ratePaise),
        ],
      );
      await app.siteChanged(d.siteId);
      if (!mounted) return;
      final parts = [
        if (result.added > 0) '${result.added} marked',
        if (result.changed > 0) '${result.changed} updated',
        if (result.removed > 0) '${result.removed} removed',
      ];
      showSnack(context, parts.isEmpty ? 'Nothing to save.' : '${parts.join(', ')}. Totals updated.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, friendlyError(e, 'Could not save the register'), error: true);
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_changed) return true;
    return confirm(
      context,
      title: 'Leave without saving?',
      message: 'The marks you made on this register have not been written to day ${_day?.dayNumber ?? ''} yet.',
      yes: 'Discard',
      destructive: true,
    );
  }

  // ---- build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final d = _day;
    final th = Theme.of(context);

    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text('Attendance')), body: const LoadingState());
    }
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Attendance')),
        body: const EmptyState(
          icon: Icons.link_off_rounded,
          title: 'Day not found',
          message: 'It may have been deleted. Go back and pick a day.',
        ),
      );
    }
    if (d.locked) {
      return Scaffold(
        appBar: AppBar(title: const Text('Attendance')),
        body: EmptyState(
          icon: Icons.lock_rounded,
          title: 'Day ${d.dayNumber} is locked',
          message: 'Unlock it from the day screen to change the register.',
          actionLabel: 'Go back',
          onAction: () => Navigator.pop(context),
        ),
      );
    }

    final visible = _visible;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeave();
        if (!leave) return;
        // `context` here is build's parameter, so it is the one that has to be
        // checked — not the State's.
        if (!context.mounted) return;
        Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Attendance'),
              Text('Day ${d.dayNumber} • ${Fmt.dow(d.date)}, ${Fmt.date(d.date)}',
                  style: th.textTheme.labelSmall),
            ],
          ),
          actions: [
            if (_crew.isNotEmpty)
              IconButton(
                tooltip: _marks.isEmpty ? 'Mark everyone present' : 'Clear the register',
                onPressed: () => _markAll(_marks.isEmpty),
                icon: Icon(_marks.isEmpty ? Icons.done_all_rounded : Icons.remove_done_rounded),
              ),
          ],
        ),
        body: _crew.isEmpty
            ? EmptyState(
                icon: Icons.groups_2_outlined,
                title: 'No workers on the roll',
                message: 'Add the crew under Site records ▸ Labour, then their attendance can be '
                    'marked here in one pass.',
                actionLabel: 'Go back',
                onAction: () => Navigator.pop(context),
              )
            : Column(
                children: [
                  if (_crew.length > 6)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                      child: PageBody(
                        padding: EdgeInsets.zero,
                        child: SearchBox(
                          hint: 'Find a worker by name or trade…',
                          value: _query,
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                    ),
                  Expanded(
                    child: visible.isEmpty
                        ? const EmptyState(
                            compact: true,
                            icon: Icons.search_off_rounded,
                            title: 'No worker matches that',
                            message: 'Try part of a name or a trade.',
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(0, 6, 0, 140),
                            itemCount: visible.length,
                            itemBuilder: (_, i) {
                              final w = visible[i];
                              return PageBody(
                                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                                child: _WorkerRow(
                                  worker: w,
                                  mark: _marks[w.id],
                                  ratePaise: _rateOf(w),
                                  onToggle: () => _toggle(w),
                                  onShift: (s) => _setShift(w, s),
                                  onRate: () => _editRate(w),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
        bottomNavigationBar: _crew.isEmpty ? null : _Bar(
          present: _marks.length,
          onRoll: _crew.length,
          workerDays: _workerDays,
          wagePaise: _wagePaise,
          saving: _saving,
          enabled: _changed,
          onSave: _save,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// one worker
// ---------------------------------------------------------------------------

class _WorkerRow extends StatelessWidget {
  final Labour worker;
  final _Mark? mark;
  final int ratePaise;
  final VoidCallback onToggle;
  final ValueChanged<double> onShift;
  final VoidCallback onRate;

  const _WorkerRow({
    required this.worker,
    required this.mark,
    required this.ratePaise,
    required this.onToggle,
    required this.onShift,
    required this.onRate,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final present = mark != null;
    final wage = present ? (ratePaise * mark!.shift).round() : 0;

    return SbCard(
      onTap: onToggle,
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      color: present ? Tint.success(context) : null,
      borderColor: present ? AppColor.success.withValues(alpha: .3) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Check(present: present),
              Gap.m,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(worker.name, style: th.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 1),
                    Text(
                      ratePaise == 0
                          ? '${worker.category} • no rate set'
                          : '${worker.category} • ${Fmt.money(ratePaise)}/day',
                      style: th.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Gap.s,
              // The wage doubles as the rate button — the number you want to
              // change is the number you tap.
              InkWell(
                onTap: onRate,
                borderRadius: R.rInput,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        present ? Fmt.money(wage) : '—',
                        style: th.textTheme.titleSmall?.copyWith(
                          color: present ? Tint.onSuccess(context) : th.textTheme.bodySmall?.color,
                        ),
                      ),
                      Text(present ? 'tap to change rate' : 'absent', style: th.textTheme.labelSmall),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (present) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                for (final (value, label) in _shifts)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _Seg(
                      label: label,
                      selected: mark!.shift == value,
                      onTap: () => onShift(value),
                    ),
                  ),
                const Spacer(),
                if (ratePaise == 0)
                  TextButton.icon(
                    onPressed: onRate,
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
                    icon: const Icon(Icons.currency_rupee_rounded, size: 14),
                    label: const Text('Set rate'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Check extends StatelessWidget {
  final bool present;
  const _Check({required this.present});

  @override
  Widget build(BuildContext context) => Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          // White on [AppColor.success] is 3.30:1; successDeep takes it to 4.55:1.
          color: present ? AppColor.successDeep : Theme.of(context).colorScheme.surfaceContainerHighest,
          shape: BoxShape.circle,
        ),
        child: Icon(
          present ? Icons.check_rounded : Icons.remove_rounded,
          size: 18,
          color: present ? Colors.white : Tint.muted(context),
        ),
      );
}

/// A small three-way selector. Deliberately not [SegmentedButton]: three of
/// these sit inside a list row on a 360 px phone, so they have to be tiny and
/// still be a comfortable tap target.
class _Seg extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Seg({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: R.rInput,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColor.primaryDeep : th.colorScheme.surface,
          borderRadius: R.rInput,
          border: Border.all(color: selected ? AppColor.primaryDeep : th.colorScheme.outline),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : th.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// running total + save
// ---------------------------------------------------------------------------

class _Bar extends StatelessWidget {
  final int present;
  final int onRoll;
  final double workerDays;
  final int wagePaise;
  final bool saving;
  final bool enabled;
  final VoidCallback onSave;

  const _Bar({
    required this.present,
    required this.onRoll,
    required this.workerDays,
    required this.wagePaise,
    required this.saving,
    required this.enabled,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final days = workerDays == workerDays.roundToDouble()
        ? workerDays.toStringAsFixed(0)
        : workerDays.toStringAsFixed(1);
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: PageBody(
        padding: EdgeInsets.zero,
        child: SbCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      label: 'Present',
                      value: '$present of $onRoll',
                      sub: '$days worker-day${days == '1' ? '' : 's'}',
                    ),
                  ),
                  Expanded(
                    child: StatTile(
                      label: 'Wages for the day',
                      value: Fmt.money(wagePaise),
                      valueColor: Tint.onSuccess(context),
                      align: CrossAxisAlignment.end,
                    ),
                  ),
                ],
              ),
              Gap.m,
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: saving || !enabled ? null : onSave,
                  icon: saving
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save_rounded, size: 18),
                  label: Text(saving
                      ? 'Saving…'
                      : enabled
                          ? 'Save register'
                          : 'Nothing changed'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// rate for today
// ---------------------------------------------------------------------------

class _RateForm extends StatefulWidget {
  final Labour worker;
  final int ratePaise;
  const _RateForm({required this.worker, required this.ratePaise});

  @override
  State<_RateForm> createState() => _RateFormState();
}

class _RateFormState extends State<_RateForm> {
  late final _c = TextEditingController(
    text: widget.ratePaise == 0 ? '' : Money.toRupees(widget.ratePaise).toStringAsFixed(0),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = Money.parse(_c.text);
    if (v == null || v < 0) {
      showSnack(context, 'Enter the rate for a full day.', error: true);
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SbField.money(
            controller: _c,
            label: 'Rate for a full day',
            helper: widget.worker.dailyRatePaise == 0
                ? 'This worker has no rate on the roll yet.'
                : 'On the roll: ${Fmt.money(widget.worker.dailyRatePaise)}/day. Changing it here '
                    'applies to this day only.',
            autofocus: true,
            action: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          Gap.l,
          Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              ),
              Gap.m,
              Expanded(child: FilledButton(onPressed: _submit, child: const Text('Use this rate'))),
            ],
          ),
        ],
      );
}
