/// Record money handed to a contractor against an agreed rate.
///
/// A rate on its own is a promise — "Rafiq, plaster, ₹22 per sq ft". This form is
/// the other half: the money that actually left, written as an ordinary
/// `contractor` day entry so it lands in the site's total spend next to labour
/// and cement instead of sitting in the rates list as a note.
///
/// Rendered inside [showFormSheet], so it is a dialog on a PC and a bottom sheet
/// on a phone. Pops a [RatePayment]; the caller writes it through
/// `AppState.payAgainstRate`, which is the only path that touches the ledger.
library;

import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

/// What the form collects. Deliberately dumb — no ids, no timestamps — because
/// the caller owns the day lookup and the entry it builds.
class RatePayment {
  final int amountPaise;
  final int dateKey;
  final String category;
  final String? remark;

  const RatePayment({
    required this.amountPaise,
    required this.dateKey,
    required this.category,
    this.remark,
  });
}

class RatePayForm extends StatefulWidget {
  final WorkRate rate;

  /// Money already recorded against this rate on this site. Shown so nobody pays
  /// the same instalment twice, and used for the "pay the balance" shortcut.
  final int paidPaise;

  /// Earlier payments against this rate, newest first. May be empty.
  final List<DayEntry> history;

  const RatePayForm({
    super.key,
    required this.rate,
    this.paidPaise = 0,
    this.history = const [],
  });

  @override
  State<RatePayForm> createState() => _RatePayFormState();
}

class _RatePayFormState extends State<RatePayForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _remark = TextEditingController();

  late int _dateKey;
  String _category = 'Running payment';
  bool _showHistory = false;

  /// The whole job, when the rate carries a quantity. Zero means the contract
  /// value is not known, so there is nothing to compare a payment against.
  int get _contract => widget.rate.contractPaise;

  int get _balance {
    final left = _contract - widget.paidPaise;
    return left > 0 ? left : 0;
  }

  int get _amountPaise => Money.parse(_amount.text) ?? 0;

  @override
  void initState() {
    super.initState();
    _dateKey = todayKey();
    // First payment on a fresh contract is nearly always the advance; after that
    // it is a running payment, which is what the field already defaults to.
    if (widget.paidPaise == 0 && _contract > 0) _category = 'Advance';
  }

  @override
  void dispose() {
    _amount.dispose();
    _remark.dispose();
    super.dispose();
  }

  void _fill(int paise) {
    final v = paise / 100.0;
    _amount.text = v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);
    setState(() {});
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_amountPaise <= 0) {
      showSnack(context, 'Enter how much was paid.', error: true);
      return;
    }
    Navigator.pop(
      context,
      RatePayment(
        amountPaise: _amountPaise,
        dateKey: _dateKey,
        category: _category,
        remark: _remark.text.trim().isEmpty ? null : _remark.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= Bp.medium;
    final r = widget.rate;
    final amount = _amountPaise;
    // What the contract will look like once this payment is in. Shown live so an
    // overpayment is visible before it is saved, not discovered later.
    final after = widget.paidPaise + amount;
    final over = _contract > 0 && after > _contract;

    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(rate: r),
          if (_contract > 0) ...[
            Gap.m,
            SbCard(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              color: Tint.primary(context),
              borderColor: AppColor.primary.withValues(alpha: .22),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: StatTile(label: 'Agreed', value: Fmt.money(_contract))),
                      Expanded(
                        child: StatTile(
                          label: 'Paid so far',
                          value: Fmt.money(widget.paidPaise),
                          valueColor: widget.paidPaise > 0 ? Tint.onSuccess(context) : null,
                        ),
                      ),
                      Expanded(
                        child: StatTile(
                          label: 'Balance',
                          value: Fmt.money(_balance),
                          valueColor: _balance == 0 ? Tint.onSuccess(context) : Tint.onWarning(context),
                          align: CrossAxisAlignment.end,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  MiniProgress(_contract == 0 ? 0 : widget.paidPaise / _contract * 100),
                ],
              ),
            ),
          ],
          Gap.m,
          SbField.money(
            controller: _amount,
            label: 'Amount paid *',
            autofocus: true,
            helper: _contract > 0 && _balance > 0 ? 'Balance left: ${Fmt.money(_balance)}' : 'Money handed over',
            onChanged: (_) => setState(() {}),
          ),
          if (_balance > 0) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 32,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final (label, paise) in <(String, int)>[
                    ('Full balance', _balance),
                    ('Half', (_balance / 2).round()),
                    ('₹10,000', 1000000),
                    ('₹50,000', 5000000),
                    ('₹1,00,000', 10000000),
                  ])
                    if (paise > 0 && paise <= _balance)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          label: Text(label),
                          visualDensity: VisualDensity.compact,
                          labelStyle: th.textTheme.labelMedium,
                          onPressed: () => _fill(paise),
                        ),
                      ),
                ],
              ),
            ),
          ],
          if (over) ...[
            const SizedBox(height: 8),
            SbCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              color: Tint.warning(context),
              borderColor: AppColor.warning.withValues(alpha: .3),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 15, color: Tint.onWarning(context)),
                  Gap.s,
                  Expanded(
                    child: Text(
                      'This takes the total past the agreed ${Fmt.money(_contract)} — '
                      'extra work is fine, it is just worth a note.',
                      style: th.textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          Gap.m,
          Text('What for', style: th.textTheme.labelMedium),
          ChipRow<String>(
            options: [for (final c in EntryKind.categories(EntryKind.contractor)) (c, c)],
            value: _category,
            onChanged: (v) => setState(() => _category = v),
          ),
          Gap.m,
          _pair(
            wide,
            DateField(
              label: 'Paid on',
              value: _dateKey,
              clearable: false,
              onChanged: (v) => setState(() => _dateKey = v ?? _dateKey),
            ),
            SbField(
              controller: _remark,
              label: 'Note',
              hint: 'Cash / cheque no.',
              icon: Icons.sticky_note_2_outlined,
              validator: (v) => (v ?? '').length > 500 ? 'That note is too long.' : null,
            ),
          ),
          if (widget.history.isNotEmpty) ...[
            Gap.m,
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _showHistory = !_showHistory),
                icon: Icon(_showHistory ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
                label: Text(_showHistory
                    ? 'Hide earlier payments'
                    : '${widget.history.length} earlier payment${widget.history.length == 1 ? '' : 's'}'),
              ),
            ),
            if (_showHistory)
              for (final e in widget.history.take(12))
                MoneyRow(
                  label: Fmt.date(e.date),
                  paise: e.amountPaise,
                  note: e.category.isEmpty ? null : e.category,
                  icon: Icons.check_circle_outline_rounded,
                ),
          ],
          Gap.xl,
          // Adding the money to the day's ledger is the whole point of the form,
          // so it is said plainly rather than left for the user to discover.
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 14, color: Tint.muted(context)),
              Gap.xs,
              Expanded(
                child: Text(
                  'Saved into ${Fmt.dateShort(_dateKey)}\'s record, so it counts in the site total.',
                  style: th.textTheme.labelSmall?.copyWith(color: Tint.muted(context)),
                ),
              ),
            ],
          ),
          Gap.m,
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
              Gap.m,
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: Text(amount > 0 ? 'Pay ${Fmt.money(amount)}' : 'Record payment'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pair(bool wide, Widget a, Widget b) => wide
      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), Gap.m, Expanded(child: b)])
      : Column(children: [a, Gap.m, b]);
}

/// Who is being paid, and for what — so the form can never be filled in against
/// the wrong contractor.
class _Head extends StatelessWidget {
  final WorkRate rate;
  const _Head({required this.rate});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final sub = [
      if (rate.work.isNotEmpty) rate.work,
      if (rate.ratePaise > 0) '${Fmt.money(rate.ratePaise)} / ${rate.unitShort}',
      if (rate.qty > 0) '${Fmt.qty(rate.qty)} ${rate.unitShort}',
    ].join('  •  ');

    return Row(
      children: [
        Avatar(Fmt.initials(rate.partyName), size: 38),
        Gap.m,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rate.partyName, style: th.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (sub.isNotEmpty)
                Text(sub,
                    style: th.textTheme.labelSmall?.copyWith(color: Tint.muted(context)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ],
    );
  }
}
