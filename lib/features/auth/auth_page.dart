/// Sign-in, sign-up and first-run setup.
///
/// There is no guest path: an account is always created against a mobile number
/// or a Google email before any site can exist.
///
/// Log in and Sign up are separate on purpose. They post to the same place — one
/// account per number — but they answer different questions, and a returning
/// user typing a number that has no account deserves to be told that instead of
/// silently getting a fresh empty ledger.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/brand.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import '../../data/account_repo.dart';
import '../../ui/widgets.dart';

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
                  title: '${AppConfig.appName} could not start',
                  message: app.bootError ?? 'The local database did not open.',
                  onRetry: app.boot,
                )
              : const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SbBrandBlock(),
                    Gap.xxl,
                    SizedBox(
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
// sign in / sign up
// ---------------------------------------------------------------------------

enum _Mode { login, signup }

enum _Step { entry, otp }

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _otp = TextEditingController();
  final _otpFocus = FocusNode();

  _Mode _mode = _Mode.login;
  _Step _step = _Step.entry;
  bool _busy = false;
  String? _error;

  /// An error the user can act on in one tap — "no account, create one" and
  /// "already registered, log in" are the two that matter.
  _Mode? _switchTo;

  String? _sentOtp;
  Timer? _ticker;
  int _resendIn = 0;

  @override
  void initState() {
    super.initState();
    // A first-run install has no accounts at all, so Sign up is the only thing
    // that can succeed — open on it rather than making the user find the tab.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final any = await context.read<AppState>().accounts.anyUserExists();
      if (!mounted || any) return;
      setState(() => _mode = _Mode.signup);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _phone.dispose();
    _name.dispose();
    _otp.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  void _setMode(_Mode m) {
    if (m == _mode && _step == _Step.entry) return;
    setState(() {
      _mode = m;
      _step = _Step.entry;
      _error = null;
      _switchTo = null;
      _otp.clear();
    });
  }

  void _fail(String message, {_Mode? switchTo}) => setState(() {
        _busy = false;
        _error = message;
        _switchTo = switchTo;
      });

  // ---- phone -------------------------------------------------------------

  Future<void> _sendOtp({bool resend = false}) async {
    final phone = _phone.text.trim();
    if (!AccountRepo.validPhone(phone)) {
      _fail('Enter a valid 10-digit mobile number — it starts with 6, 7, 8 or 9.');
      return;
    }
    if (_mode == _Mode.signup && _name.text.trim().length < 2) {
      _fail('Enter your name so your reports can carry it.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _switchTo = null;
    });

    final app = context.read<AppState>();
    final existing = await app.accounts.byPhone(phone);
    if (!mounted) return;

    // The two honest answers, instead of quietly doing the other thing.
    if (_mode == _Mode.login && existing == null) {
      _fail('No account uses +91 $phone yet.', switchTo: _Mode.signup);
      return;
    }
    if (_mode == _Mode.signup && existing != null) {
      _fail('+91 $phone already has an account.', switchTo: _Mode.login);
      return;
    }

    // Demo OTP mode: derived locally so sign-in works with no SIM, no network
    // and no Firebase project. Swap in a real sender in Settings ▸ Sign-in.
    final code = AccountRepo.demoOtpFor(phone);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _step = _Step.otp;
      _sentOtp = code;
      _otp.clear();
    });
    _startResendTimer();
    _otpFocus.requestFocus();
    if (resend) showSnack(context, 'Code sent again.');
  }

  void _startResendTimer() {
    _ticker?.cancel();
    setState(() => _resendIn = 30);
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  Future<void> _verify() async {
    if (_busy) return;
    final code = _otp.text.trim();
    if (code.length < 6) {
      _fail('Enter all six digits.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await context.read<AppState>().signInWithPhone(
          phone: _phone.text.trim(),
          otp: code,
          name: _name.text.trim(),
        );
    if (!mounted) return;
    if (!r.ok) {
      _otp.clear();
      _otpFocus.requestFocus();
      _fail(r.message ?? 'That code did not match. Try again.');
    }
    // On success the router rebuilds from AppState.landing — nothing to push.
  }

  // ---- google ------------------------------------------------------------

  Future<void> _google() async {
    final email = await showFormSheet<String>(
      context,
      title: _mode == _Mode.login ? 'Log in with Google' : 'Sign up with Google',
      builder: (c) => const _GoogleEmailForm(),
    );
    if (email == null || !mounted) return;

    final app = context.read<AppState>();
    setState(() {
      _busy = true;
      _error = null;
      _switchTo = null;
    });
    final existing = await app.accounts.byEmail(email);
    if (!mounted) return;
    if (_mode == _Mode.login && existing == null) {
      _fail('No account uses $email yet.', switchTo: _Mode.signup);
      return;
    }
    if (_mode == _Mode.signup && existing != null) {
      _fail('$email already has an account.', switchTo: _Mode.login);
      return;
    }

    final r = await app.signInWithGoogle(email: email, name: _name.text.trim());
    if (!mounted) return;
    if (!r.ok) _fail(r.message ?? 'Could not sign in with that Google account.');
  }

  // ---- layout ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 880;

    final form = Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: wide ? 32 : 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!wide) ...[
                const SbBrandBlock(compact: true),
                Gap.xl,
              ],
              SbCard(
                padding: const EdgeInsets.all(20),
                shadow: true,
                child: _step == _Step.entry ? _entryStep(context) : _otpStep(context),
              ),
              Gap.l,
              Text(
                'Your data stays on this device. ${AppConfig.appName} needs no account '
                'server and works fully offline.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: wide
            ? Row(
                children: [
                  const Expanded(child: _BrandPanel()),
                  Expanded(child: form),
                ],
              )
            : form,
      ),
    );
  }

  // ---- step 1: number or google -----------------------------------------

  Widget _entryStep(BuildContext context) {
    final th = Theme.of(context);
    final signup = _mode == _Mode.signup;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModeTabs(mode: _mode, onChanged: _busy ? null : _setMode),
        Gap.l,
        Text(signup ? 'Create your account' : 'Welcome back', style: th.textTheme.titleMedium),
        Gap.xs,
        Text(
          signup
              ? 'One account per mobile number. No card, no trial countdown — two '
                  'sites are free forever.'
              : 'Enter the mobile number your ledger is on.',
          style: th.textTheme.bodySmall,
        ),
        Gap.l,
        if (signup) ...[
          SbField(
            controller: _name,
            label: 'Your name',
            hint: 'Ramesh Patel',
            icon: Icons.person_outline_rounded,
            capitalization: TextCapitalization.words,
          ),
          Gap.m,
        ],
        TextField(
          controller: _phone,
          autofocus: !signup,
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
        if (_error != null) ...[Gap.s, _ErrorLine(_error!, switchTo: _switchTo, onSwitch: _setMode)],
        Gap.l,
        FilledButton(
          onPressed: _busy ? null : _sendOtp,
          child: _busy ? const _Spinner() : Text(signup ? 'Send OTP & continue' : 'Send OTP'),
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
          label: Text(signup ? 'Sign up with Google' : 'Log in with Google'),
        ),
      ],
    );
  }

  // ---- step 2: the code --------------------------------------------------

  Widget _otpStep(BuildContext context) {
    final th = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: _busy ? null : () => setState(() => _step = _Step.entry),
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              tooltip: 'Change number',
              visualDensity: VisualDensity.compact,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Enter the 6-digit code', style: th.textTheme.titleMedium),
                  Text('Sent to +91 ${_phone.text}', style: th.textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
        Gap.l,
        _OtpBoxes(
          controller: _otp,
          focusNode: _otpFocus,
          enabled: !_busy,
          onChanged: (_) => setState(() {}),
          onCompleted: (_) => _verify(),
        ),
        if (_sentOtp != null) ...[
          Gap.m,
          _DemoOtpNote(
            code: _sentOtp!,
            onFill: _busy
                ? null
                : () {
                    _otp.text = _sentOtp!;
                    _verify();
                  },
          ),
        ],
        if (_error != null) ...[Gap.s, _ErrorLine(_error!)],
        Gap.l,
        FilledButton(
          onPressed: _busy ? null : _verify,
          child: _busy ? const _Spinner() : const Text('Verify & continue'),
        ),
        Gap.xs,
        TextButton(
          onPressed: _busy || _resendIn > 0 ? null : () => _sendOtp(resend: true),
          child: Text(_resendIn > 0 ? 'Resend code in ${_resendIn}s' : 'Resend code'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// pieces
// ---------------------------------------------------------------------------

/// The orange half of the desktop sign-in screen.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFB8A3C), AppColor.primary, Color(0xFFD9530A)],
            stops: [0, .5, 1],
          ),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SbMark(height: 68, color: Colors.white),
                Gap.xl,
                const SbWordmark(size: 40, color: Colors.white),
                const SizedBox(height: 6),
                Text(
                  AppConfig.appTagline,
                  style: const TextStyle(fontSize: 15, height: 1.4, color: Color(0xFFFFE8D6)),
                ),
                Gap.xxl,
                for (final line in const [
                  (Icons.grid_view_rounded, 'Every site, every day, every rupee'),
                  (Icons.wifi_off_rounded, 'Works with no internet at all'),
                  (Icons.functions_rounded, 'Site calculators built in'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      children: [
                        Icon(line.$1, size: 18, color: Colors.white.withValues(alpha: .9)),
                        Gap.m,
                        Text(
                          line.$2,
                          style: const TextStyle(fontSize: 13.5, color: Colors.white, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

/// Log in ▏Sign up. Two buttons in a track, not a dropdown, so which one you are
/// on is never in doubt.
class _ModeTabs extends StatelessWidget {
  final _Mode mode;
  final ValueChanged<_Mode>? onChanged;
  const _ModeTabs({required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: dark ? AppColor.dBg : const Color(0xFFF1F5F9),
        borderRadius: R.rInput,
      ),
      child: Row(
        children: [
          for (final m in _Mode.values)
            Expanded(
              child: _Tab(
                label: m == _Mode.login ? 'Log in' : 'Sign up',
                selected: m == mode,
                onTap: onChanged == null ? null : () => onChanged!(m),
              ),
            ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  const _Tab({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: selected ? (dark ? AppColor.dSurface : Colors.white) : Colors.transparent,
      borderRadius: R.rInput,
      elevation: selected ? 1 : 0,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: onTap,
        borderRadius: R.rInput,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppColor.primaryDark : AppColor.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Six boxes over one real text field.
///
/// The field does the work — so a phone's number pad, a PC keyboard, arrow keys,
/// Ctrl+V and a mouse click all behave exactly as they do in any other input —
/// and the boxes are only what you see. Six separate fields would break paste
/// and fight the hardware keyboard, which the calculator rule ("keyboard, phone
/// keyboard or mouse, all of them") makes unacceptable here too.
class _OtpBoxes extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onCompleted;

  const _OtpBoxes({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onChanged,
    required this.onCompleted,
  });

  @override
  State<_OtpBoxes> createState() => _OtpBoxesState();
}

class _OtpBoxesState extends State<_OtpBoxes> {
  @override
  void initState() {
    super.initState();
    // Both matter to what is drawn: the digits, and which box carries the caret.
    widget.controller.addListener(_redraw);
    widget.focusNode.addListener(_redraw);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_redraw);
    widget.focusNode.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final dark = th.brightness == Brightness.dark;
    final digits = widget.controller.text;
    final focused = widget.focusNode.hasFocus;

    return Stack(
      alignment: Alignment.center,
      children: [
        // The real input: full width so a click anywhere lands on it, invisible
        // so the boxes below are what the user sees.
        SizedBox(
          height: 56,
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            enabled: widget.enabled,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.go,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            style: const TextStyle(color: Colors.transparent, fontSize: 22),
            cursorColor: Colors.transparent,
            showCursor: false,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(
              counterText: '',
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              contentPadding: EdgeInsets.zero,
            ),
            onChanged: (v) {
              widget.onChanged(v);
              if (v.length == 6) widget.onCompleted(v);
            },
            onSubmitted: widget.onCompleted,
          ),
        ),
        IgnorePointer(
          child: Row(
            children: [
              for (var i = 0; i < 6; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i == 5 ? 0 : 7),
                    child: Container(
                      height: 54,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: dark ? AppColor.dBg : const Color(0xFFF8FAFC),
                        borderRadius: R.rInput,
                        border: Border.all(
                          color: i == digits.length && focused
                              ? AppColor.primary
                              : (i < digits.length
                                  ? AppColor.primary.withValues(alpha: .45)
                                  : (dark ? AppColor.dBorder : AppColor.border)),
                          width: i == digits.length && focused ? 1.8 : 1,
                        ),
                      ),
                      child: Text(
                        i < digits.length ? digits[i] : '',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: th.colorScheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Demo OTP mode is honest about itself, and offers to fill the code in — there
/// is no SMS to read it from, so making the user copy six digits by hand would be
/// friction for nothing.
class _DemoOtpNote extends StatelessWidget {
  final String code;
  final VoidCallback? onFill;
  const _DemoOtpNote({required this.code, required this.onFill});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(11, 9, 7, 9),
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
                    const TextSpan(text: 'Demo mode — no SMS is sent. Your code is '),
                    TextSpan(text: code, style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
            ),
            TextButton(
              onPressed: onFill,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: AppColor.info,
              ),
              child: const Text('Fill in'),
            ),
          ],
        ),
      );
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
      );
}

/// An error line, with the one-tap way out when there is one.
class _ErrorLine extends StatelessWidget {
  final String text;
  final _Mode? switchTo;
  final ValueChanged<_Mode>? onSwitch;
  const _ErrorLine(this.text, {this.switchTo, this.onSwitch});

  @override
  Widget build(BuildContext context) {
    final to = switchTo;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline_rounded, size: 15, color: AppColor.danger),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: const TextStyle(fontSize: 12.5, color: AppColor.danger, height: 1.35)),
              if (to != null && onSwitch != null)
                TextButton(
                  onPressed: () => onSwitch!(to),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(to == _Mode.signup ? 'Create an account instead' : 'Log in instead'),
                ),
            ],
          ),
        ),
      ],
    );
  }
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
  const _GoogleEmailForm();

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
                      const SbAppIcon(size: 44, shadow: true),
                      Gap.m,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Welcome to ${AppConfig.appName}', style: th.textTheme.headlineSmall),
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
                          child: _busy ? const _Spinner() : const Text('Start using SITEBAHI'),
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
