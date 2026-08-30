/// The agreed-rates strip: what each party charges, shown above the day ledger.
///
/// Lives in its own file because two things need it — the site page shows the
/// rates for that site, and the flows below (add / edit / delete) are also
/// reachable from the day screen. Keeping the widget and its flows together means
/// the section can be dropped anywhere with one line.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'rate_form.dart';
import 'rate_pay_form.dart';

/// Opens the rate form and saves the result. Returns true when a rate was saved.
///
/// [siteId] null adds a standing rate that applies to every site.
Future<bool> addRateFlow(BuildContext context, {String? siteId, String? siteName}) async {
  final app = context.read<AppState>();
  final draft = await showFormSheet<WorkRate>(
    context,
    title: 'Agreed work rate',
    maxWidth: 640,
    builder: (c) => RateForm(siteId: siteId, siteName: siteName),
  );
  if (draft == null || !context.mounted) return false;
  final r = await app.saveRate(draft);
  if (!context.mounted) return false;
  if (r.error != null) {
    showSnack(context, r.error!, error: true);
    return false;
  }
  showSnack(context, '${draft.partyName} • ${Fmt.money(draft.ratePaise)} per ${draft.unitShort} saved.');
  return true;
}

/// Records money paid to a contractor against [rate]. Returns true when it saved.
///
/// The payment is written into the day ledger by `AppState.payAgainstRate`, which
/// is what makes it show up in the site's total spend — a rate is an agreement,
/// this is the money.
Future<bool> payRateFlow(BuildContext context, WorkRate rate, {required String siteId}) async {
  final app = context.read<AppState>();
  final history = await app.ratesRepo.payments(rate.id, siteId: siteId);
  if (!context.mounted) return false;
  final draft = await showFormSheet<RatePayment>(
    context,
    title: 'Pay ${rate.partyName}',
    maxWidth: 620,
    builder: (c) => RatePayForm(
      rate: rate,
      paidPaise: app.paidForRate(rate.id, siteId: siteId),
      history: history,
    ),
  );
  if (draft == null || !context.mounted) return false;
  final r = await app.payAgainstRate(
    rate: rate,
    siteId: siteId,
    amountPaise: draft.amountPaise,
    dateKey: draft.dateKey,
    category: draft.category,
    remark: draft.remark,
  );
  if (!context.mounted) return false;
  if (r.error != null) {
    showSnack(context, r.error!, error: true);
    return false;
  }
  showSnack(context,
      '${Fmt.money(draft.amountPaise)} to ${rate.partyName} — added to day ${r.dayNumber} and the site total.');
  return true;
}

/// Pay / edit / activate / delete one rate.
///
/// [siteId] is the site the menu was opened from. Without it there is nowhere to
/// book a payment, so that action is left out rather than shown and refused.
///
/// [onPaid] fires after money was actually recorded. A payment writes a day
/// entry and can open a brand-new day, so whoever is showing a day list has to
/// be told — see [WorkRatesSection].
Future<void> rateMenu(BuildContext context, WorkRate rate,
    {String? siteId, String? siteName, VoidCallback? onPaid}) async {
  final app = context.read<AppState>();
  final paid = siteId == null ? 0 : app.paidForRate(rate.id, siteId: siteId);
  final left = rate.contractPaise - paid;
  final choice = await showActionSheet<String>(
    context,
    title: rate.partyName,
    actions: [
      if (siteId != null)
        SheetAction(
          icon: Icons.payments_outlined,
          label: 'Record a payment',
          note: paid == 0
              ? 'Counts in the site total'
              : (left > 0
                  ? 'Paid ${Fmt.moneyShort(paid)} • ${Fmt.moneyShort(left)} left'
                  : 'Paid ${Fmt.moneyShort(paid)} so far'),
          value: 'pay',
        ),
      const SheetAction(icon: Icons.edit_outlined, label: 'Edit rate', value: 'edit'),
      SheetAction(
        icon: rate.active ? Icons.pause_circle_outline : Icons.play_circle_outline,
        label: rate.active ? 'Mark as finished' : 'Make active again',
        note: rate.active ? 'Keeps the record, moves it to the end' : null,
        value: 'toggle',
      ),
      const SheetAction(
        icon: Icons.content_copy_rounded,
        label: 'Duplicate',
        note: 'Same party, new work or rate',
        value: 'dup',
      ),
      const SheetAction(
        icon: Icons.delete_outline_rounded,
        label: 'Delete rate',
        value: 'delete',
        destructive: true,
      ),
    ],
  );
  if (choice == null || !context.mounted) return;

  switch (choice) {
    case 'pay':
      if (siteId != null && await payRateFlow(context, rate, siteId: siteId)) onPaid?.call();
    case 'edit':
      final edited = await showFormSheet<WorkRate>(
        context,
        title: 'Edit rate',
        maxWidth: 640,
        builder: (c) => RateForm(existing: rate, siteId: rate.siteId, siteName: siteName),
      );
      if (edited == null || !context.mounted) return;
      final r = await app.saveRate(edited);
      if (context.mounted && r.error != null) showSnack(context, r.error!, error: true);
    case 'toggle':
      await app.setRateActive(rate.id, !rate.active);
    case 'dup':
      final copy = await showFormSheet<WorkRate>(
        context,
        title: 'Duplicate rate',
        maxWidth: 640,
        builder: (c) => RateForm(existing: rate, siteId: rate.siteId, siteName: siteName),
      );
      if (copy == null || !context.mounted) return;
      // Saved with an empty id so the repo mints a new one: the point of a
      // duplicate is a second row, not an overwrite of the first.
      final r = await app.saveRate(WorkRate(
        id: '',
        siteId: copy.siteId,
        partyName: copy.partyName,
        work: copy.work,
        ratePaise: copy.ratePaise,
        unit: copy.unit,
        qty: copy.qty,
        days: copy.days,
        phone: copy.phone,
        note: copy.note,
        agreedOn: copy.agreedOn,
        createdAt: 0,
        updatedAt: 0,
      ));
      if (context.mounted && r.error != null) showSnack(context, r.error!, error: true);
    case 'delete':
      final ok = await confirm(
        context,
        title: 'Delete this rate?',
        message: '${rate.partyName} • ${Fmt.money(rate.ratePaise)} per ${rate.unitShort}. '
            'Day entries already recorded are not touched.',
        yes: 'Delete',
        destructive: true,
      );
      if (ok && context.mounted) {
        await app.deleteRate(rate.id);
        if (context.mounted) showSnack(context, 'Rate deleted.');
      }
  }
}

// ---------------------------------------------------------------------------

/// A short horizontal strip of rate cards.
///
/// Horizontal on purpose: this is a reference band above the day ledger, not the
/// main content of the screen, so it has to stay one row tall however many rates
/// a site accumulates.
class WorkRatesSection extends StatelessWidget {
  final String siteId;
  final String siteName;

  /// Called after a payment was recorded here.
  ///
  /// The paid figures on the cards come from [AppState] and refresh themselves,
  /// but a payment also writes into the day ledger and opens a new day when
  /// there is none for that date. A screen holding its own list of days would go
  /// on showing the old one until it was left and re-entered, so it gets told.
  final VoidCallback? onPaid;

  const WorkRatesSection({super.key, required this.siteId, required this.siteName, this.onPaid});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final rates = app.ratesFor(siteId);
    final paid = app.paidToContractors(siteId);
    final th = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Work rates',
          subtitle: rates.isEmpty
              ? 'What each party charges — per sq ft, per kg, per day'
              : paid > 0
                  ? '${rates.length} agreed • ${Fmt.moneyShort(paid)} paid so far'
                  : '${rates.length} agreed • ${rates.where((r) => r.active).length} running',
          icon: Icons.handshake_outlined,
          padding: const EdgeInsets.only(bottom: 8),
          trailing: rates.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Add a rate',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => addRateFlow(context, siteId: siteId, siteName: siteName),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                ),
        ),
        if (rates.isEmpty)
          SbCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            onTap: () => addRateFlow(context, siteId: siteId, siteName: siteName),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Tint.primary(context), borderRadius: R.rInput),
                  child: Icon(Icons.add_rounded, size: 18, color: Tint.onPrimary(context)),
                ),
                Gap.m,
                Expanded(
                  child: Text(
                    'Add a rate you agreed — ₹ per sq ft, per kg, per day',
                    style: th.textTheme.bodySmall,
                    maxLines: 2,
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 18, color: Tint.faint(context)),
              ],
            ),
          )
        else
          SizedBox(
            height: 142,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: rates.length,
              separatorBuilder: (_, __) => Gap.s,
              itemBuilder: (c, i) => _RateCard(rate: rates[i], siteId: siteId, siteName: siteName, onPaid: onPaid),
            ),
          ),
      ],
    );
  }
}

class _RateCard extends StatelessWidget {
  final WorkRate rate;
  final String siteId;
  final String siteName;
  final VoidCallback? onPaid;
  const _RateCard({required this.rate, required this.siteId, required this.siteName, this.onPaid});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final off = !rate.active;
    final dim = off ? .55 : 1.0;
    final paid = context.watch<AppState>().paidForRate(rate.id, siteId: siteId);
    final contract = rate.contractPaise;
    final left = contract - paid;
    final subtitle = [
      if (rate.work.isNotEmpty) rate.work,
      if (rate.siteId == null) 'all sites',
    ].join(' • ');
    final footer = [
      if (rate.days > 0) '${rate.days} day${rate.days == 1 ? '' : 's'}',
      if (rate.qty > 0) '${Fmt.qty(rate.qty)} ${rate.unitShort}',
      if (contract > 0) 'job ${Fmt.moneyShort(contract)}',
      if (rate.agreedOn != null && rate.days == 0 && rate.qty <= 0) Fmt.dateShort(rate.agreedOn),
    ].join(' • ');

    // The money line is the reason this card exists now: a rate used to be a
    // note, and the paid figure is what ties it to the site total.
    final money = paid == 0
        ? 'Nothing paid yet'
        : contract > 0
            ? (left > 0 ? '${Fmt.moneyShort(paid)} paid • ${Fmt.moneyShort(left)} left' : '${Fmt.moneyShort(paid)} paid • full')
            : '${Fmt.moneyShort(paid)} paid';

    return Opacity(
      opacity: dim,
      child: SizedBox(
        width: 226,
        child: SbCard(
          padding: const EdgeInsets.fromLTRB(11, 9, 6, 9),
          onTap: () => rateMenu(context, rate, siteId: siteId, siteName: siteName, onPaid: onPaid),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      rate.partyName,
                      style: th.textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Rate options',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    onPressed: () => rateMenu(context, rate, siteId: siteId, siteName: siteName, onPaid: onPaid),
                    icon: Icon(Icons.more_vert_rounded, size: 17, color: Tint.muted(context)),
                  ),
                ],
              ),
              if (subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    subtitle,
                    style: th.textTheme.labelSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          Fmt.money(rate.ratePaise),
                          style: th.textTheme.titleMedium?.copyWith(color: Tint.onPrimary(context), height: 1.05),
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text('/ ${rate.unitShort}',
                              style: th.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                  // Paying is the action a builder wants from this strip, so it is
                  // a button on the card and not buried three taps deep.
                  if (!off)
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: _PayPill(onTap: () async {
                        if (await payRateFlow(context, rate, siteId: siteId)) onPaid?.call();
                      }),
                    ),
                ],
              ),
              if (footer.isNotEmpty)
                Text(
                  off ? 'finished • $footer' : footer,
                  style: th.textTheme.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              else if (off)
                Text('finished', style: th.textTheme.labelSmall),
              const SizedBox(height: 5),
              if (contract > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 6, bottom: 4),
                  child: MiniProgress(paid / contract * 100, height: 4),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  money,
                  style: th.textTheme.labelSmall?.copyWith(
                    color: paid == 0 ? Tint.faint(context) : Tint.onSuccess(context),
                    fontWeight: paid == 0 ? FontWeight.w400 : FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The small "Pay" button on a rate card.
class _PayPill extends StatelessWidget {
  final VoidCallback onTap;
  const _PayPill({required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        // White at 11.5px on the brand orange is 2.80:1; on primaryDeep, 5.18:1.
        color: AppColor.primaryDeep,
        borderRadius: R.rChip,
        child: InkWell(
          borderRadius: R.rChip,
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, size: 12, color: Colors.white),
                SizedBox(width: 2),
                Text('Pay', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
              ],
            ),
          ),
        ),
      );
}
