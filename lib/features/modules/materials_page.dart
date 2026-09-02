/// Materials on site, and the stock movement behind each one.
///
/// Stock is never typed in directly — it moves. Every in/out/adjust is a row in
/// `inventory_txns` and the balance on the item is updated in the same
/// transaction, so the number on screen always has a trail behind it.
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

const _units = ['nos', 'kg', 'bag', 'ton', 'm', 'sqm', 'cum', 'brass', 'litre', 'box', 'roll', 'set'];
const _cats = ['Cement', 'Steel', 'Aggregate', 'Sand', 'Bricks', 'Tiles', 'Paint', 'Plumbing', 'Electrical', 'Hardware', 'General'];

class MaterialsPage extends StatefulWidget {
  final String siteId;
  const MaterialsPage({super.key, required this.siteId});

  @override
  State<MaterialsPage> createState() => _MaterialsPageState();
}

class _MaterialsPageState extends State<MaterialsPage> {
  static const _repo = MaterialRepo();

  List<MaterialItem> _items = const [];
  String _query = '';
  bool _lowOnly = false;
  bool _loading = true;
  int _value = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await _repo.list(
      siteId: widget.siteId,
      query: _query.trim().isEmpty ? null : _query,
      lowStockOnly: _lowOnly,
    );
    final value = await _repo.stockValue(siteId: widget.siteId);
    if (!mounted) return;
    setState(() {
      _items = items;
      _value = value;
      _loading = false;
    });
  }

  Future<void> _edit([MaterialItem? existing]) async {
    final saved = await showFormSheet<MaterialItem>(
      context,
      title: existing == null ? 'Add a material' : existing.name,
      builder: (_) => _MaterialForm(siteId: widget.siteId, existing: existing),
    );
    if (saved == null) return;
    await _repo.save(saved);
    await _load();
    if (mounted) showSnack(context, existing == null ? '${saved.name} added.' : 'Saved.');
  }

  Future<void> _move(MaterialItem m, String type) async {
    final done = await showFormSheet<bool>(
      context,
      title: switch (type) {
        'in' => 'Stock in — ${m.name}',
        'out' => 'Issued — ${m.name}',
        _ => 'Correct stock — ${m.name}',
      },
      builder: (_) => _MoveForm(item: m, type: type, siteId: widget.siteId),
    );
    if (done == true) await _load();
  }

  Future<void> _menu(MaterialItem m) async {
    final choice = await showActionSheet<String>(
      context,
      title: '${m.name} • ${Fmt.qty(m.stockQty)} ${m.unit} in stock',
      actions: const [
        SheetAction(icon: Icons.south_west_rounded, label: 'Stock in', note: 'Material received on site', value: 'in'),
        SheetAction(icon: Icons.north_east_rounded, label: 'Issue out', note: 'Consumed or moved away', value: 'out'),
        SheetAction(icon: Icons.tune_rounded, label: 'Correct the stock', note: 'After a physical count', value: 'adjust'),
        SheetAction(icon: Icons.history_rounded, label: 'Movement history', value: 'history'),
        SheetAction(icon: Icons.edit_outlined, label: 'Edit item', value: 'edit'),
        SheetAction(icon: Icons.delete_outline_rounded, label: 'Remove item', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'in':
      case 'out':
      case 'adjust':
        await _move(m, choice);
      case 'history':
        await _history(m);
      case 'edit':
        await _edit(m);
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Remove ${m.name}?',
          message: m.stockQty > 0
              ? '${Fmt.qty(m.stockQty)} ${m.unit} is still shown in stock. The movement history is kept.'
              : 'The movement history is kept.',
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

  Future<void> _history(MaterialItem m) async {
    final rows = await _repo.txns(m.id);
    if (!mounted) return;
    await showFormSheet<void>(
      context,
      title: '${m.name} — movement',
      builder: (_) => rows.isEmpty
          ? const EmptyState(
              compact: true,
              icon: Icons.history_rounded,
              title: 'No movement yet',
              message: 'Stock in what arrived, or issue out what was used.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in rows) _TxnRow(row: r, unit: m.unit),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final site = context.watch<AppState>().siteById(widget.siteId);
    final low = _items.where((m) => m.lowStock).length;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Materials & Stock'),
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
                        StatTile(label: 'Items', value: '${_items.length}', valueSize: 16),
                        StatTile(label: 'Stock value', value: Fmt.moneyShort(_value), valueSize: 16),
                        StatTile(
                          label: 'Low on stock',
                          value: '$low',
                          valueSize: 16,
                          valueColor: low > 0 ? Tint.onDanger(context) : Tint.onSuccess(context),
                        ),
                      ],
                    ),
                  ),
                  Gap.m,
                  SearchBox(
                    hint: 'Search a material',
                    onChanged: (v) {
                      _query = v;
                      _load();
                    },
                  ),
                  Gap.s,
                  ChipRow<bool>(
                    options: const [(false, 'Everything'), (true, 'Only low on stock')],
                    value: _lowOnly,
                    onChanged: (v) {
                      setState(() => _lowOnly = v);
                      _load();
                    },
                  ),
                  Gap.s,
                  if (_loading)
                    const LoadingState()
                  else if (_items.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.inventory_2_outlined,
                      title: _lowOnly
                          ? 'Nothing is running low'
                          : (_query.trim().isEmpty ? 'No materials listed' : 'No material by that name'),
                      message: _lowOnly || _query.trim().isNotEmpty
                          ? null
                          : 'List what you buy for this site — cement, steel, sand. '
                              'Set a minimum and the app warns you before you run out.',
                      actionLabel: _lowOnly || _query.trim().isNotEmpty ? null : 'Add a material',
                      onAction: _lowOnly || _query.trim().isNotEmpty ? null : _edit,
                    )
                  else
                    for (final m in _items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _MaterialRow(item: m, onTap: () => _menu(m)),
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
        label: const Text('Material'),
      ),
    );
  }
}

class _MaterialRow extends StatelessWidget {
  final MaterialItem item;
  final VoidCallback onTap;
  const _MaterialRow({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final low = item.lowStock;

    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      borderColor: low ? AppColor.danger.withValues(alpha: .35) : null,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: low ? Tint.danger(context) : Tint.primary(context),
              borderRadius: R.rInput,
            ),
            child: Icon(
              low ? Icons.warning_amber_rounded : Icons.inventory_2_outlined,
              size: 19,
              color: low ? AppColor.danger : Tint.onPrimary(context),
            ),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: th.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  [
                    item.category,
                    if (item.ratePaise > 0) '${Fmt.money(item.ratePaise)}/${item.unit}',
                    if (item.minQty > 0) 'min ${Fmt.qty(item.minQty)}',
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
                '${Fmt.qty(item.stockQty)} ${item.unit}',
                style: th.textTheme.titleSmall?.copyWith(color: low ? Tint.onDanger(context) : th.colorScheme.onSurface),
              ),
              Text(
                item.stockValuePaise > 0 ? Fmt.moneyShort(item.stockValuePaise) : 'in stock',
                style: th.textTheme.labelSmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TxnRow extends StatelessWidget {
  final Map<String, Object?> row;
  final String unit;
  const _TxnRow({required this.row, required this.unit});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final type = asStr(row['type'], 'in');
    final qty = asDouble(row['qty']);
    final amount = asInt(row['amount_paise']);
    final inward = type == 'in';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(
            switch (type) {
              'in' => Icons.south_west_rounded,
              'out' => Icons.north_east_rounded,
              _ => Icons.tune_rounded,
            },
            size: 16,
            color: inward ? Tint.onSuccess(context) : (type == 'out' ? Tint.onWarning(context) : Tint.muted(context)),
          ),
          Gap.s,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  switch (type) {
                    'in' => 'Received',
                    'out' => 'Issued',
                    _ => 'Corrected',
                  },
                  style: th.textTheme.bodyMedium,
                ),
                Text(
                  [
                    Fmt.date(asInt(row['date'])),
                    if ((row['ref'] as String? ?? '').isNotEmpty) row['ref'] as String,
                    if ((row['remark'] as String? ?? '').isNotEmpty) row['remark'] as String,
                  ].join(' • '),
                  style: th.textTheme.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${inward ? '+' : (type == 'out' ? '−' : '')}${Fmt.qty(qty)} $unit',
                style: th.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (amount > 0) Text(Fmt.moneyShort(amount), style: th.textTheme.labelSmall),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _MaterialForm extends StatefulWidget {
  final String siteId;
  final MaterialItem? existing;
  const _MaterialForm({required this.siteId, this.existing});

  @override
  State<_MaterialForm> createState() => _MaterialFormState();
}

class _MaterialFormState extends State<_MaterialForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _rate = TextEditingController();
  final _opening = TextEditingController();
  final _min = TextEditingController();
  final _hsn = TextEditingController();
  late String _category;
  late String _unit;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _category = e?.category ?? 'General';
    _unit = e?.unit ?? 'nos';
    if (e != null) {
      _name.text = e.name;
      if (e.ratePaise > 0) _rate.text = Money.toRupees(e.ratePaise).toStringAsFixed(0);
      if (e.openingQty != 0) _opening.text = Fmt.qty(e.openingQty);
      if (e.minQty != 0) _min.text = Fmt.qty(e.minQty);
      _hsn.text = e.hsn ?? '';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _rate.dispose();
    _min.dispose();
    _opening.dispose();
    _hsn.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final e = widget.existing;
    final opening = double.tryParse(_opening.text.trim()) ?? 0;
    Navigator.pop(
      context,
      MaterialItem(
        id: e?.id ?? newId(),
        siteId: widget.siteId,
        name: _name.text.trim(),
        category: _category,
        unit: _unit,
        ratePaise: Money.parse(_rate.text) ?? 0,
        openingQty: opening,
        // A new item starts at its opening quantity; an existing one keeps the
        // balance the movement history produced — editing must not silently
        // rewrite stock. Use "Correct the stock" for that.
        stockQty: _isNew ? opening : e!.stockQty,
        minQty: double.tryParse(_min.text.trim()) ?? 0,
        hsn: _hsn.text.trim().isEmpty ? null : _hsn.text.trim(),
        notes: e?.notes,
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
              label: 'Material',
              hint: 'Cement OPC 53 grade',
              icon: Icons.inventory_2_outlined,
              autofocus: _isNew,
              capitalization: TextCapitalization.words,
              validator: (v) => (v ?? '').trim().isEmpty ? 'A name is needed' : null,
            ),
            Gap.s,
            Text('Category', style: Theme.of(context).textTheme.labelMedium),
            ChipRow<String>(
              options: [for (final c in _cats) (c, c)],
              value: _cats.contains(_category) ? _category : _cats.last,
              onChanged: (v) => setState(() => _category = v),
            ),
            Gap.s,
            SbDropdown<String>(
              label: 'Unit',
              value: _unit,
              items: [for (final u in _units) (u, u)],
              onChanged: (v) => setState(() => _unit = v ?? 'nos'),
              icon: Icons.straighten_rounded,
            ),
            Gap.s,
            SbField.money(controller: _rate, label: 'Rate per $_unit'),
            Gap.s,
            Row(
              children: [
                Expanded(
                  child: SbField.number(
                    controller: _opening,
                    label: 'Opening stock',
                    suffixText: _unit,
                    enabled: _isNew,
                    helper: _isNew ? null : 'Use "Correct the stock"',
                  ),
                ),
                Gap.s,
                Expanded(
                  child: SbField.number(
                    controller: _min,
                    label: 'Warn below',
                    suffixText: _unit,
                    helper: 'Blank = no warning',
                  ),
                ),
              ],
            ),
            Gap.s,
            SbField(
              controller: _hsn,
              label: 'HSN code (optional)',
              icon: Icons.qr_code_rounded,
              capitalization: TextCapitalization.characters,
            ),
            Gap.m,
            FilledButton(onPressed: _save, child: Text(_isNew ? 'Add material' : 'Save')),
          ],
        ),
      );
}

// ---------------------------------------------------------------------------

class _MoveForm extends StatefulWidget {
  final MaterialItem item;
  final String type; // in | out | adjust
  final String siteId;
  const _MoveForm({required this.item, required this.type, required this.siteId});

  @override
  State<_MoveForm> createState() => _MoveFormState();
}

class _MoveFormState extends State<_MoveForm> {
  static const _repo = MaterialRepo();

  final _form = GlobalKey<FormState>();
  final _qty = TextEditingController();
  final _rate = TextEditingController();
  final _ref = TextEditingController();
  final _remark = TextEditingController();
  int _date = todayKey();
  bool _saving = false;

  bool get _isAdjust => widget.type == 'adjust';

  @override
  void initState() {
    super.initState();
    if (widget.item.ratePaise > 0 && widget.type == 'in') {
      _rate.text = Money.toRupees(widget.item.ratePaise).toStringAsFixed(0);
    }
    if (_isAdjust) _qty.text = Fmt.qty(widget.item.stockQty);
  }

  @override
  void dispose() {
    _qty.dispose();
    _rate.dispose();
    _ref.dispose();
    _remark.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false) || _saving) return;
    final typed = double.tryParse(_qty.text.trim()) ?? 0;

    if (_isAdjust) {
      // A correction states the counted balance; the movement is the difference.
      final delta = typed - widget.item.stockQty;
      if (delta == 0) {
        showSnack(context, 'That is the same as the current stock.');
        return;
      }
      setState(() => _saving = true);
      try {
        await _repo.move(
          materialId: widget.item.id,
          type: 'adjust',
          qty: delta,
          ratePaise: widget.item.ratePaise,
          siteId: widget.siteId,
          date: _date,
          ref: _ref.text.trim().isEmpty ? null : _ref.text.trim(),
          remark: _remark.text.trim().isEmpty ? 'Physical count' : _remark.text.trim(),
        );
      } catch (_) {
        if (mounted) {
          setState(() => _saving = false);
          showSnack(context, 'That correction was not saved. Try again.', error: true);
        }
        return;
      }
    } else {
      if (typed <= 0) {
        showSnack(context, 'Enter a quantity.', error: true);
        return;
      }
      if (widget.type == 'out' && typed > widget.item.stockQty) {
        final ok = await confirm(
          context,
          title: 'Issue more than the stock?',
          message: 'Only ${Fmt.qty(widget.item.stockQty)} ${widget.item.unit} is shown in stock. '
              'Recording ${Fmt.qty(typed)} will leave a negative balance.',
          yes: 'Record anyway',
        );
        if (!ok || !mounted) return;
      }
      setState(() => _saving = true);
      // Guarded like the correction above: a throw here left this sheet spinning
      // with no message, and the only way out was to kill the app.
      try {
        await _repo.move(
          materialId: widget.item.id,
          type: widget.type,
          qty: typed,
          ratePaise: Money.parse(_rate.text) ?? widget.item.ratePaise,
          siteId: widget.siteId,
          date: _date,
          ref: _ref.text.trim().isEmpty ? null : _ref.text.trim(),
          remark: _remark.text.trim().isEmpty ? null : _remark.text.trim(),
        );
      } catch (_) {
        if (mounted) {
          setState(() => _saving = false);
          showSnack(context, 'That entry was not saved. Try again.', error: true);
        }
        return;
      }
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.item.unit;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'In stock now: ${Fmt.qty(widget.item.stockQty)} $unit',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Gap.m,
          SbField.number(
            controller: _qty,
            label: _isAdjust ? 'Counted quantity' : (widget.type == 'in' ? 'Quantity received' : 'Quantity issued'),
            suffixText: unit,
            autofocus: true,
            helper: _isAdjust ? 'The stock is set to this figure' : null,
            validator: (v) => (double.tryParse((v ?? '').trim()) == null) ? 'Enter a number' : null,
          ),
          if (!_isAdjust) ...[
            Gap.s,
            SbField.money(controller: _rate, label: 'Rate per $unit'),
          ],
          Gap.s,
          DateField(label: 'Date', value: _date, onChanged: (v) => setState(() => _date = v ?? todayKey())),
          Gap.s,
          SbField(
            controller: _ref,
            label: widget.type == 'in' ? 'Bill / challan no.' : 'Reference (optional)',
            icon: Icons.receipt_outlined,
            capitalization: TextCapitalization.characters,
          ),
          Gap.s,
          SbField(controller: _remark, label: 'Remark (optional)', icon: Icons.notes_rounded, maxLines: 2),
          Gap.m,
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Record'),
          ),
        ],
      ),
    );
  }
}
