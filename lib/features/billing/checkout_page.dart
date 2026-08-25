/// Checkout — the screen where money actually moves.
///
/// The flow, and why each step exists:
///
///  1. `startPayment` writes a `payments` row keyed by a deterministic
///     idempotency key, so a double tap re-uses the row instead of buying twice.
///  2. The payer picks a UPI app (Google Pay / PhonePe / Paytm / any) or scans
///     the QR. Money goes straight into the owner's bank account.
///  3. The payer types the 12-digit UTR. The row becomes
///     `pending_verification` — **Pro is not granted here**. Opening a payment
///     app proves nothing.
///  4. The owner checks their bank statement and sends back an activation code.
///     Entering it calls `confirmPayment`, which is the single place a paid
///     transaction grants Pro, and is idempotent.
///
/// Card and net banking need a gateway; when no Razorpay key is configured the
/// option is disabled with the reason shown, never faked.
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
  String _method = PayMethod.upiIntent;
  UpiApp _upiApp = UpiApp.any;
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
    final setup = await PaySetup.load(app.settings);
    if (!mounted) return;
    final pay = Payments(setup);
    final available = pay.availableMethods();
    setState(() {
      _setup = setup;
      if (available.isNotEmpty && !available.contains(_method)) _method = available.first;
    });
  }

  // ---- step 1: create (or re-use) the payment row -------------------------

  Future<PaymentRecord?> _ensurePayment() async {
    final existing = _payment;
    if (existing != null) return existing;
    final start = await app.accounts.startPayment(
      userId: app.userId,
      q: quote,
      method: _method,
      appHint: _method == PayMethod.upiIntent ? _upiApp.id : null,
      gateway: _method == PayMethod.card || _method == PayMethod.netbanking ? 'razorpay' : 'upi_direct',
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

  // ---- step 2: hand off to a UPI app or show the QR -----------------------

  Future<void> _payByApp(UpiApp target) async {
    setState(() {
      _upiApp = target;
      _error = null;
      _busy = true;
    });
    final p = await _ensurePayment();
    if (p == null || !mounted) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    final launch = await Payments(_setup!).upi.open(
          amountPaise: p.payablePaise,
          reference: p.id,
          note: Payments(_setup!).noteFor(p.months),
          app: target,
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = launch.error;
      if (launch.opened) _claimedPaid = true;
    });
  }

  Future<void> _copyVpa() async {
    await Clipboard.setData(ClipboardData(text: _setup!.vpa));
    if (mounted) showSnack(context, 'UPI id copied — paste it in any UPI app.');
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
    await app.accounts.submitUtr(p.id, utr);
    final fresh = await app.accounts.payment(p.id);
    if (!mounted) return;
    setState(() {
      _payment = fresh;
      _busy = false;
    });
    showSnack(context, 'Reference saved. Send it to the owner to switch Pro on.');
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
    );
    if (!ok) {
      setState(() => _error = 'That activation code does not match this payment. '
          'Check the UTR is exactly as you sent it.');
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

                      if (!setup.hasVpa && !setup.hasRazorpay)
                        _NotSetUp(th: th)
                      else ...[
                        const SectionTitle(
                          'How do you want to pay?',
                          icon: Icons.account_balance_wallet_outlined,
                          padding: EdgeInsets.only(bottom: 8),
                        ),
                        _MethodPicker(
                          setup: setup,
                          value: _method,
                          onChanged: (m) => setState(() {
                            _method = m;
                            _error = null;
                          }),
                        ),
                        Gap.l,
                        if (_method == PayMethod.upiIntent) _upiApps(setup),
                        if (_method == PayMethod.upiQr) _qr(setup),
                        if (_method == PayMethod.card || _method == PayMethod.netbanking) _cardBlock(setup),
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

  Widget _upiApps(PaySetup setup) {
    final th = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in UpiApp.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SbCard(
              onTap: _busy ? null : () => _payByApp(a),
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
              child: Row(
                children: [
                  Icon(_upiIcon(a), size: 21, color: AppColor.primaryDark),
                  Gap.m,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.label, style: th.textTheme.titleSmall),
                        Text(
                          a == UpiApp.any
                              ? 'Let the phone show every UPI app installed'
                              : 'Opens ${a.label} with the amount filled in',
                          style: th.textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_rounded, size: 17, color: AppColor.faint),
                ],
              ),
            ),
          ),
        Gap.s,
        _Note(
          text: 'Paying to ${setup.vpa}. Money reaches the account directly — '
              'SITEBAHI never holds it.',
          tone: AppColor.muted,
          icon: Icons.info_outline_rounded,
        ),
      ],
    );
  }

  static IconData _upiIcon(UpiApp a) => switch (a) {
        UpiApp.gpay => Icons.g_mobiledata_rounded,
        UpiApp.phonepe => Icons.phone_android_rounded,
        UpiApp.paytm => Icons.account_balance_wallet_rounded,
        UpiApp.any => Icons.apps_rounded,
      };

  Widget _qr(PaySetup setup) {
    final th = Theme.of(context);
    final p = _payment;

    if (p == null) {
      // The QR encodes the payment id, so the row has to exist first.
      return Center(
        child: FilledButton.icon(
          onPressed: _busy ? null : () async {
            setState(() => _busy = true);
            await _ensurePayment();
            if (mounted) setState(() => _busy = false);
          },
          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
          label: const Text('Show the QR code'),
        ),
      );
    }

    final payload = Payments(setup).upi.qrPayload(
          amountPaise: p.payablePaise,
          reference: p.id,
          note: Payments(setup).noteFor(p.months),
        );

    return SbCard(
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
          Text('Scan with any UPI app', style: th.textTheme.titleSmall),
          Text('${Fmt.money(p.payablePaise)} to ${setup.vpa}', style: th.textTheme.bodySmall),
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
    );
  }

  Widget _cardBlock(PaySetup setup) {
    if (!setup.hasRazorpay) {
      return _Note(
        text: RazorpayGateway.unavailableMessage,
        tone: AppColor.warning,
        icon: Icons.credit_card_off_rounded,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  final p = await _ensurePayment();
                  if (p == null || !mounted) return;
                  final r = await Payments(setup).razorpay.open(payment: p);
                  if (!mounted) return;
                  setState(() {
                    _busy = false;
                    _error = r.error;
                  });
                },
          icon: const Icon(Icons.credit_card_rounded, size: 18),
          label: Text('Pay ${Fmt.money(quote.payablePaise)} by card'),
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
            text: 'Reference saved. Send these details to ${AppConfig.supportEmail} '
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
      color: AppColor.primaryTint,
      borderColor: AppColor.primary.withValues(alpha: .3),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('AMOUNT TO PAY',
                    style: th.textTheme.labelSmall?.copyWith(letterSpacing: 1.1, color: AppColor.primaryDark)),
                Text(Fmt.money(quote.payablePaise),
                    style: th.textTheme.headlineSmall?.copyWith(color: AppColor.primaryDark)),
                Text(
                  '${AppConfig.appName} Pro • ${quote.months} month${quote.months == 1 ? '' : 's'}'
                  '${quote.coupon == null ? '' : ' • ${quote.coupon!.code} −${quote.coupon!.percent}%'}',
                  style: th.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          const Icon(Icons.workspace_premium_rounded, size: 34, color: AppColor.primary),
        ],
      ),
    );
  }
}

class _MethodPicker extends StatelessWidget {
  final PaySetup setup;
  final String value;
  final ValueChanged<String> onChanged;
  const _MethodPicker({required this.setup, required this.value, required this.onChanged});

  static const _all = [PayMethod.upiIntent, PayMethod.upiQr, PayMethod.card];

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final pay = Payments(setup);
    final available = pay.availableMethods();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in _all)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SbCard(
              onTap: available.contains(m) ? () => onChanged(m) : null,
              color: m == value ? AppColor.primaryTint : null,
              borderColor: m == value ? AppColor.primary.withValues(alpha: .4) : null,
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
              child: Row(
                children: [
                  Icon(
                    m == value ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    size: 19,
                    color: available.contains(m) ? AppColor.primary : AppColor.faint,
                  ),
                  Gap.m,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PayMethod.label(m),
                          style: th.textTheme.titleSmall?.copyWith(
                            color: available.contains(m) ? null : AppColor.faint,
                          ),
                        ),
                        Text(
                          pay.blockedReason(m) ??
                              switch (m) {
                                PayMethod.upiIntent => 'Google Pay, PhonePe, Paytm or any UPI app',
                                PayMethod.upiQr => 'Scan with the phone that has your UPI app',
                                _ => 'Debit, credit or net banking',
                              },
                          style: th.textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _NotSetUp extends StatelessWidget {
  final ThemeData th;
  const _NotSetUp({required this.th});

  @override
  Widget build(BuildContext context) => SbCard(
        color: AppColor.warningTint,
        borderColor: AppColor.warning.withValues(alpha: .4),
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.settings_suggest_outlined, size: 19, color: Color(0xFF92400E)),
                Gap.s,
                Text('Payments are not set up yet',
                    style: th.textTheme.titleSmall?.copyWith(color: const Color(0xFF92400E))),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'This build has no UPI id and no gateway key, so there is nothing to '
              'pay into. Open Settings ▸ Payment Setup and add the UPI id that '
              'should receive the money.',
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: tone),
        Gap.s,
        Expanded(child: Text(text, style: th.textTheme.labelSmall?.copyWith(color: tone, height: 1.45))),
      ],
    );
  }
}
