/// The app lock: the screen that stands between whoever is holding the device
/// and the ledger.
///
/// What this is, and what it is not — the same distinction [AccountRepo]'s
/// app-lock section makes, repeated here because this is the screen that could
/// most easily imply otherwise:
///
/// IS:  a gate. With a PIN set, SITEBAHI asks for it on every launch and every
///      time it comes back from the background, so handing the phone to a
///      supervisor to show him one day's labour does not hand over the whole
///      account book.
/// NOT: encryption of the database file. Someone who can copy
///      `sitebahi.db` off the device and open it in any SQLite viewer reads it
///      regardless. The copy on this screen therefore promises a lock on the
///      app, never a lock on the file.
///
/// The lockout is what makes six digits worth anything: a million combinations
/// falls in seconds to anything automated, so [AccountRepo.checkPin] stops
/// answering after five wrong tries and doubles the wait from 30 s to 15 min.
/// This screen's job is to count that down out loud instead of just refusing.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/brand.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import '../../data/account_repo.dart';
import '../../ui/widgets.dart';
import 'pin_field.dart';

class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key});

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  final _pin = TextEditingController();
  final _focus = FocusNode();

  bool _busy = false;
  bool _invalid = false;
  String? _error;
  int _waitLeft = 0;
  Timer? _ticker;

  @override
  void dispose() {
    _ticker?.cancel();
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _ticker?.cancel();
    setState(() => _waitLeft = seconds);
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _waitLeft--);
      if (_waitLeft <= 0) {
        t.cancel();
        setState(() {
          _error = null;
          _invalid = false;
        });
        _focus.requestFocus();
      }
    });
  }

  Future<void> _submit(String pin) async {
    if (_busy || _waitLeft > 0) return;
    if (pin.length < 6) {
      setState(() {
        _error = 'Enter all six digits.';
        _invalid = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _invalid = false;
    });

    // A throw here is the worst failure in the app. This screen is the only door,
    // and a spinner that never stops on it locks somebody out of their own ledger
    // with nothing left to press — the same shape of bug as the sign-in that span
    // for ever. Whatever went wrong below, the keypad comes back.
    final PinCheck r;
    try {
      r = await context.read<AppState>().tryUnlock(pin);
    } catch (_) {
      if (mounted) {
        _pin.clear();
        setState(() {
          _busy = false;
          _invalid = false;
          _error = 'Something went wrong checking that PIN. Try it again.';
        });
        _focus.requestFocus();
      }
      return;
    }
    if (!mounted) return;

    if (r.ok) {
      // The router drops this screen the moment `locked` flips — nothing to pop.
      setState(() => _busy = false);
      return;
    }

    _pin.clear();
    setState(() {
      _busy = false;
      _invalid = true;
      _error = r.lockedOut
          ? 'Too many wrong tries.'
          : 'Wrong PIN. ${r.triesLeft} ${r.triesLeft == 1 ? 'try' : 'tries'} left before a wait.';
    });
    if (r.lockedOut) {
      _startCountdown(r.waitSeconds);
    } else {
      _focus.requestFocus();
    }
  }

  Future<void> _forgot() async {
    final ok = await confirm(
      context,
      title: 'Forgotten PIN',
      message:
          'The PIN is not stored anywhere — only a one-way fingerprint of it is — '
          'and there is no server to reset it against. So there is exactly one way '
          'back in: erase this device\'s ${AppConfig.appName} data and start over.\n\n'
          'Every site, day, entry, bill and photo goes, and so do the backup files '
          'kept inside the app. A backup you have already saved or sent somewhere '
          'else is still yours — install again and restore that instead of doing '
          'this. It brings the ledger back, though not the photos: those are never '
          'inside a backup file.',
      yes: 'Erase and start over',
      no: 'Keep trying',
      destructive: true,
    );
    if (!ok || !mounted) return;

    // Asked twice on purpose: the first tap is often reflex, and this one cannot
    // be undone from inside the app.
    final really = await confirm(
      context,
      title: 'Erase everything?',
      message: 'This cannot be undone. Continue?',
      yes: 'Yes, erase',
      destructive: true,
    );
    if (!really || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    // The one escape from a forgotten PIN, so a silent failure here is the worst
    // outcome this screen has: no spinner, no message, nothing — and the person
    // stays locked out for good, having just agreed to lose everything. There is
    // no retry worth offering either, because whatever stopped the erase will
    // stop it again, so this names the one thing that always works.
    //
    // On failure the screen stays locked, which is deliberate and comes from
    // [AppState.forgetPinAndErase]: the data is still there, so the lock must
    // still be in front of it.
    try {
      await context.read<AppState>().forgetPinAndErase();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'The data could not be erased. Uninstall ${AppConfig.appName} '
              'and install it again to start over.';
        });
      }
    }
  }

  String get _waitLabel {
    final m = _waitLeft ~/ 60;
    final s = _waitLeft % 60;
    if (m == 0) return 'Try again in ${s}s';
    return 'Try again in ${m}m ${s.toString().padLeft(2, '0')}s';
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final app = context.watch<AppState>();
    final name = app.user?.name.trim() ?? '';

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SbAppIcon(size: 62, shadow: true),
                  Gap.l,
                  Text(
                    name.isEmpty ? '${AppConfig.appName} is locked' : 'Welcome back, $name',
                    textAlign: TextAlign.center,
                    style: th.textTheme.titleLarge,
                  ),
                  Gap.xs,
                  Text(
                    'Enter your 6-digit PIN to open your ledger.',
                    textAlign: TextAlign.center,
                    style: th.textTheme.bodySmall,
                  ),
                  Gap.xl,
                  PinBoxes(
                    controller: _pin,
                    focusNode: _focus,
                    enabled: !_busy && _waitLeft == 0,
                    invalid: _invalid,
                    onChanged: (_) {
                      if (_invalid) setState(() => _invalid = false);
                    },
                    onCompleted: _submit,
                  ),
                  if (_waitLeft > 0) ...[
                    Gap.m,
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(color: Tint.danger(context), borderRadius: R.rInput),
                      child: Row(
                        children: [
                          Icon(Icons.timer_outlined, size: 16, color: Tint.onDanger(context)),
                          Gap.s,
                          Expanded(
                            child: Text(
                              '${_error ?? ''} $_waitLabel.',
                              style: TextStyle(fontSize: 12.5, color: Tint.onDanger(context), height: 1.35),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (_error != null) ...[
                    Gap.s,
                    Row(
                      children: [
                        Icon(Icons.error_outline_rounded, size: 15, color: Tint.onDanger(context)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _error!,
                            style: TextStyle(fontSize: 12.5, color: Tint.onDanger(context), height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ],
                  Gap.l,
                  FilledButton(
                    onPressed: _busy || _waitLeft > 0 ? null : () => _submit(_pin.text),
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Unlock'),
                  ),
                  Gap.xs,
                  TextButton(onPressed: _busy ? null : _forgot, child: const Text('Forgot PIN?')),
                  Gap.m,
                  Text(
                    'The lock covers this app only. It does not encrypt the data file, '
                    'so keep the device itself locked too.',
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
}

/// The sheet that sets, changes or clears the PIN. Returns true when something
/// changed, so the caller can show the right snack.
///
/// Changing a PIN asks for the current one first. Not because the digest needs
/// it — [AccountRepo.setPin] simply overwrites — but because otherwise a phone
/// left unlocked on a table for a minute is enough to lock its owner out of
/// their own ledger, and the only way back from that is the erase in [_forgot].
Future<bool> showAppLockSheet(BuildContext context) async {
  final app = context.read<AppState>();
  final changed = await showFormSheet<bool>(
    context,
    title: app.lockEnabled ? 'Change app lock PIN' : 'Set an app lock PIN',
    builder: (c) => const _PinSetupForm(),
  );
  return changed ?? false;
}

class _PinSetupForm extends StatefulWidget {
  const _PinSetupForm();

  @override
  State<_PinSetupForm> createState() => _PinSetupFormState();
}

enum _Stage { current, fresh, again }

class _PinSetupFormState extends State<_PinSetupForm> {
  final _c = TextEditingController();
  final _focus = FocusNode();

  late _Stage _stage;
  String _first = '';
  bool _busy = false;
  bool _invalid = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _stage = context.read<AppState>().lockEnabled ? _Stage.current : _Stage.fresh;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _reset(_Stage to, {String? error}) {
    _c.clear();
    setState(() {
      _stage = to;
      _error = error;
      _invalid = error != null;
      _busy = false;
    });
    _focus.requestFocus();
  }

  Future<void> _submit(String pin) async {
    if (_busy) return;
    if (!AccountRepo.validPin(pin)) {
      setState(() {
        _error = 'A PIN is exactly six digits.';
        _invalid = true;
      });
      return;
    }
    final app = context.read<AppState>();
    setState(() {
      _busy = true;
      _error = null;
      _invalid = false;
    });

    switch (_stage) {
      case _Stage.current:
        // Guarded for the same reason the unlock screen is: `_reset` is the only
        // thing that puts the keypad back, so a throw on the way to it leaves a
        // dead screen with no error on it.
        final PinCheck r;
        try {
          r = await app.accounts.checkPin(pin);
        } catch (_) {
          if (mounted) {
            _reset(_Stage.current, error: 'Something went wrong. Try that PIN again.');
          }
          return;
        }
        if (!mounted) return;
        if (!r.ok) {
          _reset(
            _Stage.current,
            error: r.lockedOut
                ? 'Too many wrong tries. Wait ${r.waitSeconds}s.'
                : 'That is not the current PIN.',
          );
          return;
        }
        _reset(_Stage.fresh);

      case _Stage.fresh:
        // 123456 and 000000 are the first two guesses anyone makes, and a PIN
        // that is the account's own mobile digits is no better. Refusing them is
        // the cheapest security this screen can offer.
        if (_tooObvious(pin)) {
          _reset(_Stage.fresh, error: 'Pick something less guessable than that.');
          return;
        }
        _first = pin;
        _reset(_Stage.again);

      case _Stage.again:
        if (pin != _first) {
          _first = '';
          _reset(_Stage.fresh, error: 'Those two did not match. Start again.');
          return;
        }
        // If the write fails the pair that was typed is worthless, so this goes
        // back to the start of the pair rather than sitting on the second box
        // waiting for a confirmation of a PIN that was never saved.
        try {
          await app.setAppLockPin(pin);
        } catch (_) {
          if (mounted) {
            _first = '';
            _reset(_Stage.fresh, error: 'That PIN could not be saved. Choose one again.');
          }
          return;
        }
        if (!mounted) return;
        Navigator.pop(context, true);
    }
  }

  bool _tooObvious(String pin) {
    if (RegExp(r'^(\d)\1{5}$').hasMatch(pin)) return true;
    const runs = ['012345', '123456', '234567', '345678', '456789', '567890', '987654', '654321'];
    if (runs.contains(pin)) return true;
    final phone = context.read<AppState>().user?.phone ?? '';
    if (phone.length >= 6 && phone.contains(pin)) return true;
    return false;
  }

  (String, String) get _copy => switch (_stage) {
        _Stage.current => ('Enter your current PIN', 'Confirm it is you before the PIN changes.'),
        _Stage.fresh => ('Choose a 6-digit PIN', 'You will type this every time ${AppConfig.appName} opens.'),
        _Stage.again => ('Type it once more', 'So a slip of the thumb cannot lock you out.'),
      };

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final app = context.watch<AppState>();
    final (title, sub) = _copy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: th.textTheme.titleMedium),
        Gap.xs,
        Text(sub, style: th.textTheme.bodySmall),
        Gap.l,
        PinBoxes(
          controller: _c,
          focusNode: _focus,
          enabled: !_busy,
          invalid: _invalid,
          onChanged: (_) {
            if (_invalid) setState(() => _invalid = false);
          },
          onCompleted: _submit,
        ),
        if (_error != null) ...[
          Gap.s,
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 15, color: Tint.onDanger(context)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 12.5, color: Tint.onDanger(context), height: 1.35),
                ),
              ),
            ],
          ),
        ],
        Gap.m,
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(color: Tint.warning(context), borderRadius: R.rInput),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 16, color: Tint.onWarning(context)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Write this PIN down somewhere safe. It is stored as a one-way '
                  'fingerprint, so nobody — not even us — can recover it, and the only '
                  'way past a forgotten PIN is erasing the data on this device.',
                  style: TextStyle(fontSize: 12, height: 1.4, color: Tint.onWarning(context)),
                ),
              ),
            ],
          ),
        ),
        Gap.l,
        FilledButton(
          onPressed: _busy ? null : () => _submit(_c.text),
          child: Text(_stage == _Stage.again ? 'Turn on app lock' : 'Continue'),
        ),
        if (app.lockEnabled && _stage == _Stage.current) ...[
          Gap.xs,
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    final ok = await confirm(
                      context,
                      title: 'Turn off the app lock?',
                      message:
                          '${AppConfig.appName} will open straight into your ledger, and '
                          'anyone holding this device can read every rupee in it.',
                      yes: 'Turn it off',
                      destructive: true,
                    );
                    if (!ok || !context.mounted) return;
                    await context.read<AppState>().clearAppLockPin();
                    if (!context.mounted) return;
                    Navigator.pop(context, true);
                  },
            child: const Text('Turn off app lock instead'),
          ),
        ],
      ],
    );
  }
}
