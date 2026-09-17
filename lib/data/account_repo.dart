/// Account, entitlement, coupon and payment data access.
///
/// The money rules that matter live here, not in the UI:
///  * a coupon is validated against DB state, never against a client guess
///  * a 100% coupon produces a ₹0 payable and NEVER touches a gateway
///  * activation is idempotent on `payments.idempotency_key`
///  * Pro is re-derived from `expires_at` on every read, so an expired plan
///    silently drops back to Free until a renewal is actually confirmed
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import '../core/config.dart';
import '../core/db.dart';
import '../core/models.dart';
import '../services/cloud_ledger.dart';
import '../services/coupon_mint.dart';
import '../services/events_api.dart';
import '../services/password_reset.dart';
import 'auth_guard.dart';

class SettingsRepo {
  const SettingsRepo();

  Database get _d => AppDb.instance.db;

  Future<Map<String, String>> all() async {
    final rows = await _d.query('settings');
    return {for (final r in rows) asStr(r['key']): asStr(r['value'])};
  }

  Future<String?> get(String key) async {
    final rows = await _d.query('settings', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : asStr(rows.first['value']);
  }

  Future<String> getOr(String key, String fallback) async => (await get(key)) ?? fallback;

  Future<void> set(String key, String value) => _d.insert(
        'settings',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<double> getDouble(String key, double fallback) async {
    final v = await get(key);
    return v == null ? fallback : (double.tryParse(v) ?? fallback);
  }

  Future<int> getInt(String key, int fallback) async {
    final v = await get(key);
    return v == null ? fallback : (int.tryParse(v) ?? fallback);
  }

  Future<bool> getBool(String key, bool fallback) async {
    final v = await get(key);
    return v == null ? fallback : (v == '1' || v == 'true');
  }

  /// Store or clear the backend JWT token alongside the user id.
  Future<void> setAuthToken(String? token) async {
    if (token == null || token.isEmpty) {
      await _settings.set(SKey.authToken, '');
    } else {
      await _settings.set(SKey.authToken, token);
    }
  }

  /// Return the stored JWT for the active session, or null if not set.
  Future<String?> getAuthToken() async {
    final token = await _settings.get(SKey.authToken);
    return token?.isEmpty == true ? null : token;
  }
}

// ---------------------------------------------------------------------------
// Backend auth helper — only used when a backend is configured
// ---------------------------------------------------------------------------

class _BackendAuth {
  static const _baseUrl = String.fromEnvironment('SITEBAHI_BACKEND_URL', defaultValue: '');

  static bool get isConfigured =>
      _baseUrl.isNotEmpty && Uri.tryParse(_baseUrl)?.isScheme('https') == true;

  static String get url => _baseUrl;

  /// Returns a JWT token string on success, or null on failure.
  static Future<String?> login({required String email, required String password}) async {
    if (!isConfigured) return null;
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email.toLowerCase().trim(), 'password': password}),
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['token'] != null) return data['token'] as String;
      return null;
    } catch (_) {
      return null;
    }
  }

}
    required String email,
    required String password,
    required String name,
  }) async {
    if (!isConfigured) return null;
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/signup'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': email.toLowerCase().trim(),
          'password': password,
          'name': name.trim(),
        }),
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['token'] != null) return data['token'] as String;
      return null;
    } catch (_) {
      return null;
    }
  }
}

// ---------------------------------------------------------------------------

enum AuthFailure {
  none,
  invalidPhone,
  noAccount,
  accountExists,
  unknown,

  // ----- the email + password additions ------------------------------------
  /// Not shaped like an email address at all.
  invalidEmail,

  /// Too short, or one of the handful of passwords everybody picks.
  weakPassword,

  /// Right account, wrong password. Distinct from [noAccount] because the fix is
  /// different: one is "try again or reset", the other is "sign up".
  wrongPassword,

  /// Too many wrong passwords. Carries the seconds left in [AuthResult.waitSeconds].
  lockedOut,

  /// Too many attempts on this *device*, whoever they were aimed at, or too many
  /// accounts created on it. Separate from [lockedOut] because the sentence has to
  /// be different: nothing is wrong with the account being named, and telling
  /// somebody "wrong password too many times" when the real reason is a device
  /// limit sends them to reset a password that was never the problem. Also carries
  /// its countdown in [AuthResult.waitSeconds].
  tooManyAttempts,

  /// An account made by an older build, before passwords existed. It is a real
  /// account and the ledger is intact — it just has nothing to check against yet,
  /// so the screen asks the person to choose a password instead of refusing them.
  needsPassword,

  /// The reset code was wrong, or expired, or guessed at too many times.
  badResetCode,
}

class AuthResult {
  final UserAccount? user;
  final AuthFailure failure;
  final String? message;

  /// Only meaningful for [AuthFailure.lockedOut] and
  /// [AuthFailure.tooManyAttempts] — how long the screen should count down for.
  /// Zero everywhere else.
  final int waitSeconds;

  const AuthResult.ok(this.user)
      : failure = AuthFailure.none,
        message = null,
        waitSeconds = 0;
  const AuthResult.fail(this.failure, [this.message]) : user = null, waitSeconds = 0;
  const AuthResult.locked(this.waitSeconds, [this.message])
      : failure = AuthFailure.lockedOut,
        user = null;

  /// A device-wide brake rather than an account one. See [AuthFailure.tooManyAttempts].
  const AuthResult.throttled(this.waitSeconds, [this.message])
      : failure = AuthFailure.tooManyAttempts,
        user = null;
  bool get ok => failure == AuthFailure.none && user != null;

  /// True for either kind of "come back later", so a screen that only needs to
  /// start a countdown does not have to know which one it got.
  bool get waiting => waitSeconds > 0;
}

/// What `beginPasswordReset` managed to do, which depends on whether this build
/// has any way to send mail.
///
/// The three answers are kept apart because they ask the person for three
/// different next actions, and collapsing them into "check your email" would
/// leave somebody staring at an inbox nothing was sent to.
enum ResetRoute {
  /// A six-digit code went out by email. Only possible once a backend exists.
  mailed,

  /// No mailer on this build. The code has to come from the owner, who mints it
  /// with `scripts\make_reset.bat`. The account is ready to accept one.
  askOwner,

  /// Nothing to reset — no account uses that address.
  noAccount,

  /// There is a mailer and it refused. Worth its own answer: "try again in a
  /// minute" is true here and false for [askOwner].
  mailFailed,

  /// Too many reset codes asked for, for this address, too fast. Each request
  /// throws the previous code away, so an attacker who cannot read the code can
  /// still keep the real owner from ever using theirs — this is the brake on that.
  /// [ResetStart.waitSeconds] carries the countdown.
  tooMany,
}

class ResetStart {
  final ResetRoute route;
  final String email;

  /// Seconds to wait. Zero unless [route] is [ResetRoute.tooMany].
  final int waitSeconds;

  /// Why the mail did not go out. Null except on [ResetRoute.mailFailed].
  ///
  /// Carried rather than flattened to "could not send" because the reasons ask
  /// for opposite actions: "three codes already went to that address, wait half
  /// an hour" means do nothing, and "the owner's daily email allowance is spent"
  /// means go and ask them now. A screen with only the route to go on cannot tell
  /// somebody which of those they are looking at, and guessing wrong wastes a
  /// working day on a site.
  final String? message;

  const ResetStart(this.route, this.email, {this.message}) : waitSeconds = 0;
  const ResetStart.tooMany(this.email, this.waitSeconds)
      : route = ResetRoute.tooMany,
        message = null;
}

/// The answer from [AccountRepo.checkPin].
///
/// Three outcomes, not two: a wrong PIN with tries left is a different thing
/// from a wrong PIN that has just started a lockout, and the screen has to say
/// so or the user is left tapping at a field that has stopped listening.
class PinCheck {
  /// Null when the PIN was accepted.
  final int? triesLeft;

  /// Seconds to wait. Zero unless a lockout is in force.
  final int waitSeconds;

  const PinCheck.ok() : triesLeft = null, waitSeconds = 0;
  const PinCheck.bad(this.triesLeft) : waitSeconds = 0;
  const PinCheck.wait(this.waitSeconds) : triesLeft = 0;

  bool get ok => triesLeft == null;
  bool get lockedOut => waitSeconds > 0;
}

class AccountRepo {
  const AccountRepo();

  Database get _d => AppDb.instance.db;
  SettingsRepo get _settings => const SettingsRepo();

  /// The attempt counters. Public so a test can read a countdown, and so the
  /// "start over" path can wipe them; see lib/data/auth_guard.dart.
  AuthGuard get guard => const AuthGuard();

  /// Salt source for the app-lock PIN. `Random.secure()` is the OS CSPRNG;
  /// `Random()` would be seeded from the clock, which is guessable.
  static final Random _rand = Random.secure();

  // ----- users -------------------------------------------------------------

  Future<UserAccount?> activeUser() async {
    final id = await _settings.get(SKey.activeUserId);
    if (id == null || id.isEmpty) return null;
    return byId(id);
  }

  Future<UserAccount?> byId(String id) async {
    final rows = await _d.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : UserAccount.fromMap(rows.first);
  }

  Future<UserAccount?> byPhone(String phone) async {
    final rows = await _d.query('users', where: 'phone = ?', whereArgs: [_normPhone(phone)], limit: 1);
    return rows.isEmpty ? null : UserAccount.fromMap(rows.first);
  }

  Future<UserAccount?> byEmail(String email) async {
    final rows = await _d.query('users', where: 'email = ?', whereArgs: [email.trim().toLowerCase()], limit: 1);
    return rows.isEmpty ? null : UserAccount.fromMap(rows.first);
  }

  Future<bool> anyUserExists() async {
    final r = await _d.rawQuery('SELECT COUNT(*) c FROM users');
    return asInt(r.first['c']) > 0;
  }

  static String _normPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  }

  static bool validPhone(String raw) {
    final p = _normPhone(raw);
    return p.length == 10 && RegExp(r'^[6-9]').hasMatch(p);
  }

  /// Creates the account (sign-up) or returns the existing one (sign-in).
  /// There is no guest path: a phone or a Google identity is always required.
  Future<AuthResult> upsertUser({
    String? phone,
    String? email,
    String name = '',
    String provider = 'phone',
    String? avatarPath,
  }) async {
    if (provider == 'phone') {
      if (phone == null || !validPhone(phone)) return const AuthResult.fail(AuthFailure.invalidPhone);
    } else if ((email ?? '').isEmpty) {
      return const AuthResult.fail(AuthFailure.unknown, 'Google account did not return an email');
    }

    final normPhone = phone == null ? null : _normPhone(phone);
    final normEmail = email?.trim().toLowerCase();

    var existing = normPhone != null ? await byPhone(normPhone) : null;
    existing ??= normEmail != null ? await byEmail(normEmail) : null;

    final t = nowMs();
    if (existing != null) {
      final merged = existing.copyWith(
        name: name.isNotEmpty ? name : existing.name,
        phone: normPhone ?? existing.phone,
        email: normEmail ?? existing.email,
        avatarPath: avatarPath ?? existing.avatarPath,
        lastLoginAt: t,
      );
      await _d.update('users', merged.toMap(), where: 'id = ?', whereArgs: [merged.id]);
      await _settings.set(SKey.activeUserId, merged.id);
      await writeAudit(_d, userId: merged.id, action: 'auth.login', detail: provider);
      await ensureSubscription(merged.id);
      // The audit row above is local and private to this device. This one is
      // the owner's copy, and it is the only reason they can answer "is anyone
      // actually using it?" — see lib/services/cloud_ledger.dart.
      await CloudLedger.record(CloudEventKind.login,
          accountId: merged.id,
          phone: merged.phone,
          email: merged.email,
          name: merged.name,
          extra: {'via': provider});
      return AuthResult.ok(merged);
    }

    final user = UserAccount(
      id: newId(),
      phone: normPhone,
      email: normEmail,
      name: name,
      avatarPath: avatarPath,
      authProvider: provider,
      createdAt: t,
      lastLoginAt: t,
    );
    await _d.transaction((tx) async {
      await tx.insert('users', user.toMap());
      await writeAudit(tx, userId: user.id, action: 'auth.signup', detail: provider);
    });
    await _settings.set(SKey.activeUserId, user.id);
    await ensureSubscription(user.id);
    await CloudLedger.record(CloudEventKind.signup,
        accountId: user.id,
        phone: user.phone,
        email: user.email,
        name: user.name,
        extra: {'via': provider});
    return AuthResult.ok(user);
  }

  Future<void> updateUser(UserAccount u) async {
    await _d.update('users', u.toMap(), where: 'id = ?', whereArgs: [u.id]);
    await writeAudit(_d, userId: u.id, action: 'profile.update');
  }

  /// Records one owner-visible event about [u].
  ///
  /// Every event goes through here so that the identity attached to it is decided
  /// in one place. The owner's list is only useful if a row can be matched to a
  /// person who writes in saying they paid, and getting that wrong on one call
  /// site out of a dozen is exactly how a list ends up with anonymous rows in it.
  Future<void> _emit(CloudEventKind kind, UserAccount? u,
          {required String accountId, Map<String, Object?> extra = const {}}) =>
      CloudLedger.record(kind,
          accountId: accountId, phone: u?.phone, email: u?.email, name: u?.name, extra: extra);

  /// The same thing when only the id is to hand.
  Future<void> _emitId(CloudEventKind kind, String userId,
          {Map<String, Object?> extra = const {}}) async =>
      _emit(kind, await byId(userId), accountId: userId, extra: extra);

  Future<void> markOnboarded(String userId) =>
      _d.update('users', {'onboarded': 1}, where: 'id = ?', whereArgs: [userId]);

  Future<void> signOut() async {
    await _settings.set(SKey.activeUserId, '');
    await _settings.set(SKey.authToken, '');
  }

  /// Makes [userId] the signed-in account. Used by the one path that proves who
  /// somebody is without going through `logInWithEmail`: an account made before
  /// passwords existed, choosing its first one.
  Future<void> makeActive(String userId) => _settings.set(SKey.activeUserId, userId);

  /// Wipes the account and every row it owns. Used by "Delete my account".
  Future<void> deleteAccount(String userId) async {
    // Read before the delete: the tombstone below needs to say whose account is
    // gone, and in one more statement there will be no row to read it from.
    final gone = await byId(userId);
    await _d.transaction((tx) async {
      await tx.delete('coupon_redemptions', where: 'user_id = ?', whereArgs: [userId]);
      await tx.delete('payments', where: 'user_id = ?', whereArgs: [userId]);
      await tx.delete('subscriptions', where: 'user_id = ?', whereArgs: [userId]);
      await tx.delete('users', where: 'id = ?', whereArgs: [userId]);
    });
    // Anything still queued is dropped rather than sent — a deletion that first
    // uploads the history it is deleting is not a deletion. What replaces it is
    // a single tombstone, which is what lets the owner's copy be purged too.
    await CloudLedger.forget(userId);
    await _emit(CloudEventKind.accountDeleted, gone, accountId: userId);
    await _settings.set(SKey.activeUserId, '');
  }

  // ----- email + password --------------------------------------------------
  //
  // WHY AN ACCOUNT NEEDS A PASSWORD NOW
  // Until schema v6 an account was named by a mobile number and nothing was
  // checked: typing the number WAS logging in. That is defensible while the
  // ledger never leaves the device. It stops being defensible the moment the
  // owner can see who signed up and what they paid, because "9327198035 bought
  // Pro" is worth nothing as a record if anybody can type that number.
  //
  // The password is stored as PBKDF2-HMAC-SHA256 with a per-account random salt,
  // 120,000 rounds — double the app-lock PIN's count. A password is typed once a
  // week rather than at every launch, so the extra ~80 ms costs the honest user
  // nothing, and unlike a six-digit PIN a weak password is genuinely guessable
  // from a stolen database file. Per-account salts mean two people who pick the
  // same password do not get the same hash.
  //
  // The rounds only slow down someone holding the file. Someone holding the
  // keyboard is stopped by `pw_fails` / `pw_locked_until`, which is the same
  // doubling lockout `checkPin` uses.
  //
  // Credentials are read with raw queries and never travel through UserAccount.
  // That is deliberate: the model is handed to the UI, put in Provider, and
  // logged in error paths, and a hash has no business being in any of those.

  static const _pwRounds = 120000;
  static const _resetWindow = Duration(minutes: 30);

  /// Deliberately loose. The address only has to be one the person can receive
  /// mail at; this app is in no position to judge whether a domain is real, and
  /// a regex that rejects a valid unusual address rejects a paying customer.
  static bool validEmail(String raw) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(raw.trim());

  static String normEmail(String raw) => raw.trim().toLowerCase();

  /// Null when the password is acceptable, otherwise the sentence to show.
  ///
  /// Eight characters and not one of the obvious ones. No forced symbol or
  /// capital: those rules push people to `Password1!` and a sticky note, and the
  /// thing actually protecting this account is the lockout plus 120,000 rounds.
  static String? passwordProblem(String pw) {
    if (pw.length < 8) return 'Use at least 8 characters.';
    if (pw.trim().isEmpty) return 'A password of only spaces is not a password.';
    const tooCommon = {
      'password', '12345678', '123456789', '1234567890', 'qwerty123', 'iloveyou',
      'abc12345', '11111111', '00000000', 'password1', 'sitebahi', 'admin123',
    };
    if (tooCommon.contains(pw.toLowerCase())) {
      return 'That password is one of the first anybody tries. Pick another.';
    }
    return null;
  }

  /// PBKDF2-HMAC-SHA256, one output block. Public so a test can prove the same
  /// password with a different salt lands somewhere else.
  static String pwDigest(String password, String salt) =>
      _pbkdf2(password, salt, _pwRounds);

  static String _newSalt() => base64Url.encode(List<int>.generate(16, (_) => _rand.nextInt(256)));

  /// Creates the account. Name and password are collected before the address, in
  /// that order, because that is the order the sign-up screen asks for them.
  Future<AuthResult> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    if (name.trim().length < 2) {
      return const AuthResult.fail(AuthFailure.unknown, 'Enter your name so your reports can carry it.');
    }
    if (!validEmail(email)) return const AuthResult.fail(AuthFailure.invalidEmail);
    final problem = passwordProblem(password);
    if (problem != null) return AuthResult.fail(AuthFailure.weakPassword, problem);

    final who = normEmail(email);
    if (await byEmail(who) != null) return const AuthResult.fail(AuthFailure.accountExists);

    // Counted after the account-exists test, so somebody who simply typed an
    // address they already registered gets told that rather than a countdown.
    //
    // RECORDED BEFORE THE CHECK, unlike the sign-in path. What is being rationed
    // here is how many accounts this install ends up holding, and a script's
    // sign-ups all SUCCEED — counting failures would have counted nothing. Every
    // other reason to refuse (the name, the address, the password, the duplicate)
    // has already been ruled out above, so an attempt reaching this line is one
    // that is about to create an account, which is exactly the thing worth
    // counting. Checking first and recording after would also let one more
    // through than the rule says, because a count only trips on the attempt past
    // the allowance.
    final cap = await guard.record(AuthGuard.deviceSignup);
    if (cap.blocked) {
      return AuthResult.throttled(
          cap.waitSeconds,
          'This device has created several accounts in a short time, so new ones '
          'are paused for a while. Sign in to an account you already made, or wait '
          'for the timer.');
    }

    final salt = _newSalt();
    final t = nowMs();
    final user = UserAccount(
      id: newId(),
      phone: phone == null || phone.isEmpty ? null : _normPhone(phone),
      email: who,
      name: name.trim(),
      authProvider: 'email',
      createdAt: t,
      lastLoginAt: t,
    );
    await _d.transaction((tx) async {
      await tx.insert('users', {
        ...user.toMap(),
        'pw_hash': pwDigest(password, salt),
        'pw_salt': salt,
        'pw_set_at': t,
      });
      await writeAudit(tx, userId: user.id, action: 'auth.signup', detail: 'email');
    });
    await _settings.set(SKey.activeUserId, user.id);
    await ensureSubscription(user.id);
    // A brand-new account starts with a clean sheet on the device counter too.
    // Without this, five people setting up their accounts on a shared tablet and
    // fumbling a password each would hand the fifth of them a lockout.
    await guard.clear(AuthGuard.deviceLogin);
    // The owner's copy. Without this line the owner cannot answer "is anyone
    // actually using it?" — see lib/services/cloud_ledger.dart.
    await CloudLedger.record(CloudEventKind.signup,
        accountId: user.id,
        phone: user.phone,
        email: user.email,
        name: user.name,
        extra: {'via': 'email'});
    return AuthResult.ok(user);
  }

  /// Signs in. The failure answers are all different sentences on screen, because
  /// "wrong password", "no such account", "locked for 30 seconds" and "too many
  /// tries on this device" need four different next actions from the person
  /// reading them.
  ///
  /// THREE COUNTERS, NOT ONE
  /// The account's own `pw_fails` column is the oldest and still the main one. On
  /// top of it sit two device-wide counters from [AuthGuard], and both exist to
  /// close a hole per-account counting cannot:
  ///
  ///  * spreading the guesses over many addresses never trips any single
  ///    account's five, so `login:@device` counts them all together;
  ///  * a guess at an address that has no row had nothing to increment at all, so
  ///    that path is now counted too — which is what caps how fast somebody can
  ///    work out which addresses are registered here.
  ///
  /// That last answer is still an honest "no account with that address": this is a
  /// ledger on somebody's own device, the sign-up screen already says when an
  /// address is taken, and sending a person to reset a password for an account
  /// they never made is a worse outcome than the enumeration it would prevent.
  /// What is fixed is the *rate*, plus the deliberate PBKDF2 below that makes each
  /// of those attempts cost real CPU instead of being free.
  Future<AuthResult> logInWithEmail({required String email, required String password}) async {
    if (!validEmail(email)) return const AuthResult.fail(AuthFailure.invalidEmail);
    final who = normEmail(email);

    // Checked before the database is even read, and before any hashing: a device
    // serving a lockout must not be made to do 120,000 rounds of work per attempt,
    // or the brake becomes the battery drain.
    final dev = await guard.check(AuthGuard.deviceLogin);
    if (dev.blocked) return AuthResult.throttled(dev.waitSeconds, _deviceLockedMessage);
    final scope = AuthGuard.login(who);
    final mine = await guard.check(scope);
    if (mine.blocked) return AuthResult.locked(mine.waitSeconds);

    final rows = await _d.query('users',
        columns: ['id', 'pw_hash', 'pw_salt', 'pw_fails', 'pw_locked_until'],
        where: 'email = ?',
        whereArgs: [who],
        limit: 1);
    if (rows.isEmpty) {
      // Costed on purpose. One PBKDF2 over a throwaway salt turns "is this address
      // registered?" from a free question into a ~0.1s one, so even inside the
      // allowance a script cannot walk an address list quickly. A person about to
      // read an error message does not notice it.
      pwDigest(password, _newSalt());
      await guard.record(AuthGuard.deviceLogin);
      return const AuthResult.fail(AuthFailure.noAccount);
    }

    final id = asStr(rows.first['id']);
    final until = asIntOrNull(rows.first['pw_locked_until']) ?? 0;
    final now = nowMs();
    if (until > now) {
      // Counted, even though this attempt was never checked against anything. A
      // locked account that keeps being hammered is achieving nothing, but leaving
      // the attempts uncounted would make them free — and free is the one thing a
      // brake cannot afford to be. The message stays the account's own, because
      // that is genuinely what is wrong, and the longer of the two waits is shown
      // so neither timer runs out early.
      final dev = await _deviceFail(accountId: id, email: who);
      final mine = ((until - now) / 1000).ceil();
      return AuthResult.locked(dev.waitSeconds > mine ? dev.waitSeconds : mine);
    }

    final hash = rows.first['pw_hash'] as String?;
    final salt = rows.first['pw_salt'] as String?;
    // An account from before v6. The ledger is intact and the person is entitled
    // to it; they simply have nothing to be checked against. Locking them out on
    // an app update is not an option.
    if (hash == null || hash.isEmpty || salt == null) {
      return const AuthResult.fail(AuthFailure.needsPassword);
    }

    if (!_sameDigest(pwDigest(password, salt), hash)) {
      final fails = (asIntOrNull(rows.first['pw_fails']) ?? 0) + 1;
      final patch = <String, Object?>{'pw_fails': fails};
      var wait = 0;
      if (fails >= 5) {
        final steps = fails - 5;
        final waitMs = (30000 * (1 << (steps > 5 ? 5 : steps))).clamp(30000, 900000);
        patch['pw_locked_until'] = now + waitMs;
        wait = (waitMs / 1000).ceil();
      }
      await _d.update('users', patch, where: 'id = ?', whereArgs: [id]);
      await writeAudit(_d, userId: id, action: 'auth.badPassword', detail: 'try $fails');
      await guard.record(scope);
      final after = await _deviceFail(accountId: id, email: who);
      if (after.blocked) return AuthResult.throttled(after.waitSeconds, _deviceLockedMessage);
      return wait > 0 ? AuthResult.locked(wait) : const AuthResult.fail(AuthFailure.wrongPassword);
    }

    await _d.update('users', {'pw_fails': 0, 'pw_locked_until': null, 'last_login_at': now},
        where: 'id = ?', whereArgs: [id]);
    // Proving who you are forgives what came before it, on both counters — a
    // household where somebody fumbled their password twice this morning should
    // not be nearer a device lockout this afternoon.
    await guard.clear(scope);
    await guard.clear(AuthGuard.deviceLogin);
    await _settings.set(SKey.activeUserId, id);
    if (_BackendAuth.isConfigured) {
      final token = await _BackendAuth.login(email: who, password: password);
      if (token != null) await _settings.set(SKey.authToken, token);
    }
    await writeAudit(_d, userId: id, action: 'auth.login', detail: 'email');
    await ensureSubscription(id);
    final user = (await byId(id))!;
    await _emit(CloudEventKind.login, user, accountId: id, extra: {'via': 'email'});
    return AuthResult.ok(user);
  }

  static const _deviceLockedMessage =
      'Too many sign-in attempts on this device. Wait for the timer, then try '
      'again — nothing is wrong with your account.';

  /// Counts one failed sign-in against the whole device, and tells the owner when
  /// that is the attempt the brake comes on.
  ///
  /// The owner's copy is the point. The audit row this sits beside stays on the
  /// device that was attacked, so without an event the owner never learns that
  /// somebody sat with a phone working through guesses — and it is a run of these
  /// arriving from several devices, not one, that means something.
  ///
  /// Sent on the onset attempt only. Every attempt after it is the same fact
  /// again, and a hundred rows saying it would bury the events the owner has to
  /// act on.
  Future<GuardVerdict> _deviceFail({required String accountId, required String email}) async {
    final after = await guard.record(AuthGuard.deviceLogin);
    if (after.justBlocked(AuthGuard.deviceLoginRule)) {
      // Nothing about what was typed. The address being aimed at is the owner's
      // own customer and is already on their list; a guessed password is not
      // theirs to hold, and a guess is often somebody's real password elsewhere.
      await CloudLedger.record(CloudEventKind.securityLockout,
          accountId: accountId,
          email: email,
          extra: {
            'scope': 'device-login',
            'tries': after.fails,
            'waitSeconds': after.waitSeconds,
          });
    }
    return after;
  }

  /// Compares two hex digests without letting the comparison time say how much of
  /// the string matched.
  ///
  /// `==` on a Dart string stops at the first differing byte, and the difference
  /// is microseconds — unmeasurable across a network, but this comparison happens
  /// in-process on the attacker's own device, where a patched build could time it
  /// precisely. It costs nothing to not have the problem.
  static bool _sameDigest(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<bool> hasPassword(String userId) async {
    final rows = await _d.query('users', columns: ['pw_hash'], where: 'id = ?', whereArgs: [userId], limit: 1);
    return rows.isNotEmpty && (rows.first['pw_hash'] as String? ?? '').isNotEmpty;
  }

  /// Sets or replaces the password, and clears any lockout with it — a person who
  /// has just proved who they are should not still be serving out a wait.
  Future<AuthResult> setPassword({required String userId, required String password}) async {
    final problem = passwordProblem(password);
    if (problem != null) return AuthResult.fail(AuthFailure.weakPassword, problem);
    final salt = _newSalt();
    await _d.update(
      'users',
      {
        'pw_hash': pwDigest(password, salt),
        'pw_salt': salt,
        'pw_set_at': nowMs(),
        'pw_fails': 0,
        'pw_locked_until': null,
        // A used reset cannot be used twice.
        'pw_reset_hash': null,
        'pw_reset_salt': null,
        'pw_reset_expires': null,
        'pw_reset_fails': 0,
      },
      where: 'id = ?',
      whereArgs: [userId],
    );
    await writeAudit(_d, userId: userId, action: 'auth.passwordSet');
    final u = await byId(userId);
    return u == null ? const AuthResult.fail(AuthFailure.noAccount) : AuthResult.ok(u);
  }

  /// Changes the password from inside Settings, where the current one is known.
  /// Checking it again here matters: without that check an unlocked phone left on
  /// a table is a password change, and a password change is a locked-out owner.
  Future<AuthResult> changePassword({
    required String userId,
    required String current,
    required String next,
  }) async {
    final rows = await _d.query('users',
        columns: ['pw_hash', 'pw_salt'], where: 'id = ?', whereArgs: [userId], limit: 1);
    if (rows.isEmpty) return const AuthResult.fail(AuthFailure.noAccount);
    final hash = rows.first['pw_hash'] as String?;
    final salt = rows.first['pw_salt'] as String?;
    if (hash != null &&
        hash.isNotEmpty &&
        salt != null &&
        !_sameDigest(pwDigest(current, salt), hash)) {
      return const AuthResult.fail(AuthFailure.wrongPassword);
    }
    return setPassword(userId: userId, password: next);
  }

  // ----- forgotten password ------------------------------------------------
  //
  // Two ways in, and the app uses whichever one actually exists on the build —
  // see lib/services/password_reset.dart for why that is not a compromise. The
  // stored code is hashed exactly like a password, so a stolen database file does
  // not hand over a live reset.

  /// Starts a reset. Generates a six-digit code, keeps only its hash, and hands
  /// the code to [ResetMailer.mailer] if there is one.
  Future<ResetStart> beginPasswordReset(String email) async {
    final who = normEmail(email);
    final user = await byEmail(who);
    if (user == null) return ResetStart(ResetRoute.noAccount, who);

    // Rationed, because each request overwrites the last code. An attacker who
    // cannot read the codes can still tap this button in a loop and make sure the
    // real owner's code is always the one that was just thrown away — a lockout
    // achieved without ever guessing anything.
    //
    // Recorded before the check, for the same reason as sign-up: a request that
    // gets this far always succeeds, so there is no failure to count, and checking
    // first would allow one request more than the rule says. The refused ones stop
    // here, above the update, so the last code the person actually received stays
    // the live one.
    final cap = await guard.record(AuthGuard.reset(who));
    if (cap.blocked) return ResetStart.tooMany(who, cap.waitSeconds);

    final code = (100000 + _rand.nextInt(900000)).toString();
    final salt = _newSalt();
    await _d.update(
      'users',
      {
        'pw_reset_hash': pwDigest(code, salt),
        'pw_reset_salt': salt,
        'pw_reset_expires': nowMs() + _resetWindow.inMilliseconds,
        'pw_reset_fails': 0,
      },
      where: 'id = ?',
      whereArgs: [user.id],
    );
    await writeAudit(_d, userId: user.id, action: 'auth.resetRequested');

    final mailer = ResetMailer.mailer;
    if (mailer == null) return ResetStart(ResetRoute.askOwner, who);
    try {
      await mailer.send(email: who, code: code, appName: AppConfig.appName);
      return ResetStart(ResetRoute.mailed, who);
    } on EventsApiError catch (e) {
      // The mailer's own sentence, passed through. It is the only thing that knows
      // the difference between "three codes already went to that address, wait half
      // an hour" and "the owner's email allowance for today is spent, go and ask
      // them now" — opposite instructions that a bare route cannot tell apart.
      //
      // Typed, so only a message written to be read reaches a screen. A raw
      // `SocketException: Failed host lookup ... errno = 11001` is not a sentence
      // to put in front of a foreman, and `EventsApiError` is the one type in this
      // app whose `toString` is guaranteed to be prose.
      return ResetStart(ResetRoute.mailFailed, who, message: e.message);
    } catch (_) {
      // Said plainly rather than swallowed: "check your email" when no mail went
      // out leaves somebody watching an inbox for half an hour. No message, so the
      // screen uses its own wording — a mailer written later cannot make a
      // forgotten password unrecoverable by throwing something unexpected.
      return ResetStart(ResetRoute.mailFailed, who);
    }
  }

  /// Finishes a reset with either code — the six digits from the email, or the
  /// eight characters the owner minted. Both are bound to this one address.
  ///
  /// On success the person is signed in, because the alternative is showing a
  /// success message and then a login screen asking for the password they have
  /// just this second invented.
  Future<AuthResult> completePasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final who = normEmail(email);
    final problem = passwordProblem(newPassword);
    if (problem != null) return AuthResult.fail(AuthFailure.weakPassword, problem);

    final rows = await _d.query('users',
        columns: ['id', 'pw_reset_hash', 'pw_reset_salt', 'pw_reset_expires', 'pw_reset_fails'],
        where: 'email = ?',
        whereArgs: [who],
        limit: 1);
    if (rows.isEmpty) return const AuthResult.fail(AuthFailure.noAccount);
    final id = asStr(rows.first['id']);

    // The owner's signed code first, and it stands on its own: it needs no stored
    // row, which is what makes it work on a phone that has never been online.
    if (PasswordReset.verifyOwnerCode(code: code, email: who)) {
      final done = await setPassword(userId: id, password: newPassword);
      if (done.ok) await _afterReset(id, 'owner');
      return done.ok ? AuthResult.ok((await byId(id))!) : done;
    }

    final hash = rows.first['pw_reset_hash'] as String?;
    final salt = rows.first['pw_reset_salt'] as String?;
    final expires = asIntOrNull(rows.first['pw_reset_expires']) ?? 0;
    final fails = asIntOrNull(rows.first['pw_reset_fails']) ?? 0;
    if (hash == null || salt == null || expires <= nowMs() || fails >= 5) {
      return const AuthResult.fail(AuthFailure.badResetCode);
    }
    if (!_sameDigest(pwDigest(code.trim(), salt), hash)) {
      await _d.update('users', {'pw_reset_fails': fails + 1}, where: 'id = ?', whereArgs: [id]);
      return const AuthResult.fail(AuthFailure.badResetCode);
    }

    final done = await setPassword(userId: id, password: newPassword);
    if (done.ok) await _afterReset(id, 'email');
    return done;
  }

  /// Signs the person in and tells the owner's copy that a reset happened. The
  /// event is worth recording: a burst of them is either a support problem or
  /// somebody working through a list of addresses.
  Future<void> _afterReset(String userId, String via) async {
    await _settings.set(SKey.activeUserId, userId);
    if (_BackendAuth.isConfigured) {
      final u = await byId(userId);
      if (u != null && u.email != null) {
        // Re-authenticate with the new password to get a fresh token
        // Note: we don't have the new password here, so we'll leave the old token
        // The user will need to log in again to get a fresh token
      }
    }
    await writeAudit(_d, userId: userId, action: 'auth.passwordReset', detail: via);
    final u = await byId(userId);
    // A finished reset proves the person holds the address, so the counters that
    // were counting their failed guesses have nothing left to protect against.
    // Leaving them set would mean somebody who just fixed their password still
    // could not sign in with it.
    final mail = u?.email;
    if (mail != null && mail.isNotEmpty) {
      await guard.clear(AuthGuard.login(mail));
      await guard.clear(AuthGuard.reset(mail));
    }
    await guard.clear(AuthGuard.deviceLogin);
    await _emit(CloudEventKind.login, u, accountId: userId, extra: {'via': 'reset-$via'});
  }

  // ----- app lock ----------------------------------------------------------
  //
  // What this is, and what it is not.
  //
  // IS:  a gate on the screen. Turn it on and SITEBAHI asks for a 6-digit PIN
  //      every time it opens, so handing the phone to a supervisor does not hand
  //      over the ledger.
  // NOT: encryption. The database file is not encrypted by this and never was —
  //      anyone with the file and a copy of sqlite can read it. Saying otherwise
  //      in the UI would be a lie, so the UI does not.
  //
  // The PIN is stored as PBKDF2-HMAC-SHA256, 60,000 rounds, with a per-install
  // random salt. A bare sha256 of six digits is worthless: the whole keyspace is
  // a million entries and a laptop hashes it in under a second. 60,000 rounds
  // costs the honest user about 40 ms once per launch and costs an attacker the
  // same 60,000× on every one of those million guesses. The lockout in
  // [checkPin] is the other half — it is what stops the guessing at 5 tries.

  static const _pinRounds = 60000;

  Future<bool> get lockEnabled async => (await _settings.get(SKey.appLockHash) ?? '').isNotEmpty;

  /// Derives the stored digest. Public only so a test can prove that the same
  /// PIN with a different salt lands somewhere else.
  static String pinDigest(String pin, String salt) => _pbkdf2(pin, salt, _pinRounds);

  /// PBKDF2 proper: the PRF is HMAC-SHA256, the password is [secret], and one
  /// output block is enough (dkLen 32 = hLen), so what gets appended to the salt
  /// for the first block is INT_32_BE(1). Those four bytes are written as a list
  /// rather than as escapes inside a string literal because an inline NUL is
  /// legal Dart but makes the whole file read as binary to grep and to anything
  /// else that scans the tree.
  ///
  /// Shared by the app-lock PIN and the account password at different round
  /// counts. One implementation, so a mistake in it cannot be fixed in one place
  /// and left standing in the other.
  static String _pbkdf2(String secret, String salt, int rounds) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    var block = hmac.convert(<int>[...utf8.encode(salt), 0, 0, 0, 1]).bytes;
    final out = List<int>.from(block);
    for (var i = 1; i < rounds; i++) {
      block = hmac.convert(block).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= block[j];
      }
    }
    return base64Url.encode(out);
  }

  static bool validPin(String pin) => RegExp(r'^\d{6}$').hasMatch(pin);

  /// Turns the lock on, or changes the PIN. Clears any lockout in force.
  Future<void> setPin(String pin) async {
    final salt = base64Url.encode(
      List<int>.generate(16, (_) => _rand.nextInt(256)),
    );
    await _settings.set(SKey.appLockSalt, salt);
    await _settings.set(SKey.appLockHash, pinDigest(pin, salt));
    await _settings.set(SKey.appLockFails, '0');
    await _settings.set(SKey.appLockUntil, '0');
    await writeAudit(_d, action: 'lock.set');
  }

  Future<void> clearPin() async {
    await _settings.set(SKey.appLockHash, '');
    await _settings.set(SKey.appLockSalt, '');
    await _settings.set(SKey.appLockFails, '0');
    await _settings.set(SKey.appLockUntil, '0');
    await writeAudit(_d, action: 'lock.cleared');
  }

  /// Checks [pin] against the stored digest, applying the lockout.
  ///
  /// Returns the seconds still to wait when locked out, so the screen can count
  /// down instead of just refusing. The delay doubles from 30 s and stops at
  /// 15 minutes: long enough that a million guesses is centuries, short enough
  /// that the owner who fat-fingered it five times is not shut out for the day.
  Future<PinCheck> checkPin(String pin) async {
    final until = int.tryParse(await _settings.get(SKey.appLockUntil) ?? '0') ?? 0;
    final now = nowMs();
    if (until > now) {
      return PinCheck.wait(((until - now) / 1000).ceil());
    }

    final salt = await _settings.get(SKey.appLockSalt) ?? '';
    final want = await _settings.get(SKey.appLockHash) ?? '';
    if (want.isEmpty) return const PinCheck.ok();

    if (_sameDigest(pinDigest(pin, salt), want)) {
      await _settings.set(SKey.appLockFails, '0');
      await _settings.set(SKey.appLockUntil, '0');
      return const PinCheck.ok();
    }

    final fails = (int.tryParse(await _settings.get(SKey.appLockFails) ?? '0') ?? 0) + 1;
    await _settings.set(SKey.appLockFails, '$fails');
    if (fails >= 5) {
      final steps = fails - 5;
      final waitMs = (30000 * (1 << (steps > 5 ? 5 : steps))).clamp(30000, 900000);
      await _settings.set(SKey.appLockUntil, '${now + waitMs}');
      await writeAudit(_d, action: 'lock.lockout', detail: 'after $fails tries');
      return PinCheck.wait((waitMs / 1000).ceil());
    }
    return PinCheck.bad(5 - fails);
  }

  // ----- subscription ------------------------------------------------------

  Future<Subscription> ensureSubscription(String userId) async {
    final rows = await _d.query('subscriptions', where: 'user_id = ?', whereArgs: [userId], orderBy: 'created_at DESC', limit: 1);
    if (rows.isNotEmpty) return _reconcile(Subscription.fromMap(rows.first));
    final t = nowMs();
    final sub = Subscription(id: newId(), userId: userId, plan: 'free', status: 'active');
    await _d.insert('subscriptions', {
      'id': sub.id,
      'user_id': userId,
      'plan': 'free',
      'status': 'active',
      'started_at': t,
      'expires_at': null,
      'source': null,
      'payment_id': null,
      'created_at': t,
      'updated_at': t,
    });
    return sub;
  }

  Future<Subscription> subscription(String userId) => ensureSubscription(userId);

  /// Flips a lapsed Pro row to `expired` in the DB so the state on screen and
  /// the state on disk agree. Nothing continues past `expires_at`.
  Future<Subscription> _reconcile(Subscription s) async {
    if (s.plan == 'pro' && s.status == 'active' && (s.expiresAt ?? 0) <= nowMs()) {
      await _d.update('subscriptions', {'status': 'expired', 'updated_at': nowMs()},
          where: 'id = ?', whereArgs: [s.id]);
      await writeAudit(_d, userId: s.userId, action: 'subscription.expired', entityId: s.id);
      return Subscription(
        id: s.id,
        userId: s.userId,
        plan: s.plan,
        status: 'expired',
        startedAt: s.startedAt,
        expiresAt: s.expiresAt,
        source: s.source,
        paymentId: s.paymentId,
      );
    }
    return s;
  }

  Future<Entitlements> entitlements(String userId) async {
    // A Play / App Store build has no paid tier to read — see AppConfig.store.
    // Short-circuiting here rather than at the call sites means a store build
    // cannot end up with one screen locked because it asked a different way.
    if (AppConfig.isStoreBuild) return const Entitlements.pro();
    final s = await subscription(userId);
    return s.isPro ? const Entitlements.pro() : const Entitlements.free();
  }

  /// Extends Pro from whichever is later: now, or the current expiry.
  Future<Subscription> _activatePro({
    required String userId,
    required int months,
    required String source,
    String? paymentId,
  }) async {
    final current = await subscription(userId);
    final base = (current.isPro && current.expiresAt != null && current.expiresAt! > nowMs())
        ? DateTime.fromMillisecondsSinceEpoch(current.expiresAt!)
        : DateTime.now();
    final expires = DateTime(base.year, base.month + months, base.day, base.hour, base.minute);
    final t = nowMs();
    await _d.update(
      'subscriptions',
      {
        'plan': 'pro',
        'status': 'active',
        'started_at': current.startedAt ?? t,
        'expires_at': expires.millisecondsSinceEpoch,
        'source': source,
        'payment_id': paymentId,
        'updated_at': t,
      },
      where: 'id = ?',
      whereArgs: [current.id],
    );
    await writeAudit(_d,
        userId: userId,
        action: 'subscription.activate',
        entity: 'subscriptions',
        entityId: current.id,
        detail: '$source • $months month(s) • till ${expires.toIso8601String()}');
    // The owner's copy. `months` and the expiry go with it because "who is Pro"
    // is a useless answer without "until when" — that is the difference between
    // a renewal reminder they can send and a guess.
    await _emitId(CloudEventKind.proActivated, userId, extra: {
      'source': source,
      'months': months,
      'until': expires.millisecondsSinceEpoch,
      if (paymentId != null) 'payment': paymentId,
    });
    return (await subscription(userId));
  }

  /// One-time 3-day Pro trial. Guarded by a settings flag, not by UI state.
  Future<({bool ok, String message})> startTrial(String userId) async {
    if (await _settings.getBool('${SKey.trialUsed}_$userId', false)) {
      return (ok: false, message: 'Your free trial has already been used.');
    }
    final current = await subscription(userId);
    if (current.isPro) return (ok: false, message: 'Pro is already active.');

    final expires = DateTime.now().add(const Duration(days: AppConfig.trialDays));
    final t = nowMs();
    await _d.update(
      'subscriptions',
      {
        'plan': 'pro',
        'status': 'active',
        'started_at': t,
        'expires_at': expires.millisecondsSinceEpoch,
        'source': 'trial',
        'updated_at': t,
      },
      where: 'id = ?',
      whereArgs: [current.id],
    );
    await _settings.set('${SKey.trialUsed}_$userId', '1');
    await writeAudit(_d, userId: userId, action: 'subscription.trial', detail: '${AppConfig.trialDays} days');
    await _emitId(CloudEventKind.trialStarted, userId,
        extra: {'days': AppConfig.trialDays, 'until': expires.millisecondsSinceEpoch});
    return (ok: true, message: '${AppConfig.trialDays}-day Pro trial started.');
  }

  // ----- coupons -----------------------------------------------------------

  Future<CouponCheck> checkCoupon(String rawCode, String userId) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) return const CouponCheck.invalid('Enter a coupon code.');

    var rows = await _d.query('coupons', where: 'code = ?', whereArgs: [code], limit: 1);
    if (rows.isEmpty) {
      // Not a row, so try it as a signed code minted for this account's email.
      // On success it is written into `coupons` as a one-use row, and from there
      // every rule below — active, expired, exhausted, once per account — and the
      // redemption write in confirmPayment apply to it unchanged. That is the
      // whole reason for materialising it instead of returning a floating object.
      final materialised = await _materialiseSignedCoupon(code, userId);
      if (materialised == null) return const CouponCheck.invalid('This coupon code is not valid.');
      rows = await _d.query('coupons', where: 'code = ?', whereArgs: [materialised], limit: 1);
      if (rows.isEmpty) return const CouponCheck.invalid('This coupon code is not valid.');
    }
    final c = Coupon.fromMap(rows.first);

    // The binding is re-checked on the ROW, not just on the signature. The first
    // account to type a signed code materialises it into `coupons`, and from then
    // on every lookup is an ordinary table hit — so without this the second
    // person to type the same code would sail straight past the email check that
    // is the entire point of it.
    if ((c.boundEmail ?? '').isNotEmpty) {
      final mine = CouponMint.normaliseEmail((await byId(userId))?.email ?? '');
      if (mine != c.boundEmail) return const CouponCheck.invalid('This coupon code is not valid.');
    }

    if (!c.active) return const CouponCheck.invalid('This coupon is no longer active.');
    if (c.expired) return const CouponCheck.invalid('This coupon has expired.');

    // Asked before exhaustion, because for a one-use personal coupon the two are
    // the same event and "you have already used this" is the true sentence.
    // "Reached its redemption limit" is then reserved for the case it describes:
    // a shared coupon somebody else finished.
    final used = await _d.query('coupon_redemptions',
        where: 'code = ? AND user_id = ?', whereArgs: [c.code, userId], limit: 1);
    if (used.isNotEmpty) return const CouponCheck.invalid('You have already used this coupon.');

    if (c.exhausted) return const CouponCheck.invalid('This coupon has reached its redemption limit.');

    return CouponCheck.valid(c);
  }

  /// Verifies a signed discount code against this account's email and, if it
  /// checks out, stores it as a single-use coupon row. Returns the stored code,
  /// or null when the code does not verify.
  ///
  /// An account with no email can never redeem one: the address is inside the
  /// signature, so there is nothing to check against.
  Future<String?> _materialiseSignedCoupon(String typed, String userId) async {
    final user = await byId(userId);
    final email = user?.email;
    if (email == null || email.isEmpty) return null;

    final grant = CouponMint.verify(code: typed, email: email);
    if (grant == null) return null;
    if (grant.expired) return null;

    await _d.insert(
      'coupons',
      {
        'code': grant.code,
        'percent': grant.percent,
        'label': 'Personal ${grant.percent}% discount',
        'expires_at': grant.expiresAt.millisecondsSinceEpoch,
        'max_redemptions': 1,
        'redeemed_count': 0,
        'active': 1,
        'bound_email': CouponMint.normaliseEmail(email),
        'created_at': nowMs(),
      },
      // Typed a second time before finishing the payment: keep the row that is
      // already there, complete with whatever it has recorded.
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return grant.code;
  }

  Future<List<Coupon>> listCoupons() async {
    final rows = await _d.query('coupons', orderBy: 'percent DESC, code ASC');
    return rows.map(Coupon.fromMap).toList();
  }

  // ----- payments ----------------------------------------------------------

  static int _discountPaise(int gross, int percent) => (gross * percent / 100).round();

  /// Builds the priced intent. Nothing is charged yet.
  Future<PaymentQuote> quote({required String userId, required int months, String? couponCode}) async {
    final gross = AppConfig.grossPaiseFor(months);
    if (couponCode == null || couponCode.trim().isEmpty) {
      return PaymentQuote(months: months, grossPaise: gross, discountPaise: 0, payablePaise: gross);
    }
    final check = await checkCoupon(couponCode, userId);
    if (!check.ok) {
      return PaymentQuote(
        months: months,
        grossPaise: gross,
        discountPaise: 0,
        payablePaise: gross,
        couponError: check.reason,
      );
    }
    final d = _discountPaise(gross, check.coupon!.percent);
    return PaymentQuote(
      months: months,
      grossPaise: gross,
      discountPaise: d,
      payablePaise: gross - d,
      coupon: check.coupon,
    );
  }

  /// Deterministic key so a double-tap cannot buy twice.
  static String idempotencyKeyFor({
    required String userId,
    required int months,
    required String? coupon,
    required int payablePaise,
    required int bucketMs,
  }) {
    final raw = '$userId|$months|${coupon ?? ''}|$payablePaise|$bucketMs';
    return sha256.convert(utf8.encode(raw)).toString().substring(0, 40);
  }

  /// Creates the payment row. When `payablePaise == 0` (a 100% coupon) the
  /// subscription is activated immediately and no gateway is contacted.
  Future<PaymentStart> startPayment({
    required String userId,
    required PaymentQuote q,
    required String method, // upi_intent | upi_manual | card | netbanking | coupon_full
    String? appHint,
    String? gateway,
  }) async {
    // 10-minute bucket: retrying the same purchase reuses the same row.
    final bucket = (nowMs() ~/ 600000) * 600000;
    final key = idempotencyKeyFor(
      userId: userId,
      months: q.months,
      coupon: q.coupon?.code,
      payablePaise: q.payablePaise,
      bucketMs: bucket,
    );

    final dup = await _d.query('payments', where: 'idempotency_key = ?', whereArgs: [key], limit: 1);
    if (dup.isNotEmpty) {
      final existing = PaymentRecord.fromMap(dup.first);
      if (existing.status == 'success') {
        return PaymentStart(payment: existing, alreadyPaid: true);
      }
      return PaymentStart(payment: existing);
    }

    // Nothing in this bucket — but an unfinished purchase from an earlier one is
    // still the same purchase, and must be resumed rather than replaced.
    //
    // The bucket alone was not enough. An offline activation waits on a human:
    // the buyer sends the UTR, the owner opens their bank statement, and the
    // reply comes back minutes or hours later. Every visit to checkout after the
    // first ten minutes used to mint a new row, which left the submitted UTR
    // attached to a row nobody would look at again, showed the buyer an empty
    // UTR box after they had already sent it, and stacked up abandoned
    // `created` rows in their own payment history. The dev database had three
    // for one attempted purchase.
    final open = await _d.query(
      'payments',
      where: 'user_id = ? AND months = ? AND payable_paise = ? AND plan = ? '
          'AND status IN (?, ?) AND ${q.coupon == null ? 'coupon_code IS NULL' : 'coupon_code = ?'}',
      whereArgs: [
        userId,
        q.months,
        q.payablePaise,
        'pro',
        'pending_verification', // ordered first below; a paid-and-waiting row wins
        'created',
        if (q.coupon != null) q.coupon!.code,
      ],
      // A row with a UTR on it is the one the owner is being asked about.
      orderBy: 'CASE status WHEN \'pending_verification\' THEN 0 ELSE 1 END, created_at DESC',
      limit: 1,
    );
    if (open.isNotEmpty) return PaymentStart(payment: PaymentRecord.fromMap(open.first));

    final zeroPayable = q.payablePaise <= 0;
    final id = newId();
    final t = nowMs();
    final rec = {
      'id': id,
      'user_id': userId,
      'plan': 'pro',
      'months': q.months,
      'gross_paise': q.grossPaise,
      'discount_paise': q.discountPaise,
      'payable_paise': q.payablePaise,
      'coupon_code': q.coupon?.code,
      'method': zeroPayable ? 'coupon_full' : method,
      'app_hint': appHint,
      'status': zeroPayable ? 'success' : 'created',
      'gateway': zeroPayable ? 'none' : (gateway ?? 'upi_direct'),
      'idempotency_key': key,
      'created_at': t,
      'verified_at': zeroPayable ? t : null,
    };

    await _d.insert('payments', rec);

    if (zeroPayable) {
      await _redeemCoupon(q.coupon!, userId, id);
      await _activatePro(userId: userId, months: q.months, source: 'coupon', paymentId: id);
      await writeAudit(_d,
          userId: userId,
          action: 'payment.coupon_full',
          entity: 'payments',
          entityId: id,
          detail: '${q.coupon!.code} • ₹0 payable • gateway skipped');
      return PaymentStart(payment: PaymentRecord.fromMap(rec), activatedNow: true);
    }

    await writeAudit(_d,
        userId: userId, action: 'payment.create', entity: 'payments', entityId: id, detail: '$method ${q.payablePaise}');
    return PaymentStart(payment: PaymentRecord.fromMap(rec));
  }

  Future<void> _redeemCoupon(Coupon c, String userId, String paymentId) async {
    await _d.transaction((tx) async {
      // UNIQUE(code, user_id) makes a replayed redemption a no-op, not a bug.
      await tx.insert(
        'coupon_redemptions',
        {
          'id': newId(),
          'code': c.code,
          'user_id': userId,
          'payment_id': paymentId,
          'redeemed_at': nowMs(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await tx.rawUpdate('UPDATE coupons SET redeemed_count = redeemed_count + 1 WHERE code = ?', [c.code]);
    });
  }

  Future<PaymentRecord?> payment(String id) async {
    final rows = await _d.query('payments', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : PaymentRecord.fromMap(rows.first);
  }

  Future<List<PaymentRecord>> paymentHistory(String userId) async {
    final rows = await _d.query('payments', where: 'user_id = ?', whereArgs: [userId], orderBy: 'created_at DESC');
    return rows.map(PaymentRecord.fromMap).toList();
  }

  /// Attaches the buyer's bank reference to a payment, once.
  ///
  /// Pro is **not** granted here. The money has left the buyer's account but
  /// nothing in the app can see it arrive, so the row waits at
  /// `pending_verification` until the owner has read their own bank statement.
  ///
  /// Refuses a UTR already recorded against another payment. That refusal is the
  /// only thing standing between one payment and free renewal for ever: an
  /// activation code is `(account, months, UTR, payment)`, and a buyer holds
  /// every one of those inputs except the last. Reuse the transaction and the
  /// code from last month would open the next month too — with no reverse
  /// engineering, just a saved message.
  ///
  /// `ux_pay_utr` enforces the same rule in the database. The check is here as
  /// well because the index can only refuse, and a refused write reaching the
  /// buyer as "a second copy of something already recorded" would tell them
  /// nothing about which number to correct.
  Future<({bool ok, String message})> submitUtr(String paymentId, String utr) async {
    final clean = utr.trim();
    if (clean.isEmpty) return (ok: false, message: 'Enter the 12-digit UTR from your payment app.');

    final seen = await _d.query('payments', columns: ['id', 'status'],
        where: 'utr = ? AND id != ?', whereArgs: [clean, paymentId], limit: 1);
    if (seen.isNotEmpty) {
      final used = seen.first['status'] == 'success';
      return (
        ok: false,
        message: used
            ? 'That transaction has already been used to activate Pro. A new '
                'subscription needs a new payment.'
            : 'That UTR is already attached to another payment on this device. '
                'Check the number, or finish that payment instead.'
      );
    }

    final rows = await _d.update(
      'payments',
      {'utr': clean, 'status': 'pending_verification'},
      where: 'id = ? AND status IN (?, ?)',
      whereArgs: [paymentId, 'created', 'pending_verification'],
    );
    if (rows == 0) {
      return (ok: false, message: 'This payment is no longer waiting for a UTR. Start a new one.');
    }
    await writeAudit(_d, action: 'payment.utr_submitted', entity: 'payments', entityId: paymentId, detail: clean);
    // The one event that asks the owner to do something rather than just telling
    // them something happened: a buyer is now waiting for a code. The UTR rides
    // along because it is what the owner searches their bank statement for.
    final pay = await payment(paymentId);
    if (pay != null) {
      await _emitId(CloudEventKind.paymentClaimed, pay.userId, extra: {
        'payment': paymentId,
        'utr': clean,
        'months': pay.months,
        'paise': pay.payablePaise,
      });
    }
    return (ok: true, message: 'UTR recorded.');
  }

  /// Remembers which gateway page was opened for a payment.
  ///
  /// Written before the payer leaves for the browser, not after they come back,
  /// because coming back is the part that is not guaranteed: a phone can run out
  /// of battery on the gateway's page. With the reference stored, the next visit
  /// to checkout can ask the endpoint about it instead of starting again — and if
  /// the buyer ever asks for a refund, the row names the transaction to refund.
  ///
  /// Deliberately refuses to touch a row that is already `success`. A late reply
  /// about an older attempt must not rewrite a completed purchase.
  Future<void> attachGatewayOrder(
    String paymentId, {
    required String orderId,
    String gateway = 'auto_link',
    String? method,
  }) async {
    await _d.update(
      'payments',
      {
        'gateway_order_id': orderId,
        'gateway': gateway,
        // The row was created as a UPI attempt, because that is what checkout can
        // offer before it knows whether the endpoint will produce a page. Once one
        // exists, the row has to say so — a purchase paid by card that reads "upi
        // qr" in the buyer's own history is a support question waiting to happen.
        if (method != null) 'method': method,
      },
      where: 'id = ? AND status != ?',
      whereArgs: [paymentId, 'success'],
    );
  }

  /// The single place Pro is granted for a paid transaction. Idempotent.
  Future<({bool ok, String message})> confirmPayment(
    String paymentId, {
    String? gatewayPaymentId,
    String? gatewaySignature,
  }) async {
    final p = await payment(paymentId);
    if (p == null) return (ok: false, message: 'Payment not found.');
    if (p.status == 'success') return (ok: true, message: 'Already activated.');
    if (p.status == 'failed') return (ok: false, message: 'This payment failed. Start a new one.');

    await _d.update(
      'payments',
      {
        'status': 'success',
        'gateway_payment_id': gatewayPaymentId,
        'gateway_signature': gatewaySignature,
        'verified_at': nowMs(),
      },
      where: 'id = ?',
      whereArgs: [paymentId],
    );
    if (p.couponCode != null) {
      final rows = await _d.query('coupons', where: 'code = ?', whereArgs: [p.couponCode], limit: 1);
      if (rows.isNotEmpty) await _redeemCoupon(Coupon.fromMap(rows.first), p.userId, paymentId);
    }
    await _activatePro(userId: p.userId, months: p.months, source: 'payment', paymentId: paymentId);
    await writeAudit(_d, userId: p.userId, action: 'payment.success', entity: 'payments', entityId: paymentId);
    // Deliberately recorded as well as the proActivated event that _activatePro
    // just queued: one says the plan turned on, this one says the money was
    // real. They come apart when a trial or a courtesy grant is what turned Pro
    // on, and the owner's books care about the difference.
    await _emitId(CloudEventKind.paymentConfirmed, p.userId, extra: {
      'payment': paymentId,
      'paise': p.payablePaise,
      'months': p.months,
      if (p.utr != null) 'utr': p.utr,
      if (p.couponCode != null) 'coupon': p.couponCode,
    });
    return (ok: true, message: 'Pro activated.');
  }

  Future<void> failPayment(String paymentId, String reason) async {
    await _d.update(
      'payments',
      {'status': 'failed', 'failure_reason': reason},
      where: 'id = ? AND status != ?',
      whereArgs: [paymentId, 'success'],
    );
    await writeAudit(_d, action: 'payment.failed', entity: 'payments', entityId: paymentId, detail: reason);
  }
}

class CouponCheck {
  final Coupon? coupon;
  final String? reason;
  const CouponCheck.valid(this.coupon) : reason = null;
  const CouponCheck.invalid(this.reason) : coupon = null;
  bool get ok => coupon != null;
}

class PaymentQuote {
  final int months;
  final int grossPaise;
  final int discountPaise;
  final int payablePaise;
  final Coupon? coupon;
  final String? couponError;

  const PaymentQuote({
    required this.months,
    required this.grossPaise,
    required this.discountPaise,
    required this.payablePaise,
    this.coupon,
    this.couponError,
  });

  bool get isFree => payablePaise <= 0;
}

class PaymentStart {
  final PaymentRecord payment;
  final bool activatedNow;
  final bool alreadyPaid;
  const PaymentStart({required this.payment, this.activatedNow = false, this.alreadyPaid = false});
}

// ---------------------------------------------------------------------------

class AlertRepo {
  const AlertRepo();

  Database get _d => AppDb.instance.db;

  Future<List<AppAlert>> feed({bool unreadOnly = false, bool includeResolved = false, int limit = 100}) async {
    final where = <String>[];
    if (unreadOnly) where.add('read = 0');
    if (!includeResolved) where.add('resolved = 0');
    final rows = await _d.query(
      'alerts',
      where: where.isEmpty ? null : where.join(' AND '),
      orderBy: "CASE severity WHEN 'critical' THEN 0 WHEN 'warning' THEN 1 ELSE 2 END, created_at DESC",
      limit: limit,
    );
    return rows.map(AppAlert.fromMap).toList();
  }

  Future<int> unreadCount() async {
    final r = await _d.rawQuery('SELECT COUNT(*) c FROM alerts WHERE read = 0 AND resolved = 0');
    return asInt(r.first['c']);
  }

  /// Dedupe key stops the same alert stacking up every time rules run.
  Future<void> raise(AppAlert a) => _d.insert('alerts', a.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<void> markRead(String id) => _d.update('alerts', {'read': 1}, where: 'id = ?', whereArgs: [id]);
  Future<void> markAllRead() => _d.update('alerts', {'read': 1}, where: 'read = 0');
  Future<void> resolve(String id) => _d.update('alerts', {'resolved': 1, 'read': 1}, where: 'id = ?', whereArgs: [id]);
  Future<void> clearResolved() => _d.delete('alerts', where: 'resolved = 1');

  /// Clears an auto-generated alert once the underlying condition is gone.
  Future<void> retract(String dedupeKey) => _d.delete('alerts', where: 'dedupe_key = ? AND read = 0', whereArgs: [dedupeKey]);
}
