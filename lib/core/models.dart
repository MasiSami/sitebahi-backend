/// SITEBAHI domain models. Plain classes, no codegen.
///
/// Every `*Paise` field is an int. Every `*At`/`date` field is epoch millis.
library;

import 'db.dart';

// ---------------------------------------------------------------------------
// enums as string constants (they live in SQLite as TEXT)
// ---------------------------------------------------------------------------

class SiteStatus {
  static const active = 'active';
  static const inactive = 'inactive';
  static const delayed = 'delayed';
  static const completed = 'completed';
  static const all = [active, delayed, inactive, completed];
  static String label(String s) => switch (s) {
        active => 'Active',
        inactive => 'Inactive',
        delayed => 'Delayed',
        completed => 'Completed',
        _ => s,
      };
}

/// The 9 buckets a day's money can fall into. `received` is money coming IN.
///
/// `contractor` is money handed to a thekedaar against an agreed rate. It is a
/// bucket of its own rather than a flavour of `labour` because a builder needs to
/// read the two apart — "₹2 Cr went to the contractor, ₹1 Cr went into the work
/// itself" — and because it is the one figure that used to live only in the rates
/// list, where it never reached the site's total.
class EntryKind {
  static const labour = 'labour';
  static const contractor = 'contractor';
  static const material = 'material';
  static const machinery = 'machinery';
  static const fuel = 'fuel';
  static const transport = 'transport';
  static const management = 'management';
  static const other = 'other';
  static const received = 'received';

  /// Expense buckets only, in display order.
  static const expenses = [labour, contractor, material, machinery, fuel, transport, management, other];
  static const all = [...expenses, received];

  static String label(String k) => switch (k) {
        labour => 'Labour / Workers',
        contractor => 'Contractor / Thekedaar',
        material => 'Material',
        machinery => 'Machinery',
        fuel => 'Fuel',
        transport => 'Transport',
        management => 'Management',
        other => 'Other Expense',
        received => 'Amount Received',
        _ => k,
      };

  static String shortLabel(String k) => switch (k) {
        labour => 'Labour',
        contractor => 'Contractor',
        material => 'Material',
        machinery => 'Machinery',
        fuel => 'Fuel',
        transport => 'Transport',
        management => 'Mgmt',
        other => 'Other',
        received => 'Received',
        _ => k,
      };

  /// Suggested categories per bucket — user can always type their own.
  static List<String> categories(String k) => switch (k) {
        labour => const [
            'Mason', 'Helper', 'Carpenter', 'Bar Bender', 'Welder', 'Fitter', 'Electrician',
            'Plumber', 'Painter', 'Tile Mason', 'Plasterer', 'Driver', 'Watchman', 'Supervisor',
            'Female Helper', 'Contract Labour', 'Other',
          ],
        contractor => const [
            'Advance', 'Running payment', 'Stage payment', 'Final settlement',
            'Material advance', 'Extra work', 'Penalty deducted', 'Other',
          ],
        material => const [
            'Cement', 'Steel / TMT', 'Sand', 'Aggregate / Metal', 'Bricks', 'Blocks', 'RMC',
            'Tiles', 'Marble / Granite', 'Paint', 'Putty', 'Plywood', 'Shuttering', 'Binding Wire',
            'Nails', 'Hardware', 'Electrical', 'Plumbing / Pipes', 'Sanitary', 'Waterproofing',
            'Glass', 'Aluminium', 'Wood', 'Chemicals / Admixture', 'Other',
          ],
        machinery => const [
            'JCB', 'Excavator / Poclain', 'Crane', 'Concrete Mixer', 'Batching Plant', 'Pump',
            'Vibrator', 'Roller', 'Tractor', 'Tipper / Dumper', 'Hoist / Lift', 'Generator',
            'Drilling Machine', 'Scaffolding', 'Other',
          ],
        fuel => const ['Diesel', 'Petrol', 'Oil / Lubricant', 'Gas', 'Electricity', 'Other'],
        transport => const [
            'Material Transport', 'Labour Transport', 'Loading / Unloading', 'Hamali',
            'Freight', 'Toll', 'Other',
          ],
        management => const [
            'Site Office', 'Staff Salary', 'Supervision', 'Consultant / Engineer', 'Municipal / Approval',
            'Tea & Snacks', 'Stationery', 'Mobile / Internet', 'Security', 'Safety / PPE',
            'Water Tanker', 'Rent', 'Other',
          ],
        other => const [
            'Miscellaneous', 'Repair & Maintenance', 'Tools', 'Penalty', 'Wastage',
            'Medical / First Aid', 'Puja / Function', 'Bank Charges', 'Other',
          ],
        received => const ['Client Payment', 'Advance', 'RA Bill', 'Mobilisation', 'Retention Release', 'Other'],
        _ => const ['Other'],
      };

  static List<String> units(String k) => switch (k) {
        labour => const ['day', 'nos', 'shift', 'hr', 'sqft', 'sqm', 'lump'],
        contractor => const ['lump', 'sqft', 'sqm', 'cft', 'cum', 'kg', 'nos', 'day'],
        material => const [
            'bag', 'kg', 'quintal', 'ton', 'nos', 'brass', 'cft', 'cum', 'sqft', 'sqm',
            'ltr', 'rft', 'rmt', 'bundle', 'roll', 'box', 'trip', 'lump',
          ],
        machinery => const ['hr', 'day', 'shift', 'trip', 'nos', 'lump'],
        fuel => const ['ltr', 'nos', 'unit', 'lump'],
        transport => const ['trip', 'ton', 'km', 'nos', 'lump'],
        management => const ['nos', 'month', 'day', 'lump'],
        _ => const ['nos', 'lump', 'day', 'kg', 'ltr'],
      };
}

class IssuePriority {
  static const all = ['low', 'medium', 'high', 'critical'];
}

class AlertType {
  static const delayedSite = 'delayed_site';
  static const criticalSite = 'critical_site';
  static const abnormalExpense = 'abnormal_expense';
  static const outstanding = 'outstanding';
  static const lowStock = 'low_stock';
  static const taskDeadline = 'task_deadline';
}

// ---------------------------------------------------------------------------
// identity + entitlement
// ---------------------------------------------------------------------------

class UserAccount {
  final String id;
  final String? phone;
  final String? email;
  final String name;
  final String? avatarPath;
  final String authProvider; // phone | google
  final String role;
  final String companyName;
  final String? companyPhone;
  final String? companyEmail;
  final String? companyGstin;
  final String? companyAddress;
  final String? companyLogoPath;
  final int createdAt;
  final int? lastLoginAt;
  final bool onboarded;

  const UserAccount({
    required this.id,
    this.phone,
    this.email,
    this.name = '',
    this.avatarPath,
    this.authProvider = 'phone',
    this.role = 'owner',
    this.companyName = '',
    this.companyPhone,
    this.companyEmail,
    this.companyGstin,
    this.companyAddress,
    this.companyLogoPath,
    required this.createdAt,
    this.lastLoginAt,
    this.onboarded = false,
  });

  factory UserAccount.fromMap(Map<String, Object?> m) => UserAccount(
        id: asStr(m['id']),
        phone: m['phone'] as String?,
        email: m['email'] as String?,
        name: asStr(m['name']),
        avatarPath: m['avatar_path'] as String?,
        authProvider: asStr(m['auth_provider'], 'phone'),
        role: asStr(m['role'], 'owner'),
        companyName: asStr(m['company_name']),
        companyPhone: m['company_phone'] as String?,
        companyEmail: m['company_email'] as String?,
        companyGstin: m['company_gstin'] as String?,
        companyAddress: m['company_address'] as String?,
        companyLogoPath: m['company_logo_path'] as String?,
        createdAt: asInt(m['created_at']),
        lastLoginAt: asIntOrNull(m['last_login_at']),
        onboarded: asBool(m['onboarded']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'phone': phone,
        'email': email,
        'name': name,
        'avatar_path': avatarPath,
        'auth_provider': authProvider,
        'role': role,
        'company_name': companyName,
        'company_phone': companyPhone,
        'company_email': companyEmail,
        'company_gstin': companyGstin,
        'company_address': companyAddress,
        'company_logo_path': companyLogoPath,
        'created_at': createdAt,
        'last_login_at': lastLoginAt,
        'onboarded': onboarded ? 1 : 0,
      };

  UserAccount copyWith({
    String? name,
    String? phone,
    String? email,
    String? avatarPath,
    String? companyName,
    String? companyPhone,
    String? companyEmail,
    String? companyGstin,
    String? companyAddress,
    String? companyLogoPath,
    int? lastLoginAt,
    bool? onboarded,
  }) =>
      UserAccount(
        id: id,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        name: name ?? this.name,
        avatarPath: avatarPath ?? this.avatarPath,
        authProvider: authProvider,
        role: role,
        companyName: companyName ?? this.companyName,
        companyPhone: companyPhone ?? this.companyPhone,
        companyEmail: companyEmail ?? this.companyEmail,
        companyGstin: companyGstin ?? this.companyGstin,
        companyAddress: companyAddress ?? this.companyAddress,
        companyLogoPath: companyLogoPath ?? this.companyLogoPath,
        createdAt: createdAt,
        lastLoginAt: lastLoginAt ?? this.lastLoginAt,
        onboarded: onboarded ?? this.onboarded,
      );

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }
}

class Subscription {
  final String id;
  final String userId;
  final String plan; // free | pro
  final String status; // active | expired | pending
  final int? startedAt;
  final int? expiresAt;
  final String? source; // payment | coupon | trial
  final String? paymentId;

  const Subscription({
    required this.id,
    required this.userId,
    this.plan = 'free',
    this.status = 'active',
    this.startedAt,
    this.expiresAt,
    this.source,
    this.paymentId,
  });

  factory Subscription.fromMap(Map<String, Object?> m) => Subscription(
        id: asStr(m['id']),
        userId: asStr(m['user_id']),
        plan: asStr(m['plan'], 'free'),
        status: asStr(m['status'], 'active'),
        startedAt: asIntOrNull(m['started_at']),
        expiresAt: asIntOrNull(m['expires_at']),
        source: m['source'] as String?,
        paymentId: m['payment_id'] as String?,
      );

  /// Pro only while the paid window is genuinely open. Expiry must NOT be
  /// trusted to a background job — it is evaluated on every read.
  bool get isPro {
    if (plan != 'pro' || status != 'active') return false;
    final e = expiresAt;
    if (e == null) return false;
    return DateTime.now().millisecondsSinceEpoch < e;
  }

  int get daysLeft {
    final e = expiresAt;
    if (e == null) return 0;
    final ms = e - DateTime.now().millisecondsSinceEpoch;
    return ms <= 0 ? 0 : (ms / 86400000).ceil();
  }
}

class Coupon {
  final String code;
  final int percent;
  final String? label;
  final int? expiresAt;
  final int maxRedemptions;
  final int redeemedCount;
  final bool active;

  /// Set when the coupon was minted for one person. The account redeeming it
  /// must own this address; see AccountRepo.checkCoupon.
  final String? boundEmail;

  const Coupon({
    required this.code,
    required this.percent,
    this.label,
    this.expiresAt,
    this.maxRedemptions = 1,
    this.redeemedCount = 0,
    this.active = true,
    this.boundEmail,
  });

  factory Coupon.fromMap(Map<String, Object?> m) => Coupon(
        code: asStr(m['code']),
        percent: asInt(m['percent']),
        label: m['label'] as String?,
        expiresAt: asIntOrNull(m['expires_at']),
        maxRedemptions: asInt(m['max_redemptions'], 1),
        redeemedCount: asInt(m['redeemed_count']),
        active: asBool(m['active']),
        boundEmail: m['bound_email'] as String?,
      );

  bool get expired => expiresAt != null && DateTime.now().millisecondsSinceEpoch > expiresAt!;
  bool get exhausted => redeemedCount >= maxRedemptions;
}

class PaymentRecord {
  final String id;
  final String userId;
  final String plan;
  final int months;
  final int grossPaise;
  final int discountPaise;
  final int payablePaise;
  final String? couponCode;
  final String method;
  final String? appHint;
  final String status;
  final String? utr;
  final String? gateway;
  final String? gatewayOrderId;
  final String? gatewayPaymentId;
  final String idempotencyKey;
  final String? failureReason;
  final int createdAt;
  final int? verifiedAt;

  const PaymentRecord({
    required this.id,
    required this.userId,
    this.plan = 'pro',
    this.months = 1,
    required this.grossPaise,
    this.discountPaise = 0,
    required this.payablePaise,
    this.couponCode,
    required this.method,
    this.appHint,
    this.status = 'created',
    this.utr,
    this.gateway,
    this.gatewayOrderId,
    this.gatewayPaymentId,
    required this.idempotencyKey,
    this.failureReason,
    required this.createdAt,
    this.verifiedAt,
  });

  factory PaymentRecord.fromMap(Map<String, Object?> m) => PaymentRecord(
        id: asStr(m['id']),
        userId: asStr(m['user_id']),
        plan: asStr(m['plan'], 'pro'),
        months: asInt(m['months'], 1),
        grossPaise: asInt(m['gross_paise']),
        discountPaise: asInt(m['discount_paise']),
        payablePaise: asInt(m['payable_paise']),
        couponCode: m['coupon_code'] as String?,
        method: asStr(m['method']),
        appHint: m['app_hint'] as String?,
        status: asStr(m['status'], 'created'),
        utr: m['utr'] as String?,
        gateway: m['gateway'] as String?,
        gatewayOrderId: m['gateway_order_id'] as String?,
        gatewayPaymentId: m['gateway_payment_id'] as String?,
        idempotencyKey: asStr(m['idempotency_key']),
        failureReason: m['failure_reason'] as String?,
        createdAt: asInt(m['created_at']),
        verifiedAt: asIntOrNull(m['verified_at']),
      );
}

// ---------------------------------------------------------------------------
// sites
// ---------------------------------------------------------------------------

class Site {
  final String id;
  final String name;
  final String? code;
  final String? clientName;
  final String? city;
  final String? state;
  final String? address;
  final String status;
  final int projectValuePaise;
  final int budgetPaise;
  final int? startDate;
  final int? endDate;
  final double progressPercent;
  final bool progressManual;
  final String? incharge;
  final String? contact;
  final String? notes;
  final bool pinned;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;

  const Site({
    required this.id,
    required this.name,
    this.code,
    this.clientName,
    this.city,
    this.state,
    this.address,
    this.status = SiteStatus.active,
    this.projectValuePaise = 0,
    this.budgetPaise = 0,
    this.startDate,
    this.endDate,
    this.progressPercent = 0,
    this.progressManual = true,
    this.incharge,
    this.contact,
    this.notes,
    this.pinned = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Site.fromMap(Map<String, Object?> m) => Site(
        id: asStr(m['id']),
        name: asStr(m['name']),
        code: m['code'] as String?,
        clientName: m['client_name'] as String?,
        city: m['city'] as String?,
        state: m['state'] as String?,
        address: m['address'] as String?,
        status: asStr(m['status'], SiteStatus.active),
        projectValuePaise: asInt(m['project_value_paise']),
        budgetPaise: asInt(m['budget_paise']),
        startDate: asIntOrNull(m['start_date']),
        endDate: asIntOrNull(m['end_date']),
        progressPercent: asDouble(m['progress_percent']),
        progressManual: asBool(m['progress_manual']),
        incharge: m['incharge'] as String?,
        contact: m['contact'] as String?,
        notes: m['notes'] as String?,
        pinned: asBool(m['pinned']),
        sortOrder: asInt(m['sort_order']),
        createdAt: asInt(m['created_at']),
        updatedAt: asInt(m['updated_at']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'code': code,
        'client_name': clientName,
        'city': city,
        'state': state,
        'address': address,
        'status': status,
        'project_value_paise': projectValuePaise,
        'budget_paise': budgetPaise,
        'start_date': startDate,
        'end_date': endDate,
        'progress_percent': progressPercent,
        'progress_manual': progressManual ? 1 : 0,
        'incharge': incharge,
        'contact': contact,
        'notes': notes,
        'pinned': pinned ? 1 : 0,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  Site copyWith({
    String? name,
    String? code,
    String? clientName,
    String? city,
    String? state,
    String? address,
    String? status,
    int? projectValuePaise,
    int? budgetPaise,
    int? startDate,
    int? endDate,
    double? progressPercent,
    bool? progressManual,
    String? incharge,
    String? contact,
    String? notes,
    bool? pinned,
    int? sortOrder,
    int? updatedAt,
  }) =>
      Site(
        id: id,
        name: name ?? this.name,
        code: code ?? this.code,
        clientName: clientName ?? this.clientName,
        city: city ?? this.city,
        state: state ?? this.state,
        address: address ?? this.address,
        status: status ?? this.status,
        projectValuePaise: projectValuePaise ?? this.projectValuePaise,
        budgetPaise: budgetPaise ?? this.budgetPaise,
        startDate: startDate ?? this.startDate,
        endDate: endDate ?? this.endDate,
        progressPercent: progressPercent ?? this.progressPercent,
        progressManual: progressManual ?? this.progressManual,
        incharge: incharge ?? this.incharge,
        contact: contact ?? this.contact,
        notes: notes ?? this.notes,
        pinned: pinned ?? this.pinned,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt,
        updatedAt: updatedAt ?? nowMs(),
      );

  String get location => [city, state].whereType<String>().where((e) => e.isNotEmpty).join(', ');
}

/// Cumulative money picture for one site (or all sites).
class SiteTotals {
  final int investedPaise; // total spent
  final int receivedPaise; // total money in
  final int projectValuePaise;
  final int outstandingPaise; // project value - received
  final int unpaidPaise; // entries billed but not yet paid out
  final int dayCount;
  final int workerDays;
  final Map<String, int> byKind; // kind -> paise

  const SiteTotals({
    this.investedPaise = 0,
    this.receivedPaise = 0,
    this.projectValuePaise = 0,
    this.outstandingPaise = 0,
    this.unpaidPaise = 0,
    this.dayCount = 0,
    this.workerDays = 0,
    this.byKind = const {},
  });

  /// Realised profit = money in − money spent.
  int get profitPaise => receivedPaise - investedPaise;

  /// Projected profit if the whole contract gets billed at current burn.
  int get projectedProfitPaise => projectValuePaise - investedPaise;

  double get marginPercent => projectValuePaise == 0 ? 0 : (projectedProfitPaise / projectValuePaise) * 100;

  int kind(String k) => byKind[k] ?? 0;

  SiteTotals operator +(SiteTotals o) {
    final merged = <String, int>{...byKind};
    o.byKind.forEach((k, v) => merged[k] = (merged[k] ?? 0) + v);
    return SiteTotals(
      investedPaise: investedPaise + o.investedPaise,
      receivedPaise: receivedPaise + o.receivedPaise,
      projectValuePaise: projectValuePaise + o.projectValuePaise,
      outstandingPaise: outstandingPaise + o.outstandingPaise,
      unpaidPaise: unpaidPaise + o.unpaidPaise,
      dayCount: dayCount + o.dayCount,
      workerDays: workerDays + o.workerDays,
      byKind: merged,
    );
  }
}

// ---------------------------------------------------------------------------
// agreed work rates
// ---------------------------------------------------------------------------

/// The units a rate can be agreed in.
///
/// This is the whole Indian site vocabulary, not a tidy SI subset: a mason quotes
/// per square foot, steel comes per kilo, sand arrives per brass and a crew is
/// hired per day. Offering only metres would mean every user has to convert in
/// their head before typing, which is exactly how wrong numbers get recorded.
class RateUnit {
  const RateUnit._();

  static const all = <(String, String, String)>[
    // (id, short label used after the ₹, long label for the picker)
    ('sqft', 'sq ft', 'Square foot'),
    ('sqm', 'sq m', 'Square metre'),
    ('ft', 'ft', 'Running foot'),
    ('m', 'm', 'Running metre'),
    ('rft', 'r ft', 'Running foot (girth)'),
    ('kg', 'kg', 'Kilogram'),
    ('quintal', 'qtl', 'Quintal (100 kg)'),
    ('ton', 'ton', 'Metric ton'),
    ('cft', 'cu ft', 'Cubic foot'),
    ('cum', 'cu m', 'Cubic metre'),
    ('brass', 'brass', 'Brass (100 cu ft)'),
    ('bag', 'bag', 'Bag'),
    ('nos', 'nos', 'Number / piece'),
    ('day', 'day', 'Per day'),
    ('head', 'head', 'Per head per day'),
    ('trip', 'trip', 'Trip / load'),
    ('hour', 'hr', 'Per hour'),
    ('litre', 'L', 'Litre'),
    ('lumpsum', 'job', 'Lump sum for the whole job'),
  ];

  static const ids = ['sqft', 'sqm', 'ft', 'm', 'rft', 'kg', 'quintal', 'ton', 'cft',
    'cum', 'brass', 'bag', 'nos', 'day', 'head', 'trip', 'hour', 'litre', 'lumpsum'];

  static bool valid(String id) => ids.contains(id);

  /// `sq ft` — what goes after the money on a card.
  static String short(String id) {
    for (final (i, s, _) in all) {
      if (i == id) return s;
    }
    return id;
  }

  static String label(String id) {
    for (final (i, _, l) in all) {
      if (i == id) return l;
    }
    return id;
  }
}

/// One rate agreed with one contractor.
///
/// [siteId] null means "this is what they charge us anywhere", which is how a
/// regular crew's standing rate is recorded without duplicating it per site.
class WorkRate {
  final String id;
  final String? siteId;
  final String partyName;
  final String work;
  final int ratePaise;
  final String unit;
  final double qty;
  final int days;
  final String? phone;
  final String? note;
  final int? agreedOn;
  final bool active;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;

  const WorkRate({
    required this.id,
    this.siteId,
    required this.partyName,
    this.work = '',
    this.ratePaise = 0,
    this.unit = 'sqft',
    this.qty = 0,
    this.days = 0,
    this.phone,
    this.note,
    this.agreedOn,
    this.active = true,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory WorkRate.fromMap(Map<String, Object?> m) => WorkRate(
        id: asStr(m['id']),
        siteId: m['site_id'] as String?,
        partyName: asStr(m['party_name']),
        work: asStr(m['work']),
        ratePaise: asInt(m['rate_paise']),
        unit: asStr(m['unit'], 'sqft'),
        qty: asDouble(m['qty']),
        days: asInt(m['days']),
        phone: m['phone'] as String?,
        note: m['note'] as String?,
        agreedOn: asIntOrNull(m['agreed_on']),
        active: asBool(m['active']),
        sortOrder: asInt(m['sort_order']),
        createdAt: asInt(m['created_at']),
        updatedAt: asInt(m['updated_at']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'party_name': partyName,
        'work': work,
        'rate_paise': ratePaise,
        'unit': unit,
        'qty': qty,
        'days': days,
        'phone': phone,
        'note': note,
        'agreed_on': agreedOn,
        'active': active ? 1 : 0,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  WorkRate copyWith({
    String? siteId,
    bool clearSite = false,
    String? partyName,
    String? work,
    int? ratePaise,
    String? unit,
    double? qty,
    int? days,
    String? phone,
    String? note,
    int? agreedOn,
    bool? active,
    int? sortOrder,
    int? updatedAt,
  }) =>
      WorkRate(
        id: id,
        siteId: clearSite ? null : (siteId ?? this.siteId),
        partyName: partyName ?? this.partyName,
        work: work ?? this.work,
        ratePaise: ratePaise ?? this.ratePaise,
        unit: unit ?? this.unit,
        qty: qty ?? this.qty,
        days: days ?? this.days,
        phone: phone ?? this.phone,
        note: note ?? this.note,
        agreedOn: agreedOn ?? this.agreedOn,
        active: active ?? this.active,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt,
        updatedAt: updatedAt ?? nowMs(),
      );

  /// Rate × agreed quantity, when a quantity was given. Zero means "not agreed
  /// yet", which is different from "agreed as zero" and is why it is not shown.
  int get contractPaise => qty <= 0 ? 0 : (ratePaise * qty).round();

  /// `sq ft` — the unit as it reads after the money. Formatting the money itself
  /// belongs to the widget, which is why there is no `rateLabel` here.
  String get unitShort => RateUnit.short(unit);
}

// ---------------------------------------------------------------------------
// days + entries
// ---------------------------------------------------------------------------

class SiteDay {
  final String id;
  final String siteId;
  final int dayNumber;
  final int date;
  final String? weather;
  final String? workDone;
  final String? notes;
  final int workerCount;
  final int labourPaise;
  final int contractorPaise;
  final int materialPaise;
  final int machineryPaise;
  final int fuelPaise;
  final int transportPaise;
  final int managementPaise;
  final int otherPaise;
  final int expensePaise;
  final int receivedPaise;
  final int unpaidPaise;
  final bool locked;
  final int createdAt;
  final int updatedAt;

  const SiteDay({
    required this.id,
    required this.siteId,
    required this.dayNumber,
    required this.date,
    this.weather,
    this.workDone,
    this.notes,
    this.workerCount = 0,
    this.labourPaise = 0,
    this.contractorPaise = 0,
    this.materialPaise = 0,
    this.machineryPaise = 0,
    this.fuelPaise = 0,
    this.transportPaise = 0,
    this.managementPaise = 0,
    this.otherPaise = 0,
    this.expensePaise = 0,
    this.receivedPaise = 0,
    this.unpaidPaise = 0,
    this.locked = false,
    required this.createdAt,
    required this.updatedAt,
  });

  factory SiteDay.fromMap(Map<String, Object?> m) => SiteDay(
        id: asStr(m['id']),
        siteId: asStr(m['site_id']),
        dayNumber: asInt(m['day_number']),
        date: asInt(m['date']),
        weather: m['weather'] as String?,
        workDone: m['work_done'] as String?,
        notes: m['notes'] as String?,
        workerCount: asInt(m['worker_count']),
        labourPaise: asInt(m['labour_paise']),
        contractorPaise: asInt(m['contractor_paise']),
        materialPaise: asInt(m['material_paise']),
        machineryPaise: asInt(m['machinery_paise']),
        fuelPaise: asInt(m['fuel_paise']),
        transportPaise: asInt(m['transport_paise']),
        managementPaise: asInt(m['management_paise']),
        otherPaise: asInt(m['other_paise']),
        expensePaise: asInt(m['expense_paise']),
        receivedPaise: asInt(m['received_paise']),
        unpaidPaise: asInt(m['unpaid_paise']),
        locked: asBool(m['locked']),
        createdAt: asInt(m['created_at']),
        updatedAt: asInt(m['updated_at']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'day_number': dayNumber,
        'date': date,
        'weather': weather,
        'work_done': workDone,
        'notes': notes,
        'worker_count': workerCount,
        'labour_paise': labourPaise,
        'contractor_paise': contractorPaise,
        'material_paise': materialPaise,
        'machinery_paise': machineryPaise,
        'fuel_paise': fuelPaise,
        'transport_paise': transportPaise,
        'management_paise': managementPaise,
        'other_paise': otherPaise,
        'expense_paise': expensePaise,
        'received_paise': receivedPaise,
        'unpaid_paise': unpaidPaise,
        'locked': locked ? 1 : 0,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  int kind(String k) => switch (k) {
        EntryKind.labour => labourPaise,
        EntryKind.contractor => contractorPaise,
        EntryKind.material => materialPaise,
        EntryKind.machinery => machineryPaise,
        EntryKind.fuel => fuelPaise,
        EntryKind.transport => transportPaise,
        EntryKind.management => managementPaise,
        EntryKind.other => otherPaise,
        EntryKind.received => receivedPaise,
        _ => 0,
      };

  Map<String, int> get byKind => {for (final k in EntryKind.all) k: kind(k)};

  int get netPaise => receivedPaise - expensePaise;
  bool get isEmpty => expensePaise == 0 && receivedPaise == 0 && workerCount == 0;

  SiteDay copyWith({
    int? dayNumber,
    int? date,
    String? weather,
    String? workDone,
    String? notes,
    bool? locked,
  }) =>
      SiteDay(
        id: id,
        siteId: siteId,
        dayNumber: dayNumber ?? this.dayNumber,
        date: date ?? this.date,
        weather: weather ?? this.weather,
        workDone: workDone ?? this.workDone,
        notes: notes ?? this.notes,
        workerCount: workerCount,
        labourPaise: labourPaise,
        contractorPaise: contractorPaise,
        materialPaise: materialPaise,
        machineryPaise: machineryPaise,
        fuelPaise: fuelPaise,
        transportPaise: transportPaise,
        managementPaise: managementPaise,
        otherPaise: otherPaise,
        expensePaise: expensePaise,
        receivedPaise: receivedPaise,
        unpaidPaise: unpaidPaise,
        locked: locked ?? this.locked,
        createdAt: createdAt,
        updatedAt: nowMs(),
      );
}

class DayEntry {
  final String id;
  final String siteDayId;
  final String siteId;
  final int date;
  final String kind;
  final String category;
  final String title;
  final double qty;
  final String unit;
  final int ratePaise;
  final int amountPaise;
  final int paidPaise;
  final int people;
  final double hours;
  final String? vendor;
  final String? billNo;
  final String? remark;
  final String? materialId;
  final String? labourId;
  final String? machineryId;

  /// The agreed rate this row pays against, when it was created from one.
  ///
  /// Nullable because most rows are not tied to a rate. When it is set, the rate
  /// card can show paid-versus-agreed without keeping a second running total that
  /// could drift out of step with the ledger.
  final String? workRateId;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;

  const DayEntry({
    required this.id,
    required this.siteDayId,
    required this.siteId,
    required this.date,
    required this.kind,
    this.category = '',
    this.title = '',
    this.qty = 1,
    this.unit = 'nos',
    this.ratePaise = 0,
    this.amountPaise = 0,
    this.paidPaise = 0,
    this.people = 0,
    this.hours = 0,
    this.vendor,
    this.billNo,
    this.remark,
    this.materialId,
    this.labourId,
    this.machineryId,
    this.workRateId,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory DayEntry.fromMap(Map<String, Object?> m) => DayEntry(
        id: asStr(m['id']),
        siteDayId: asStr(m['site_day_id']),
        siteId: asStr(m['site_id']),
        date: asInt(m['date']),
        kind: asStr(m['kind']),
        category: asStr(m['category']),
        title: asStr(m['title']),
        qty: asDouble(m['qty'], 1),
        unit: asStr(m['unit'], 'nos'),
        ratePaise: asInt(m['rate_paise']),
        amountPaise: asInt(m['amount_paise']),
        paidPaise: asInt(m['paid_paise']),
        people: asInt(m['people']),
        hours: asDouble(m['hours']),
        vendor: m['vendor'] as String?,
        billNo: m['bill_no'] as String?,
        remark: m['remark'] as String?,
        materialId: m['material_id'] as String?,
        labourId: m['labour_id'] as String?,
        machineryId: m['machinery_id'] as String?,
        workRateId: m['work_rate_id'] as String?,
        sortOrder: asInt(m['sort_order']),
        createdAt: asInt(m['created_at']),
        updatedAt: asInt(m['updated_at']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_day_id': siteDayId,
        'site_id': siteId,
        'date': date,
        'kind': kind,
        'category': category,
        'title': title,
        'qty': qty,
        'unit': unit,
        'rate_paise': ratePaise,
        'amount_paise': amountPaise,
        'paid_paise': paidPaise,
        'people': people,
        'hours': hours,
        'vendor': vendor,
        'bill_no': billNo,
        'remark': remark,
        'material_id': materialId,
        'labour_id': labourId,
        'machinery_id': machineryId,
        'work_rate_id': workRateId,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  int get outstandingPaise => (amountPaise - paidPaise).clamp(0, amountPaise);

  /// "6 × ₹800/day" or "50 bag × ₹380"
  String get formula {
    final n = people > 0 ? people : qty;
    if (ratePaise == 0) return '';
    final unitStr = kind == EntryKind.labour && people > 0 ? 'head' : unit;
    return '${_num(n)} $unitStr × rate';
  }

  static String _num(num v) {
    final s = v.toStringAsFixed(2);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  String get displayTitle => title.isNotEmpty ? title : (category.isNotEmpty ? category : EntryKind.label(kind));

  DayEntry copyWith({
    String? kind,
    String? category,
    String? title,
    double? qty,
    String? unit,
    int? ratePaise,
    int? amountPaise,
    int? paidPaise,
    int? people,
    double? hours,
    String? vendor,
    String? billNo,
    String? remark,
    String? materialId,
    String? labourId,
    String? machineryId,
    String? workRateId,
    int? sortOrder,
  }) =>
      DayEntry(
        id: id,
        siteDayId: siteDayId,
        siteId: siteId,
        date: date,
        kind: kind ?? this.kind,
        category: category ?? this.category,
        title: title ?? this.title,
        qty: qty ?? this.qty,
        unit: unit ?? this.unit,
        ratePaise: ratePaise ?? this.ratePaise,
        amountPaise: amountPaise ?? this.amountPaise,
        paidPaise: paidPaise ?? this.paidPaise,
        people: people ?? this.people,
        hours: hours ?? this.hours,
        vendor: vendor ?? this.vendor,
        billNo: billNo ?? this.billNo,
        remark: remark ?? this.remark,
        materialId: materialId ?? this.materialId,
        labourId: labourId ?? this.labourId,
        machineryId: machineryId ?? this.machineryId,
        workRateId: workRateId ?? this.workRateId,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt,
        updatedAt: nowMs(),
      );
}

// ---------------------------------------------------------------------------
// masters
// ---------------------------------------------------------------------------

class Labour {
  final String id;
  final String? siteId;
  final String name;
  final String? phone;
  final String category;
  final int dailyRatePaise;
  final String? idProof;
  final bool active;
  final String? notes;

  const Labour({
    required this.id,
    this.siteId,
    required this.name,
    this.phone,
    this.category = 'Helper',
    this.dailyRatePaise = 0,
    this.idProof,
    this.active = true,
    this.notes,
  });

  factory Labour.fromMap(Map<String, Object?> m) => Labour(
        id: asStr(m['id']),
        siteId: m['site_id'] as String?,
        name: asStr(m['name']),
        phone: m['phone'] as String?,
        category: asStr(m['category'], 'Helper'),
        dailyRatePaise: asInt(m['daily_rate_paise']),
        idProof: m['id_proof'] as String?,
        active: asBool(m['active']),
        notes: m['notes'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'name': name,
        'phone': phone,
        'category': category,
        'daily_rate_paise': dailyRatePaise,
        'id_proof': idProof,
        'active': active ? 1 : 0,
        'notes': notes,
      };
}

class MaterialItem {
  final String id;
  final String? siteId;
  final String name;
  final String category;
  final String unit;
  final int ratePaise;
  final double openingQty;
  final double stockQty;
  final double minQty;
  final String? hsn;
  final String? notes;

  const MaterialItem({
    required this.id,
    this.siteId,
    required this.name,
    this.category = 'General',
    this.unit = 'nos',
    this.ratePaise = 0,
    this.openingQty = 0,
    this.stockQty = 0,
    this.minQty = 0,
    this.hsn,
    this.notes,
  });

  factory MaterialItem.fromMap(Map<String, Object?> m) => MaterialItem(
        id: asStr(m['id']),
        siteId: m['site_id'] as String?,
        name: asStr(m['name']),
        category: asStr(m['category'], 'General'),
        unit: asStr(m['unit'], 'nos'),
        ratePaise: asInt(m['rate_paise']),
        openingQty: asDouble(m['opening_qty']),
        stockQty: asDouble(m['stock_qty']),
        minQty: asDouble(m['min_qty']),
        hsn: m['hsn'] as String?,
        notes: m['notes'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'name': name,
        'category': category,
        'unit': unit,
        'rate_paise': ratePaise,
        'opening_qty': openingQty,
        'stock_qty': stockQty,
        'min_qty': minQty,
        'hsn': hsn,
        'notes': notes,
      };

  bool get lowStock => minQty > 0 && stockQty <= minQty;
  int get stockValuePaise => (stockQty * ratePaise).round();
}

class Machine {
  final String id;
  final String? siteId;
  final String name;
  final String type;
  final String? regNo;
  final bool owned;
  final int hourlyRatePaise;
  final String? operator;
  final bool active;

  const Machine({
    required this.id,
    this.siteId,
    required this.name,
    this.type = 'Other',
    this.regNo,
    this.owned = false,
    this.hourlyRatePaise = 0,
    this.operator,
    this.active = true,
  });

  factory Machine.fromMap(Map<String, Object?> m) => Machine(
        id: asStr(m['id']),
        siteId: m['site_id'] as String?,
        name: asStr(m['name']),
        type: asStr(m['type'], 'Other'),
        regNo: m['reg_no'] as String?,
        owned: asBool(m['owned']),
        hourlyRatePaise: asInt(m['hourly_rate_paise']),
        operator: m['operator'] as String?,
        active: asBool(m['active']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'name': name,
        'type': type,
        'reg_no': regNo,
        'owned': owned ? 1 : 0,
        'hourly_rate_paise': hourlyRatePaise,
        'operator': operator,
        'active': active ? 1 : 0,
      };
}

class WorkItem {
  final String id;
  final String siteId;
  final String name;
  final String unit;
  final double qty;
  final double doneQty;
  final int ratePaise;
  final int plannedValuePaise;
  final int sortOrder;

  const WorkItem({
    required this.id,
    required this.siteId,
    required this.name,
    this.unit = 'sqm',
    this.qty = 0,
    this.doneQty = 0,
    this.ratePaise = 0,
    this.plannedValuePaise = 0,
    this.sortOrder = 0,
  });

  factory WorkItem.fromMap(Map<String, Object?> m) => WorkItem(
        id: asStr(m['id']),
        siteId: asStr(m['site_id']),
        name: asStr(m['name']),
        unit: asStr(m['unit'], 'sqm'),
        qty: asDouble(m['qty']),
        doneQty: asDouble(m['done_qty']),
        ratePaise: asInt(m['rate_paise']),
        plannedValuePaise: asInt(m['planned_value_paise']),
        sortOrder: asInt(m['sort_order']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'name': name,
        'unit': unit,
        'qty': qty,
        'done_qty': doneQty,
        'rate_paise': ratePaise,
        'planned_value_paise': plannedValuePaise,
        'sort_order': sortOrder,
      };

  /// Planned value defaults to qty × rate when not explicitly weighted.
  int get weightPaise => plannedValuePaise > 0 ? plannedValuePaise : (qty * ratePaise).round();
  int get earnedPaise => (doneQty * ratePaise).round();
  double get percent => qty == 0 ? 0 : (doneQty / qty * 100).clamp(0, 100);
}

class Measurement {
  final String id;
  final String siteId;
  final String? siteDayId;
  final String? workItemId;
  final String label;
  final String shape;
  final double nos;
  final double length;
  final double width;
  final double height;
  final double deduction;
  final double result;
  final String unit;
  final int date;
  final String? notes;

  const Measurement({
    required this.id,
    required this.siteId,
    this.siteDayId,
    this.workItemId,
    this.label = '',
    this.shape = 'cuboid',
    this.nos = 1,
    this.length = 0,
    this.width = 0,
    this.height = 0,
    this.deduction = 0,
    this.result = 0,
    this.unit = 'm3',
    required this.date,
    this.notes,
  });

  factory Measurement.fromMap(Map<String, Object?> m) => Measurement(
        id: asStr(m['id']),
        siteId: asStr(m['site_id']),
        siteDayId: m['site_day_id'] as String?,
        workItemId: m['work_item_id'] as String?,
        label: asStr(m['label']),
        shape: asStr(m['shape'], 'cuboid'),
        nos: asDouble(m['nos'], 1),
        length: asDouble(m['length']),
        width: asDouble(m['width']),
        height: asDouble(m['height']),
        deduction: asDouble(m['deduction']),
        result: asDouble(m['result']),
        unit: asStr(m['unit'], 'm3'),
        date: asInt(m['date']),
        notes: m['notes'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'site_day_id': siteDayId,
        'work_item_id': workItemId,
        'label': label,
        'shape': shape,
        'nos': nos,
        'length': length,
        'width': width,
        'height': height,
        'deduction': deduction,
        'result': result,
        'unit': unit,
        'date': date,
        'notes': notes,
      };
}

class RaBill {
  final String id;
  final String siteId;
  final String number;
  final int? fromDate;
  final int? toDate;
  final int date;
  final int grossPaise;
  final int previousPaise;
  final int deductionPaise;
  final double retentionPercent;
  final int retentionPaise;
  final double taxPercent;
  final int taxPaise;
  final int netPaise;
  final int receivedPaise;
  final String status;
  final String? notes;

  const RaBill({
    required this.id,
    required this.siteId,
    required this.number,
    this.fromDate,
    this.toDate,
    required this.date,
    this.grossPaise = 0,
    this.previousPaise = 0,
    this.deductionPaise = 0,
    this.retentionPercent = 0,
    this.retentionPaise = 0,
    this.taxPercent = 18,
    this.taxPaise = 0,
    this.netPaise = 0,
    this.receivedPaise = 0,
    this.status = 'draft',
    this.notes,
  });

  factory RaBill.fromMap(Map<String, Object?> m) => RaBill(
        id: asStr(m['id']),
        siteId: asStr(m['site_id']),
        number: asStr(m['number']),
        fromDate: asIntOrNull(m['from_date']),
        toDate: asIntOrNull(m['to_date']),
        date: asInt(m['date']),
        grossPaise: asInt(m['gross_paise']),
        previousPaise: asInt(m['previous_paise']),
        deductionPaise: asInt(m['deduction_paise']),
        retentionPercent: asDouble(m['retention_percent']),
        retentionPaise: asInt(m['retention_paise']),
        taxPercent: asDouble(m['tax_percent'], 18),
        taxPaise: asInt(m['tax_paise']),
        netPaise: asInt(m['net_paise']),
        receivedPaise: asInt(m['received_paise']),
        status: asStr(m['status'], 'draft'),
        notes: m['notes'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'number': number,
        'from_date': fromDate,
        'to_date': toDate,
        'date': date,
        'gross_paise': grossPaise,
        'previous_paise': previousPaise,
        'deduction_paise': deductionPaise,
        'retention_percent': retentionPercent,
        'retention_paise': retentionPaise,
        'tax_percent': taxPercent,
        'tax_paise': taxPaise,
        'net_paise': netPaise,
        'received_paise': receivedPaise,
        'status': status,
        'notes': notes,
      };

  int get outstandingPaise => (netPaise - receivedPaise).clamp(0, netPaise);

  /// gross − previous − deductions − retention + tax
  static int computeNet({
    required int grossPaise,
    int previousPaise = 0,
    int deductionPaise = 0,
    double retentionPercent = 0,
    double taxPercent = 0,
  }) {
    final thisBill = grossPaise - previousPaise;
    final retention = (thisBill * retentionPercent / 100).round();
    final taxable = thisBill - deductionPaise - retention;
    final tax = (taxable * taxPercent / 100).round();
    return taxable + tax;
  }
}

class RaBillItem {
  final String id;
  final String raBillId;
  final String? workItemId;
  final String description;
  final double qty;
  final String unit;
  final int ratePaise;
  final int amountPaise;
  final int sortOrder;

  const RaBillItem({
    required this.id,
    required this.raBillId,
    this.workItemId,
    this.description = '',
    this.qty = 0,
    this.unit = 'nos',
    this.ratePaise = 0,
    this.amountPaise = 0,
    this.sortOrder = 0,
  });

  factory RaBillItem.fromMap(Map<String, Object?> m) => RaBillItem(
        id: asStr(m['id']),
        raBillId: asStr(m['ra_bill_id']),
        workItemId: m['work_item_id'] as String?,
        description: asStr(m['description']),
        qty: asDouble(m['qty']),
        unit: asStr(m['unit'], 'nos'),
        ratePaise: asInt(m['rate_paise']),
        amountPaise: asInt(m['amount_paise']),
        sortOrder: asInt(m['sort_order']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'ra_bill_id': raBillId,
        'work_item_id': workItemId,
        'description': description,
        'qty': qty,
        'unit': unit,
        'rate_paise': ratePaise,
        'amount_paise': amountPaise,
        'sort_order': sortOrder,
      };
}

class SitePayment {
  final String id;
  final String siteId;
  final String? raBillId;
  final String direction; // in | out
  final int date;
  final int amountPaise;
  final String mode;
  final String? party;
  final String? ref;
  final String? notes;

  const SitePayment({
    required this.id,
    required this.siteId,
    this.raBillId,
    this.direction = 'in',
    required this.date,
    this.amountPaise = 0,
    this.mode = 'upi',
    this.party,
    this.ref,
    this.notes,
  });

  factory SitePayment.fromMap(Map<String, Object?> m) => SitePayment(
        id: asStr(m['id']),
        siteId: asStr(m['site_id']),
        raBillId: m['ra_bill_id'] as String?,
        direction: asStr(m['direction'], 'in'),
        date: asInt(m['date']),
        amountPaise: asInt(m['amount_paise']),
        mode: asStr(m['mode'], 'upi'),
        party: m['party'] as String?,
        ref: m['ref'] as String?,
        notes: m['notes'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'ra_bill_id': raBillId,
        'direction': direction,
        'date': date,
        'amount_paise': amountPaise,
        'mode': mode,
        'party': party,
        'ref': ref,
        'notes': notes,
      };
}

class Issue {
  final String id;
  final String siteId;
  final String kind; // issue | task
  final String title;
  final String? description;
  final String priority;
  final String status;
  final String? assignee;
  final int? dueDate;
  final int? resolvedAt;
  final int createdAt;

  const Issue({
    required this.id,
    required this.siteId,
    this.kind = 'issue',
    required this.title,
    this.description,
    this.priority = 'medium',
    this.status = 'open',
    this.assignee,
    this.dueDate,
    this.resolvedAt,
    required this.createdAt,
  });

  factory Issue.fromMap(Map<String, Object?> m) => Issue(
        id: asStr(m['id']),
        siteId: asStr(m['site_id']),
        kind: asStr(m['kind'], 'issue'),
        title: asStr(m['title']),
        description: m['description'] as String?,
        priority: asStr(m['priority'], 'medium'),
        status: asStr(m['status'], 'open'),
        assignee: m['assignee'] as String?,
        dueDate: asIntOrNull(m['due_date']),
        resolvedAt: asIntOrNull(m['resolved_at']),
        createdAt: asInt(m['created_at']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'kind': kind,
        'title': title,
        'description': description,
        'priority': priority,
        'status': status,
        'assignee': assignee,
        'due_date': dueDate,
        'resolved_at': resolvedAt,
        'created_at': createdAt,
      };

  bool get overdue =>
      dueDate != null && status != 'resolved' && status != 'closed' && DateTime.now().millisecondsSinceEpoch > dueDate!;
}

class DocumentFile {
  final String id;
  final String? siteId;
  final String? siteDayId;
  final String title;
  final String type;
  final String filePath;
  final int sizeBytes;
  final String? tag;
  final int createdAt;

  const DocumentFile({
    required this.id,
    this.siteId,
    this.siteDayId,
    this.title = '',
    this.type = 'photo',
    required this.filePath,
    this.sizeBytes = 0,
    this.tag,
    required this.createdAt,
  });

  factory DocumentFile.fromMap(Map<String, Object?> m) => DocumentFile(
        id: asStr(m['id']),
        siteId: m['site_id'] as String?,
        siteDayId: m['site_day_id'] as String?,
        title: asStr(m['title']),
        type: asStr(m['type'], 'photo'),
        filePath: asStr(m['file_path']),
        sizeBytes: asInt(m['size_bytes']),
        tag: m['tag'] as String?,
        createdAt: asInt(m['created_at']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'site_id': siteId,
        'site_day_id': siteDayId,
        'title': title,
        'type': type,
        'file_path': filePath,
        'size_bytes': sizeBytes,
        'tag': tag,
        'created_at': createdAt,
      };

  bool get isImage => type == 'photo' || type == 'drawing' && filePath.toLowerCase().endsWith('.png');
}

class AppAlert {
  final String id;
  final String type;
  final String? siteId;
  final String title;
  final String body;
  final String severity;
  final String dedupeKey;
  final bool read;
  final bool resolved;
  final int createdAt;

  const AppAlert({
    required this.id,
    required this.type,
    this.siteId,
    required this.title,
    this.body = '',
    this.severity = 'info',
    required this.dedupeKey,
    this.read = false,
    this.resolved = false,
    required this.createdAt,
  });

  factory AppAlert.fromMap(Map<String, Object?> m) => AppAlert(
        id: asStr(m['id']),
        type: asStr(m['type']),
        siteId: m['site_id'] as String?,
        title: asStr(m['title']),
        body: asStr(m['body']),
        severity: asStr(m['severity'], 'info'),
        dedupeKey: asStr(m['dedupe_key']),
        read: asBool(m['read']),
        resolved: asBool(m['resolved']),
        createdAt: asInt(m['created_at']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'type': type,
        'site_id': siteId,
        'title': title,
        'body': body,
        'severity': severity,
        'dedupe_key': dedupeKey,
        'read': read ? 1 : 0,
        'resolved': resolved ? 1 : 0,
        'created_at': createdAt,
      };
}

class CalcHistoryEntry {
  final String id;
  final String calcId;
  final String title;
  final String inputsJson;
  final String resultText;
  final String? siteId;
  final bool pinned;
  final int createdAt;

  const CalcHistoryEntry({
    required this.id,
    required this.calcId,
    this.title = '',
    this.inputsJson = '{}',
    this.resultText = '',
    this.siteId,
    this.pinned = false,
    required this.createdAt,
  });

  factory CalcHistoryEntry.fromMap(Map<String, Object?> m) => CalcHistoryEntry(
        id: asStr(m['id']),
        calcId: asStr(m['calc_id']),
        title: asStr(m['title']),
        inputsJson: asStr(m['inputs_json'], '{}'),
        resultText: asStr(m['result_text']),
        siteId: m['site_id'] as String?,
        pinned: asBool(m['pinned']),
        createdAt: asInt(m['created_at']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'calc_id': calcId,
        'title': title,
        'inputs_json': inputsJson,
        'result_text': resultText,
        'site_id': siteId,
        'pinned': pinned ? 1 : 0,
        'created_at': createdAt,
      };
}

class CustomFormula {
  final String id;
  final String name;
  final String expression;
  final String varsJson;
  final String? unit;
  final String? notes;

  const CustomFormula({
    required this.id,
    required this.name,
    required this.expression,
    this.varsJson = '[]',
    this.unit,
    this.notes,
  });

  factory CustomFormula.fromMap(Map<String, Object?> m) => CustomFormula(
        id: asStr(m['id']),
        name: asStr(m['name']),
        expression: asStr(m['expression']),
        varsJson: asStr(m['vars_json'], '[]'),
        unit: m['unit'] as String?,
        notes: m['notes'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'expression': expression,
        'vars_json': varsJson,
        'unit': unit,
        'notes': notes,
      };
}
