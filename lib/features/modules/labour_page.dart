/// The crew: who is on the roll, what they cost per day, and what they are owed.
///
/// The ledger figures are not stored here — they are summed from the day entries
/// that reference a worker, so a wage recorded on Day 7 shows up against that
/// worker without anyone entering it twice.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/master_repo.dart';
import '../../ui/widgets.dart';

const _categories = ['Mason', 'Helper', 'Carpenter', 'Bar bender', 'Electrician', 'Plumber', 'Painter', 'Operator', 'Supervisor'];

class LabourPage extends StatefulWidget {
  final String siteId;
  const LabourPage({super.key, required this.siteId});

  @override
  State<LabourPage> createState() => _LabourPageState();
}

class _LabourPageState extends State<LabourPage> {
  static const _repo = LabourRepo();

  List<Labour> _crew = const [];
  Map<String, ({Labour worker, int days, int earned, int paid})> _ledger = const {};
  String _query = '';
  bool _showInactive = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final crew = await _repo.list(siteId: widget.siteId, activeOnly: !_showInactive, query: _query.trim().isEmpty ? null : _query);
    final rows = await _repo.ledger(widget.siteId);
    if (!mounted) return;
    setState(() {
      _crew = crew;
      _ledger = {for (final r in rows) r.worker.id: r};
      _loading = false;
    });
  }

  Future<void> _edit([Labour? existing]) async {
    final saved = await showFormSheet<Labour>(
      context,
      title: existing == null ? 'Add a worker' : existing.name,
      builder: (_) => _LabourForm(siteId: widget.siteId, existing: existing),
    );
    if (saved == null) return;
    await _repo.save(saved);
    await _load();
    if (mounted) showSnack(context, existing == null ? '${saved.name} added to the roll.' : 'Saved.');
  }

  /// Opens today's register, creating today's day if the site has not recorded
  /// it yet — marking attendance is the reason most people open this screen, and
  /// it should not require a detour through the day list.
  Future<void> _attendanceToday() async {
    final app = context.read<AppState>();
    final today = todayKey();
    var day = await app.daysRepo.byDate(widget.siteId, today);
    var created = false;
    if (day == null) {
      day = await app.daysRepo.addDay(widget.siteId, dateKey: today);
      created = true;
      await app.siteChanged(widget.siteId);
    }
    if (!mounted) return;
    final saved = await Navigator.pushNamed(context, Routes.attendance, arguments: day.id);
    if (saved == true) {
      await _load();
      if (mounted) await context.read<AppState>().siteChanged(widget.siteId);
    } else if (created && mounted) {
      showSnack(context, 'Day ${day.dayNumber} was added for today.');
    }
  }

  Future<void> _menu(Labour w) async {
    final l = _ledger[w.id];
    final choice = await showActionSheet<String>(
      context,
      title: w.name,
      actions: [
        const SheetAction(icon: Icons.edit_outlined, label: 'Edit details', value: 'edit'),
        if ((w.phone ?? '').trim().isNotEmpty)
          SheetAction(icon: Icons.call_outlined, label: 'Phone', note: w.phone, value: 'phone'),
        SheetAction(
          icon: w.active ? Icons.person_off_outlined : Icons.person_add_alt_rounded,
          label: w.active ? 'Mark left the site' : 'Bring back on the roll',
          note: w.active ? 'Keeps the past record, hides from the list' : null,
          value: 'active',
        ),
        SheetAction(
          icon: Icons.delete_outline_rounded,
          label: 'Remove worker',
          note: l != null && l.days > 0 ? 'Their ${l.days} recorded days stay on the site' : null,
          value: 'delete',
          destructive: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'edit':
        await _edit(w);
      case 'phone':
        showSnack(context, w.phone!);
      case 'active':
        await _repo.save(Labour(
          id: w.id,
          siteId: w.siteId,
          name: w.name,
          phone: w.phone,
          category: w.category,
          dailyRatePaise: w.dailyRatePaise,
          idProof: w.idProof,
          active: !w.active,
          notes: w.notes,
        ));
        await _load();
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Remove ${w.name}?',
          message: 'The worker goes off the roll. Wages already recorded against days stay where they are.',
          yes: 'Remove',
          destructive: true,
        );
        if (ok) {
          await _repo.softDelete(w.id);
          await _load();
          if (mounted) showSnack(context, '${w.name} removed.');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final site = context.watch<AppState>().siteById(widget.siteId);
    var earned = 0, paid = 0, days = 0;
    for (final r in _ledger.values) {
      earned += r.earned;
      paid += r.paid;
      days += r.days;
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Labour'),
            if (site != null)
              Text(site.name, style: Theme.of(context).textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [
          if (_crew.isNotEmpty)
            IconButton(
              tooltip: "Mark today's attendance",
              onPressed: _attendanceToday,
              icon: const Icon(Icons.how_to_reg_outlined),
            ),
          IconButton(
            tooltip: _showInactive ? 'Hide those who left' : 'Show those who left',
            onPressed: () {
              setState(() => _showInactive = !_showInactive);
              _load();
            },
            icon: Icon(_showInactive ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          ),
        ],
      ),
      body: RefreshWrap(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            PageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SbCard(
                    child: AutoGrid(
                      minTileWidth: 110,
                      spacing: 10,
                      children: [
                        StatTile(label: 'On the roll', value: '${_crew.where((w) => w.active).length}', valueSize: 16),
                        StatTile(label: 'Worker-days', value: '$days', valueSize: 16),
                        StatTile(label: 'Earned', value: Fmt.moneyShort(earned), valueSize: 16),
                        StatTile(
                          label: 'Still owed',
                          value: Fmt.moneyShort((earned - paid).clamp(0, earned)),
                          valueSize: 16,
                          valueColor: earned - paid > 0 ? Tint.onWarning(context) : Tint.onSuccess(context),
                        ),
                      ],
                    ),
                  ),
                  Gap.m,
                  SearchBox(
                    hint: 'Search a worker by name',
                    onChanged: (v) {
                      _query = v;
                      _load();
                    },
                  ),
                  Gap.m,
                  if (_loading)
                    const LoadingState()
                  else if (_crew.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.person_add_alt_rounded,
                      title: _query.trim().isEmpty ? 'No workers on the roll' : 'No worker by that name',
                      message: _query.trim().isEmpty
                          ? 'Add the people who work here and their daily rate. '
                              'Then a wage entry on any day can be tagged to a name.'
                          : null,
                      actionLabel: _query.trim().isEmpty ? 'Add a worker' : null,
                      onAction: _query.trim().isEmpty ? _edit : null,
                    )
                  else
                    for (final w in _crew)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _WorkerRow(
                          worker: w,
                          ledger: _ledger[w.id],
                          onTap: () => _menu(w),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _edit,
        icon: const Icon(Icons.person_add_alt_rounded),
        label: const Text('Worker'),
      ),
    );
  }
}

class _WorkerRow extends StatelessWidget {
  final Labour worker;
  final ({Labour worker, int days, int earned, int paid})? ledger;
  final VoidCallback onTap;
  const _WorkerRow({required this.worker, required this.ledger, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final owed = ledger == null ? 0 : (ledger!.earned - ledger!.paid).clamp(0, ledger!.earned);

    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Avatar(Fmt.initials(worker.name)),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(worker.name,
                          style: th.textTheme.titleSmall?.copyWith(
                            decoration: worker.active ? null : TextDecoration.lineThrough,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (!worker.active) ...[
                      const SizedBox(width: 5),
                      Text('left', style: th.textTheme.labelSmall),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    worker.category,
                    if (worker.dailyRatePaise > 0) '${Fmt.money(worker.dailyRatePaise)}/day',
                    if (ledger != null && ledger!.days > 0) '${ledger!.days} days worked',
                  ].join(' • '),
                  style: th.textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Gap.s,
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                ledger == null || ledger!.earned == 0 ? '—' : Fmt.moneyShort(ledger!.earned),
                style: th.textTheme.titleSmall?.copyWith(color: th.colorScheme.onSurface),
              ),
              Text(
                owed > 0 ? '${Fmt.moneyShort(owed, symbol: false)} due' : 'settled',
                style: th.textTheme.labelSmall?.copyWith(color: owed > 0 ? Tint.onWarning(context) : Tint.onSuccess(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _LabourForm extends StatefulWidget {
  final String siteId;
  final Labour? existing;
  const _LabourForm({required this.siteId, this.existing});

  @override
  State<_LabourForm> createState() => _LabourFormState();
}

class _LabourFormState extends State<_LabourForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _rate = TextEditingController();
  final _idProof = TextEditingController();
  final _notes = TextEditingController();
  late String _category;
  late bool _active;
  late bool _allSites;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _category = e?.category ?? 'Helper';
    _active = e?.active ?? true;
    _allSites = e != null && e.siteId == null;
    if (e != null) {
      _name.text = e.name;
      _phone.text = e.phone ?? '';
      if (e.dailyRatePaise > 0) _rate.text = Money.toRupees(e.dailyRatePaise).toStringAsFixed(0);
      _idProof.text = e.idProof ?? '';
      _notes.text = e.notes ?? '';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _rate.dispose();
    _idProof.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.pop(
      context,
      Labour(
        id: widget.existing?.id ?? newId(),
        siteId: _allSites ? null : widget.siteId,
        name: _name.text.trim(),
        phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        category: _category,
        dailyRatePaise: Money.parse(_rate.text) ?? 0,
        idProof: _idProof.text.trim().isEmpty ? null : _idProof.text.trim(),
        active: _active,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SbField(
              controller: _name,
              label: 'Name',
              icon: Icons.person_outline_rounded,
              autofocus: widget.existing == null,
              capitalization: TextCapitalization.words,
              validator: (v) => (v ?? '').trim().isEmpty ? 'A name is needed' : null,
            ),
            Gap.s,
            Text('Trade', style: Theme.of(context).textTheme.labelMedium),
            ChipRow<String>(
              options: [for (final c in _categories) (c, c)],
              value: _categories.contains(_category) ? _category : _categories.first,
              onChanged: (v) => setState(() => _category = v),
            ),
            Gap.s,
            SbField.money(
              controller: _rate,
              label: 'Daily rate',
              helper: 'Used to pre-fill a wage entry. Leave blank if it varies.',
            ),
            Gap.s,
            SbField(
              controller: _phone,
              label: 'Phone (optional)',
              icon: Icons.call_outlined,
              keyboardType: TextInputType.phone,
              capitalization: TextCapitalization.none,
            ),
            Gap.s,
            SbField(
              controller: _idProof,
              label: 'ID proof (optional)',
              hint: 'Aadhaar last 4, licence no.',
              icon: Icons.badge_outlined,
              capitalization: TextCapitalization.characters,
            ),
            Gap.s,
            SbField(
              controller: _notes,
              label: 'Notes (optional)',
              maxLines: 2,
              icon: Icons.notes_rounded,
            ),
            Gap.m,
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _allSites,
              onChanged: (v) => setState(() => _allSites = v),
              title: const Text('Works across all sites'),
              subtitle: const Text('Keep off if this person belongs to this site only'),
            ),
            if (widget.existing != null)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _active,
                onChanged: (v) => setState(() => _active = v),
                title: const Text('Still on the roll'),
              ),
            Gap.m,
            FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Add worker' : 'Save')),
          ],
        ),
      );
}
