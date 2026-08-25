/// Sign-in and first-run setup.
///
/// There is no guest path: an account is always created against a mobile number
/// or a Google email before any site can exist.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import '../../data/account_repo.dart';
import '../../ui/widgets.dart';

// ---------------------------------------------------------------------------
// brand mark
// ---------------------------------------------------------------------------

/// The SITEBAHI logo: a plumb-bob triangle over a ledger line, drawn in code so
/// it stays sharp at any size and adds no asset weight.
class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 64});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColor.primary, Color(0xFFEA580C)],
          ),
          borderRadius: BorderRadius.circular(size * .28),
          boxShadow: [
            BoxShadow(color: AppColor.primary.withValues(alpha: .32), blurRadius: size * .3, offset: Offset(0, size * .12)),
          ],
        ),
        child: CustomPaint(painter: _MarkPainter()),
      );
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * .075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // plumb line + triangle (site) …
    final top = Offset(s.width * .5, s.height * .22);
    canvas.drawPath(
      Path()
        ..moveTo(top.dx, top.dy)
        ..lineTo(s.width * .27, s.height * .60)
        ..lineTo(s.width * .73, s.height * .60)
        ..close(),
      p,
    );
    // … over two ledger rules (bahi)
    canvas.drawLine(Offset(s.width * .22, s.height * .74), Offset(s.width * .78, s.height * .74), p);
    canvas.drawLine(Offset(s.width * .34, s.height * .86), Offset(s.width * .66, s.height * .86), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class BrandHeader extends StatelessWidget {
  final bool compact;
  const BrandHeader({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Column(
      children: [
        BrandMark(size: compact ? 52 : 68),
        Gap.l,
        Text(
          AppConfig.appName,
          style: TextStyle(
            fontSize: compact ? 26 : 32,
            fontWeight: FontWeight.w700,
            letterSpacing: 3,
            color: th.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(AppConfig.appTagline, style: th.textTheme.bodySmall, textAlign: TextAlign.center),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// splash / boot gate
// ---------------------------------------------------------------------------

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: app.stage == BootStage.failed
              ? ErrorState(
                  title: 'SITEBAHI could not start',
                  message: app.bootError ?? 'The local database did not open.',
                  onRetry: app.boot,
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const BrandHeader(),
                    Gap.xxl,
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColor.primary),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// sign in
// ---------------------------------------------------------------------------

enum _AuthStep { phone, otp }

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final _otpFocus = FocusNode();

  _AuthStep _step = _AuthStep.phone;
  bool _busy = false;
  String? _error;
  String? _sentOtp;

  @override
  void dispose() {
    _phone.dispose();
    _otp.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final phone = _phone.text.trim();
    if (!AccountRepo.validPhone(phone)) {
      setState(() => _error = 'Enter a valid 10-digit Indian mobile number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    // Demo OTP mode: derived locally so sign-in works with no SIM, no network
    // and no Firebase project. Swap in a real sender in Settings ▸ Sign-in.
    final code = AccountRepo.demoOtpFor(phone);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _step = _AuthStep.otp;
      _sentOtp = code;
      _otp.clear();
    });
    _otpFocus.requestFocus();
  }

  Future<void> _verify() async {
    final app = context.read<AppState>();
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await app.signInWithPhone(phone: _phone.text.trim(), otp: _otp.text.trim());
    if (!mounted) return;
    if (!r.ok) {
      setState(() {
        _busy = false;
        _error = r.message ?? 'Could not sign in. Check the number and OTP.';
      });
    }
    // On success AppShell rebuilds from AppState.landing — nothing to push.
  }

  Future<void> _google() async {
    final email = await showFormSheet<String>(
      context,
      title: 'Continue with Google',
      builder: (c) => _GoogleEmailForm(),
    );
    if (email == null || !mounted) return;
    final app = context.read<AppState>();
    setState(() => _busy = true);
    final r = await app.signInWithGoogle(email: email);
    if (!mounted) return;
    if (!r.ok) {
      setState(() {
        _busy = false;
        _error = r.message ?? 'Could not sign in with that Google account.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const BrandHeader(),
                  Gap.xxl,
                  SbCard(
                    padding: const EdgeInsets.all(20),
                    shadow: true,
                    child: _step == _AuthStep.phone ? _phoneStep(th) : _otpStep(th),
                  ),
                  Gap.l,
                  Text(
                    'Your data stays on this device. SITEBAHI needs no account server '
                    'and works fully offline.',
                    textAlign: TextAlign.center,
                    style: th.textTheme.labelSmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _phoneStep(ThemeData th) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Sign in or create your account', style: th.textTheme.titleMedium),
          Gap.xs,
          Text('Mobile number or Google — both create the same account.', style: th.textTheme.bodySmall),
          Gap.l,
          TextField(
            controller: _phone,
            autofocus: true,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.go,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
            onSubmitted: (_) => _sendOtp(),
            style: th.textTheme.bodyLarge?.copyWith(
              color: th.colorScheme.onSurface,
              fontSize: 17,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
            decoration: const InputDecoration(
              labelText: 'Mobile number',
              prefixText: '+91  ',
              hintText: '9876543210',
              prefixIcon: Icon(Icons.smartphone_rounded, size: 19),
            ),
          ),
          if (_error != null) ...[Gap.s, _ErrorLine(_error!)],
          Gap.l,
          FilledButton(
            onPressed: _busy ? null : _sendOtp,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Send OTP'),
          ),
          Gap.m,
          Row(
            children: [
              Expanded(child: Divider(color: th.colorScheme.outline)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('or', style: th.textTheme.labelSmall),
              ),
              Expanded(child: Divider(color: th.colorScheme.outline)),
            ],
          ),
          Gap.m,
          OutlinedButton.icon(
            onPressed: _busy ? null : _google,
            icon: const _GoogleG(),
            label: const Text('Continue with Google'),
          ),
        ],
      );

  Widget _otpStep(ThemeData th) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: _busy ? null : () => setState(() => _step = _AuthStep.phone),
                icon: const Icon(Icons.arrow_back_rounded, size: 20),
                tooltip: 'Change number',
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Enter the OTP', style: th.textTheme.titleMedium),
                    Text('Sent to +91 ${_phone.text}', style: th.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          Gap.l,
          TextField(
            controller: _otp,
            focusNode: _otpFocus,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.go,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            onSubmitted: (_) => _verify(),
            onChanged: (v) {
              if (v.length == 6) _verify();
            },
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: 12,
              color: th.colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: const InputDecoration(hintText: '••••••', counterText: ''),
          ),
          if (_sentOtp != null) ...[
            Gap.m,
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: AppColor.infoTint, borderRadius: R.rInput),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 16, color: AppColor.info),
                  Gap.s,
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: const TextStyle(fontSize: 12, color: Color(0xFF1E3A8A), height: 1.35),
                        children: [
                          const TextSpan(text: 'Demo OTP mode — no SMS is sent. Your code is '),
                          TextSpan(text: _sentOtp, style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
                          const TextSpan(text: '.'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_error != null) ...[Gap.s, _ErrorLine(_error!)],
          Gap.l,
          FilledButton(
            onPressed: _busy ? null : _verify,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Verify & continue'),
          ),
          Gap.s,
          TextButton(onPressed: _busy ? null : _sendOtp, child: const Text('Resend code')),
        ],
      );
}

class _ErrorLine extends StatelessWidget {
  final String text;
  const _ErrorLine(this.text);

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 15, color: AppColor.danger),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 12.5, color: AppColor.danger, height: 1.35)),
          ),
        ],
      );
}

class _GoogleG extends StatelessWidget {
  const _GoogleG();

  @override
  Widget build(BuildContext context) => Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: Colors.white),
        child: const Text(
          'G',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF4285F4), height: 1),
        ),
      );
}

class _GoogleEmailForm extends StatefulWidget {
  @override
  State<_GoogleEmailForm> createState() => _GoogleEmailFormState();
}

class _GoogleEmailFormState extends State<_GoogleEmailForm> {
  final _c = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _c.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}$').hasMatch(v)) {
      setState(() => _err = 'Enter a valid email address.');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColor.warningTint, borderRadius: R.rInput),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, size: 16, color: Color(0xFF92400E)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'The Google consent screen needs a Firebase/OAuth client ID, which a '
                    'sideloaded build cannot ship. Until you add one, SITEBAHI links your '
                    'account to this Google email locally — the account and data are identical.',
                    style: TextStyle(fontSize: 12, height: 1.4, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          ),
          Gap.l,
          TextField(
            controller: _c,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Google email',
              hintText: 'you@gmail.com',
              prefixIcon: Icon(Icons.alternate_email_rounded, size: 19),
            ),
          ),
          if (_err != null) ...[Gap.s, _ErrorLine(_err!)],
          Gap.l,
          FilledButton(onPressed: _submit, child: const Text('Continue')),
        ],
      );
}

// ---------------------------------------------------------------------------
// onboarding
// ---------------------------------------------------------------------------

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _name = TextEditingController();
  final _company = TextEditingController();
  final _city = TextEditingController();
  bool _busy = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    final u = context.read<AppState>().user;
    _name.text = u?.name ?? '';
    _company.text = u?.companyName ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _company.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 2) {
      setState(() => _err = 'Please enter your name.');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    final app = context.read<AppState>();
    await app.saveProfile(
      name: _name.text.trim(),
      companyName: _company.text.trim(),
      companyAddress: _city.text.trim().isEmpty ? null : _city.text.trim(),
      markOnboarded: true,
    );
    // AppShell switches to Home once `onboarded` flips.
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final app = context.watch<AppState>();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const BrandMark(size: 42),
                      Gap.m,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Welcome to SITEBAHI', style: th.textTheme.headlineSmall),
                            Text(
                              app.user?.phone != null ? '+91 ${app.user!.phone}' : (app.user?.email ?? ''),
                              style: th.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Gap.xl,
                  SbCard(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Tell us who the ledger belongs to', style: th.textTheme.titleMedium),
                        Gap.xs,
                        Text('This appears on every report and PDF you export.', style: th.textTheme.bodySmall),
                        Gap.l,
                        SbField(
                          controller: _name,
                          label: 'Your name',
                          hint: 'Ramesh Patel',
                          icon: Icons.person_outline_rounded,
                          autofocus: true,
                          capitalization: TextCapitalization.words,
                        ),
                        Gap.m,
                        SbField(
                          controller: _company,
                          label: 'Firm / company name (optional)',
                          hint: 'Patel Construction',
                          icon: Icons.business_outlined,
                          capitalization: TextCapitalization.words,
                        ),
                        Gap.m,
                        SbField(
                          controller: _city,
                          label: 'Office address (optional)',
                          hint: 'Ahmedabad, Gujarat',
                          icon: Icons.place_outlined,
                          action: TextInputAction.done,
                          onSubmitted: (_) => _save(),
                        ),
                        if (_err != null) ...[Gap.s, _ErrorLine(_err!)],
                        Gap.xl,
                        FilledButton(
                          onPressed: _busy ? null : _save,
                          child: _busy
                              ? const SizedBox(
                                  width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Text('Start using SITEBAHI'),
                        ),
                      ],
                    ),
                  ),
                  Gap.l,
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Signed in as a different person? ', style: th.textTheme.labelSmall),
                      TextButton(
                        onPressed: () => context.read<AppState>().signOut(),
                        style: TextButton.styleFrom(minimumSize: const Size(0, 30), padding: EdgeInsets.zero),
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
