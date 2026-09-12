/// Checkout — the screen where money actually moves.
///
/// There are two ways off this screen, and the difference between them is who
/// has to do something next.
///
/// **The automatic one, when the build has an endpoint with a gateway behind it.**
///
///  1. `startPayment` writes a `payments` row keyed by a deterministic
///     idempotency key, so a double tap re-uses the row instead of buying twice.
///  2. "Pay now" asks the owner's endpoint for a hosted payment page for that
///     row and opens it in the browser. The endpoint recomputes the price
///     itself, so a patched app cannot ask for a cheaper one.
///  3. The payer pays — card, UPI, net banking, wallet, whatever the gateway
///     offers. Nothing about the card comes anywhere near this app.
///  4. This screen polls the endpoint, which asks the gateway. On a **signed**
///     `paid`, `confirmPayment` runs and Pro is on. Nobody typed anything, and
///     the sale appears on the owner's Master admin screen by itself.
///
/// **The manual one, which is always underneath and is the only one when there
/// is no endpoint.**
///
///  1. The payer copies the UPI id and pastes it into their own UPI app. Money
///     goes straight into the owner's bank account.
///  2. The payer types the 12-digit UTR. The row becomes
///     `pending_verification` — **Pro is not granted here**. Opening a payment
///     app proves nothing.
///  3. The owner checks their bank statement and sends back an activation code.
///     Entering it calls `confirmPayment`, which is the single place a paid
///     transaction grants Pro, and is idempotent.
///
/// Why both, rather than replacing one with the other: a UPI transfer into a
/// personal account notifies nobody but that bank, so the manual path is the only
/// one that can work with no gateway — and it is also the one that still works
/// when the endpoint is unreachable. Neither route is ever hidden from the
/// other's failure.
///
/// **WHAT USED TO BE HERE AND IS NOT ANY MORE: a QR code.** It was the headline of
/// the manual route and it is gone entirely — the dependency too, not merely the
/// widget. Three reasons, in the order they matter. A QR is a picture of a payee,
/// so it can be screenshotted and forwarded and paid weeks later against a
/// reference already spent. Nothing that reads one can be told what name to show,
/// so the payer sees whatever name the bank holds — the complaint the gateway
/// exists to answer. And a payer on a phone cannot scan a code on that same
/// phone's screen, which is most of the people who saw it. What replaced it is a
/// copyable id and a copyable amount.
///
/// Which UPI route appears is decided by [Payments.availableMethods], not by this
/// file guessing:
///
///   * Phone — "Pay with a UPI app" comes first. The deep link carries the payee
///     *and the amount*, so the payer confirms rather than types. Copy-and-paste
///     cannot do that: it fills in the payee and leaves the amount to be pasted
///     separately, which is where a mismatched payment comes from. The copy block
///     stays underneath for anyone paying from a second device.
///   * PC — the copy block only, and the note says so. A desktop has no UPI app
///     to open, so telling a Windows user to tap "Pay with a UPI app" describes
///     something that is not on the machine in front of them.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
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

class _CheckoutPageState extends State<CheckoutPage> with WidgetsBindingObserver {
  final _utr = TextEditingController();
  final _code = TextEditingController();

  PaySetup? _setup;
  PaymentRecord? _payment;
  String? _error;
  bool _busy = false;

  // Direct UPI flow state
  bool _upiLaunched = false;
  bool _paymentConfirmed = false;

  /// Whether the owner's endpoint can actually open a payment page, as answered
  /// by the endpoint itself in [_init].
  ///
  /// Not derived from the build's configuration, because those two are not the
  /// same thing and the difference is a screen a paying customer sees. The owner
  /// adds gateway keys to their script whenever they like, with no rebuild, so a
  /// build carrying an endpoint URL may or may not have a gateway behind it
  /// today. Assuming it does shows a card button that dies with `no-gateway`;
  /// assuming it does not hides a gateway that works. So it is asked.
  ///
  /// Starts false so the first frame — drawn before the answer arrives — offers
  /// the UPI route, which is always real. See [PayGateway.ready].
  bool _autoReady = false;

  /// The gateway page that was opened, once it has been. Its presence is what
  /// says "this purchase is being watched" — it survives the payer switching
  /// away, which a bool named `_waiting` would not have made obvious.
  PayLink? _link;

  /// The repeating ask. Non-null only while a gateway payment is outstanding.
  Timer? _poll;
  int _polls = 0;
  bool _checking = false;

  /// What the gateway route has to say, in a sentence a payer can act on. Kept
  /// apart from [_error] because "still waiting" is not an error and must not be
  /// painted red.
  String? _autoNote;

  /// Ten minutes at four seconds. Long enough for a bank's OTP page on a bad
  /// connection, short enough that an abandoned tab stops asking. Nothing is lost
  /// when it stops: "Check now" is still there, and so is the UTR box.
  static const _maxPolls = 150;
  static const _pollEvery = Duration(seconds: 4);

  /// Set once the payer says they have paid, so the UTR box appears at the
  /// right moment instead of cluttering the first screen.
  bool _claimedPaid = false;

  PaymentQuote get quote => widget.quote;
  AppState get app => context.read<AppState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _utr.dispose();
    _code.dispose();
    super.dispose();
  }

  /// Coming back from the browser is the moment the answer is most likely to have
  /// changed, so it is asked for immediately rather than waiting up to four
  /// seconds for the timer. On Windows the timer is what does the work, because
  /// an external browser does not necessarily take the app out of `resumed`.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _link != null) _checkNow(byHand: false);
  }

  Future<void> _init() async {
    final setup = PaySetup.publisher();
    if (!mounted) return;
    setState(() => _setup = setup);
    // Asked once per screen, and awaited before the row is made so the screen
    // settles into its final shape in one step instead of sprouting a card
    // button a second after the payer has started reading. `isConfigured` gates
    // it first so a build with no endpoint spends no time on a request that
    // cannot succeed.
    if (Payments(setup).auto.isConfigured) {
      final ready = await Payments(setup).auto.ready();
      if (!mounted) return;
      setState(() => _autoReady = ready);
    }
    // The payable figure is read off the row, so the row has to exist before the
    // amount can be shown. Creating it here rather than behind a button is safe:
    // the id is derived from account + months + coupon, so coming back to this
    // screen re-uses the same row instead of stacking up abandoned ones.
    if (setup.hasVpa || _autoReady) {
      final p = await _ensurePayment();
      // A payment that was left on a gateway page — battery died, tab closed —
      // is asked about the moment the screen opens again. Without this the buyer
      // would have to pay a second time to find out they had already paid.
      if (p != null && p.gatewayOrderId != null && p.status != 'success') {
        setState(() {
          _link = PayLink(url: '', id: p.gatewayOrderId!, paise: p.payablePaise);
          _autoNote = 'Checking an earlier payment attempt…';
        });
        _startPolling();
        await _checkNow(byHand: false);
      }
    }
  }

  // ---- step 1: create (or re-use) the payment row -------------------------

  Future<PaymentRecord?> _ensurePayment() async {
    final existing = _payment;
    if (existing != null) return existing;
    final start = await app.accounts.startPayment(
      userId: app.userId,
      q: quote,
      method: PayMethod.upiManual,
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

  /// The automatic route: a gateway page, then a signed answer about it.
  Future<void> _payAutomatically() async {
    final p = await _ensurePayment();
    if (p == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _autoNote = null;
    });
    // The gateway call, the order it creates and the re-read of the payment are
    // one guarded run. A throw part-way used to freeze this screen, and it is the
    // one screen where freezing costs money: the payment page may already exist
    // at the gateway with the payer's money on the way to it.
    final PayLaunch launch;
    final PayLink? link;
    try {
      final r = await const AutoPayGateway().open(
        payment: p,
        email: app.user?.email,
        name: app.user?.name,
      );
      launch = r.launch;
      // The link id is stored even when the browser refused to open, because the
      // page exists at the gateway either way and the payer may finish it by
      // pasting the address. Losing the reference would orphan a real payment.
      link = r.link;
      if (link != null) {
        await app.accounts.attachGatewayOrder(p.id, orderId: link.id, method: PayMethod.paymentPage);
        final fresh = await app.accounts.payment(p.id);
        if (!mounted) return;
        if (fresh != null) _payment = fresh;
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _autoNote = null;
          _error = 'The payment page could not be opened. If one did open in your '
              'browser, finish it there — otherwise pay by UPI below.';
        });
      }
      return;
    }
    if (!mounted) return;

    setState(() {
      _busy = false;
      _link = link;
      _error = launch.opened ? null : launch.error;
      _autoNote = launch.opened
          ? 'Waiting for the payment. Finish it in the page that just opened — '
              'Pro switches on here by itself, you do not have to type anything.'
          : null;
    });
    if (launch.opened) _startPolling();
  }

  void _startPolling() {
    _poll?.cancel();
    _polls = 0;
    _poll = Timer.periodic(_pollEvery, (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (++_polls > _maxPolls) {
        t.cancel();
        setState(() => _autoNote = 'Stopped checking after ten minutes. If you have '
            'paid, tap "Check now" — nothing is lost.');
        return;
      }
      _checkNow(byHand: false);
    });
  }

  /// Asks the endpoint once. [byHand] only changes what is said afterwards: a
  /// payer who pressed a button is owed an answer even when the answer is "not
  /// yet", while the timer must not put a message on screen every four seconds.
  Future<void> _checkNow({required bool byHand}) async {
    final p = _payment;
    if (p == null || _checking) return;
    if (p.status == 'success') return;
    _checking = true;
    if (byHand && mounted) setState(() => _busy = true);
    // `_checking` is the re-entry guard for both the timer and the button, so a
    // throw that left it true would silently stop every future check on this
    // screen — the poll would keep firing and keep returning at the first line.
    // The finally is what makes a failed check cost one check rather than all of
    // them.
    final PayLinkStatus st;
    try {
      st = await const AutoPayGateway().check(p.id);
    } catch (_) {
      if (mounted && byHand) {
        setState(() {
          _busy = false;
          _autoNote = 'Could not reach the payment page just now. Check again in '
              'a moment.';
        });
      }
      return;
    } finally {
      _checking = false;
    }
    if (!mounted) return;

    if (st.isPaid) {
      _poll?.cancel();
      // The one call that grants Pro. `confirmPayment` is idempotent, so a timer
      // tick that overlaps a manual check cannot activate twice or double-count
      // the sale in the owner's totals.
      final bool granted;
      final String? failure;
      try {
        final r = await app.accounts.confirmPayment(
          p.id,
          gatewayPaymentId: st.gatewayPaymentId,
          gatewaySignature: 'auto-verified',
        );
        await app.refreshEntitlements();
        granted = r.ok;
        failure = r.message;
      } catch (_) {
        // The gateway has said the money arrived, so this never claims failure.
        if (mounted) {
          setState(() {
            _busy = false;
            _error = 'The payment went through but this screen could not finish. '
                'Close it and open Plans again.';
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() => _busy = false);
      if (granted) {
        showSnack(context, 'Payment received — Pro is on.');
        Navigator.pop(context, true);
      } else {
        setState(() => _error = failure);
      }
      return;
    }

    setState(() {
      _busy = false;
      switch (st.state) {
        case PayLinkState.pending:
          if (byHand) {
            _autoNote = st.message ??
                'Not received yet. If you have just paid, give it a few seconds and '
                    'check again.';
          }
        case PayLinkState.cancelled:
        case PayLinkState.expired:
          _poll?.cancel();
          _autoNote = null;
          _error = st.state == PayLinkState.cancelled
              ? 'That payment was cancelled, so nothing was charged. Tap "Pay now" '
                  'to try again, or pay by UPI id below.'
              : 'That payment page expired. Tap "Pay now" for a fresh one.';
          _link = null;
        case PayLinkState.unsigned:
        case PayLinkState.unsupported:
          // Both mean the automatic route cannot finish this purchase. The UTR
          // box is opened rather than merely offered, because the payer may have
          // already paid and the reference is now the only way through.
          _poll?.cancel();
          _autoNote = null;
          _error = st.message;
          _claimedPaid = true;
        case PayLinkState.paid:
          break; // handled above
      }
    });
  }

  Future<void> _copyVpa() async {
    await Clipboard.setData(ClipboardData(text: _setup!.vpa));
    if (mounted) showSnack(context, 'UPI id copied — paste it in any UPI app.');
  }

  /// Copies one field and says which one, because two Copy buttons sitting next
  /// to each other with one confirmation between them is how a payer ends up
  /// pasting an amount into the payee box.
  Future<void> _copy(String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showSnack(context, '$what copied.');
  }

  /// Hands the payment to an installed UPI app, amount already filled in.
  ///
  /// Only reachable where [Payments.availableMethods] says the intent is
  /// possible, i.e. Android and iOS. A failure here is not fatal — the UPI id is
  /// still on screen — so it is reported and nothing else changes.
  Future<void> _payWithApp(PaySetup setup) async {
    final p = await _ensurePayment();
    if (p == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // Handing off to a UPI app can throw on a device where the platform channel
    // is missing or the intent is refused outright. Nothing has been charged in
    // that case, and the copy-the-id block below still works, so this reports and
    // gets out of the way rather than blocking the screen.
    final PayLaunch r;
    try {
      r = await Payments(setup).upi.open(
            amountPaise: p.payablePaise,
            reference: p.id,
            note: Payments(setup).noteFor(p.months),
          );
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'No UPI app could be opened. Copy the UPI id below and pay '
              'from your payment app instead.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      // Not shown as a payment error: nothing was charged and nothing failed on
      // our side. The copy-the-id block below still works.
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
    // The UTR is the payer's only proof that money left their account, so a
    // frozen Submit here is worse than a plain error: they cannot tell whether it
    // was recorded and the number is not stored anywhere else. The field keeps
    // what they typed, so trying again costs one tap.
    final bool ok;
    final String? failure;
    try {
      final p = await _ensurePayment();
      if (p == null || !mounted) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final r = await app.accounts.submitUtr(p.id, utr);
      final fresh = await app.accounts.payment(p.id);
      if (!mounted) return;
      _payment = fresh;
      ok = r.ok;
      failure = r.message;
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'That reference was not saved. Check the connection and press '
              'Submit again — the number in the box is still yours.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      // A refusal here is almost always the same mistake — the UTR of a payment
      // already used — so it belongs beside the field, not in a snackbar that
      // slides away while they are still reading it.
      _error = ok ? null : failure;
    });
    if (ok) {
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
    // Both awaits in one guard. The bad case is `refreshEntitlements` throwing
    // after `confirmPayment` succeeded: Pro is on and the activation code is
    // spent, and a frozen screen would read as a failure and send somebody back
    // to the owner for a second code. So the message points at the history rather
    // than claiming anything about the outcome.
    final bool confirmed;
    final String? failure;
    try {
      final r = await app.accounts.confirmPayment(p.id, gatewayPaymentId: 'offline:${_code.text.trim()}');
      await app.refreshEntitlements();
      confirmed = r.ok;
      failure = r.message;
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Something went wrong. Close this screen and open Plans ▸ '
              'Payment history to see whether it went through.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (confirmed) {
      Navigator.pop(context, true);
    } else {
      setState(() => _error = failure);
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
      message: _link != null
          ? 'If you have already paid, nothing is lost — come back from Plans ▸ '
              'Payment history and this screen will check again.'
          : 'If you have already paid, keep the UTR safe — you can enter it '
              'again from Plans ▸ Payment history.',
      yes: 'Leave',
      no: 'Stay',
    );
    if (ok && mounted) {
      _poll?.cancel();
      Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = _setup;
    final th = Theme.of(context);
    // The probed answer, not the compiled-in one. `_init` asks the endpoint
    // whether it can open a payment page at all; until it answers this is false
    // and the UPI route is what the payer sees, because the UPI route is the one
    // that is true of every build.
    final autoOn = setup != null && _autoReady;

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

                      if (autoOn) ...[
                        _autoBlock(),
                        if (setup.hasVpa) ...[
                          Gap.l,
                          const _OrDivider(),
                          Gap.l,
                        ],
                      ],

                      if (!setup.hasVpa)
                        // Only a real dead end when there is no gateway either.
                        // With one, this build can take money perfectly well
                        // without a UPI id and saying otherwise would be wrong.
                        if (!autoOn) _NotSetUp(th: th) else const SizedBox.shrink()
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
                              ? 'Or pay from another device'
                              : 'Pay by UPI id',
                          subtitle: 'Works with every UPI app — Google Pay, PhonePe, '
                              'Paytm, or your own bank app.',
                          icon: Icons.content_paste_rounded,
                          padding: const EdgeInsets.only(bottom: 10),
                        ),
                        _upiByHand(setup),
                      ],

                      if (_error != null) ...[
                        Gap.l,
                        _Note(text: _error!, tone: AppColor.danger, icon: Icons.error_outline_rounded),
                      ],

                      if (setup.hasVpa || autoOn) ...[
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

  /// The automatic route. One button before, a waiting card after.
  Widget _autoBlock() {
    final waiting = _link != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          waiting ? 'Waiting for your payment' : 'Pay now — Pro turns on by itself',
          subtitle: waiting
              ? 'This screen is checking with the payment provider. Leave it open.'
              : 'Card, UPI, net banking or wallet on a secure payment page. '
                  'Nothing to type afterwards and no waiting for anybody.',
          icon: waiting ? Icons.hourglass_top_rounded : Icons.bolt_rounded,
          padding: const EdgeInsets.only(bottom: 10),
        ),
        if (!waiting)
          FilledButton.icon(
            onPressed: _busy ? null : _payAutomatically,
            icon: const Icon(Icons.lock_rounded, size: 18),
            label: Text('Pay ${Fmt.money(quote.payablePaise)} now'),
          )
        else
          SbCard(
            padding: const EdgeInsets.fromLTRB(15, 14, 15, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const SizedBox(
                        width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    Gap.m,
                    Expanded(
                      child: Text(
                        _autoNote ?? 'Checking every few seconds…',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                Gap.m,
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : () => _checkNow(byHand: true),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Check now'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _payAutomatically,
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('Open again'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (!waiting && _autoNote != null) ...[
          Gap.s,
          _Note(text: _autoNote!, tone: AppColor.info, icon: Icons.info_outline_rounded),
        ],
      ],
    );
  }

  /// The hand-typed UPI route — the fallback for a build with no gateway.
  ///
  /// This is what the scan-a-QR block became. It is deliberately plainer than
  /// what it replaced, because a QR code invited the payer to treat the picture
  /// as the payee: it could be screenshotted, forwarded and paid weeks later
  /// against a reference that had already been used. A copied id has to be pasted
  /// into an app the payer is holding, now.
  ///
  /// SAID PLAINLY, BECAUSE IT IS THE ONE THING THIS ROUTE CANNOT DO: whatever
  /// name the payer's own UPI app shows is the name their bank has on the
  /// account, and no link, QR or id can change it. That is exactly why the
  /// gateway block above comes first and this one is the fallback.
  Widget _upiByHand(PaySetup setup) {
    final th = Theme.of(context);
    final p = _payment;

    // The row is created in initState, so this is a blink at most — but the
    // amount line has to say the real payable figure, and that comes off the row,
    // so nothing is drawn until it exists.
    if (p == null) {
      return SizedBox(
        height: 180,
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
                          // The only control on the screen at this point. A throw
                          // here used to disable it for good, leaving a checkout
                          // with nothing on it that could be pressed.
                          try {
                            await _ensurePayment();
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Try again'),
                ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SbCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            children: [
              _CopyRow(
                label: 'Pay to this UPI id',
                value: setup.vpa,
                onCopy: _copyVpa,
              ),
              Gap.m,
              // The amount is copyable too. Typing an amount by hand is the one
              // mistake on this screen that costs the payer money rather than
              // time, because a short payment is a real transfer that does not
              // match the price and cannot be auto-confirmed.
              _CopyRow(
                label: 'Amount',
                value: Fmt.money(p.payablePaise),
                onCopy: () => _copy((p.payablePaise / 100).toStringAsFixed(2), 'Amount'),
              ),
              Gap.m,
              Text(Payments(setup).noteFor(p.months),
                  style: th.textTheme.bodySmall, textAlign: TextAlign.center),
            ],
          ),
        ),
        Gap.m,
        // What to do next depends on what the payer is sitting in front of, and
        // `blockedReason` is where that sentence lives so the screen and the
        // payment layer cannot drift apart.
        if (PaySetup.canLaunchUpiApp)
          const _Note(
            text: 'Paying from this same device? Use "Pay with a UPI app" above — '
                'it fills the id and the amount in for you.',
            tone: AppColor.info,
            icon: Icons.smartphone_rounded,
          )
        else
          _Note(
            text: Payments(setup).blockedReason(PayMethod.upiIntent) ??
                'Paste this id into the UPI app on your phone.',
            tone: AppColor.info,
            icon: Icons.smartphone_rounded,
          ),
        Gap.s,
        _Note(
          text: 'Money reaches the account directly — SITEBAHI never holds it. '
              'Keep the UTR your app shows you; the next step asks for it.',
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

/// One label, one value the payer has to reproduce exactly, and a Copy button.
///
/// The value is shown in a monospaced face because these are strings a person
/// will check character by character against what they have pasted, and a
/// proportional font makes `l`, `1` and `I` the same shape.
class _CopyRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onCopy;
  const _CopyRow({required this.label, required this.value, required this.onCopy});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: th.textTheme.labelSmall?.copyWith(color: Tint.muted(context))),
              const SizedBox(height: 2),
              // Selectable as well as copyable: a payer reading the id aloud to
              // somebody else needs to be able to hold their finger on it, and a
              // clipboard is not always available on a locked-down device.
              SelectableText(
                value,
                style: th.textTheme.titleSmall?.copyWith(
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['Courier New', 'monospace'],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded, size: 18),
          tooltip: 'Copy $label',
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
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

/// Separates the two ways of paying, so the block underneath reads as an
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
