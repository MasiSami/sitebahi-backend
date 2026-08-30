/// The measurement book — the arithmetic behind every claimed quantity.
///
/// Nos × L × B × H, minus deductions, per shape. The result is computed by
/// [MeasurementRepo.compute] on save rather than trusted from the form, so a
/// stored entry and a recomputed one can never disagree. Totals are grouped by
/// unit because m² and m³ cannot be added.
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

class MeasurementsPage extends StatefulWidget {
  final String siteId;
  const MeasurementsPage({super.key, required this.siteId});

  @override
  State<MeasurementsPage> createState() => _MeasurementsPageState();
}

class _MeasurementsPageState extends State<MeasurementsPage> {
  static const _repo = MeasurementRepo();
  static const _work = WorkItemRepo();

  List<Measurement> _rows = const [];
  List<WorkItem> _items = const [];
  String? _filterItem;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _repo.list(widget.siteId, workItemId: _filterItem, limit: 500);
    final items = await _work.list(widget.siteId);
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _items = items;
      _loading = false;
    });
  }

  Future<void> _edit([Measurement? existing]) async {
    final saved = await showFormSheet<Measurement>(
      context,
      title: existing == null ? 'New measurement' : 'Edit measurement',
      builder: (_) => _MeasurementForm(siteId: widget.siteId, items: _items, existing: existing),
    );
    if (saved == null) return;
    await _repo.save(saved);
    await _load();
    if (mounted) showSnack(context, 'Measurement saved.');
  }

  Future<void> _menu(Measurement m) async {
    final choice = await showActionSheet<String>(
      context,
      title: m.label.trim().isEmpty ? MeasurementRepo.shapeLabel(m.shape) : m.label,
      actions: const [
        SheetAction(icon: Icons.edit_outlined, label: 'Edit', value: 'edit'),
        SheetAction(icon: Icons.content_copy_rounded, label: 'Duplicate', note: 'Same figures, today’s date', value: 'copy'),
        SheetAction(icon: Icons.delete_outline_rounded, label: 'Delete', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'edit':
        await _edit(m);
      case 'copy':
        await _repo.save(Measurement(
          id: newId(),
          siteId: m.siteId,
          siteDayId: null,
          workItemId: m.workItemId,
          label: m.label,
          shape: m.shape,
          nos: m.nos,
          length: m.length,
          width: m.width,
          height: m.height,
          deduction: m.deduction,
          unit: m.unit,
          date: todayKey(),
          notes: m.notes,
        ));
        await _load();
        if (mounted) showSnack(context, 'Duplicated into today.');
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Delete this measurement?',
          message: '${Fmt.qty(m.result)} ${m.unit} comes off the total.',
          yes: 'Delete',
          destructive: true,
        );
        if (ok) {
          await _repo.softDelete(m.id);
          await _load();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final site = context.watch<AppState>().siteById(widget.siteId);

    // m² and m³ are different things; keep them apart.
    final byUnit = <String, double>{};
    for (final m in _rows) {
      byUnit[m.unit] = (byUnit[m.unit] ?? 0) + m.result;
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Measurement Book'),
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
                    child: byUnit.isEmpty
                        ? Text('No measurements recorded yet.', style: Theme.of(context).textTheme.bodySmall)
                        : AutoGrid(
                            minTileWidth: 110,
                            spacing: 10,
                            children: [
                              StatTile(label: 'Entries', value: '${_rows.length}', valueSize: 16),
                              for (final e in byUnit.entries)
                                StatTile(label: 'Total ${e.key}', value: Fmt.qty(e.value), valueSize: 16),
                            ],
                          ),
                  ),
                  if (_items.isNotEmpty) ...[
                    Gap.m,
                    Text('Filter by work item', style: Theme.of(context).textTheme.labelMedium),
                    ChipRow<String>(
                      options: [
                        ('', 'Everything'),
                        for (final w in _items) (w.id, w.name),
                      ],
                      value: _filterItem ?? '',
                      onChanged: (v) {
                        setState(() => _filterItem = v.isEmpty ? null : v);
                        _load();
                      },
                    ),
                  ],
                  Gap.m,
                  if (_loading)
                    const LoadingState()
                  else if (_rows.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.straighten_rounded,
                      title: 'Nothing measured yet',
                      message: 'Record the actual dimensions on site. Every entry keeps its '
                          'Nos × L × B × H, so a client can check the arithmetic.',
                      actionLabel: 'Add a measurement',
                      onAction: _edit,
                    )
                  else
                    for (final m in _rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _MeasureRow(
                          entry: m,
                          workItem: _items.where((w) => w.id == m.workItemId).firstOrNull,
                          onTap: () => _menu(m),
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
        icon: const Icon(Icons.add_rounded),
        label: const Text('Measure'),
      ),
    );
  }
}

class _MeasureRow extends StatelessWidget {
  final Measurement entry;
  final WorkItem? workItem;
  final VoidCallback onTap;
  const _MeasureRow({required this.entry, required this.workItem, required this.onTap});

  /// The working, spelled out — this is the whole point of a measurement book.
  String get _working {
    final parts = <String>[];
    if (entry.nos != 1) parts.add(Fmt.qty(entry.nos));
    switch (entry.shape) {
      case 'linear':
        parts.add(Fmt.qty(entry.length));
      case 'square':
        parts.addAll([Fmt.qty(entry.length), Fmt.qty(entry.length)]);
      case 'circle':
        parts.add('π × ${Fmt.qty(entry.length)}²');
      case 'triangle':
        parts.addAll(['½', Fmt.qty(entry.length), Fmt.qty(entry.width)]);
      case 'trapezoid':
        parts.addAll(['½', '(${Fmt.qty(entry.length)} + ${Fmt.qty(entry.width)})', Fmt.qty(entry.height)]);
      case 'cylinder':
        parts.addAll(['π × ${Fmt.qty(entry.length)}²', Fmt.qty(entry.height)]);
      case 'rect':
        parts.addAll([Fmt.qty(entry.length), Fmt.qty(entry.width)]);
      default:
        parts.addAll([Fmt.qty(entry.length), Fmt.qty(entry.width), Fmt.qty(entry.height)]);
    }
    final base = parts.join(' × ');
    return entry.deduction != 0 ? '$base − ${Fmt.qty(entry.deduction)}' : base;
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.label.trim().isEmpty ? MeasurementRepo.shapeLabel(entry.shape) : entry.label.trim(),
                  style: th.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(_working, style: th.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  [
                    Fmt.date(entry.date),
                    if (workItem != null) workItem!.name,
                  ].join(' • '),
                  style: th.textTheme.labelSmall,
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
                Fmt.qty(entry.result),
                style: th.textTheme.titleSmall?.copyWith(color: th.colorScheme.onSurface),
              ),
              Text(entry.unit, style: th.textTheme.labelSmall),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _MeasurementForm extends StatefulWidget {
  final String siteId;
  final List<WorkItem> items;
  final Measurement? existing;
  const _MeasurementForm({required this.siteId, required this.items, this.existing});

  @override
  State<_MeasurementForm> createState() => _MeasurementFormState();
}

class _MeasurementFormState extends State<_MeasurementForm> {
  final _label = TextEditingController();
  final _nos = TextEditingController(text: '1');
  final _length = TextEditingController();
  final _width = TextEditingController();
  final _height = TextEditingController();
  final _deduction = TextEditingController();
  final _notes = TextEditingController();

  late String _shape;
  String? _workItemId;
  late int _date;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _shape = e?.shape ?? 'cuboid';
    _workItemId = e?.workItemId;
    _date = e?.date ?? todayKey();
    if (e != null) {
      _label.text = e.label;
      _nos.text = Fmt.qty(e.nos);
      if (e.length != 0) _length.text = Fmt.qty(e.length);
      if (e.width != 0) _width.text = Fmt.qty(e.width);
      if (e.height != 0) _height.text = Fmt.qty(e.height);
      if (e.deduction != 0) _deduction.text = Fmt.qty(e.deduction);
      _notes.text = e.notes ?? '';
    }
  }

  @override
  void dispose() {
    _label.dispose();
    _nos.dispose();
    _length.dispose();
    _width.dispose();
    _height.dispose();
    _deduction.dispose();
    _notes.dispose();
    super.dispose();
  }

  double get _n => double.tryParse(_nos.text.trim()) ?? 1;
  double get _l => double.tryParse(_length.text.trim()) ?? 0;
  double get _w => double.tryParse(_width.text.trim()) ?? 0;
  double get _h => double.tryParse(_height.text.trim()) ?? 0;
  double get _d => double.tryParse(_deduction.text.trim()) ?? 0;

  double get _result => MeasurementRepo.compute(
        shape: _shape,
        nos: _n,
        length: _l,
        width: _w,
        height: _h,
        deduction: _d,
      );

  /// Which boxes this shape actually uses — showing a width field for a running
  /// length is how wrong numbers get typed.
  bool get _needsWidth => const {'rect', 'triangle', 'trapezoid', 'cuboid'}.contains(_shape);
  bool get _needsHeight => const {'trapezoid', 'cuboid', 'cylinder'}.contains(_shape);
  String get _lengthLabel => switch (_shape) {
        'circle' || 'cylinder' => 'Radius',
        'triangle' => 'Base',
        'trapezoid' => 'Side a',
        'linear' => 'Length',
        _ => 'Length',
      };
  String get _widthLabel => switch (_shape) {
        'triangle' => 'Height of triangle',
        'trapezoid' => 'Side b',
        _ => 'Width',
      };

  void _save() {
    if (_result == 0) {
      showSnack(context, 'Enter the dimensions first.', error: true);
      return;
    }
    Navigator.pop(
      context,
      Measurement(
        id: widget.existing?.id ?? newId(),
        siteId: widget.siteId,
        siteDayId: widget.existing?.siteDayId,
        workItemId: _workItemId,
        label: _label.text.trim(),
        shape: _shape,
        nos: _n == 0 ? 1 : _n,
        length: _l,
        width: _w,
        height: _h,
        deduction: _d,
        unit: MeasurementRepo.unitFor(_shape),
        date: _date,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unit = MeasurementRepo.unitFor(_shape);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SbField(
          controller: _label,
          label: 'What is being measured',
          hint: 'Ground floor slab, grid A–D',
          icon: Icons.label_outline_rounded,
          autofocus: widget.existing == null,
        ),
        Gap.s,
        SbDropdown<String>(
          label: 'Shape',
          value: _shape,
          items: [for (final s in MeasurementRepo.shapes) (s, MeasurementRepo.shapeLabel(s))],
          onChanged: (v) => setState(() => _shape = v ?? 'cuboid'),
          icon: Icons.category_outlined,
        ),
        Gap.s,
        Row(
          children: [
            Expanded(
              child: SbField.number(
                controller: _nos,
                label: 'Nos',
                onChanged: (_) => setState(() {}),
              ),
            ),
            Gap.s,
            Expanded(
              flex: 2,
              child: SbField.number(
                controller: _length,
                label: _lengthLabel,
                suffixText: 'm',
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        if (_needsWidth || _needsHeight) ...[
          Gap.s,
          Row(
            children: [
              if (_needsWidth)
                Expanded(
                  child: SbField.number(
                    controller: _width,
                    label: _widthLabel,
                    suffixText: 'm',
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              if (_needsWidth && _needsHeight) Gap.s,
              if (_needsHeight)
                Expanded(
                  child: SbField.number(
                    controller: _height,
                    label: _shape == 'cylinder' ? 'Height' : 'Depth / height',
                    suffixText: 'm',
                    onChanged: (_) => setState(() {}),
                  ),
                ),
            ],
          ),
        ],
        Gap.s,
        SbField.number(
          controller: _deduction,
          label: 'Deduction',
          suffixText: unit,
          helper: 'Openings, voids — taken off the result',
          onChanged: (_) => setState(() {}),
        ),
        Gap.s,
        DateField(label: 'Date measured', value: _date, onChanged: (v) => setState(() => _date = v ?? todayKey())),
        if (widget.items.isNotEmpty) ...[
          Gap.s,
          SbDropdown<String>(
            label: 'Against work item (optional)',
            value: _workItemId ?? '',
            items: [
              ('', 'Not linked'),
              for (final w in widget.items) (w.id, w.name),
            ],
            onChanged: (v) => setState(() => _workItemId = (v == null || v.isEmpty) ? null : v),
            icon: Icons.checklist_rounded,
            helper: 'Links this quantity to the BOQ item it claims against',
          ),
        ],
        Gap.s,
        SbField(controller: _notes, label: 'Notes (optional)', maxLines: 2, icon: Icons.notes_rounded),
        Gap.m,
        SbCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          color: Tint.primary(context),
          child: Row(
            children: [
              Expanded(child: Text('Result', style: Theme.of(context).textTheme.titleSmall)),
              Text(
                '${Fmt.qty(_result)} $unit',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Tint.onPrimary(context)),
              ),
            ],
          ),
        ),
        Gap.m,
        FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Save measurement' : 'Save')),
      ],
    );
  }
}
