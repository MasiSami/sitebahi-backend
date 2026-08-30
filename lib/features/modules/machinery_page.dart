/// Machines on site — owned or hired — with running hours and fuel.
///
/// Hours and fuel are not stored on the machine. They are summed from the day
/// entries tagged to it, so the usage figures here and the Machinery report can
/// never disagree.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/master_repo.dart';
import '../../ui/widgets.dart';

const _types = ['JCB', 'Excavator', 'Mixer', 'Crane', 'Tractor', 'Roller', 'Vibrator', 'Pump', 'Generator', 'Truck', 'Other'];

class MachineryPage extends StatefulWidget {
  final String siteId;
  const MachineryPage({super.key, required this.siteId});

  @override
  State<MachineryPage> createState() => _MachineryPageState();
}

class _MachineryPageState extends State<MachineryPage> {
  static const _repo = MachineRepo();

  List<Machine> _machines = const [];
  Map<String, ({Machine machine, double hours, int cost, double fuelLitres, int fuelCost})> _usage = const {};
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await _repo.list(siteId: widget.siteId, activeOnly: false, query: _query.trim().isEmpty ? null : _query);
    final rows = await _repo.usage(widget.siteId);
    if (!mounted) return;
    setState(() {
      _machines = list;
      _usage = {for (final r in rows) r.machine.id: r};
      _loading = false;
    });
  }

  Future<void> _edit([Machine? existing]) async {
    final saved = await showFormSheet<Machine>(
      context,
      title: existing == null ? 'Add a machine' : existing.name,
      builder: (_) => _MachineForm(siteId: widget.siteId, existing: existing),
    );
    if (saved == null) return;
    await _repo.save(saved);
    await _load();
    if (mounted) showSnack(context, existing == null ? '${saved.name} added.' : 'Saved.');
  }

  Future<void> _menu(Machine m) async {
    final choice = await showActionSheet<String>(
      context,
      title: m.name,
      actions: [
        const SheetAction(icon: Icons.edit_outlined, label: 'Edit details', value: 'edit'),
        SheetAction(
          icon: m.active ? Icons.pause_circle_outline_rounded : Icons.play_circle_outline_rounded,
          label: m.active ? 'Mark off site' : 'Back on site',
          value: 'active',
        ),
        const SheetAction(icon: Icons.delete_outline_rounded, label: 'Remove machine', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'edit':
        await _edit(m);
      case 'active':
        await _repo.save(Machine(
          id: m.id,
          siteId: m.siteId,
          name: m.name,
          type: m.type,
          regNo: m.regNo,
          owned: m.owned,
          hourlyRatePaise: m.hourlyRatePaise,
          operator: m.operator,
          active: !m.active,
        ));
        await _load();
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Remove ${m.name}?',
          message: 'Hours and fuel already recorded against days stay where they are.',
          yes: 'Remove',
          destructive: true,
        );
        if (ok) {
          await _repo.softDelete(m.id);
          await _load();
          if (mounted) showSnack(context, '${m.name} removed.');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final site = context.watch<AppState>().siteById(widget.siteId);
    var hours = 0.0, cost = 0, fuelCost = 0;
    var litres = 0.0;
    for (final u in _usage.values) {
      hours += u.hours;
      cost += u.cost;
      litres += u.fuelLitres;
      fuelCost += u.fuelCost;
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Machinery & Fuel'),
            if (site != null)
              Text(site.name, style: Theme.of(context).textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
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
                        StatTile(label: 'Machines', value: '${_machines.length}', valueSize: 16),
                        StatTile(label: 'Hours run', value: Fmt.qty(hours), valueSize: 16),
                        StatTile(label: 'Machine cost', value: Fmt.moneyShort(cost), valueSize: 16),
                        StatTile(
                          label: 'Fuel',
                          value: Fmt.moneyShort(fuelCost),
                          sub: litres > 0 ? '${Fmt.qty(litres)} litres' : null,
                          valueSize: 16,
                        ),
                      ],
                    ),
                  ),
                  Gap.m,
                  SearchBox(
                    hint: 'Search a machine',
                    onChanged: (v) {
                      _query = v;
                      _load();
                    },
                  ),
                  Gap.m,
                  if (_loading)
                    const LoadingState()
                  else if (_machines.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.agriculture_outlined,
                      title: _query.trim().isEmpty ? 'No machines listed' : 'No machine by that name',
                      message: _query.trim().isEmpty
                          ? 'List the JCB, mixer or crane on this site. Then an hours or fuel '
                              'entry on any day can be tagged to it.'
                          : null,
                      actionLabel: _query.trim().isEmpty ? 'Add a machine' : null,
                      onAction: _query.trim().isEmpty ? _edit : null,
                    )
                  else
                    for (final m in _machines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _MachineRow(machine: m, usage: _usage[m.id], onTap: () => _menu(m)),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _edit,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Machine'),
      ),
    );
  }
}

class _MachineRow extends StatelessWidget {
  final Machine machine;
  final ({Machine machine, double hours, int cost, double fuelLitres, int fuelCost})? usage;
  final VoidCallback onTap;
  const _MachineRow({required this.machine, required this.usage, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final total = (usage?.cost ?? 0) + (usage?.fuelCost ?? 0);

    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: machine.active ? Tint.primary(context) : th.colorScheme.surfaceContainerHighest,
              borderRadius: R.rInput,
            ),
            child: Icon(
              Icons.agriculture_rounded,
              size: 20,
              color: machine.active ? Tint.onPrimary(context) : Tint.muted(context),
            ),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(machine.name, style: th.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: machine.owned ? Tint.success(context) : Tint.info(context),
                        borderRadius: R.rChip,
                      ),
                      child: Text(
                        machine.owned ? 'own' : 'hired',
                        style: th.textTheme.labelSmall?.copyWith(
                          color: machine.owned ? Tint.onSuccess(context) : Tint.onInfo(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    machine.type,
                    if ((machine.regNo ?? '').trim().isNotEmpty) machine.regNo!.trim(),
                    if (machine.hourlyRatePaise > 0) '${Fmt.money(machine.hourlyRatePaise)}/hr',
                    if ((machine.operator ?? '').trim().isNotEmpty) machine.operator!.trim(),
                    if (!machine.active) 'off site',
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
                total == 0 ? '—' : Fmt.moneyShort(total),
                style: th.textTheme.titleSmall?.copyWith(color: th.colorScheme.onSurface),
              ),
              Text(
                usage == null || usage!.hours == 0 ? 'no hours' : '${Fmt.qty(usage!.hours)} hrs',
                style: th.textTheme.labelSmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _MachineForm extends StatefulWidget {
  final String siteId;
  final Machine? existing;
  const _MachineForm({required this.siteId, this.existing});

  @override
  State<_MachineForm> createState() => _MachineFormState();
}

class _MachineFormState extends State<_MachineForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _reg = TextEditingController();
  final _rate = TextEditingController();
  final _operator = TextEditingController();
  late String _type;
  late bool _owned;
  late bool _active;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = e?.type ?? 'Other';
    _owned = e?.owned ?? false;
    _active = e?.active ?? true;
    if (e != null) {
      _name.text = e.name;
      _reg.text = e.regNo ?? '';
      if (e.hourlyRatePaise > 0) _rate.text = Money.toRupees(e.hourlyRatePaise).toStringAsFixed(0);
      _operator.text = e.operator ?? '';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _reg.dispose();
    _rate.dispose();
    _operator.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.pop(
      context,
      Machine(
        id: widget.existing?.id ?? newId(),
        siteId: widget.siteId,
        name: _name.text.trim(),
        type: _type,
        regNo: _reg.text.trim().isEmpty ? null : _reg.text.trim(),
        owned: _owned,
        hourlyRatePaise: Money.parse(_rate.text) ?? 0,
        operator: _operator.text.trim().isEmpty ? null : _operator.text.trim(),
        active: _active,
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
              label: 'Machine',
              hint: 'JCB 3DX',
              icon: Icons.agriculture_outlined,
              autofocus: widget.existing == null,
              capitalization: TextCapitalization.words,
              validator: (v) => (v ?? '').trim().isEmpty ? 'A name is needed' : null,
            ),
            Gap.s,
            Text('Type', style: Theme.of(context).textTheme.labelMedium),
            ChipRow<String>(
              options: [for (final t in _types) (t, t)],
              value: _types.contains(_type) ? _type : _types.last,
              onChanged: (v) => setState(() => _type = v),
            ),
            Gap.s,
            ChipRow<bool>(
              options: const [(false, 'Hired'), (true, 'Owned')],
              value: _owned,
              onChanged: (v) => setState(() => _owned = v),
            ),
            Gap.s,
            SbField.money(
              controller: _rate,
              label: 'Rate per hour',
              helper: _owned ? 'Running cost you charge to the site' : 'What the owner charges',
            ),
            Gap.s,
            SbField(
              controller: _reg,
              label: 'Registration no. (optional)',
              icon: Icons.confirmation_number_outlined,
              capitalization: TextCapitalization.characters,
            ),
            Gap.s,
            SbField(
              controller: _operator,
              label: 'Operator (optional)',
              icon: Icons.person_outline_rounded,
              capitalization: TextCapitalization.words,
            ),
            if (widget.existing != null)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _active,
                onChanged: (v) => setState(() => _active = v),
                title: const Text('Currently on site'),
              ),
            Gap.m,
            FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Add machine' : 'Save')),
          ],
        ),
      );
}
