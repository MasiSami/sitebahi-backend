/// Sign-in, sign-up and first-run setup.
///
/// There is no guest path: an account is always created against a mobile number
/// before any site can exist.
///
/// Log in and Sign up are separate on purpose. They post to the same place — one
/// account per number — but they answer different questions, and a returning
/// user typing a number that has no account deserves to be told that instead of
/// silently getting a fresh empty ledger.
///
/// No code is sent and none is asked for. SITEBAHI holds every rupee on this one
/// device with no account server, so there is nothing a verified number would
/// protect: the number names the ledger. An earlier build put a six-box OTP step
/// here and then printed the expected code on the same screen, which checked
/// nothing and only taught the user that the step was decoration. What actually
/// keeps another pair of hands out of the ledger is Settings ▸ App lock, and the
/// footer below points at it.
library;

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

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _phone = TextEditingController();
  final _name = TextEditingController();

  _Mode _mode = _Mode.login;
  bool _busy = false;
  String? _error;

  /// An error the user can act on in one tap — "no account, create one" and
  /// "already registered, log in" are the two that matter.
  _Mode? _switchTo;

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
    _phone.dispose();
    _name.dispose();
    super.dispose();
  }

  void _setMode(_Mode m) {
    if (m == _mode) return;
    setState(() {
      _mode = m;
      _error = null;
      _switchTo = null;
    });
  }

  void _fail(String message, {_Mode? switchTo}) => setState(() {
        _busy = false;
        _error = message;
        _switchTo = switchTo;
      });

  // ---- submit -------------------------------------------------------------

  Future<void> _submit() async {
    if (_busy) return;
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

    final r = await app.signInWithPhone(phone: phone, name: _name.text.trim());
    if (!mounted) return;
    if (!r.ok) _fail(r.message ?? 'Could not open that account. Try again.');
    // On success the router rebuilds from AppState.landing — nothing to push.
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
                child: _entryStep(context),
              ),
              Gap.l,
              Text(
                'Your data stays on this device. ${AppConfig.appName} needs no account '
                'server and works fully offline. Add a PIN later in Settings ▸ App lock.',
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

  // ---- the one step: your number -----------------------------------------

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
          onSubmitted: (_) => _submit(),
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
          onPressed: _busy ? null : _submit,
          child: _busy ? const _Spinner() : Text(signup ? 'Create account' : 'Log in'),
        ),
        Gap.m,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline_rounded, size: 14, color: th.textTheme.labelSmall?.color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                signup
                    ? 'Nothing is sent to us and no SMS is sent to you — the number is '
                        'simply the name on your ledger.'
                    : 'Same number, same ledger. Nothing was uploaded, so nothing has to '
                        'come back down.',
                style: th.textTheme.labelSmall,
              ),
            ),
          ],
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
              color: selected ? Tint.onPrimary(context) : Tint.muted(context),
            ),
          ),
        ),
      ),
    );
  }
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
        Icon(Icons.error_outline_rounded, size: 15, color: Tint.onDanger(context)),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: TextStyle(fontSize: 12.5, color: Tint.onDanger(context), height: 1.35)),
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
