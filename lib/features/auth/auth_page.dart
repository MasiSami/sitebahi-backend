/// Sign-in, sign-up, forgotten password, and first-run setup.
///
/// There is no guest path: an account exists before any site can.
///
/// AN EMAIL ADDRESS AND A PASSWORD, NOT A PHONE NUMBER
/// Earlier builds named the account by mobile number and checked nothing —
/// typing the number was the whole of logging in. That was defensible while the
/// ledger never left the device. It stopped being defensible the moment the owner
/// began keeping a record of who signed up and who paid, because such a record is
/// worth nothing if anybody can type somebody else's number.
///
/// Before that came a six-box OTP step which printed the expected code on the
/// same screen. It checked nothing at all and taught the user the step was
/// decoration. Both are gone. What guards the account now is a password stored as
/// PBKDF2-HMAC-SHA256 at 120,000 rounds with a per-account salt, behind a lockout
/// that stops guessing at five tries — see `AccountRepo.logInWithEmail`.
///
/// Sign up and Log in stay separate. They reach the same table, but they answer
/// different questions, and a returning user whose address has no account
/// deserves to be told so rather than silently handed a fresh empty ledger.
///
/// FORGOT PASSWORD
/// [ForgotPasswordPage] below. An app with no backend cannot send mail, so it
/// does not claim to: with a mailer configured a six-digit code goes to the
/// inbox, and without one the screen says plainly that the code comes from
/// SITEBAHI support, who mint it with `scripts\make_reset.bat`. Both codes are
/// bound to the one address. See lib/services/password_reset.dart.
///
/// A password is not encryption, and the app lock is still the thing that keeps a
/// borrowed phone out of the ledger — the footer keeps pointing at it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/brand.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import '../../data/account_repo.dart';
import '../../services/password_reset.dart';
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
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  _Mode _mode = _Mode.login;
  bool _busy = false;
  String? _error;

  /// An error the user can act on in one tap — "no account, create one" and
  /// "already registered, log in" are the two that matter.
  _Mode? _switchTo;

  /// Set when the address belongs to an account made before passwords existed.
  /// The person is not locked out; the screen turns into "choose a password".
  bool _adopting = false;

  /// Counts down a lockout so the button says how long, instead of just refusing.
  int _lockedFor = 0;

  /// What the countdown is for. Null means the ordinary "wrong password too many
  /// times" lockout on this one account; a device-wide brake sets its own sentence,
  /// because telling somebody to use "Forgot password" when their password was
  /// never the problem sends them to reset an account that is perfectly fine.
  String? _lockedReason;
  Timer? _tick;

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
    _tick?.cancel();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _setMode(_Mode m) {
    if (m == _mode) return;
    setState(() {
      _mode = m;
      _error = null;
      _switchTo = null;
      _adopting = false;
      _confirm.clear();
    });
  }

  void _fail(String message, {_Mode? switchTo}) => setState(() {
        _busy = false;
        _error = message;
        _switchTo = switchTo;
      });

  /// Runs the lockout down on screen. A refusal with no visible end to it looks
  /// like a broken app, and the next thing that happens is a support call.
  void _startLockout(int seconds, {String? reason}) {
    _tick?.cancel();
    setState(() {
      _busy = false;
      _error = null;
      _switchTo = null;
      _lockedFor = seconds;
      _lockedReason = reason;
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _lockedFor -= 1);
      if (_lockedFor <= 0) t.cancel();
    });
  }

  // ---- submit -------------------------------------------------------------

  Future<void> _submit() async {
    if (_busy || _lockedFor > 0) return;
    final email = _email.text.trim();
    final password = _password.text;

    if (!AccountRepo.validEmail(email)) {
      _fail('Enter the email address for your account, like ramesh@gmail.com.');
      return;
    }
    if (_mode == _Mode.signup || _adopting) {
      if (_mode == _Mode.signup && _name.text.trim().length < 2) {
        _fail('Enter your name so your reports can carry it.');
        return;
      }
      final problem = AccountRepo.passwordProblem(password);
      if (problem != null) {
        _fail(problem);
        return;
      }
      if (_confirm.text != password) {
        _fail('The two passwords do not match.');
        return;
      }
    } else if (password.isEmpty) {
      _fail('Enter your password.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _switchTo = null;
    });

    final app = context.read<AppState>();
    final AuthResult r;
    try {
      r = _adopting
          ? await app.adoptPassword(email: email, password: password)
          : _mode == _Mode.signup
              ? await app.signUpWithEmail(name: _name.text.trim(), email: email, password: password)
              : await app.logInWithEmail(email: email, password: password);
    } catch (e) {
      // A spinner that never stops is the worst way for this screen to fail: the
      // person has no error to read, no button to press again, and no way to tell
      // a wrong password from a broken app. Whatever went wrong below — and the
      // sign-in may well have succeeded before it did — the button comes back.
      if (mounted) {
        _fail('Could not finish signing in. Close the app, open it again, and try '
            'once more. Your records are safe on this device.');
      }
      return;
    }
    if (!mounted) return;
    // On success the router rebuilds from AppState.landing — nothing to push.
    // `_busy` is deliberately left true on that path: this screen is about to be
    // replaced, and clearing it would flash an enabled button first.
    if (r.ok) {
      await _afterSignIn();
      if (!mounted) return;
      return;
    }

    switch (r.failure) {
      case AuthFailure.noAccount:
        _fail('No account uses $email yet.', switchTo: _Mode.signup);
      case AuthFailure.accountExists:
        _fail('$email already has an account.', switchTo: _Mode.login);
      case AuthFailure.wrongPassword:
        _fail('That password does not match this account.');
      case AuthFailure.lockedOut:
        _startLockout(r.waitSeconds);
      case AuthFailure.tooManyAttempts:
        // A brake on the device, not on this account. Same countdown, different
        // sentence — and it is reached from sign-up too, where "Forgot password"
        // would be meaningless.
        _startLockout(r.waitSeconds, reason: r.message);
      case AuthFailure.needsPassword:
        // Made by an older build, so there is nothing to check against. Ask for a
        // password rather than refusing somebody their own ledger.
        setState(() {
          _busy = false;
          _adopting = true;
          _error = null;
          _switchTo = null;
          _password.clear();
          _confirm.clear();
        });
      case AuthFailure.invalidEmail:
        _fail('That does not look like an email address.');
      case AuthFailure.weakPassword:
        _fail(r.message ?? 'Choose a longer password.');
      default:
        _fail(r.message ?? 'Could not open that account. Try again.');
    }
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

  // ---- the form -----------------------------------------------------------

  Widget _entryStep(BuildContext context) {
    final th = Theme.of(context);
    final signup = _mode == _Mode.signup;

    // Three states, not two. Adopting is a real account being given its first
    // password, so it shows neither tab's copy.
    final title = _adopting
        ? 'Choose a password'
        : signup
            ? 'Create your account'
            : 'Welcome back';
    final blurb = _adopting
        ? 'This account was made before SITEBAHI asked for passwords. Your sites '
            'and records are all still here — pick a password and they open.'
        : signup
            ? 'One account per email address. No card, no trial countdown — two '
                'sites are free forever.'
            : 'Sign in with the email address your ledger is on.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModeTabs(mode: _mode, onChanged: _busy || _adopting ? null : _setMode),
        Gap.l,
        Text(title, style: th.textTheme.titleMedium),
        Gap.xs,
        Text(blurb, style: th.textTheme.bodySmall),
        Gap.l,

        // Sign-up asks in this order on purpose: who you are, the password you
        // will type from now on, then the address it belongs to. The address goes
        // last because it is the one field people pause over.
        if (signup && !_adopting) ...[
          SbField(
            controller: _name,
            label: 'Your name',
            hint: 'Ramesh Patel',
            icon: Icons.person_outline_rounded,
            autofocus: true,
            capitalization: TextCapitalization.words,
          ),
          Gap.m,
          SbPasswordField(
            controller: _password,
            label: 'Create a password',
            hint: 'At least 8 characters',
            newPassword: true,
          ),
          Gap.m,
          SbPasswordField(
            controller: _confirm,
            label: 'Type it again',
            newPassword: true,
            onSubmitted: (_) => _submit(),
          ),
          Gap.m,
          _EmailField(controller: _email, onSubmitted: (_) => _submit()),
        ] else if (_adopting) ...[
          _EmailField(controller: _email, enabled: false),
          Gap.m,
          SbPasswordField(
            controller: _password,
            label: 'New password',
            hint: 'At least 8 characters',
            newPassword: true,
            autofocus: true,
          ),
          Gap.m,
          SbPasswordField(
            controller: _confirm,
            label: 'Type it again',
            newPassword: true,
            onSubmitted: (_) => _submit(),
          ),
        ] else ...[
          // Log in: the address on top, the password below it.
          _EmailField(controller: _email, autofocus: true),
          Gap.m,
          SbPasswordField(
            controller: _password,
            label: 'Password',
            onSubmitted: (_) => _submit(),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _busy ? null : _openForgot,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Forgot password?'),
            ),
          ),
        ],

        if (_error != null) ...[Gap.s, _ErrorLine(_error!, switchTo: _switchTo, onSwitch: _setMode)],
        if (_lockedFor > 0) ...[Gap.s, _LockoutLine(seconds: _lockedFor, reason: _lockedReason)],
        Gap.l,
        FilledButton(
          onPressed: _busy || _lockedFor > 0 ? null : _submit,
          child: _busy
              ? const _Spinner()
              : Text(_adopting
                  ? 'Save password and open'
                  : signup
                      ? 'Create account'
                      : 'Log in'),
        ),
        Gap.m,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline_rounded, size: 14, color: th.textTheme.labelSmall?.color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                signup && !_adopting
                    ? 'Your password is never stored as you typed it, and never leaves '
                        'this device. Your ledger stays here too.'
                    : 'Same address, same ledger. Nothing was uploaded, so nothing has to '
                        'come back down.',
                style: th.textTheme.labelSmall,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _openForgot() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ForgotPasswordPage(email: _email.text.trim())),
    );
    if (!mounted || done != true) return;
    // A finished reset signs the person in, so there is nothing to say here —
    // AppState.landing has already moved the router on.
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

/// The address field. Its own widget only because it appears in four places and
/// the keyboard settings matter: `emailAddress` puts the @ on the phone keyboard,
/// and `none` stops the first letter being capitalised into an address nobody has.
class _EmailField extends StatelessWidget {
  final TextEditingController controller;
  final bool autofocus;
  final bool enabled;
  final void Function(String)? onSubmitted;
  const _EmailField({
    required this.controller,
    this.autofocus = false,
    this.enabled = true,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) => SbField(
        controller: controller,
        label: 'Email address',
        hint: 'ramesh@gmail.com',
        icon: Icons.alternate_email_rounded,
        keyboardType: TextInputType.emailAddress,
        capitalization: TextCapitalization.none,
        autofocus: autofocus,
        enabled: enabled,
        action: TextInputAction.go,
        onSubmitted: onSubmitted,
      );
}

/// The lockout, counted down. Kept separate from [_ErrorLine] because it is not
/// an error the person made — it is a wait, and the sentence has to say when it
/// ends or the app simply looks broken.
class _LockoutLine extends StatelessWidget {
  final int seconds;

  /// Null for the ordinary account lockout. Set when something else imposed the
  /// wait, so the line says what actually happened.
  final String? reason;
  const _LockoutLine({required this.seconds, this.reason});

  @override
  Widget build(BuildContext context) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    final left = m > 0 ? '$m min ${s.toString().padLeft(2, '0')} s' : '$s s';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.timer_outlined, size: 15, color: Tint.onDanger(context)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            reason == null
                ? 'Too many wrong passwords. Try again in $left, or use Forgot password.'
                : '$reason Try again in $left.',
            style: TextStyle(fontSize: 12.5, color: Tint.onDanger(context), height: 1.35),
          ),
        ),
      ],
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

// ---------------------------------------------------------------------------
// forgotten password
// ---------------------------------------------------------------------------

/// Two steps: the address, then the code and the new password.
///
/// WHY THIS SCREEN TELLS THE TRUTH ABOUT WHERE THE CODE COMES FROM
/// SITEBAHI has no account server, and for most of its life it could not send
/// mail at all — a screen that says "check your inbox" when nothing was sent
/// leaves somebody refreshing mail for half an hour and then ringing to complain.
/// So the screen never claims a route. It reads the answer from
/// [AccountRepo.beginPasswordReset] and says which one actually opened:
///
///   * [ResetRoute.mailed] — six digits are in the inbox. The ordinary path now
///     that the owner's endpoint can send mail: address, tap, read, done, with
///     nobody else involved.
///   * [ResetRoute.askOwner] — this build has no endpoint compiled in, so the
///     eight-character code comes from SITEBAHI support, who mint it against this
///     one address. It needs no network on the phone, which is why it stays.
///   * [ResetRoute.mailFailed] — there is a mailer and it refused. Its own
///     sentence is shown, because the reasons ask for opposite things: "three
///     codes already went to that address" means wait, and "today's email
///     allowance is spent" means go and ask now.
///
/// Either code is accepted in the same box. Both are bound to the address, so
/// neither works on anybody else's account, and a person who was emailed a code
/// that never arrived can ring the owner and type theirs in without going back a
/// step.
class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, this.email = ''});

  /// Carried over from the login screen so nobody types their address twice.
  final String email;

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  late final TextEditingController _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  ResetRoute? _route;

  /// The mailer's own explanation, on [ResetRoute.mailFailed] only. See
  /// [ResetStart.message] for why this is not flattened into the route.
  String? _routeNote;

  /// True once a second code has been asked for on this screen. Only there to
  /// stop the button silently doing nothing visible — a resend that looks
  /// identical to no resend gets tapped four times, and each tap throws the
  /// previous code away.
  bool _resent = false;

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _fail(String m) => setState(() {
        _busy = false;
        _error = m;
      });

  Future<void> _start({bool again = false}) async {
    if (_busy) return;
    final email = _email.text.trim();
    if (!AccountRepo.validEmail(email)) {
      _fail('Enter the email address on the account.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    // Guarded like the sign-in button. Get code is the first thing somebody who
    // is already locked out presses, and a spinner that never stops here leaves
    // them with no code, no error and no second route on screen.
    final ResetStart r;
    try {
      r = await context.read<AppState>().beginPasswordReset(email);
    } catch (_) {
      if (mounted) {
        _fail('Could not ask for a code just now. Check the connection and try '
            'again, or ask the owner for a code.');
      }
      return;
    }
    if (!mounted) return;
    if (r.route == ResetRoute.noAccount) {
      _fail('No account uses $email. Check the spelling, or sign up instead.');
      return;
    }
    // Rationed, because each request throws the previous code away. Said as a
    // wait rather than an error: the account is fine and the code they were
    // already sent may still work.
    if (r.route == ResetRoute.tooMany) {
      final m = r.waitSeconds ~/ 60;
      _fail('Too many reset codes asked for. Wait ${m > 0 ? '$m minutes' : '${r.waitSeconds} seconds'} '
          'and try again. If a code already reached you, it still works.');
      return;
    }
    setState(() {
      _busy = false;
      _route = r.route;
      _routeNote = r.message;
      // A resend that fails must not leave "a new code is on its way" on screen,
      // so this tracks the outcome rather than the tap.
      _resent = again && r.route == ResetRoute.mailed;
      // The old digits are wrong the moment a new code is minted. Clearing the box
      // is not tidiness: leaving them there invites a tap on the button below,
      // which spends one of three attempts failing against a code that no longer
      // exists.
      if (again) _code.clear();
    });
  }

  Future<void> _finish() async {
    if (_busy) return;
    if (_code.text.trim().isEmpty) {
      _fail('Enter the code.');
      return;
    }
    final problem = AccountRepo.passwordProblem(_password.text);
    if (problem != null) {
      _fail(problem);
      return;
    }
    if (_confirm.text != _password.text) {
      _fail('The two passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    // The password may well have been changed before whatever threw — the write
    // happens before the sign-in that follows it — so this says "try logging in"
    // rather than "it failed", which would send somebody to ask for a third code
    // against a password that is already the new one.
    final AuthResult r;
    try {
      r = await context.read<AppState>().completePasswordReset(
            email: _email.text.trim(),
            code: _code.text,
            newPassword: _password.text,
          );
    } catch (_) {
      if (mounted) {
        _fail('Something went wrong. Close this and try logging in with the new '
            'password — it may already have been set.');
      }
      return;
    }
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    _fail(r.failure == AuthFailure.badResetCode
        ? 'That code is not right, or it has expired. Ask for a new one.'
        : r.message ?? 'Could not change the password. Try again.');
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Forgot password')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SbCard(
                padding: const EdgeInsets.all(20),
                child: _route == null ? _askEmail(th) : _askCode(th),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _askEmail(ThemeData th) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Which account?', style: th.textTheme.titleMedium),
          Gap.xs,
          Text(
            // Two different sentences, because two different things happen next,
            // and the button below says the same thing. `canMail` is the one honest
            // way to know which — it is the field `beginPasswordReset` itself reads.
            PasswordReset.canMail
                ? 'Enter the email address you signed up with and we will send a '
                    'six-digit code to it. Your sites and records are untouched by '
                    'this — only the password changes.'
                : 'Enter the email address you signed up with. Your sites and records '
                    'are untouched by this — only the password changes.',
            style: th.textTheme.bodySmall,
          ),
          Gap.l,
          _EmailField(controller: _email, autofocus: true, onSubmitted: (_) => _start()),
          if (_error != null) ...[Gap.s, _ErrorLine(_error!)],
          Gap.l,
          FilledButton(
            onPressed: _busy ? null : _start,
            // Named after what it does. "Continue" on a build that is about to send
            // mail hides the one fact the person needs, and "Get OTP" on a build
            // that cannot send any would be a lie.
            child: _busy
                ? const _Spinner()
                : Text(PasswordReset.canMail ? 'Email me a code' : 'Continue'),
          ),
        ],
      );

  Widget _askCode(ThemeData th) {
    final mailed = _route == ResetRoute.mailed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          switch (_route) {
            ResetRoute.mailed => 'Check your email',
            ResetRoute.mailFailed => 'The email did not go out',
            _ => 'Get a code from SITEBAHI',
          },
          style: th.textTheme.titleMedium,
        ),
        Gap.xs,
        Text(_routeBlurb(), style: th.textTheme.bodySmall),
        Gap.l,
        SbField(
          controller: _code,
          label: mailed ? 'Six-digit code' : 'Code from SITEBAHI',
          hint: mailed ? '123456' : 'ABCD-EFGH',
          // The box takes either code, and this is where that has to be said. A
          // person whose emailed code never arrived rings the owner, gets eight
          // characters, and needs to know they can type them here instead of going
          // back a step and starting again.
          helper: mailed ? 'An eight-character code from SITEBAHI also works here.' : null,
          icon: Icons.pin_outlined,
          autofocus: true,
          // Not restricted to digits even when six digits are expected, precisely
          // because of the line above: a formatter that drops letters would make the
          // fallback code untypeable on the screen that recommends it.
          capitalization: TextCapitalization.characters,
        ),
        Gap.m,
        SbPasswordField(
          controller: _password,
          label: 'New password',
          hint: 'At least 8 characters',
          newPassword: true,
        ),
        Gap.m,
        SbPasswordField(
          controller: _confirm,
          label: 'Type it again',
          newPassword: true,
          onSubmitted: (_) => _finish(),
        ),
        if (_error != null) ...[Gap.s, _ErrorLine(_error!)],
        Gap.l,
        FilledButton(
          onPressed: _busy ? null : _finish,
          child: _busy ? const _Spinner() : const Text('Set password and log in'),
        ),
        // Only offered when there is a mailer to ask again. On the askOwner route
        // the button would do nothing but mint a code nobody is going to read.
        if (PasswordReset.canMail && _route != ResetRoute.askOwner) ...[
          Gap.s,
          TextButton(
            onPressed: _busy ? null : () => _start(again: true),
            child: Text(_route == ResetRoute.mailFailed ? 'Try again' : 'Send another code'),
          ),
          if (_resent)
            Text(
              // Said after the fact, not as a warning before it: the person has
              // already tapped, and what they need now is to know which of the two
              // codes in their inbox is the live one.
              'A new code is on its way. The earlier one has stopped working.',
              style: th.textTheme.bodySmall?.copyWith(color: th.colorScheme.primary),
              textAlign: TextAlign.center,
            ),
        ],
        Gap.s,
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _route = null;
                    _routeNote = null;
                    _resent = false;
                    // The code belonged to the address being left behind, and it
                    // will not work on the next one.
                    _code.clear();
                  }),
          child: const Text('Use a different email address'),
        ),
      ],
    );
  }

  /// The sentence has to name the route, because the next thing the person does
  /// differs: one of them means "open your inbox" and the other means "message
  /// us". Getting this wrong is the difference between a reset and a complaint.
  String _routeBlurb() {
    final email = _email.text.trim();
    switch (_route) {
      case ResetRoute.mailed:
        return 'A six-digit code is on its way to $email. It works for the next 30 '
            'minutes. Then pick your new password below.';
      case ResetRoute.mailFailed:
        // The mailer's own words when it left any, because only it knows whether
        // this is "wait half an hour" or "today's allowance is spent, ask now". The
        // fallback covers a mailer that threw something unreadable.
        return '${_routeNote ?? 'The code could not be emailed to $email just now.'} '
            'A code from ${AppConfig.supportEmail} (or WhatsApp '
            '${AppConfig.supportPhone}) works in the box below just as well.';
      default:
        return 'This copy of ${AppConfig.appName} sends no email of its own, so the '
            'code comes from us. Message ${AppConfig.supportEmail} '
            '(or WhatsApp ${AppConfig.supportPhone}) with the address $email and '
            'you will get an eight-character code that works only on this account.';
    }
  }
}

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
    // The first screen a new account ever sees, and the only way off it. A throw
    // in `saveProfile` used to leave Continue spinning for ever on an account
    // that existed and worked — the same defect as the sign-in button, one screen
    // later.
    try {
      await app.saveProfile(
        name: _name.text.trim(),
        companyName: _company.text.trim(),
        companyAddress: _city.text.trim().isEmpty ? null : _city.text.trim(),
        markOnboarded: true,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = 'Could not save that just now. Try again.';
        });
      }
      return;
    }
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
