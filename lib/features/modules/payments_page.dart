/// Money in and money out on a site.
///
/// A receipt can be tagged to an RA bill, and [BillingRepo.savePayment] refuses
/// one that would take a bill past its net — that check lives in the repo, not
/// here, so it holds no matter which screen writes the row. This page reports
/// whatever the repo says instead of guessing.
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

const _modes = <(String, String)>[
  ('cash', 'Cash'),
  ('upi', 'UPI'),
  ('bank', 'Bank transfer'),
  ('cheque', 'Cheque'),
  ('card', 'Card'),
  ('other', 'Other'),
];

String _modeLabel(String m) => _modes.where((e) => e.$1 == m).map((e) => e.$2).firstOrNull ?? m;

class PaymentsPage extends StatefulWidget {
  final String siteId;
  const PaymentsPage({super.key, required this.siteId});

  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  static const _repo = BillingRepo();

  List<SitePayment> _rows = const [];
  List<RaBill> _bills = const [];
  String _filter = 'all'; // all | in | out
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _repo.payments(widget.siteId, direction: _filter == 'all' ? null : _filter);
    final bills = await _repo.bills(widget.siteId);
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _bills = bills;
      _loading = false;
    });
  }

  Future<void> _edit({SitePayment? existing, String direction = 'in'}) async {
    final draft = await showFormSheet<SitePayment>(
      context,
      title: existing != null
          ? 'Edit entry'
          : direction == 'in'
              ? 'Money received'
              : 'Money paid out',
      builder: (_) => _PaymentForm(
        siteId: widget.siteId,
        existing: existing,
        direction: existing?.direction ?? direction,
        bills: _bills,
      ),
    );
    if (draft == null) return;

    final result = await _repo.savePayment(draft);
    if (!mounted) return;
    if (!result.ok) {
      // The repo's allocation limit refused it. Say what it said — do not
      // silently write a smaller amount.
      showSnack(context, result.error ?? 'That payment could not be saved.', error: true);
      return;
    }
    await _load();
    if (mounted) showSnack(context, 'Saved.');
  }

  Future<void> _menu(SitePayment p) async {
    final bill = _bills.where((b) => b.id == p.raBillId).firstOrNull;
    final choice = await showActionSheet<String>(
      context,
      title: '${p.direction == 'in' ? 'Received' : 'Paid'} ${Fmt.money(p.amountPaise)}'
          '${bill == null ? '' : ' • bill ${bill.number}'}',
      actions: const [
        SheetAction(icon: Icons.edit_outlined, label: 'Edit entry', value: 'edit'),
        SheetAction(icon: Icons.delete_outline_rounded, label: 'Delete entry', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    if (choice == 'edit') {
      await _edit(existing: p);
      return;
    }
    final ok = await confirm(
      context,
      title: 'Delete this entry?',
      message: bill == null
          ? '${Fmt.money(p.amountPaise)} comes off the site total.'
          : 'Bill ${bill.number} goes back to ${Fmt.money(bill.outstandingPaise + p.amountPaise)} outstanding.',
      yes: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    await _repo.deletePayment(p.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final site = context.watch<AppState>().siteById(widget.siteId);

    // Totals are of everything on the site, not of the filtered view — a
    // filter is for finding a row, not for changing what the site is owed.
    var inPaise = 0, outPaise = 0;
    for (final p in _rows) {
      if (p.direction == 'in') {
        inPaise += p.amountPaise;
      } else {
        outPaise += p.amountPaise;
      }
    }
    final showsBoth = _filter == 'all';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Payments'),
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
                        StatTile(label: 'Entries', value: '${_rows.length}', valueSize: 16),
                        StatTile(
                          label: 'Received',
                          value: Fmt.moneyShort(inPaise),
                          valueSize: 16,
                          valueColor: Tint.onSuccess(context),
                        ),
                        StatTile(
                          label: 'Paid out',
                          value: Fmt.moneyShort(outPaise),
                          valueSize: 16,
                          valueColor: Tint.onDanger(context),
                        ),
                        if (showsBoth)
                          StatTile(
                            label: 'Net',
                            value: Fmt.moneyShort(inPaise - outPaise),
                            valueSize: 16,
                            valueColor: inPaise - outPaise >= 0 ? Tint.onSuccess(context) : Tint.onDanger(context),
                          ),
                      ],
                    ),
                  ),
                  Gap.m,
                  ChipRow<String>(
                    options: const [('all', 'Everything'), ('in', 'Received'), ('out', 'Paid out')],
                    value: _filter,
                    onChanged: (v) {
                      setState(() => _filter = v);
                      _load();
                    },
                  ),
                  Gap.m,
                  if (_loading)
                    const LoadingState()
                  else if (_rows.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'Nothing recorded yet',
                      message: 'Record what the client paid and what went out. A receipt tagged '
                          'to an RA bill reduces that bill’s outstanding straight away.',
                      actionLabel: 'Record a receipt',
                      onAction: () => _edit(),
                    )
                  else
                    for (final p in _rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _PaymentRow(
                          payment: p,
                          bill: _bills.where((b) => b.id == p.raBillId).firstOrNull,
                          onTap: () => _menu(p),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.small(
            heroTag: 'pay-out',
            tooltip: 'Money paid out',
            backgroundColor: Tint.danger(context),
            foregroundColor: AppColor.danger,
            elevation: 0,
            onPressed: () => _edit(direction: 'out'),
            child: const Icon(Icons.north_east_rounded),
          ),
          const SizedBox(height: 10),
          FloatingActionButton.extended(
            heroTag: 'pay-in',
            onPressed: () => _edit(),
            icon: const Icon(Icons.south_west_rounded),
            label: const Text('Received'),
          ),
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  final SitePayment payment;
  final RaBill? bill;
  final VoidCallback onTap;
  const _PaymentRow({required this.payment, required this.bill, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final incoming = payment.direction == 'in';
    final c = incoming ? AppColor.success : AppColor.danger;
    // [c] is the wash behind the arrow; the arrow itself and the amount are
    // text-weight and take the readable ink for it.
    final ink = Tint.inkOf(context, c);

    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: R.rInput),
            child: Icon(incoming ? Icons.south_west_rounded : Icons.north_east_rounded, size: 18, color: ink),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (payment.party ?? '').trim().isEmpty
                      ? (incoming ? 'Received' : 'Paid out')
                      : payment.party!.trim(),
                  style: th.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    Fmt.date(payment.date),
                    _modeLabel(payment.mode),
                    if (bill != null) 'bill ${bill!.number}',
                    if ((payment.ref ?? '').trim().isNotEmpty) payment.ref!.trim(),
                  ].join(' • '),
                  style: th.textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Gap.s,
          Text(
            '${incoming ? '+' : '−'}${Fmt.moneyShort(payment.amountPaise)}',
            style: th.textTheme.titleSmall?.copyWith(color: ink),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _PaymentForm extends StatefulWidget {
  final String siteId;
  final SitePayment? existing;
  final String direction;
  final List<RaBill> bills;
  const _PaymentForm({
    required this.siteId,
    this.existing,
    required this.direction,
    required this.bills,
  });

  @override
  State<_PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<_PaymentForm> {
  final _amount = TextEditingController();
  final _party = TextEditingController();
  final _ref = TextEditingController();
  final _notes = TextEditingController();

  late String _direction;
  late String _mode;
  late int _date;
  String? _billId;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _direction = widget.direction;
    _mode = e?.mode ?? 'upi';
    _date = e?.date ?? todayKey();
    _billId = e?.raBillId;
    if (e != null) {
      if (e.amountPaise > 0) _amount.text = Money.toRupees(e.amountPaise).toStringAsFixed(0);
      _party.text = e.party ?? '';
      _ref.text = e.ref ?? '';
      _notes.text = e.notes ?? '';
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _party.dispose();
    _ref.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// Only bills with something still due are worth tagging — plus whichever one
  /// this entry is already tagged to, so an edit does not lose its link.
  List<RaBill> get _tagged =>
      widget.bills.where((b) => b.outstandingPaise > 0 || b.id == _billId).toList();

  void _save() {
    final paise = Money.parse(_amount.text) ?? 0;
    if (paise <= 0) {
      showSnack(context, 'Enter the amount.', error: true);
      return;
    }
    Navigator.pop(
      context,
      SitePayment(
        id: widget.existing?.id ?? newId(),
        siteId: widget.siteId,
        raBillId: _direction == 'in' ? _billId : null,
        direction: _direction,
        date: _date,
        amountPaise: paise,
        mode: _mode,
        party: _party.text.trim().isEmpty ? null : _party.text.trim(),
        ref: _ref.text.trim().isEmpty ? null : _ref.text.trim(),
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final incoming = _direction == 'in';
    final bill = widget.bills.where((b) => b.id == _billId).firstOrNull;
    final typed = Money.parse(_amount.text) ?? 0;
    final over = bill != null && typed > bill.outstandingPaise + (widget.existing?.amountPaise ?? 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipRow<String>(
          options: const [('in', 'Money received'), ('out', 'Money paid out')],
          value: _direction,
          onChanged: (v) => setState(() {
            _direction = v;
            if (v == 'out') _billId = null;
          }),
        ),
        Gap.s,
        SbField.money(
          controller: _amount,
          label: 'Amount',
          autofocus: widget.existing == null,
          onChanged: (_) => setState(() {}),
        ),
        Gap.s,
        DateField(label: 'Date', value: _date, onChanged: (v) => setState(() => _date = v ?? todayKey())),
        Gap.s,
        SbDropdown<String>(
          label: 'Mode',
          value: _mode,
          items: _modes,
          onChanged: (v) => setState(() => _mode = v ?? 'upi'),
          icon: Icons.payments_outlined,
        ),
        if (incoming && _tagged.isNotEmpty) ...[
          Gap.s,
          SbDropdown<String>(
            label: 'Against a bill (optional)',
            value: _billId ?? '',
            items: [
              ('', 'Not against any bill'),
              for (final b in _tagged) (b.id, '${b.number} • ${Fmt.moneyShort(b.outstandingPaise)} due'),
            ],
            onChanged: (v) => setState(() => _billId = (v == null || v.isEmpty) ? null : v),
            icon: Icons.receipt_long_outlined,
            helper: 'Reduces that bill’s outstanding amount',
          ),
        ],
        Gap.s,
        SbField(
          controller: _party,
          label: incoming ? 'Received from' : 'Paid to',
          icon: Icons.person_outline_rounded,
          capitalization: TextCapitalization.words,
        ),
        Gap.s,
        SbField(
          controller: _ref,
          label: 'Reference no. (optional)',
          hint: 'UTR, cheque no., UPI ref',
          icon: Icons.tag_rounded,
        ),
        Gap.s,
        SbField(controller: _notes, label: 'Notes (optional)', maxLines: 2, icon: Icons.notes_rounded),
        if (over) ...[
          Gap.m,
          SbCard(
            color: Tint.warning(context),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text(
              'That is more than bill ${bill.number} still has due '
              '(${Fmt.money(bill.outstandingPaise)}). Saving will be refused — record the '
              'excess without a bill tag, or raise the next bill first.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Tint.onWarning(context)),
            ),
          ),
        ],
        Gap.m,
        FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Save entry' : 'Save')),
      ],
    );
  }
}
