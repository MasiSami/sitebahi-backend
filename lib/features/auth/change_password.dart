/// Changing the account password from inside the app.
///
/// Two states, because two things can be true of an account: it has a password
/// and the current one has to be proved, or it is an account from before
/// passwords existed and is choosing its first. The second case exists because
/// schema v6 added passwords to installs that already had ledgers in them, and
/// locking those people out of their own records was never an option.
///
/// The current password is asked for even though the app is already unlocked and
/// showing the ledger. That is not ceremony: an unlocked phone left on a table
/// would otherwise be a password change, and a password change by somebody else
/// is a locked-out owner.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import '../../data/account_repo.dart';
import '../../ui/widgets.dart';

/// Returns true when the password was changed.
Future<bool> showChangePasswordSheet(BuildContext context) async {
  final app = context.read<AppState>();
  final id = app.user?.id;
  if (id == null) return false;
  final has = await app.accounts.hasPassword(id);
  if (!context.mounted) return false;
  final ok = await showFormSheet<bool>(
    context,
    title: has ? 'Change password' : 'Set a password',
    builder: (_) => _ChangePassword(hasExisting: has),
  );
  return ok == true;
}

class _ChangePassword extends StatefulWidget {
  const _ChangePassword({required this.hasExisting});

  final bool hasExisting;

  @override
  State<_ChangePassword> createState() => _ChangePasswordState();
}

class _ChangePasswordState extends State<_ChangePassword> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final problem = AccountRepo.passwordProblem(_next.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    if (_confirm.text != _next.text) {
      setState(() => _error = 'The two passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    final app = context.read<AppState>();
    // Two calls, because two different things are being asked. With an existing
    // password the current one has to be proved; without one there is nothing to
    // prove and demanding it would lock the account out of its own ledger.
    // Guarded where the flag is raised rather than behind a helper, so that the
    // handler is visible at the point it matters: without it, a throw in either
    // branch left Save disabled and spinning with nothing on screen to say why.
    final AuthResult r;
    try {
      r = widget.hasExisting
          ? await app.accounts.changePassword(
              userId: app.user!.id,
              current: _current.text,
              next: _next.text,
            )
          : await app.accounts.setPassword(userId: app.user!.id, password: _next.text);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Something went wrong. Try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    if (r.ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = r.failure == AuthFailure.wrongPassword
          ? 'That is not the current password.'
          : r.message ?? 'Could not change the password. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.hasExisting
              ? 'You will use the new password the next time you log in. Nothing in your '
                  'ledger changes.'
              : 'This account was made before ${AppConfig.appName} asked for passwords. Choose one '
                  'now and it is what logs you in from here on.',
          style: th.textTheme.bodySmall,
        ),
        Gap.l,
        if (widget.hasExisting) ...[
          SbPasswordField(controller: _current, label: 'Current password', autofocus: true),
          Gap.m,
        ],
        SbPasswordField(
          controller: _next,
          label: 'New password',
          hint: 'At least 8 characters',
          newPassword: true,
          autofocus: !widget.hasExisting,
        ),
        Gap.m,
        SbPasswordField(
          controller: _confirm,
          label: 'Type it again',
          newPassword: true,
          onSubmitted: (_) => _save(),
        ),
        if (_error != null) ...[
          Gap.s,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline_rounded, size: 15, color: Tint.onDanger(context)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(_error!,
                    style: TextStyle(fontSize: 12.5, color: Tint.onDanger(context), height: 1.35)),
              ),
            ],
          ),
        ],
        Gap.xl,
        FilledButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(widget.hasExisting ? 'Change password' : 'Set password'),
        ),
      ],
    );
  }
}
