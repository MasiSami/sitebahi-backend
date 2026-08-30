/// Checkout — the screen where money actually moves.
///
/// The flow, and why each step exists:
///
///  1. `startPayment` writes a `payments` row keyed by a deterministic
///     idempotency key, so a double tap re-uses the row instead of buying twice.
///  2. The payer scans the QR — or copies the UPI id and pastes it into their own
///     UPI app. Money goes straight into the owner's bank account.
///  3. The payer types the 12-digit UTR. The row becomes
///     `pending_verification` — **Pro is not granted here**. Opening a payment
///     app proves nothing.
///  4. The owner checks their bank statement and sends back an activation code.
///     Entering it calls `confirmPayment`, which is the single place a paid
///     transaction grants Pro, and is idempotent.
///
/// UPI is the only route on this screen: one account, reached either by handing
/// the payment to an installed UPI app or by scanning the QR. There is no card
/// option, because a card needs a gateway that this build has no key for, and
/// offering a button that cannot possibly charge is worse than not offering it.
///
/// Which of the two UPI routes appears is decided by [Payments.availableMethods],
/// not by this file guessing:
///
///   * Phone — "Pay with a UPI app" comes first. The deep link carries the payee
///     *and the amount*, so the payer confirms rather than types. Copy-and-paste
///     cannot do that: it fills in the payee and leaves the amount to be typed by
///     hand, which is exactly where a mismatched payment comes from. The QR stays
///     underneath for anyone paying from a second device.
///   * PC — QR only, and the note says so. A desktop has no UPI app to open, so
///     telling a Windows user to paste the id into "your UPI app" describes
///     something that is not on the machine in front of them.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/account_repo.dart';
import '../../services/payments.dart';
import '../../ui/widgets.dart';

class CheckoutPage extends StatefulWidget {
  final PaymentQuote quote;
  const CheckoutPage({super.key, required this.quote});

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final _utr = TextEditingController();
  final _code = TextEditingController();

  PaySetup? _setup;
  PaymentRecord? _payment;
  String? _error;
  bool _busy = false;

  /// Set once the payer says they have paid, so the UTR box appears at the
  /// right moment instead of cluttering the first screen.
  bool _claimedPaid = false;

  PaymentQuote get quote => widget.quote;
  AppState get app => context.read<AppState>();

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _utr.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final setup = PaySetup.publisher();
    if (!mounted) return;
    setState(() => _setup = setup);
    // The QR encodes the payment id, so the row has to exist before anything can
    // be drawn. Creating it here rather than behind a button is safe: the id is
    // derived from account + months + coupon, so coming back to this screen
    // re-uses the same row instead of stacking up abandoned ones.
    if (setup.hasVpa) await _ensurePayment();
  }

  // ---- step 1: create (or re-use) the payment row -------------------------

  Future<PaymentRecord?> _ensurePayment() async {
    final existing = _payment;
    if (existing != null) return existing;
    final start = await app.accounts.startPayment(
      userId: app.userId,
      q: quote,
      method: PayMethod.upiQr,
      gateway: 'upi_direct',
    );
    if (!mounted) return null;
    if (start.alreadyPaid) {
      await app.refreshEntitlements();
      if (mounted) Navigator.pop(context, true);
      return null;
    }
    setState(() {
      _payment = start.payment;
      final saved = start.payment.utr;
      if (saved != null && _utr.text.isEmpty) {
        _utr.text = saved;
        _claimedPaid = true;
      }
    });
    return start.payment;
  }

  // ---- step 2: the payer sends the money ----------------------------------

  Future<void> _copyVpa() async {
    await Clipboard.setData(ClipboardData(text: _setup!.vpa));
    if (mounted) showSnack(context, 'UPI id copied — paste it in any UPI app.');
  }

  /// Hands the payment to an installed UPI app, amount already filled in.
  ///
  /// Only reachable where [Payments.availableMethods] says the intent is
  /// possible, i.e. Android and iOS. A failure here is not fatal — the QR is
  /// still on screen — so it is reported and nothing else changes.
  Future<void> _payWithApp(PaySetup setup) async {
    final p = await _ensurePayment();
    if (p == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await Payments(setup).upi.open(
          amountPaise: p.payablePaise,
          reference: p.id,
          note: Payments(setup).noteFor(p.months),
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      // Not shown as a payment error: nothing was charged and nothing failed on
      // our side. The QR below still works.
      _error = r.opened ? null : r.error;
    });
    if (r.opened) {
      showSnack(context, 'Finish the payment in your UPI app, then come back '
          'and enter the UTR.');
    }
  }

  // ---- step 3: UTR ---------------------------------------------------------

  Future<void> _submitUtr() async {
    final utr = _utr.text.trim();
    if (!UpiDirectGateway.validUtr(utr)) {
      setState(() => _error = 'A UTR is exactly 12 digits. Check your payment app\'s receipt.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final p = await _ensurePayment();
    if (p == null || !mounted) return;
    final r = await app.accounts.submitUtr(p.id, utr);
    final fresh = await app.accounts.payment(p.id);
    if (!mounted) return;
    setState(() {
      _payment = fresh;
      _busy = false;
      // A refusal here is almost always the same mistake — the UTR of a payment
      // already used — so it belongs beside the field, not in a snackbar that
      // slides away while they are still reading it.
      _error = r.ok ? null : r.message;
    });
    if (r.ok) {
      showSnack(context, 'Reference saved. Send it to the owner to switch Pro on.');
    }
  }

  Future<void> _shareDetails() async {
    final p = _payment;
    if (p == null) return;
    final text = 'SITEBAHI Pro activation request\n'
        'Account: ${app.user?.phone ?? app.user?.email ?? app.userId}\n'
        'Account id: ${app.userId}\n'
        'Months: ${p.months}\n'
        'Amount paid: ${Fmt.money(p.payablePaise)}\n'
        '${p.couponCode == null ? '' : 'Coupon: ${p.couponCode}\n'}'
        'UTR: ${p.utr ?? _utr.text.trim()}\n'
        'Payment ref: ${p.id}';
    await Share.share(text, subject: 'SITEBAHI Pro activation');
  }

  // ---- step 4: activation code -------------------------------------------

  Future<void> _activate() async {
    final p = _payment;
    if (p == null) return;
    final reference = (p.utr ?? _utr.text).trim();
    if (reference.isEmpty) {
      setState(() => _error = 'Enter the UTR first.');
      return;
    }
    final ok = ActivationCode.verify(
      input: _code.text,
      userId: p.userId,
      months: p.months,
      reference: reference,
      paymentId: p.id,
    );
    if (!ok) {
      setState(() => _error = 'That activation code does not match this payment. '
          'Check that the UTR and the payment ref are exactly as you sent them.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await app.accounts.confirmPayment(p.id, gatewayPaymentId: 'offline:${_code.text.trim()}');
    await app.refreshEntitlements();
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _error = r.message);
    }
  }

  Future<void> _cancel() async {
    final p = _payment;
    if (p == null || p.status == 'success') {
      if (mounted) Navigator.pop(context, false);
      return;
    }
    final ok = await confirm(
      context,
      title: 'Leave this payment?',
      message: 'If you have already paid, keep the UTR safe — you can enter it '
          'again from Plans ▸ Payment history.',
      yes: 'Leave',
      no: 'Stay',
    );
    if (ok && mounted) Navigator.pop(context, false);
  }

  @override
  Widget build(BuildContext context) {
    final setup = _setup;
    final th = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pay for Pro'),
        leading: IconButton(onPressed: _cancel, icon: const Icon(Icons.arrow_back_rounded)),
      ),
      body: setup == null
          ? const LoadingState(message: 'Getting payment options…')
          : ListView(
              padding: const EdgeInsets.only(bottom: 40),
              children: [
                PageBody(
                  maxWidth: 720,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _AmountCard(quote: quote),
                      Gap.l,

                      if (!setup.hasVpa)
                        _NotSetUp(th: th)
                      else ...[
                        if (Payments(setup).availableMethods().contains(PayMethod.upiIntent)) ...[
                          const SectionTitle(
                            'Pay from this phone',
                            subtitle: 'Opens your UPI app with the payee and the '
                                'amount already filled in.',
                            icon: Icons.account_balance_wallet_rounded,
                            padding: EdgeInsets.only(bottom: 10),
                          ),
                          FilledButton.icon(
                            onPressed: _busy ? null : () => _payWithApp(setup),
                            icon: const Icon(Icons.open_in_new_rounded, size: 18),
                            label: const Text('Pay with a UPI app'),
                          ),
                          Gap.l,
                          const _OrDivider(),
                          Gap.l,
                        ],
                        SectionTitle(
                          Payments(setup).availableMethods().contains(PayMethod.upiIntent)
                              ? 'Or scan from another device'
                              : 'Scan this code to pay',
                          subtitle: 'Works with every UPI app — Google Pay, PhonePe, '
                              'Paytm, or your own bank app.',
                          icon: Icons.qr_code_2_rounded,
                          padding: const EdgeInsets.only(bottom: 10),
                        ),
                        _qr(setup),
                      ],

                      if (_error != null) ...[
                        Gap.l,
                        _Note(text: _error!, tone: AppColor.danger, icon: Icons.error_outline_rounded),
                      ],

                      if (setup.hasVpa) ...[
                        Gap.xl,
                        const Divider(height: 1),
                        Gap.l,
                        _paidBlock(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  // ---- blocks -------------------------------------------------------------

  Widget _qr(PaySetup setup) {
    final th = Theme.of(context);
    final p = _payment;

    // The row is created in initState, so this is a blink at most — but the
    // amount line underneath has to say the real payable figure, and that comes
    // off the row, so nothing is drawn until it exists.
    if (p == null) {
      return SizedBox(
        height: 260,
        child: Center(
          child: _error == null
              ? const CircularProgressIndicator(strokeWidth: 2.5)
              : OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() {
                            _busy = true;
                            _error = null;
                          });
                          await _ensurePayment();
                          if (mounted) setState(() => _busy = false);
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Try again'),
                ),
        ),
      );
    }

    final payload = Payments(setup).upi.qrPayload(
          amountPaise: p.payablePaise,
          reference: p.id,
          note: Payments(setup).noteFor(p.months),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SbCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: R.rCard),
                child: QrImageView(
                  data: payload,
                  version: QrVersions.auto,
                  size: 220,
                  gapless: true,
                  backgroundColor: Colors.white,
                  errorStateBuilder: (_, __) => const SizedBox(
                    height: 220,
                    child: Center(child: Text('Could not draw the QR.')),
                  ),
                ),
              ),
              Gap.m,
              Text('${Fmt.money(p.payablePaise)} to ${setup.vpa}', style: th.textTheme.titleSmall),
              Text('The amount is already filled in — nothing to type.',
                  style: th.textTheme.bodySmall, textAlign: TextAlign.center),
              Gap.m,
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _copyVpa,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy UPI id'),
                  ),
                ],
              ),
            ],
          ),
        ),
        Gap.m,
        // What to do next depends on what the payer is sitting in front of. A
        // phone cannot scan a code on its own screen; a PC has no UPI app to
        // paste into at all, and `blockedReason` is where that sentence lives so
        // the screen and the payment layer cannot drift apart.
        if (PaySetup.canLaunchUpiApp)
          const _Note(
            text: 'Paying from this same device? Use "Pay with a UPI app" above — '
                'or tap "Copy UPI id", paste it as the payee and send the amount '
                'shown.',
            tone: AppColor.info,
            icon: Icons.smartphone_rounded,
          )
        else
          _Note(
            text: Payments(setup).blockedReason(PayMethod.upiIntent) ??
                'Scan this code with your phone.',
            tone: AppColor.info,
            icon: Icons.smartphone_rounded,
          ),
        Gap.s,
        _Note(
          text: 'Paying to ${setup.vpa}. Money reaches the account directly — '
              'SITEBAHI never holds it.',
          tone: Tint.muted(context),
          icon: Icons.info_outline_rounded,
        ),
      ],
    );
  }

  /// Everything after the money has left the payer's account.
  Widget _paidBlock() {
    final th = Theme.of(context);
    final p = _payment;
    final waiting = p?.status == 'pending_verification';

    if (!_claimedPaid && !waiting) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () async {
            setState(() => _claimedPaid = true);
            await _ensurePayment();
          },
          icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
          label: const Text('I have already paid'),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(
          'Confirm your payment',
          subtitle: 'Pro switches on only after the transfer is confirmed — '
              'not when a payment app opens.',
          icon: Icons.verified_outlined,
          padding: EdgeInsets.only(bottom: 10),
        ),
        SbField(
          controller: _utr,
          label: 'UTR / reference number (12 digits)',
          hint: '123456789012',
          helper: 'In your UPI app: open the payment ▸ "UTR" or "Transaction ID".',
          keyboardType: TextInputType.number,
          capitalization: TextCapitalization.none,
          onSubmitted: (_) => _submitUtr(),
        ),
        Gap.m,
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _busy ? null : _submitUtr,
                icon: const Icon(Icons.save_outlined, size: 17),
                label: const Text('Save reference'),
              ),
            ),
            if (waiting) ...[
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _shareDetails,
                  icon: const Icon(Icons.send_rounded, size: 17),
                  label: const Text('Send to owner'),
                ),
              ),
            ],
          ],
        ),
        if (waiting) ...[
          Gap.l,
          _Note(
            text: 'Reference saved. Tap "Send to owner" above to pass these details on, '
                'and you will get an 8-character activation code back.',
            tone: AppColor.info,
            icon: Icons.hourglass_top_rounded,
          ),
          Gap.l,
          SbField(
            controller: _code,
            label: 'Activation code',
            hint: 'XXXX-XXXX',
            capitalization: TextCapitalization.characters,
            onSubmitted: (_) => _activate(),
          ),
          Gap.m,
          FilledButton.icon(
            onPressed: _busy ? null : _activate,
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('Turn on Pro'),
          ),
          Gap.m,
          Text(
            'The code is tied to this account, these ${p!.months} month'
            '${p.months == 1 ? '' : 's'} and this UTR, so it works once and only here.',
            style: th.textTheme.labelSmall,
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _AmountCard extends StatelessWidget {
  final PaymentQuote quote;
  const _AmountCard({required this.quote});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return SbCard(
      color: Tint.primary(context),
      borderColor: AppColor.primary.withValues(alpha: .3),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('AMOUNT TO PAY',
                    style: th.textTheme.labelSmall?.copyWith(letterSpacing: 1.1, color: Tint.onPrimary(context))),
                Text(Fmt.money(quote.payablePaise),
                    style: th.textTheme.headlineSmall?.copyWith(color: Tint.onPrimary(context))),
                Text(
                  '${AppConfig.appName} Pro • ${quote.months} month${quote.months == 1 ? '' : 's'}'
                  '${quote.coupon == null ? '' : ' • ${quote.coupon!.code} −${quote.coupon!.percent}%'}',
                  style: th.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          Icon(Icons.workspace_premium_rounded, size: 34, color: Tint.onPrimary(context)),
        ],
      ),
    );
  }
}

class _NotSetUp extends StatelessWidget {
  final ThemeData th;
  const _NotSetUp({required this.th});

  @override
  Widget build(BuildContext context) => SbCard(
        color: Tint.warning(context),
        borderColor: AppColor.warning.withValues(alpha: .4),
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.settings_suggest_outlined, size: 19, color: Tint.onWarning(context)),
                Gap.s,
                Text('Payments are not set up yet',
                    style: th.textTheme.titleSmall?.copyWith(color: Tint.onWarning(context))),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'This build was made without a UPI id, so there is nothing to pay '
              'into. Nothing you can do on this screen will fix that — please '
              'contact whoever gave you the app.',
              style: th.textTheme.bodySmall,
            ),
          ],
        ),
      );
}

class _Note extends StatelessWidget {
  final String text;
  final Color tone;
  final IconData icon;
  const _Note({required this.text, required this.tone, required this.icon});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    // [tone] is passed as a semantic colour, and every one of these notes is
    // 11px text with no wash behind it — AppColor.info on the dark scaffold is
    // 3.62:1. inkOf turns a fill into the ink for that fill and leaves an
    // already-resolved colour alone, which is what the muted note passes.
    final ink = Tint.inkOf(context, tone);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: ink),
        Gap.s,
        Expanded(child: Text(text, style: th.textTheme.labelSmall?.copyWith(color: ink, height: 1.45))),
      ],
    );
  }
}

/// Separates the two ways of paying, so the QR underneath reads as an
/// alternative rather than a second step the payer still has to complete.
class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Row(
      children: [
        const Expanded(child: Divider(height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('or', style: th.textTheme.labelSmall?.copyWith(color: Tint.muted(context))),
        ),
        const Expanded(child: Divider(height: 1)),
      ],
    );
  }
}
