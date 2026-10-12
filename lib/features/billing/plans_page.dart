/// Plans & pricing — the only screen that prices Pro.
///
/// Money rules the UI must not break, all enforced in [AccountRepo]:
///  * the payable amount is quoted by the repo from DB state, never computed here
///  * a 100% coupon makes the payable ₹0 and skips the gateway completely
///  * Pro is granted only by `startPayment` (₹0 case) or `confirmPayment`
///  * an expired plan is already back to Free before this screen paints
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/account_repo.dart';
import '../../ui/widgets.dart';

class PlansPage extends StatefulWidget {
  const PlansPage({super.key});

  @override
  State<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends State<PlansPage> {
  final _coupon = TextEditingController();
  int _months = 1;
  PaymentQuote? _quote;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _requote();
  }

  @override
  void dispose() {
    _coupon.dispose();
    super.dispose();
  }

  AppState get app => context.read<AppState>();

  Future<void> _requote() async {
    final q = await app.accounts.quote(
      userId: app.userId,
      months: _months,
      couponCode: _coupon.text.trim().isEmpty ? null : _coupon.text.trim(),
    );
    if (mounted) setState(() => _quote = q);
  }

  Future<void> _setMonths(int m) async {
    setState(() => _months = m);
    await _requote();
  }

  Future<void> _clearCoupon() async {
    _coupon.clear();
    await _requote();
  }

  Future<void> _trial() async {
    setState(() => _busy = true);
    final ({bool ok, String message}) r;
    try {
      r = await app.startTrial();
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, 'Could not start the trial just now. Try again.', error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(context, r.message, error: !r.ok);
  }

  /// ₹0 payable (a 100% coupon). Activates directly — no gateway is contacted.
  Future<void> _redeemFull(PaymentQuote q) async {
    final ok = await confirm(
      context,
      title: 'Redeem ${q.coupon!.code}?',
      message: '${q.coupon!.percent}% off makes this ${Fmt.money(0)}. '
          'Pro turns on for ${q.months} month${q.months == 1 ? '' : 's'} straight away — '
          'no payment needed.\n\nThe code can only be used once.',
      yes: 'Redeem',
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    // Both awaits inside one guard, because the damaging case is the second one
    // throwing after the first has succeeded: the coupon is spent and Pro is on,
    // and a frozen screen would read as "it did not work" and invite a second
    // attempt with a code that can only be used once. So the message says look
    // rather than saying it failed.
    final bool activated;
    try {
      final start = await app.accounts.startPayment(
        userId: app.userId,
        q: q,
        method: PayMethodName.couponFull,
      );
      await app.refreshEntitlements();
      activated = start.activatedNow || start.alreadyPaid;
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(
          context,
          'Something went wrong. Close this screen and open Plans again to see '
              'whether the code went through — do not redeem it a second time.',
          error: true,
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);

    if (activated) {
      await _done('Pro is active', 'Redeemed ${q.coupon!.code}. '
          'Everything is unlocked until ${Fmt.date(app.subscription?.expiresAt)}.');
    } else {
      showSnack(context, 'Could not redeem that coupon. Try again.', error: true);
    }
  }

  Future<void> _done(String title, String body) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.verified_rounded, color: AppColor.success, size: 40),
        title: Text(title),
        content: Text(body),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Start using Pro'))],
      ),
    );
    if (mounted) await _requote();
  }

  Future<void> _checkout(PaymentQuote q) async {
    final changed = await Navigator.pushNamed(context, Routes.checkout, arguments: q);
    if (!mounted) return;
    await app.refreshEntitlements();
    await _requote();
    if (changed == true && mounted && app.isPro) {
      await _done('Pro is active', 'Thank you. Pro runs until ${Fmt.date(app.subscription?.expiresAt)}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final th = Theme.of(context);
    final sub = app.subscription;
    final q = _quote;
    final pro = app.isPro;

    return Scaffold(
      appBar: AppBar(
        title: const Text('SITEBAHI Pro'),
        actions: [
          IconButton(
            tooltip: 'Payment history',
            onPressed: _showHistory,
            icon: const Icon(Icons.receipt_long_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          PageBody(
            maxWidth: 860,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StatusCard(sub: sub, pro: pro, siteCount: app.liveSiteCount),
                Gap.l,

                if (!pro) ...[
                  const SectionTitle(
                    'How long',
                    subtitle: 'Pro is billed monthly. Pay for more months at once if you prefer.',
                    icon: Icons.event_repeat_rounded,
                    padding: EdgeInsets.only(bottom: 8),
                  ),
                  ChipRow<int>(
                    value: _months,
                    onChanged: _setMonths,
                    options: [
                      for (final m in AppConfig.monthOptions) (m, m == 1 ? '1 month' : '$m months'),
                    ],
                  ),
                  Gap.l,
                ],

                SectionTitle(
                  pro ? 'Extend Pro' : 'Have a coupon?',
                  subtitle: 'Codes give 20%, 50% or 100% off. One use per account.',
                  icon: Icons.confirmation_number_outlined,
                  padding: const EdgeInsets.only(bottom: 8),
                ),
                _CouponField(
                  controller: _coupon,
                  applied: q?.coupon,
                  error: q?.couponError,
                  onApply: _requote,
                  onClear: _clearCoupon,
                ),
                Gap.l,

                if (q != null) _QuoteCard(quote: q, months: _months),
                Gap.l,

                if (!pro && !app.trialUsed) ...[
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _trial,
                    icon: const Icon(Icons.timer_outlined, size: 18),
                    label: const Text('Try Pro free for ${AppConfig.trialDays} days'),
                  ),
                  Gap.m,
                  Text(
                    'One trial per account. No card, no payment details — it simply '
                    'stops after ${AppConfig.trialDays} days unless you pay.',
                    style: th.textTheme.labelSmall,
                  ),
                  Gap.l,
                ],

                const SectionTitle(
                  'What you get',
                  icon: Icons.workspace_premium_outlined,
                  padding: EdgeInsets.only(bottom: 8),
                ),
                const _Compare(),
                Gap.l,
                Text(
                  'Payment goes straight to the developer\'s bank account over UPI. '
                  'No auto-debit and no saved card — when the month is up, Pro simply '
                  'stops until you renew.',
                  style: th.textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: q == null
          ? null
          : _PayBar(
              quote: q,
              busy: _busy,
              pro: pro,
              onPay: () => q.isFree ? _redeemFull(q) : _checkout(q),
            ),
    );
  }

  Future<void> _showHistory() async {
    final list = await app.accounts.paymentHistory(app.userId);
    if (!mounted) return;
    await showFormSheet<void>(
      context,
      title: 'Payment history',
      builder: (_) => list.isEmpty
          ? const EmptyState(
              compact: true,
              icon: Icons.receipt_long_outlined,
              title: 'No payments yet',
              message: 'Every purchase, coupon redemption and failed attempt is listed here.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final p in list) _PaymentRow(p: p)],
            ),
    );
  }
}

/// Mirrors `AccountRepo.startPayment`'s method strings without importing the
/// payments service into this screen.
class PayMethodName {
  const PayMethodName._();
  static const couponFull = 'coupon_full';
}

// ---------------------------------------------------------------------------

class _StatusCard extends StatelessWidget {
  final Subscription? sub;
  final bool pro;
  final int siteCount;
  const _StatusCard({required this.sub, required this.pro, required this.siteCount});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final days = sub?.daysLeft ?? 0;
    final expiring = pro && days <= 5;

    return SbCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      color: pro ? Tint.primary(context) : null,
      borderColor: pro ? AppColor.primary.withValues(alpha: .3) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(pro ? Icons.workspace_premium_rounded : Icons.lock_open_rounded,
                  size: 20, color: pro ? Tint.onPrimary(context) : Tint.faint(context)),
              Gap.s,
              Text(pro ? 'Pro is active' : 'You are on Free',
                  style: th.textTheme.titleMedium?.copyWith(
                    color: pro ? Tint.onPrimary(context) : th.colorScheme.onSurface,
                  )),
              if (pro && sub?.source == 'trial') ...[Gap.s, const TagChip('TRIAL')],
            ],
          ),
          const SizedBox(height: 6),
          if (pro)
            Text(
              days <= 0
                  ? 'Ends today.'
                  : 'Ends ${Fmt.date(sub?.expiresAt)} — $days day${days == 1 ? '' : 's'} left.',
              style: th.textTheme.bodyMedium?.copyWith(
                color: expiring ? Tint.onDanger(context) : null,
                fontWeight: expiring ? FontWeight.w600 : null,
              ),
            )
          else
            Text(
              'Free covers $siteCount of ${AppConfig.freeSiteLimit} sites, the basic '
              'calculator and rectangle area. Everything else is Pro.',
              style: th.textTheme.bodyMedium,
            ),
          if (pro && sub?.status == 'expired')
            Text('Renew to continue.', style: th.textTheme.bodySmall?.copyWith(color: Tint.onDanger(context))),
        ],
      ),
    );
  }
}

class _CouponField extends StatelessWidget {
  final TextEditingController controller;
  final Coupon? applied;
  final String? error;
  final Future<void> Function() onApply;
  final Future<void> Function() onClear;

  const _CouponField({
    required this.controller,
    required this.applied,
    required this.error,
    required this.onApply,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SbField(
                controller: controller,
                label: 'Coupon code',
                hint: 'SITEBAHI50',
                capitalization: TextCapitalization.characters,
                onSubmitted: (_) => onApply(),
                suffix: controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: onClear,
                      ),
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 22),
              child: FilledButton.tonal(onPressed: onApply, child: const Text('Apply')),
            ),
          ],
        ),
        if (applied != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(Icons.check_circle_rounded, size: 15, color: Tint.onSuccess(context)),
                Gap.s,
                Expanded(
                  child: Text(
                    '${applied!.code} applied — ${applied!.percent}% off'
                    '${applied!.label == null ? '' : ' (${applied!.label})'}',
                    style: th.textTheme.bodySmall?.copyWith(color: Tint.onSuccess(context)),
                  ),
                ),
              ],
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 15, color: Tint.onDanger(context)),
                Gap.s,
                Expanded(child: Text(error!, style: th.textTheme.bodySmall?.copyWith(color: Tint.onDanger(context)))),
              ],
            ),
          ),
      ],
    );
  }
}

class _QuoteCard extends StatelessWidget {
  final PaymentQuote quote;
  final int months;
  const _QuoteCard({required this.quote, required this.months});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final hasCoupon = quote.discountPaise > 0;

    return SbCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyRow(
            label: 'Pro × $months month${months == 1 ? '' : 's'}',
            paise: quote.grossPaise,
            note: '${Fmt.money(AppConfig.proMonthlyPaise)} per month',
          ),
          // Original price with strikethrough, sale price, and % OFF
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    Fmt.money(quote.originalPaise),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      decoration: TextDecoration.lineThrough,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                Gap.s,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${Fmt.money(quote.grossPaise)} (${quote.planDiscountPercent}% off)',
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (hasCoupon) ...[
            MoneyRow(
              label: 'Coupon ${quote.coupon!.code} (−${quote.coupon!.percent}%)',
              paise: -quote.discountPaise,
              color: Tint.onSuccess(context),
            ),
          ],
          const Divider(height: 18),
          MoneyRow(label: 'To pay', paise: quote.payablePaise, bold: true),
          if (quote.isFree)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Nothing to pay — no payment app will open.',
                style: th.textTheme.labelSmall?.copyWith(color: Tint.onSuccess(context)),
              ),
            ),
        ],
      ),
    );
  }
}

class _PayBar extends StatelessWidget {
  final PaymentQuote quote;
  final bool busy;
  final bool pro;
  final VoidCallback onPay;
  const _PayBar({required this.quote, required this.busy, required this.pro, required this.onPay});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final hasCoupon = quote.discountPaise > 0;
    final originalPaise = quote.originalPaise;
    final salePaise = quote.grossPaise;
    final discountPct = hasCoupon ? quote.planDiscountPercent : AppConfig.discountPercentFor(quote.months);

    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!quote.isFree) ...[
                      Text(
                        Fmt.money(originalPaise),
                        style: th.textTheme.bodyMedium?.copyWith(
                          decoration: TextDecoration.lineThrough,
                          color: th.colorScheme.onSurface,
                        ),
                      ),
                      Gap.xs,
                      Text(
                        '${Fmt.money(salePaise)} ($discountPct% off)',
                        style: th.textTheme.titleLarge?.copyWith(
                          color: Tint.onPrimary(context),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ] else ...[
                      Text(
                        'Free with coupon',
                        style: th.textTheme.titleLarge?.copyWith(color: Tint.onPrimary(context))),
                    ],
                    Text(
                      '${quote.months} month${quote.months == 1 ? '' : 's'} of Pro'
                      '${quote.discountPaise > 0 ? ' • saved ${Fmt.money(quote.discountPaise)}' : ''}',
                      style: th.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              Gap.m,
              FilledButton.icon(
                onPressed: busy ? null : onPay,
                icon: Icon(quote.isFree ? Icons.redeem_rounded : Icons.arrow_forward_rounded, size: 18),
                label: Text(quote.isFree
                    ? 'Redeem'
                    : pro
                        ? 'Extend'
                        : 'Continue'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Compare extends StatelessWidget {
  const _Compare();

  static const _rows = <(String, String, String)>[
    ('Sites', 'Up to ${AppConfig.freeSiteLimit}', 'Unlimited'),
    ('Day book & totals', 'Yes', 'Yes'),
    ('Calculators', 'Basic + Rectangle area', 'All of them'),
    ('Custom formulas', '—', 'Yes'),
    ('Reports (PDF + Excel)', '—', 'All 14'),
    ('RA billing & payments', '—', 'Yes'),
    ('Inventory & measurements', '—', 'Yes'),
    ('Documents & photos', '—', 'Yes'),
    ('Smart alerts', '—', 'Yes'),
    ('Backup & restore', '—', 'Yes'),
  ];

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return SbCard(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                const Expanded(flex: 4, child: SizedBox()),
                Expanded(flex: 3, child: Text('Free', style: th.textTheme.labelMedium, textAlign: TextAlign.center)),
                Expanded(
                  flex: 3,
                  child: Text('Pro',
                      style: th.textTheme.labelMedium?.copyWith(color: Tint.onPrimary(context)),
                      textAlign: TextAlign.center),
                ),
              ],
            ),
          ),
          for (final r in _rows) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Expanded(flex: 4, child: Text(r.$1, style: th.textTheme.bodyMedium)),
                  Expanded(
                    flex: 3,
                    child: Text(r.$2, style: th.textTheme.bodySmall, textAlign: TextAlign.center),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      r.$3,
                      textAlign: TextAlign.center,
                      style: th.textTheme.bodySmall?.copyWith(
                        color: Tint.onPrimary(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  final PaymentRecord p;
  const _PaymentRow({required this.p});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final (color, label) = switch (p.status) {
      'success' => (AppColor.success, 'Paid'),
      'failed' => (AppColor.danger, 'Failed'),
      'pending_verification' => (AppColor.warning, 'Awaiting confirmation'),
      _ => (Tint.faint(context), 'Started'),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SbCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${p.months} month${p.months == 1 ? '' : 's'} • ${p.method.replaceAll('_', ' ')}',
                      style: th.textTheme.titleSmall),
                  Text(
                    '${Fmt.dateTime(p.createdAt)}'
                    '${p.couponCode == null ? '' : ' • ${p.couponCode}'}'
                    '${p.utr == null ? '' : ' • UTR ${p.utr}'}',
                    style: th.textTheme.labelSmall,
                  ),
                  if (p.failureReason != null)
                    Text(p.failureReason!, style: th.textTheme.labelSmall?.copyWith(color: Tint.onDanger(context))),
                ],
              ),
            ),
            Gap.s,
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(Fmt.money(p.payablePaise), style: th.textTheme.titleSmall),
                Text(label, style: th.textTheme.labelSmall?.copyWith(color: Tint.inkOf(context, color))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
