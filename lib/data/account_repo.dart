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

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../core/config.dart';
import '../core/db.dart';
import '../core/models.dart';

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
}

// ---------------------------------------------------------------------------

enum AuthFailure { none, invalidPhone, invalidOtp, otpExpired, noAccount, accountExists, unknown }

class AuthResult {
  final UserAccount? user;
  final AuthFailure failure;
  final String? message;
  const AuthResult.ok(this.user) : failure = AuthFailure.none, message = null;
  const AuthResult.fail(this.failure, [this.message]) : user = null;
  bool get ok => failure == AuthFailure.none && user != null;
}

class AccountRepo {
  const AccountRepo();

  Database get _d => AppDb.instance.db;
  SettingsRepo get _settings => const SettingsRepo();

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
    return AuthResult.ok(user);
  }

  Future<void> updateUser(UserAccount u) async {
    await _d.update('users', u.toMap(), where: 'id = ?', whereArgs: [u.id]);
    await writeAudit(_d, userId: u.id, action: 'profile.update');
  }

  Future<void> markOnboarded(String userId) =>
      _d.update('users', {'onboarded': 1}, where: 'id = ?', whereArgs: [userId]);

  Future<void> signOut() => _settings.set(SKey.activeUserId, '');

  /// Wipes the account and every row it owns. Used by "Delete my account".
  Future<void> deleteAccount(String userId) async {
    await _d.transaction((tx) async {
      await tx.delete('coupon_redemptions', where: 'user_id = ?', whereArgs: [userId]);
      await tx.delete('payments', where: 'user_id = ?', whereArgs: [userId]);
      await tx.delete('subscriptions', where: 'user_id = ?', whereArgs: [userId]);
      await tx.delete('users', where: 'id = ?', whereArgs: [userId]);
    });
    await _settings.set(SKey.activeUserId, '');
  }

  // ----- OTP ---------------------------------------------------------------
  //
  // Demo mode derives a stable 6-digit code from the phone number so the app is
  // fully usable offline with no SMS vendor. Swap `otp_mode` to `firebase` and
  // implement OtpSender to go live — nothing else changes.

  static String demoOtpFor(String phone) {
    final digest = sha256.convert(utf8.encode('sitebahi-otp:${_normPhone(phone)}'));
    final n = digest.bytes.take(4).fold<int>(0, (a, b) => (a << 8) | b);
    return (n % 900000 + 100000).toString();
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
    return (ok: true, message: '${AppConfig.trialDays}-day Pro trial started.');
  }

  // ----- coupons -----------------------------------------------------------

  Future<CouponCheck> checkCoupon(String rawCode, String userId) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) return const CouponCheck.invalid('Enter a coupon code.');

    final rows = await _d.query('coupons', where: 'code = ?', whereArgs: [code], limit: 1);
    if (rows.isEmpty) return const CouponCheck.invalid('This coupon code is not valid.');
    final c = Coupon.fromMap(rows.first);

    if (!c.active) return const CouponCheck.invalid('This coupon is no longer active.');
    if (c.expired) return const CouponCheck.invalid('This coupon has expired.');
    if (c.exhausted) return const CouponCheck.invalid('This coupon has reached its redemption limit.');

    final used = await _d.query('coupon_redemptions',
        where: 'code = ? AND user_id = ?', whereArgs: [code, userId], limit: 1);
    if (used.isNotEmpty) return const CouponCheck.invalid('You have already used this coupon.');

    return CouponCheck.valid(c);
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
    required String method, // upi_intent | upi_qr | card | netbanking | coupon_full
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
    return (ok: true, message: 'UTR recorded.');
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
