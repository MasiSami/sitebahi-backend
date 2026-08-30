/// Running account bills.
///
/// Gross this bill, less what was already billed, less deductions and retention,
/// plus tax. The net is computed by [RaBill.computeNet] — the same function the
/// repo uses — so the figure on the form and the figure in the database are the
/// same arithmetic, not two implementations that might drift.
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

const _billStatuses = ['draft', 'submitted', 'approved', 'paid'];

String _statusLabel(String s) => switch (s) {
      'draft' => 'Draft',
      'submitted' => 'Submitted',
      'approved' => 'Approved',
      'paid' => 'Paid',
      _ => s,
    };

Color _statusColor(BuildContext context, String s) => switch (s) {
      'draft' => Tint.muted(context),
      'submitted' => AppColor.info,
      'approved' => AppColor.warning,
      'paid' => AppColor.success,
      _ => Tint.muted(context),
    };

class BillingPage extends StatefulWidget {
  final String siteId;
  const BillingPage({super.key, required this.siteId});

  @override
  State<BillingPage> createState() => _BillingPageState();
}

class _BillingPageState extends State<BillingPage> {
  static const _repo = BillingRepo();
  static const _work = WorkItemRepo();

  List<RaBill> _bills = const [];
  ({int billed, int received, int outstanding}) _summary = (billed: 0, received: 0, outstanding: 0);
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bills = await _repo.bills(widget.siteId);
    final summary = await _repo.summary(widget.siteId);
    if (!mounted) return;
    setState(() {
      _bills = bills;
      _summary = summary;
      _loading = false;
    });
  }

  Future<void> _edit([RaBill? existing]) async {
    final items = await _work.list(widget.siteId);
    final lines = existing == null ? <RaBillItem>[] : await _repo.items(existing.id);
    final number = existing?.number ?? await _repo.nextNumber(widget.siteId);
    if (!mounted) return;

    // Everything billed before this one — the "previous" figure on an RA bill.
    final previous = _bills
        .where((b) => existing == null || b.id != existing.id)
        .fold<int>(0, (s, b) => s + b.grossPaise);

    final result = await showFormSheet<({RaBill bill, List<RaBillItem> lines})>(
      context,
      title: existing == null ? 'RA Bill $number' : 'Bill ${existing.number}',
      builder: (_) => _BillForm(
        siteId: widget.siteId,
        number: number,
        existing: existing,
        lines: lines,
        workItems: items,
        previousBilled: previous,
      ),
    );
    if (result == null) return;
    await _repo.save(result.bill, result.lines);
    await _load();
    if (mounted) showSnack(context, existing == null ? 'Bill $number raised.' : 'Bill saved.');
  }

  Future<void> _menu(RaBill b) async {
    final choice = await showActionSheet<String>(
      context,
      title: 'Bill ${b.number} • ${Fmt.money(b.netPaise)}',
      actions: [
        const SheetAction(icon: Icons.visibility_outlined, label: 'View the working', value: 'view'),
        const SheetAction(icon: Icons.edit_outlined, label: 'Edit bill', value: 'edit'),
        SheetAction(
          icon: Icons.flag_outlined,
          label: 'Change status',
          note: 'Now ${_statusLabel(b.status)}',
          value: 'status',
        ),
        if (b.outstandingPaise > 0)
          SheetAction(
            icon: Icons.south_west_rounded,
            label: 'Record a receipt',
            note: '${Fmt.money(b.outstandingPaise)} still outstanding',
            value: 'pay',
          ),
        const SheetAction(icon: Icons.delete_outline_rounded, label: 'Delete bill', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'view':
        await _view(b);
      case 'edit':
        await _edit(b);
      case 'status':
        final s = await showActionSheet<String>(
          context,
          title: 'Status of bill ${b.number}',
          actions: [
            for (final s in _billStatuses)
              SheetAction(
                icon: s == b.status ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                label: _statusLabel(s),
                value: s,
              ),
          ],
        );
        if (s != null) {
          await _repo.setStatus(b.id, s);
          await _load();
        }
      case 'pay':
        if (!mounted) return;
        await Navigator.pushNamed(context, Routes.payments, arguments: widget.siteId);
        await _load();
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Delete bill ${b.number}?',
          message: b.receivedPaise > 0
              ? '${Fmt.money(b.receivedPaise)} has already been received against it. Those receipts stay recorded.'
              : 'The bill and its line items are removed.',
          yes: 'Delete',
          destructive: true,
        );
        if (ok) {
          await _repo.softDelete(b.id);
          await _load();
        }
    }
  }

  Future<void> _view(RaBill b) async {
    final lines = await _repo.items(b.id);
    if (!mounted) return;
    await showFormSheet<void>(
      context,
      title: 'Bill ${b.number}',
      builder: (_) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (lines.isNotEmpty) ...[
            SectionTitle('Line items', padding: const EdgeInsets.only(bottom: 6)),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.description, style: Theme.of(context).textTheme.bodyMedium),
                          Text('${Fmt.qty(l.qty)} ${l.unit} @ ${Fmt.money(l.ratePaise)}',
                              style: Theme.of(context).textTheme.labelSmall),
                        ],
                      ),
                    ),
                    Text(Fmt.money(l.amountPaise), style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
            const Divider(height: 20),
          ],
          MoneyRow(label: 'Gross value of work', paise: b.grossPaise),
          if (b.previousPaise > 0) MoneyRow(label: 'Less already billed', paise: b.previousPaise, negative: true),
          if (b.deductionPaise > 0) MoneyRow(label: 'Less deductions', paise: b.deductionPaise, negative: true),
          if (b.retentionPaise > 0)
            MoneyRow(
              label: 'Less retention',
              paise: b.retentionPaise,
              note: '${Fmt.qty(b.retentionPercent)}%',
              negative: true,
            ),
          if (b.taxPaise > 0)
            MoneyRow(label: 'Add tax', paise: b.taxPaise, note: '${Fmt.qty(b.taxPercent)}%'),
          const Divider(height: 20),
          MoneyRow(label: 'Net payable', paise: b.netPaise, bold: true),
          MoneyRow(label: 'Received', paise: b.receivedPaise, color: Tint.onSuccess(context)),
          MoneyRow(
            label: 'Outstanding',
            paise: b.outstandingPaise,
            bold: true,
            color: b.outstandingPaise > 0 ? Tint.onWarning(context) : Tint.onSuccess(context),
          ),
          if ((b.notes ?? '').trim().isNotEmpty) ...[
            Gap.m,
            Text(b.notes!.trim(), style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final site = context.watch<AppState>().siteById(widget.siteId);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('RA Bills'),
            if (site != null)
              Text(site.name, style: Theme.of(context).textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Payments',
            onPressed: () async {
              await Navigator.pushNamed(context, Routes.payments, arguments: widget.siteId);
              await _load();
            },
            icon: const Icon(Icons.account_balance_wallet_outlined),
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
                        StatTile(label: 'Bills', value: '${_bills.length}', valueSize: 16),
                        StatTile(label: 'Billed', value: Fmt.moneyShort(_summary.billed), valueSize: 16),
                        StatTile(
                          label: 'Received',
                          value: Fmt.moneyShort(_summary.received),
                          valueSize: 16,
                          valueColor: Tint.onSuccess(context),
                        ),
                        StatTile(
                          label: 'Outstanding',
                          value: Fmt.moneyShort(_summary.outstanding),
                          valueSize: 16,
                          valueColor: _summary.outstanding > 0 ? Tint.onWarning(context) : Tint.onSuccess(context),
                        ),
                      ],
                    ),
                  ),
                  Gap.m,
                  if (_loading)
                    const LoadingState()
                  else if (_bills.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.receipt_long_outlined,
                      title: 'No bills raised yet',
                      message: 'An RA bill claims the work done so far, less what was already '
                          'billed, less retention. Fill it from your work items in one tap.',
                      actionLabel: 'Raise the first bill',
                      onAction: _edit,
                    )
                  else
                    for (final b in _bills)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _BillRow(bill: b, onTap: () => _menu(b)),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _edit,
        icon: const Icon(Icons.post_add_rounded),
        label: const Text('RA Bill'),
      ),
    );
  }
}

class _BillRow extends StatelessWidget {
  final RaBill bill;
  final VoidCallback onTap;
  const _BillRow({required this.bill, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final c = _statusColor(context, bill.status);
    final ink = Tint.inkOf(context, c);

    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: R.rInput),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('BILL', style: th.textTheme.labelSmall?.copyWith(fontSize: 8, letterSpacing: 1)),
                Text(
                  bill.number.replaceAll(RegExp(r'[^0-9]'), ''),
                  style: th.textTheme.titleMedium?.copyWith(color: ink, height: 1),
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
                    Flexible(child: Text(bill.number, style: th.textTheme.titleSmall)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: R.rChip),
                      child: Text(_statusLabel(bill.status), style: th.textTheme.labelSmall?.copyWith(color: ink)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    Fmt.date(bill.date),
                    if (bill.fromDate != null && bill.toDate != null)
                      '${Fmt.dateNum(bill.fromDate!)}–${Fmt.dateNum(bill.toDate!)}',
                    if (bill.retentionPaise > 0) 'retention ${Fmt.moneyShort(bill.retentionPaise)}',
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
              Text(Fmt.moneyShort(bill.netPaise),
                  style: th.textTheme.titleSmall?.copyWith(color: th.colorScheme.onSurface)),
              Text(
                bill.outstandingPaise > 0 ? '${Fmt.moneyShort(bill.outstandingPaise, symbol: false)} due' : 'settled',
                style: th.textTheme.labelSmall?.copyWith(
                  color: bill.outstandingPaise > 0 ? Tint.onWarning(context) : Tint.onSuccess(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _BillForm extends StatefulWidget {
  final String siteId;
  final String number;
  final RaBill? existing;
  final List<RaBillItem> lines;
  final List<WorkItem> workItems;
  final int previousBilled;

  const _BillForm({
    required this.siteId,
    required this.number,
    this.existing,
    required this.lines,
    required this.workItems,
    required this.previousBilled,
  });

  @override
  State<_BillForm> createState() => _BillFormState();
}

class _BillFormState extends State<_BillForm> {
  final _previous = TextEditingController();
  final _deduction = TextEditingController();
  final _retention = TextEditingController();
  final _tax = TextEditingController();
  final _notes = TextEditingController();

  late List<RaBillItem> _lines;
  late int _date;
  int? _from;
  int? _to;
  late String _status;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _lines = [...widget.lines];
    _date = e?.date ?? todayKey();
    _from = e?.fromDate;
    _to = e?.toDate;
    _status = e?.status ?? 'draft';
    _previous.text = Money.toRupees(e?.previousPaise ?? widget.previousBilled).toStringAsFixed(0);
    if ((e?.deductionPaise ?? 0) > 0) _deduction.text = Money.toRupees(e!.deductionPaise).toStringAsFixed(0);
    _retention.text = Fmt.qty(e?.retentionPercent ?? 5);
    _tax.text = Fmt.qty(e?.taxPercent ?? 18);
    _notes.text = e?.notes ?? '';
  }

  @override
  void dispose() {
    _previous.dispose();
    _deduction.dispose();
    _retention.dispose();
    _tax.dispose();
    _notes.dispose();
    super.dispose();
  }

  int get _gross => _lines.fold<int>(0, (s, l) => s + l.amountPaise);
  int get _previousPaise => Money.parse(_previous.text) ?? 0;
  int get _deductionPaise => Money.parse(_deduction.text) ?? 0;
  double get _retentionPct => double.tryParse(_retention.text.trim()) ?? 0;
  double get _taxPct => double.tryParse(_tax.text.trim()) ?? 0;

  int get _thisBill => _gross - _previousPaise;
  int get _retentionPaise => (_thisBill * _retentionPct / 100).round();
  int get _taxPaise => ((_thisBill - _deductionPaise - _retentionPaise) * _taxPct / 100).round();
  int get _net => RaBill.computeNet(
        grossPaise: _gross,
        previousPaise: _previousPaise,
        deductionPaise: _deductionPaise,
        retentionPercent: _retentionPct,
        taxPercent: _taxPct,
      );

  /// Fills the bill from the BOQ: every item with work done becomes a line at
  /// its full done-quantity. "Previous" then removes what was already claimed.
  void _fillFromWork() {
    final made = <RaBillItem>[];
    for (final w in widget.workItems) {
      if (w.doneQty <= 0 || w.ratePaise <= 0) continue;
      made.add(RaBillItem(
        id: newId(),
        raBillId: widget.existing?.id ?? '',
        workItemId: w.id,
        description: w.name,
        qty: w.doneQty,
        unit: w.unit,
        ratePaise: w.ratePaise,
        amountPaise: (w.doneQty * w.ratePaise).round(),
      ));
    }
    if (made.isEmpty) {
      showSnack(context, 'No work item has a quantity done and a rate yet.', error: true);
      return;
    }
    setState(() => _lines = made);
  }

  Future<void> _addLine([RaBillItem? existing]) async {
    final line = await showFormSheet<RaBillItem>(
      context,
      title: existing == null ? 'Add a line' : 'Edit line',
      builder: (_) => _LineForm(
        billId: widget.existing?.id ?? '',
        existing: existing,
        workItems: widget.workItems,
      ),
    );
    if (line == null) return;
    setState(() {
      final at = _lines.indexWhere((l) => l.id == line.id);
      if (at >= 0) {
        _lines[at] = line;
      } else {
        _lines.add(line);
      }
    });
  }

  void _save() {
    if (_gross <= 0) {
      showSnack(context, 'Add at least one line item.', error: true);
      return;
    }
    if (_net <= 0) {
      showSnack(context, 'The net comes to zero or less. Check the previous and deduction figures.', error: true);
      return;
    }
    final e = widget.existing;
    Navigator.pop(
      context,
      (
        bill: RaBill(
          id: e?.id ?? newId(),
          siteId: widget.siteId,
          number: widget.number,
          fromDate: _from,
          toDate: _to,
          date: _date,
          grossPaise: _gross,
          previousPaise: _previousPaise,
          deductionPaise: _deductionPaise,
          retentionPercent: _retentionPct,
          retentionPaise: _retentionPaise,
          taxPercent: _taxPct,
          taxPaise: _taxPaise,
          netPaise: _net,
          receivedPaise: e?.receivedPaise ?? 0,
          status: _status,
          notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        ),
        lines: _lines,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: SectionTitle('Line items', padding: EdgeInsets.zero)),
            if (widget.workItems.isNotEmpty)
              TextButton.icon(
                onPressed: _fillFromWork,
                icon: const Icon(Icons.auto_awesome_motion_rounded, size: 16),
                label: const Text('From work items'),
              ),
          ],
        ),
        if (_lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('Nothing added yet.', style: th.textTheme.bodySmall),
          )
        else
          for (final l in _lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                onTap: () => _addLine(l),
                borderRadius: R.rInput,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.description, style: th.textTheme.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text('${Fmt.qty(l.qty)} ${l.unit} @ ${Fmt.money(l.ratePaise)}', style: th.textTheme.labelSmall),
                          ],
                        ),
                      ),
                      Text(Fmt.money(l.amountPaise), style: th.textTheme.bodyMedium),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Remove line',
                        onPressed: () => setState(() => _lines.removeWhere((x) => x.id == l.id)),
                        icon: const Icon(Icons.close_rounded, size: 16),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _addLine(),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('Add a line'),
          ),
        ),
        const Divider(height: 22),
        DateField(label: 'Bill date', value: _date, onChanged: (v) => setState(() => _date = v ?? todayKey())),
        Gap.s,
        Row(
          children: [
            Expanded(
              child: DateField(
                label: 'Period from',
                value: _from,
                clearable: true,
                onChanged: (v) => setState(() => _from = v),
              ),
            ),
            Gap.s,
            Expanded(
              child: DateField(
                label: 'to',
                value: _to,
                clearable: true,
                onChanged: (v) => setState(() => _to = v),
              ),
            ),
          ],
        ),
        Gap.s,
        SbField.money(
          controller: _previous,
          label: 'Already billed before this',
          helper: 'Pre-filled from earlier bills on this site',
          onChanged: (_) => setState(() {}),
        ),
        Gap.s,
        SbField.money(
          controller: _deduction,
          label: 'Deductions',
          helper: 'Advance recovery, penalty, material issued',
          onChanged: (_) => setState(() {}),
        ),
        Gap.s,
        Row(
          children: [
            Expanded(
              child: SbField.number(
                controller: _retention,
                label: 'Retention',
                suffixText: '%',
                onChanged: (_) => setState(() {}),
              ),
            ),
            Gap.s,
            Expanded(
              child: SbField.number(
                controller: _tax,
                label: 'Tax (GST)',
                suffixText: '%',
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        Gap.s,
        SbDropdown<String>(
          label: 'Status',
          value: _status,
          items: [for (final s in _billStatuses) (s, _statusLabel(s))],
          onChanged: (v) => setState(() => _status = v ?? 'draft'),
          icon: Icons.flag_outlined,
        ),
        Gap.s,
        SbField(controller: _notes, label: 'Notes (optional)', maxLines: 2, icon: Icons.notes_rounded),
        Gap.m,
        SbCard(
          color: Tint.primary(context),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            children: [
              MoneyRow(label: 'Gross value of work', paise: _gross),
              if (_previousPaise > 0) MoneyRow(label: 'Less already billed', paise: _previousPaise, negative: true),
              if (_deductionPaise > 0) MoneyRow(label: 'Less deductions', paise: _deductionPaise, negative: true),
              if (_retentionPaise > 0)
                MoneyRow(label: 'Less retention', paise: _retentionPaise, note: '${Fmt.qty(_retentionPct)}%', negative: true),
              if (_taxPaise > 0) MoneyRow(label: 'Add tax', paise: _taxPaise, note: '${Fmt.qty(_taxPct)}%'),
              const Divider(height: 16),
              MoneyRow(label: 'Net payable', paise: _net, bold: true),
            ],
          ),
        ),
        Gap.m,
        FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Raise bill' : 'Save bill')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _LineForm extends StatefulWidget {
  final String billId;
  final RaBillItem? existing;
  final List<WorkItem> workItems;
  const _LineForm({required this.billId, this.existing, required this.workItems});

  @override
  State<_LineForm> createState() => _LineFormState();
}

class _LineFormState extends State<_LineForm> {
  final _desc = TextEditingController();
  final _qty = TextEditingController();
  final _rate = TextEditingController();
  String _unit = 'nos';
  String? _workItemId;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _desc.text = e.description;
      if (e.qty != 0) _qty.text = Fmt.qty(e.qty);
      if (e.ratePaise > 0) _rate.text = Money.toRupees(e.ratePaise).toStringAsFixed(0);
      _unit = e.unit;
      _workItemId = e.workItemId;
    }
  }

  @override
  void dispose() {
    _desc.dispose();
    _qty.dispose();
    _rate.dispose();
    super.dispose();
  }

  int get _amount => ((double.tryParse(_qty.text.trim()) ?? 0) * (Money.parse(_rate.text) ?? 0)).round();

  void _pickWorkItem(String? id) {
    final w = widget.workItems.where((x) => x.id == id).firstOrNull;
    setState(() {
      _workItemId = (id == null || id.isEmpty) ? null : id;
      if (w != null) {
        _desc.text = w.name;
        _unit = w.unit;
        if (w.doneQty > 0) _qty.text = Fmt.qty(w.doneQty);
        if (w.ratePaise > 0) _rate.text = Money.toRupees(w.ratePaise).toStringAsFixed(0);
      }
    });
  }

  void _save() {
    if (_desc.text.trim().isEmpty) {
      showSnack(context, 'Describe the line.', error: true);
      return;
    }
    if (_amount <= 0) {
      showSnack(context, 'Enter a quantity and a rate.', error: true);
      return;
    }
    Navigator.pop(
      context,
      RaBillItem(
        id: widget.existing?.id ?? newId(),
        raBillId: widget.billId,
        workItemId: _workItemId,
        description: _desc.text.trim(),
        qty: double.tryParse(_qty.text.trim()) ?? 0,
        unit: _unit,
        ratePaise: Money.parse(_rate.text) ?? 0,
        amountPaise: _amount,
        sortOrder: widget.existing?.sortOrder ?? 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.workItems.isNotEmpty) ...[
            SbDropdown<String>(
              label: 'From a work item',
              value: _workItemId ?? '',
              items: [
                ('', 'Type it myself'),
                for (final w in widget.workItems) (w.id, w.name),
              ],
              onChanged: _pickWorkItem,
              icon: Icons.checklist_rounded,
            ),
            Gap.s,
          ],
          SbField(
            controller: _desc,
            label: 'Description',
            icon: Icons.short_text_rounded,
            autofocus: widget.existing == null && widget.workItems.isEmpty,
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
                child: SbField.money(
                  controller: _rate,
                  label: 'Rate',
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          Gap.m,
          MoneyRow(label: 'Amount', paise: _amount, bold: true),
          Gap.m,
          FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Add line' : 'Save line')),
        ],
      );
}
