/// Brute-force and bot brakes for the screens where an identity is claimed.
///
/// WHY THIS EXISTS SEPARATELY FROM `users.pw_fails`
/// The account row already counts wrong passwords and stops answering after
/// five. That is the right control and it stays — but it is *per account*, and
/// per-account counting has two holes a script walks straight through:
///
///  1. **Spread the guesses.** Five tries on this account, five on the next, five
///     on the one after. Nothing is ever locked because no single counter ever
///     reaches five. This file adds a counter the whole device shares, so the
///     hundredth guess is the hundredth guess no matter whose address it was
///     aimed at.
///  2. **Guess at an address that does not exist.** There is no row, so there is
///     no counter to increment, so that path was free and unlimited — and it is
///     also the path that tells an attacker which addresses ARE real. Now it
///     costs the same as a wrong password and is counted the same way.
///
/// It also puts a brake on two things that were not counted anywhere:
/// **creating accounts** (a loop could fill the table overnight) and **asking
/// for password-reset codes** (each request replaces the last one, so an attacker
/// who cannot read the code can still stop the real owner from ever using theirs).
///
/// WHAT IT IS AND IS NOT WORTH
/// Everything here runs on the device, in the same SQLite file it protects, and
/// this file does not pretend otherwise: somebody holding an unlocked phone with
/// a debugger attached can delete these rows. What it stops is the realistic
/// attack — an automated run against a device somebody left on a desk, or an app
/// driven by a script — and it makes each of those cost wall-clock time instead
/// of CPU time. The thing standing between a stranger and the ledger itself is
/// the app lock (see `AccountRepo.checkPin`); this is what stands between a
/// stranger and *somebody's account*.
library;

import 'package:sqflite/sqflite.dart';

import '../core/db.dart';

/// How one kind of attempt is rationed.
///
/// The shape is "a handful of free tries, then a wait that doubles". A doubling
/// wait is what makes automation pointless while barely inconveniencing a person
/// who mistyped: the tenth wrong guess in a row costs half an hour, the second
/// costs nothing at all.
class GuardRule {
  const GuardRule({
    required this.burst,
    required this.firstWait,
    required this.maxWait,
    required this.window,
  });

  /// Attempts allowed before any wait at all.
  final int burst;

  /// The wait imposed by the attempt just past [burst]. Doubles from there.
  final Duration firstWait;

  /// The wait never grows past this, because a lockout longer than a person's
  /// patience is indistinguishable from a broken app and produces a support call
  /// rather than security.
  final Duration maxWait;

  /// Quiet for this long and the count is forgotten. Without it, five typos
  /// spread over a year would eventually lock an honest account for good.
  final Duration window;
}

/// The answer to "may this attempt proceed, and what do I tell the person?"
class GuardVerdict {
  const GuardVerdict({required this.waitSeconds, required this.triesLeft, this.fails = 0});

  /// Zero when the attempt may go ahead.
  final int waitSeconds;

  /// Free attempts left before a wait starts. Zero once one has.
  final int triesLeft;

  /// How many attempts are on the counter, this one included. Read by the caller
  /// that reports a lockout to the owner, so it can do that on the attempt the
  /// brake comes on and not on every attempt after it.
  final int fails;

  const GuardVerdict.clear(this.triesLeft, [this.fails = 0]) : waitSeconds = 0;

  bool get blocked => waitSeconds > 0;

  /// True on the exact attempt that started a wait. What makes "tell the owner
  /// once" possible without keeping a second flag somewhere.
  bool justBlocked(GuardRule rule) => blocked && fails == rule.burst + 1;
}

/// Counts attempts per *scope* — a string naming both what was attempted and
/// against whom.
///
/// The table lives in the app's own database, so it is already one per install;
/// `@device` is therefore a real scope name rather than a placeholder for a
/// device id that would have nothing to distinguish it from.
class AuthGuard {
  const AuthGuard();

  Database get _d => AppDb.instance.db;

  // ---- the scopes ---------------------------------------------------------

  /// Wrong passwords aimed at one address. Deliberately the same shape as the
  /// `users.pw_fails` lockout it sits beside, so the two cannot give a person two
  /// different countdowns for the same mistake.
  static String login(String email) => 'login:${email.trim().toLowerCase()}';

  /// Every failed sign-in on this install, whoever it was aimed at. This is the
  /// one that closes the spread-the-guesses hole.
  static const deviceLogin = 'login:@device';

  /// Accounts created on this install.
  static const deviceSignup = 'signup:@device';

  /// Reset codes asked for, for one address.
  static String reset(String email) => 'reset:${email.trim().toLowerCase()}';

  // ---- the limits ---------------------------------------------------------
  //
  // The numbers the user asked for: five to ten tries, then stop. Five for a
  // single account (a person who has typed their own password wrong five times is
  // going to use "Forgot password", not the sixth try), ten for the device,
  // because the device total has to cover a household where three people each get
  // their own honest mistakes before anybody is stopped.

  static const loginRule = GuardRule(
    burst: 5,
    firstWait: Duration(seconds: 30),
    maxWait: Duration(minutes: 15),
    window: Duration(hours: 1),
  );

  static const deviceLoginRule = GuardRule(
    burst: 10,
    firstWait: Duration(minutes: 1),
    maxWait: Duration(minutes: 30),
    window: Duration(hours: 6),
  );

  /// Sign-ups are counted when an account is *created*, not when one is refused —
  /// the thing being rationed is how many accounts exist, and a bot's attempts all
  /// succeed, so there would be no failures to count. Five is well above a shared
  /// tablet's honest need and far below what an overnight loop wants.
  static const signupRule = GuardRule(
    burst: 5,
    firstWait: Duration(minutes: 10),
    maxWait: Duration(hours: 2),
    window: Duration(hours: 24),
  );

  static const resetRule = GuardRule(
    burst: 5,
    firstWait: Duration(minutes: 15),
    maxWait: Duration(hours: 2),
    window: Duration(hours: 6),
  );

  static GuardRule ruleFor(String scope) {
    if (scope == deviceLogin) return deviceLoginRule;
    if (scope == deviceSignup) return signupRule;
    if (scope.startsWith('reset:')) return resetRule;
    return loginRule;
  }

  // ---- reading and writing -----------------------------------------------

  /// Whether [scope] may be attempted right now. Reads only; nothing is counted.
  Future<GuardVerdict> check(String scope) async {
    final rule = ruleFor(scope);
    final row = await _row(scope);
    if (row == null) return GuardVerdict.clear(rule.burst);

    final now = nowMs();
    final until = asIntOrNull(row['until']) ?? 0;
    if (until > now) {
      return GuardVerdict(
          waitSeconds: ((until - now) / 1000).ceil(),
          triesLeft: 0,
          fails: asIntOrNull(row['fails']) ?? 0);
    }
    // Past its wait, and quiet long enough to be forgiven. Reported as a clean
    // slate here and actually cleared by the next `record`, which is the only
    // place that writes — a read must not have side effects, or a screen that
    // merely opened would reset an attacker's counter.
    final fails = _liveFails(row, now, rule);
    return GuardVerdict.clear((rule.burst - fails).clamp(0, rule.burst), fails);
  }

  /// Counts one attempt against [scope] and says what it costs.
  ///
  /// The returned verdict describes the state *after* this attempt, so a caller
  /// that has just refused a wrong password can hand the person the countdown
  /// they are now serving without a second query.
  ///
  /// TWO WAYS TO USE THIS, AND THE ORDER IS THE DIFFERENCE
  ///  * Rationing **failures** (a wrong password): [check] first, refuse if
  ///    blocked, do the work, and `record` only when it failed. A correct password
  ///    must never be charged for the guesses that came before it.
  ///  * Rationing **things that succeed** (making an account, asking for a reset
  ///    code): `record` first and refuse if the verdict is blocked. A bot's
  ///    sign-ups all succeed, so counting failures would count nothing — and
  ///    checking before recording would let one more through than the rule says,
  ///    because the count only trips on the attempt *past* the allowance.
  Future<GuardVerdict> record(String scope) async {
    final rule = ruleFor(scope);
    final now = nowMs();
    final row = await _row(scope);
    final fails = (row == null ? 0 : _liveFails(row, now, rule)) + 1;

    var wait = 0;
    if (fails > rule.burst) {
      final steps = fails - rule.burst - 1;
      // Capped before shifting: 1 << 40 is not a number, and a rule could
      // legitimately allow enough failures to get there.
      final shift = steps > 20 ? 20 : steps;
      final ms = rule.firstWait.inMilliseconds * (1 << shift);
      wait = ms > rule.maxWait.inMilliseconds ? rule.maxWait.inMilliseconds : ms;
    }

    await _d.insert(
      'auth_guard',
      {
        'scope': scope,
        'fails': fails,
        'until': wait == 0 ? 0 : now + wait,
        'first_at': row == null ? now : (asIntOrNull(row['first_at']) ?? now),
        'last_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return GuardVerdict(
      waitSeconds: wait == 0 ? 0 : (wait / 1000).ceil(),
      triesLeft: (rule.burst - fails).clamp(0, rule.burst),
      fails: fails,
    );
  }

  /// Forgets [scope] entirely. Called when the person proves who they are, so a
  /// successful sign-in wipes the failures that preceded it.
  Future<void> clear(String scope) =>
      _d.delete('auth_guard', where: 'scope = ?', whereArgs: [scope]);

  /// Everything, for the "start again" path in tests and for a full account wipe.
  Future<void> clearAll() => _d.delete('auth_guard');

  Future<Map<String, Object?>?> _row(String scope) async {
    final rows = await _d.query('auth_guard', where: 'scope = ?', whereArgs: [scope], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// The failure count that still counts — zero once the window has gone by with
  /// nothing happening in it.
  ///
  /// Measured from the LAST attempt, not the first. Measuring from the first
  /// would hand an attacker a free reset every window: keep guessing steadily and
  /// the count that matters never stops being "recent".
  int _liveFails(Map<String, Object?> row, int now, GuardRule rule) {
    final last = asIntOrNull(row['last_at']) ?? 0;
    if (now - last > rule.window.inMilliseconds) return 0;
    return asIntOrNull(row['fails']) ?? 0;
  }
}
