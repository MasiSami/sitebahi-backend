/// The BOQ: what was promised, and how much of it is actually built.
///
/// Progress is weighted by value, not by counting items. Ten percent of the
/// excavation and ten percent of the finishing are not the same ten percent, so
/// each item carries a planned value and the site percentage is earned-over-
/// planned across all of them.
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

const _units = ['sqm', 'cum', 'm', 'nos', 'kg', 'ton', 'bag', 'rmt', 'lot'];

class WorkItemsPage extends StatefulWidget {
  final String siteId;
  const WorkItemsPage({super.key, required this.siteId});

  @override
  State<WorkItemsPage> createState() => _WorkItemsPageState();
}

class _WorkItemsPageState extends State<WorkItemsPage> {
  static const _repo = WorkItemRepo();

  List<WorkItem> _items = const [];
  ({double percent, int planned, int earned}) _progress = (percent: 0, planned: 0, earned: 0);
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await _repo.list(widget.siteId);
    final progress = await _repo.progress(widget.siteId);
    if (!mounted) return;
    setState(() {
      _items = items;
      _progress = progress;
      _loading = false;
    });
  }

  Future<void> _edit([WorkItem? existing]) async {
    final saved = await showFormSheet<WorkItem>(
      context,
      title: existing == null ? 'Add a work item' : existing.name,
      builder: (_) => _WorkItemForm(
        siteId: widget.siteId,
        existing: existing,
        nextOrder: _items.isEmpty ? 0 : _items.map((e) => e.sortOrder).reduce((a, b) => a > b ? a : b) + 1,
      ),
    );
    if (saved == null) return;
    await _repo.save(saved);
    await _refreshEverywhere();
    if (mounted) showSnack(context, existing == null ? '${saved.name} added.' : 'Saved.');
  }

  /// Progress lives on the site row too — the home card shows it — so the site
  /// cache has to be told, not just this screen.
  Future<void> _refreshEverywhere() async {
    final app = context.read<AppState>();
    await app.siteChanged(widget.siteId);
    await _load();
  }

  Future<void> _setDone(WorkItem w) async {
    final done = await showFormSheet<double>(
      context,
      title: 'Quantity done — ${w.name}',
      builder: (_) => _DoneForm(item: w),
    );
    if (done == null) return;
    await _repo.setDone(w.id, done);
    await _refreshEverywhere();
  }

  Future<void> _menu(WorkItem w) async {
    final choice = await showActionSheet<String>(
      context,
      title: w.name,
      actions: [
        SheetAction(
          icon: Icons.playlist_add_check_rounded,
          label: 'Update quantity done',
          note: '${Fmt.qty(w.doneQty)} of ${Fmt.qty(w.qty)} ${w.unit}',
          value: 'done',
        ),
        const SheetAction(icon: Icons.edit_outlined, label: 'Edit item', value: 'edit'),
        const SheetAction(icon: Icons.delete_outline_rounded, label: 'Remove item', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'done':
        await _setDone(w);
      case 'edit':
        await _edit(w);
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Remove ${w.name}?',
          message: 'The site progress percentage is recalculated without it.',
          yes: 'Remove',
          destructive: true,
        );
        if (ok) {
          await _repo.softDelete(w.id);
          await _refreshEverywhere();
          if (mounted) showSnack(context, 'Removed. Progress updated.');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final site = context.watch<AppState>().siteById(widget.siteId);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Work Items'),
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
                    color: Tint.primary(context),
                    borderColor: AppColor.primary.withValues(alpha: .25),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('Progress by value', style: Theme.of(context).textTheme.titleSmall),
                            ),
                            Text(
                              Fmt.pct(_progress.percent),
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Tint.onPrimary(context)),
                            ),
                          ],
                        ),
                        Gap.s,
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (_progress.percent / 100).clamp(0.0, 1.0),
                            minHeight: 7,
                            backgroundColor: Colors.white.withValues(alpha: .55),
                            valueColor: const AlwaysStoppedAnimation(AppColor.primary),
                          ),
                        ),
                        Gap.s,
                        Text(
                          _progress.planned == 0
                              ? 'Add work items with a quantity and a rate to see a weighted percentage.'
                              : '${Fmt.moneyShort(_progress.earned)} earned of ${Fmt.moneyShort(_progress.planned)} planned',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Gap.m,
                  if (_loading)
                    const LoadingState()
                  else if (_items.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.checklist_rounded,
                      title: 'No work items yet',
                      message: 'Break the contract into items — excavation, PCC, slab, plaster — '
                          'each with its quantity and rate. Progress and RA bills both read from here.',
                      actionLabel: 'Add the first item',
                      onAction: _edit,
                    )
                  else
                    for (final w in _items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _WorkRow(item: w, onTap: () => _menu(w), onQuick: () => _setDone(w)),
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
        label: const Text('Work item'),
      ),
    );
  }
}

class _WorkRow extends StatelessWidget {
  final WorkItem item;
  final VoidCallback onTap;
  final VoidCallback onQuick;
  const _WorkRow({required this.item, required this.onTap, required this.onQuick});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final pct = item.percent;
    final done = pct >= 99.95;

    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(item.name, style: th.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
              Gap.s,
              Text(
                Fmt.pct(pct),
                style: th.textTheme.titleSmall?.copyWith(color: done ? Tint.onSuccess(context) : Tint.onPrimary(context)),
              ),
              IconButton(
                tooltip: 'Update quantity done',
                visualDensity: VisualDensity.compact,
                onPressed: onQuick,
                icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: (pct / 100).clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: th.colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation(done ? AppColor.success : AppColor.primary),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${Fmt.qty(item.doneQty)} of ${Fmt.qty(item.qty)} ${item.unit}'
                  '${item.ratePaise > 0 ? ' @ ${Fmt.money(item.ratePaise)}' : ''}',
                  style: th.textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${Fmt.moneyShort(item.earnedPaise)} of ${Fmt.moneyShort(item.weightPaise)}',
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

class _WorkItemForm extends StatefulWidget {
  final String siteId;
  final WorkItem? existing;
  final int nextOrder;
  const _WorkItemForm({required this.siteId, this.existing, required this.nextOrder});

  @override
  State<_WorkItemForm> createState() => _WorkItemFormState();
}

class _WorkItemFormState extends State<_WorkItemForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _qty = TextEditingController();
  final _rate = TextEditingController();
  final _done = TextEditingController();
  late String _unit;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _unit = e?.unit ?? 'sqm';
    if (e != null) {
      _name.text = e.name;
      if (e.qty != 0) _qty.text = Fmt.qty(e.qty);
      if (e.ratePaise > 0) _rate.text = Money.toRupees(e.ratePaise).toStringAsFixed(0);
      if (e.doneQty != 0) _done.text = Fmt.qty(e.doneQty);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _rate.dispose();
    _done.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final e = widget.existing;
    Navigator.pop(
      context,
      WorkItem(
        id: e?.id ?? newId(),
        siteId: widget.siteId,
        name: _name.text.trim(),
        unit: _unit,
        qty: double.tryParse(_qty.text.trim()) ?? 0,
        doneQty: double.tryParse(_done.text.trim()) ?? 0,
        ratePaise: Money.parse(_rate.text) ?? 0,
        plannedValuePaise: e?.plannedValuePaise ?? 0,
        sortOrder: e?.sortOrder ?? widget.nextOrder,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final qty = double.tryParse(_qty.text.trim()) ?? 0;
    final rate = Money.parse(_rate.text) ?? 0;
    final value = (qty * rate).round();

    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SbField(
            controller: _name,
            label: 'Work item',
            hint: 'RCC slab casting, first floor',
            icon: Icons.checklist_rounded,
            autofocus: widget.existing == null,
            capitalization: TextCapitalization.sentences,
            validator: (v) => (v ?? '').trim().isEmpty ? 'A description is needed' : null,
          ),
          Gap.s,
          Row(
            children: [
              Expanded(
                child: SbField.number(
                  controller: _qty,
                  label: 'Quantity',
                  suffixText: _unit,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Gap.s,
              Expanded(
                child: SbDropdown<String>(
                  label: 'Unit',
                  value: _unit,
                  items: [for (final u in _units) (u, u)],
                  onChanged: (v) => setState(() => _unit = v ?? 'sqm'),
                ),
              ),
            ],
          ),
          Gap.s,
          SbField.money(
            controller: _rate,
            label: 'Rate per $_unit',
            onChanged: (_) => setState(() {}),
          ),
          Gap.s,
          SbField.number(
            controller: _done,
            label: 'Quantity already done',
            suffixText: _unit,
            helper: 'Leave 0 if work has not started',
          ),
          if (value > 0) ...[
            Gap.m,
            SbCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              color: Tint.primary(context),
              child: MoneyRow(label: 'Value of this item', paise: value, bold: true),
            ),
          ],
          Gap.m,
          FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Add item' : 'Save')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _DoneForm extends StatefulWidget {
  final WorkItem item;
  const _DoneForm({required this.item});

  @override
  State<_DoneForm> createState() => _DoneFormState();
}

class _DoneFormState extends State<_DoneForm> {
  late final _c = TextEditingController(text: Fmt.qty(widget.item.doneQty));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = double.tryParse(_c.text.trim());
    if (v == null || v < 0) {
      showSnack(context, 'Enter the total quantity finished so far.', error: true);
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.item;
    final typed = double.tryParse(_c.text.trim()) ?? 0;
    final over = w.qty > 0 && typed > w.qty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Planned: ${Fmt.qty(w.qty)} ${w.unit}', style: Theme.of(context).textTheme.bodySmall),
        Gap.m,
        SbField.number(
          controller: _c,
          label: 'Total done so far',
          suffixText: w.unit,
          autofocus: true,
          helper: 'The running total, not what was done today',
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
        Gap.s,
        // Quick jumps — faster than typing on a phone at a site.
        ChipRow<int>(
          options: const [(25, '25%'), (50, '50%'), (75, '75%'), (100, 'All done')],
          value: -1,
          onChanged: (pct) {
            if (w.qty <= 0) return;
            _c.text = Fmt.qty(w.qty * pct / 100);
            setState(() {});
          },
        ),
        if (over) ...[
          Gap.s,
          Text(
            'That is more than the planned quantity. Progress caps at 100%, '
            'so record extra work as its own item.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Tint.onWarning(context)),
          ),
        ],
        Gap.m,
        FilledButton(onPressed: _submit, child: const Text('Update')),
      ],
    );
  }
}
