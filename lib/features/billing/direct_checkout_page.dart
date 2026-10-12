/// Direct UPI checkout with backend verification.
///
/// Flow:
/// 1. User selects GPay/PhonePe/Any UPI
/// 2. App launches UPI intent with pre-filled VPA + amount
/// 3. User pays in their UPI app
/// 4. User returns to app and taps "I COMPLETED THE PAYMENT"
/// 5. Backend creates order + payment (PENDING_VERIFICATION)
/// 6. Telegram notification sent to admin
/// 7. Admin approves/rejects via backend
/// 8. Pro activated automatically
library;

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';


import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/format.dart';

import '../../core/theme.dart';
import '../../data/account_repo.dart';
import '../../services/payments.dart';
import '../../ui/widgets.dart';

/// Direct UPI checkout page with backend verification.
class DirectCheckoutPage extends StatefulWidget {
  final PaymentQuote quote;
  const DirectCheckoutPage({super.key, required this.quote});

  @override
  State<DirectCheckoutPage> createState() => _DirectCheckoutPageState();
}

class _DirectCheckoutPageState extends State<DirectCheckoutPage> {
  PaySetup? _setup;
  String? _orderId;
  String? _paymentId;
  String? _paymentStatus;
  String? _error;
  bool _busy = false;
  bool _paymentInitiated = false;
  Timer? _pollTimer;
  late final String _requestId =
      'r${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${quote.months}';

  PaymentQuote get quote => widget.quote;
  AppState get app => context.read<AppState>();

  String get _backendUrl => AppConfig.backendUrl;

  String? _getAuthToken() => app.getSessionToken();

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    final setup = PaySetup.publisher();
    if (!mounted) return;
    setState(() => _setup = setup);

    // Check for existing pending payment
    final payments = await app.accounts.paymentHistory(app.userId);
    final pending = payments.where((p) => p.status == 'pending_verification').toList();
    if (pending.isNotEmpty) {
      setState(() {
        _paymentId = pending.first.id;
        _paymentStatus = pending.first.status;
      });
      _startPolling();
    }
  }

  /// Launch UPI payment with pre-filled VPA and amount
  Future<void> _launchUpi(String scheme) async {
    final setup = _setup!;
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final result = await Payments(setup).upi.open(
        amountPaise: quote.payablePaise,
        reference: 'SB_${DateTime.now().millisecondsSinceEpoch}',
        note: Payments(setup).noteFor(quote.months),
        app: UpiApp.byId(scheme),
      );

      if (!mounted) return;
      setState(() {
        _busy = false;
        _paymentInitiated = result.opened;
        _error = result.opened ? null : result.error;
      });

      if (result.opened) {
        showSnack(context, 'Return to this page after paying and tap "I COMPLETED"');
      } else {
        showSnack(context, 'Could not open UPI app. Copy the details below to pay manually.');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Failed to launch UPI: $e';
        });
      }
    }
  }

  /// Submit payment confirmation to backend
  Future<void> _confirmPayment() async {
    if (_orderId == null) {
      // Create order first via backend
      await _createOrder();
    }
    if (_orderId == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final token = _getAuthToken();
      if (token == null) {
        setState(() {
          _busy = false;
          _error = 'Not logged in';
        });
        return;
      }

      final response = await http.post(
        Uri.parse('$_backendUrl/api/payments/orders/$_orderId/confirm'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 30));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          setState(() {
            _paymentId = data['paymentId'];
            _paymentStatus = 'PENDING_VERIFICATION';
            _busy = false;
          });
          _startPolling();
          showSnack(context, 'Payment submitted. Waiting for verification...');
        } else {
          setState(() {
            _busy = false;
            _error = data['message'] ?? 'Confirmation failed';
          });
        }
      } else if (response.statusCode == 401) {
        setState(() {
          _busy = false;
          _error = 'Session expired. Please login again.';
        });
      } else {
        setState(() {
          _busy = false;
          _error = 'Server error: ${response.statusCode}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Network error: $e';
        });
      }
    }
  }

  Future<void> _createOrder() async {
    try {
      final token = _getAuthToken();
      if (token == null) {
        setState(() => _error = 'Not logged in');
        return;
      }

      final response = await http.post(
        Uri.parse('$_backendUrl/api/payments/orders'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'planId': 'pro',
          'months': quote.months,
          'requestId': _requestId,
        }),
      ).timeout(const Duration(seconds: 30));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['ok'] == true) {
          setState(() {
            _orderId = data['orderId'];
          });
        } else {
          setState(() => _error = data['error'] ?? 'Failed to create order');
        }
      } else if (response.statusCode == 401) {
        setState(() => _error = 'Session expired. Please login again.');
      } else {
        setState(() => _error = 'Server error: ${response.statusCode}');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Failed to create order: $e');
      }
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) async {
      if (!mounted || _paymentId == null) return;

      final token = _getAuthToken();
      if (token == null) return;

      try {
        final response = await http.get(
          Uri.parse('$_backendUrl/api/payments/orders/$_paymentId/status'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 15));

        if (!mounted) return;

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final status = data['status'] as String?;
          setState(() => _paymentStatus = status);

          if (status == 'PAID' || status == 'success') {
            _pollTimer?.cancel();
            await app.refreshEntitlements();
            if (mounted) {
              showSnack(context, 'Payment verified! Pro activated.');
              Navigator.pop(context, true);
            }
          } else if (status == 'REJECTED' || status == 'failed') {
            _pollTimer?.cancel();
            setState(() => _paymentStatus = 'REJECTED');
          }
        }
      } catch (e) {
        // Silently ignore network errors during polling
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final setup = _setup;
    if (setup == null) return const LoadingState(message: 'Loading...');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pay for SITEBAHI Pro'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _AmountCard(quote: quote),
          Gap.l,

          // Payment method selection
          if (_paymentStatus != 'PENDING_VERIFICATION' && _paymentStatus != 'PAID') ...[
            const SectionTitle(
              'Choose Payment Method',
              subtitle: 'Select your UPI app to complete payment',
              icon: Icons.payment_rounded,
              padding: EdgeInsets.only(bottom: 12),
            ),
            _PaymentMethodButton(
              label: 'Google Pay',
              icon: Icons.account_balance_wallet_rounded,
              color: const Color(0xFF4285F4),
              onTap: () => _launchUpi('gpay'),
            ),
            Gap.m,
            _PaymentMethodButton(
              label: 'PhonePe',
              icon: Icons.phone_iphone_rounded,
              color: const Color(0xFF5F259F),
              onTap: () => _launchUpi('phonepe'),
            ),
            Gap.m,
            _PaymentMethodButton(
              label: 'Any UPI App',
              icon: Icons.apps_rounded,
              color: th.colorScheme.primary,
              onTap: () => _launchUpi('any'),
            ),
            Gap.l,

            // UPI details for manual payment
            if (setup.hasVpa) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded, size: 15, color: Colors.blue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cannot open UPI app? Copy the details below and pay manually.',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
              Gap.s,
              _CopyRow(label: 'UPI ID', value: setup.vpa, onCopy: () => _copy(setup.vpa)),
              Gap.s,
              _CopyRow(label: 'Amount', value: Fmt.money(quote.payablePaise), onCopy: () => _copy(Fmt.money(quote.payablePaise))),
            ],
          ],

          // Payment confirmation button
          if (_paymentInitiated && _paymentStatus != 'PENDING_VERIFICATION' && _paymentStatus != 'PAID') ...[
            Gap.xl,
            const Divider(height: 1),
            Gap.l,
            Center(
              child: FilledButton.icon(
                onPressed: _busy ? null : _confirmPayment,
                icon: const Icon(Icons.check_circle_rounded, size: 20),
                label: const Text('I COMPLETED THE PAYMENT'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                  textStyle: const TextStyle(fontSize: 16),
                ),
              ),
            ),
            Gap.s,
            Center(
              child: TextButton(
                onPressed: () => setState(() => _paymentInitiated = false),
                child: const Text('Payment Not Completed'),
              ),
            ),
          ],

          // Pending verification state
          if (_paymentStatus == 'PENDING_VERIFICATION') ...[
            Gap.xl,
            const Divider(height: 1),
            Gap.l,
            const Center(
              child: Icon(Icons.hourglass_top_rounded, size: 48, color: Colors.orange),
            ),
            Gap.m,
            const Center(
              child: Text(
                '⏳ Payment Verification in Progress',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            Gap.s,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                'Your payment has been submitted successfully.\n\n'
                'Verification usually takes a few minutes.\n\n'
                'You can continue using SITEBAHI normally.\n'
                'You do not need to stay on this page.\n\n'
                'Once your payment is verified, your SITEBAHI Pro subscription will be activated automatically.',
                textAlign: TextAlign.center,
                style: th.textTheme.bodyMedium,
              ),
            ),
          ],

          // Payment completed
          if (_paymentStatus == 'PAID') ...[
            Gap.xl,
            const Center(child: Icon(Icons.verified_rounded, size: 64, color: Colors.green)),
            Gap.m,
            const Center(
              child: Text(
                '🎉 Payment Verified!',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.green),
              ),
            ),
            Gap.s,
            Center(
              child: Text(
                'SITEBAHI Pro Activated!\nDuration: ${quote.months} month${quote.months > 1 ? 's' : ''}',
                textAlign: TextAlign.center,
              ),
            ),
          ],

          // Payment rejected
          if (_paymentStatus == 'REJECTED') ...[
            Gap.xl,
            const Center(child: Icon(Icons.cancel_rounded, size: 48, color: Colors.red)),
            Gap.m,
            const Center(
              child: Text(
                'Payment Not Verified',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.red),
              ),
            ),
            Gap.s,
            Center(
              child: Text(
                'The admin did not detect this payment.\nYou can start a new payment attempt.',
                textAlign: TextAlign.center,
              ),
            ),
            Gap.l,
            FilledButton(
              onPressed: () => setState(() {
                _paymentStatus = null;
                _paymentInitiated = false;
                _orderId = null;
                _paymentId = null;
              }),
              child: const Text('Start New Payment'),
            ),
          ],

          if (_error != null) ...[
            Gap.l,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline_rounded, size: 15, color: Colors.red),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _error!,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.red),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showSnack(context, 'Copied');
  }
}

class _AmountCard extends StatelessWidget {
  final PaymentQuote quote;
  const _AmountCard({required this.quote});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final originalPaise = quote.originalPaise;
    final salePaise = quote.grossPaise;
    final discountPct = quote.planDiscountPercent;

    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.star_rounded, color: Colors.amber, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SITEBAHI Pro',
                        style: th.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${quote.months} Month Subscription',
                        style: th.textTheme.bodyMedium?.copyWith(color: th.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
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
                      style: th.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: th.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentMethodButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _PaymentMethodButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, color: color),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.3)),
      ),
    );
  }
}

class _CopyRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onCopy;

  const _CopyRow({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 80,
          child: Text(label, style: th.textTheme.bodySmall),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: th.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.content_copy_rounded, size: 20),
          onPressed: onCopy,
        ),
      ],
    );
  }
}
