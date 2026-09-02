/// SITEBAHI local database — SQLite on every platform.
///
/// Android / iOS  -> sqflite
/// Windows / macOS / Linux -> sqflite_common_ffi (sqlite3 bundled by
/// sqlite3_flutter_libs)
///
/// Conventions
///  * every id is a TEXT uuid-v4-ish string (see [newId])
///  * every money column is named `*_paise` and is an INTEGER
///  * every timestamp is epoch millis INTEGER
///  * soft delete via `deleted_at` (null = live) so sync can replay deletes
///  * every mutation also writes an `outbox` row (sync-ready, no server yet)
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
// The plugin-backed factory (Android / iOS) and the FFI factory (desktop) are
// both global getters called `databaseFactory`, so the mobile one is prefixed:
// resolving it by accident on desktop would open the wrong engine.
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const kDbName = 'sitebahi.db';
const kDbVersion = 7;

final _rand = Random.secure();

/// RFC-4122 v4 without pulling in a dependency.
String newId() {
  final b = List<int>.generate(16, (_) => _rand.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  final s = StringBuffer();
  for (var i = 0; i < 16; i++) {
    if (i == 4 || i == 6 || i == 8 || i == 10) s.write('-');
    s.write(h(i));
  }
  return s.toString();
}

int nowMs() => DateTime.now().millisecondsSinceEpoch;

class AppDb {
  AppDb._();
  static final AppDb instance = AppDb._();

  Database? _db;
  Database get db {
    final d = _db;
    if (d == null) throw StateError('AppDb.open() was not awaited');
    return d;
  }

  bool get isOpen => _db != null;

  Future<Database> open({String? overridePath}) async {
    if (_db != null) return _db!;
    late final DatabaseFactory factory;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      factory = databaseFactoryFfi;
    } else {
      factory = mobile.databaseFactory;
    }

    final path = overridePath ?? p.join((await _dataDir()).path, kDbName);
    _db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: kDbVersion,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: (d, v) async => _migrate(d, 0, v),
        onUpgrade: _migrate,
        onOpen: (d) async {
          // Write-ahead logging + a generous cache is what keeps the UI at
          // 0 jank while a day is being edited.
          //
          // `PRAGMA journal_mode = WAL` answers with a row holding the mode it
          // settled on, and on Android sqflite routes execute() to
          // SQLiteDatabase.execSQL(), which refuses any statement that returns
          // rows ("Queries can be performed using SQLiteDatabase query or
          // rawQuery methods only"). It has to go through rawQuery there. The
          // three setters below return nothing, so execute() is right for them.
          await _tune(d, 'PRAGMA journal_mode = WAL', returnsRows: true);
          await _tune(d, 'PRAGMA synchronous = NORMAL');
          await _tune(d, 'PRAGMA cache_size = -8000'); // ~8 MB
          await _tune(d, 'PRAGMA temp_store = MEMORY');
        },
      ),
    );
    return _db!;
  }

  // Every pragma in onOpen is a performance hint, never a correctness
  // requirement, so one that a platform's SQLite build will not accept must
  // cost the user a slower app and nothing else. Before this was guarded, a
  // single rejected pragma aborted openDatabase() and the whole app stopped at
  // "Could not open your data".
  Future<void> _tune(Database d, String sql, {bool returnsRows = false}) async {
    try {
      if (returnsRows) {
        await d.rawQuery(sql);
      } else {
        await d.execute(sql);
      }
    } catch (_) {
      // Deliberately ignored - see above.
    }
  }

  Future<Directory> _dataDir() async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory(p.join(d.path, 'data'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Where photos / documents / exports live.
  Future<Directory> filesDir(String bucket) async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory(p.join(d.path, bucket));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  /// The tables that are not the account book: who is signed in, what they have
  /// paid for, the app's own settings and the queues that carry those two off the
  /// device. Everything else — sites, days, entries, labour, materials, bills,
  /// photos, alerts, the audit trail — is the ledger.
  ///
  /// Named here so [wipe] can be handed it by "clear the site data but keep my
  /// account", and so the split is stated in one place instead of being implied by
  /// two different lists in two different screens.
  static const identityTables = <String>{
    'users',
    'subscriptions',
    'coupons',
    'coupon_redemptions',
    'payments',
    'settings',
    'auth_guard',
    // Pending account events — "this account bought Pro" — wait here for a
    // backend that does not exist yet. Erasing site data must not throw away a
    // payment record that has never been reported.
    'outbox',
  };

  /// Erases what this device holds — every row in every table outside [keep], and
  /// the files that go with them. The database is left open and usable, with the
  /// schema intact, so the caller carries on instead of restarting the app.
  ///
  /// With no [keep] this is a factory reset: the account, the billing rows, the
  /// settings and every backup file go too, and the seeded defaults are put back
  /// as if the app had just been installed. Passing [identityTables] keeps the
  /// sign-in, the subscription and the backups, and erases only the account book.
  ///
  /// WHY THIS EXISTS SEPARATELY FROM `AccountRepo.deleteAccount`
  /// That method removes the identity and the billing rows and nothing else,
  /// because the ledger is not owned by anybody: there is no `user_id` on
  /// `sites`, `site_days` or `day_entries`. One device, one account book. So
  /// "delete my account" correctly leaves the site data — the Profile screen says
  /// so — but "erase this device and start over", which is the only way past a
  /// forgotten app-lock PIN, must actually erase it. Without this, that escape
  /// deleted the sign-in and left the whole ledger sitting there for the next
  /// account created on the phone: a lock with a documented way around it.
  ///
  /// WHY NOT DELETE THE FILE
  /// Every repository holds `AppDb.instance.db`, and closing to delete the file
  /// leaves all of them pointing at a dead handle until something reopens it —
  /// which is exactly the window in which the caller is showing a confirmation.
  /// Sweeping the rows keeps the handle valid throughout.
  ///
  /// The table list comes from `sqlite_master` rather than a list written here,
  /// so a table added by a future migration is erased on the day it is added
  /// instead of the day somebody remembers this method exists.
  Future<void> wipe({Set<String> keep = const {}}) async {
    final d = db;
    final rows = await d.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%'",
    );
    final tables = [
      for (final r in rows)
        if (!keep.contains(r['name'])) r['name'] as String,
    ];

    // Foreign keys off for the sweep. With them on, the order of the deletes
    // decides whether it works — a child row still pointing at a parent already
    // gone aborts the statement — and no fixed order can be right for whatever
    // tables a later migration adds. Nothing can be left half-erased either way,
    // because the sweep is one transaction. The pragma is outside it on purpose:
    // SQLite ignores a change to `foreign_keys` made inside a transaction.
    await _tune(d, 'PRAGMA foreign_keys = OFF');
    try {
      await d.transaction((tx) async {
        for (final t in tables) {
          await tx.delete(t);
        }
        // Put back what a fresh install has, but only when the sweep took the
        // settings with it. Skipping this on a factory reset would leave theme,
        // currency and date format unreadable and the next launch reading nulls
        // out of `prefs`; running it when `settings` was kept would collide with
        // the rows that are still there.
        if (tables.contains('settings')) await _seedV1(tx);
      });
    } finally {
      await _tune(d, 'PRAGMA foreign_keys = ON');
    }

    // The files, after the rows. Photos and bills are as much of the ledger as
    // the numbers are. On a factory reset `backups` goes with them, because a
    // backup file in app storage IS the whole database and leaving it behind
    // would make the erase a lie; on a ledger-only clear it stays, because the
    // account and its backups are not what was being cleared. Either way, a
    // backup already saved or sent somewhere else is out of this app's reach and
    // still theirs.
    final buckets = keep.isEmpty
        ? const ['docs', 'exports', 'backups']
        : const ['docs', 'exports'];
    for (final bucket in buckets) {
      final dir = await filesDir(bucket);
      for (final entry in dir.listSync()) {
        entry.deleteSync(recursive: true);
      }
    }
  }

  Future<void> _migrate(Database d, int from, int to) async {
    if (from < 1) {
      for (final stmt in _schemaV1) {
        await d.execute(stmt);
      }
      await _seedV1(d);
    }
    if (from < 2) {
      for (final stmt in _schemaV2) {
        await d.execute(stmt);
      }
    }
    if (from < 3) {
      for (final stmt in _schemaV3) {
        await d.execute(stmt);
      }
    }
    if (from < 4) {
      for (final stmt in _schemaV4) {
        await d.execute(stmt);
      }
    }
    if (from < 5) {
      for (final stmt in _schemaV5) {
        await d.execute(stmt);
      }
    }
    if (from < 6) {
      for (final stmt in _schemaV6) {
        await d.execute(stmt);
      }
    }
    if (from < 7) {
      for (final stmt in _schemaV7) {
        await d.execute(stmt);
      }
    }
  }
}

// ---------------------------------------------------------------------------
// SCHEMA
// ---------------------------------------------------------------------------

const _schemaV1 = <String>[
  // ----- identity ---------------------------------------------------------
  '''
  CREATE TABLE users (
    id TEXT PRIMARY KEY,
    phone TEXT,
    email TEXT,
    name TEXT NOT NULL DEFAULT '',
    avatar_path TEXT,
    auth_provider TEXT NOT NULL DEFAULT 'phone',   -- phone | google
    role TEXT NOT NULL DEFAULT 'owner',            -- owner | manager | supervisor | accountant | viewer
    company_name TEXT NOT NULL DEFAULT '',
    company_phone TEXT,
    company_email TEXT,
    company_gstin TEXT,
    company_address TEXT,
    company_logo_path TEXT,
    created_at INTEGER NOT NULL,
    last_login_at INTEGER,
    onboarded INTEGER NOT NULL DEFAULT 0
  )''',
  'CREATE UNIQUE INDEX ux_users_phone ON users(phone) WHERE phone IS NOT NULL',
  'CREATE UNIQUE INDEX ux_users_email ON users(email) WHERE email IS NOT NULL',

  // ----- subscription / billing of the app itself -------------------------
  '''
  CREATE TABLE subscriptions (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    plan TEXT NOT NULL DEFAULT 'free',       -- free | pro
    status TEXT NOT NULL DEFAULT 'active',   -- active | expired | pending
    started_at INTEGER,
    expires_at INTEGER,
    source TEXT,                             -- payment | coupon | trial
    payment_id TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_sub_user ON subscriptions(user_id, status)',
  '''
  CREATE TABLE coupons (
    code TEXT PRIMARY KEY,
    percent INTEGER NOT NULL,                -- 20 | 50 | 100
    label TEXT,
    expires_at INTEGER,
    max_redemptions INTEGER NOT NULL DEFAULT 1,
    redeemed_count INTEGER NOT NULL DEFAULT 0,
    active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL
  )''',
  '''
  CREATE TABLE coupon_redemptions (
    id TEXT PRIMARY KEY,
    code TEXT NOT NULL,
    user_id TEXT NOT NULL,
    payment_id TEXT,
    redeemed_at INTEGER NOT NULL,
    FOREIGN KEY(code) REFERENCES coupons(code) ON DELETE CASCADE
  )''',
  // one-time redemption per user is enforced in the DB, not just in code
  'CREATE UNIQUE INDEX ux_redeem_once ON coupon_redemptions(code, user_id)',
  '''
  CREATE TABLE payments (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    plan TEXT NOT NULL DEFAULT 'pro',
    months INTEGER NOT NULL DEFAULT 1,
    gross_paise INTEGER NOT NULL,
    discount_paise INTEGER NOT NULL DEFAULT 0,
    payable_paise INTEGER NOT NULL,
    coupon_code TEXT,
    method TEXT NOT NULL,                    -- upi_intent | upi_manual | card | netbanking | coupon_full
                                             -- (upi_qr also appears, in rows written before the QR route was removed)
    app_hint TEXT,                           -- gpay | phonepe | paytm | bhim | other
    status TEXT NOT NULL DEFAULT 'created',  -- created | pending_verification | success | failed | expired
    utr TEXT,
    gateway TEXT,                            -- razorpay | upi_direct | none
    gateway_order_id TEXT,
    gateway_payment_id TEXT,
    gateway_signature TEXT,
    idempotency_key TEXT NOT NULL,
    failure_reason TEXT,
    created_at INTEGER NOT NULL,
    verified_at INTEGER
  )''',
  'CREATE UNIQUE INDEX ux_pay_idem ON payments(idempotency_key)',
  'CREATE INDEX ix_pay_user ON payments(user_id, created_at DESC)',

  // ----- sites ------------------------------------------------------------
  '''
  CREATE TABLE sites (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    code TEXT,
    client_name TEXT,
    city TEXT,
    state TEXT,
    address TEXT,
    status TEXT NOT NULL DEFAULT 'active',   -- active | inactive | delayed | completed
    project_value_paise INTEGER NOT NULL DEFAULT 0,
    budget_paise INTEGER NOT NULL DEFAULT 0,
    start_date INTEGER,
    end_date INTEGER,
    progress_percent REAL NOT NULL DEFAULT 0,
    progress_manual INTEGER NOT NULL DEFAULT 1, -- 0 = derive from work items
    incharge TEXT,
    contact TEXT,
    notes TEXT,
    pinned INTEGER NOT NULL DEFAULT 0,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER
  )''',
  'CREATE INDEX ix_sites_live ON sites(deleted_at, status, pinned DESC, sort_order)',

  // ----- one row per calendar day per site --------------------------------
  '''
  CREATE TABLE site_days (
    id TEXT PRIMARY KEY,
    site_id TEXT NOT NULL,
    day_number INTEGER NOT NULL,
    date INTEGER NOT NULL,                   -- midnight epoch millis
    weather TEXT,
    work_done TEXT,
    notes TEXT,
    worker_count INTEGER NOT NULL DEFAULT 0,
    -- cached rollups, recomputed on every entry write (keeps lists instant)
    labour_paise INTEGER NOT NULL DEFAULT 0,
    material_paise INTEGER NOT NULL DEFAULT 0,
    machinery_paise INTEGER NOT NULL DEFAULT 0,
    fuel_paise INTEGER NOT NULL DEFAULT 0,
    transport_paise INTEGER NOT NULL DEFAULT 0,
    management_paise INTEGER NOT NULL DEFAULT 0,
    other_paise INTEGER NOT NULL DEFAULT 0,
    expense_paise INTEGER NOT NULL DEFAULT 0,   -- sum of all above
    received_paise INTEGER NOT NULL DEFAULT 0,  -- money received that day
    unpaid_paise INTEGER NOT NULL DEFAULT 0,    -- amount - paid, across entries
    locked INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(site_id) REFERENCES sites(id) ON DELETE CASCADE
  )''',
  'CREATE UNIQUE INDEX ux_day_date ON site_days(site_id, date)',
  'CREATE INDEX ix_day_site ON site_days(site_id, deleted_at, date DESC)',

  // ----- THE flexible line item table ------------------------------------
  // Handles every "type" the user can invent: 6 masons @ ₹800, cement
  // ₹1,00,000, 2-inch metal nails ₹5,000, JCB 4 hrs, diesel 20 L, tea ₹150.
  '''
  CREATE TABLE day_entries (
    id TEXT PRIMARY KEY,
    site_day_id TEXT NOT NULL,
    site_id TEXT NOT NULL,
    date INTEGER NOT NULL,
    kind TEXT NOT NULL,          -- labour|material|machinery|fuel|transport|management|other|received
    category TEXT NOT NULL DEFAULT '',
    title TEXT NOT NULL DEFAULT '',
    qty REAL NOT NULL DEFAULT 1,
    unit TEXT NOT NULL DEFAULT 'nos',
    rate_paise INTEGER NOT NULL DEFAULT 0,
    amount_paise INTEGER NOT NULL DEFAULT 0,
    paid_paise INTEGER NOT NULL DEFAULT 0,
    people INTEGER NOT NULL DEFAULT 0,   -- head count for labour rows
    hours REAL NOT NULL DEFAULT 0,       -- machinery hours / overtime
    vendor TEXT,
    bill_no TEXT,
    remark TEXT,
    material_id TEXT,
    labour_id TEXT,
    machinery_id TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(site_day_id) REFERENCES site_days(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_entry_day ON day_entries(site_day_id, deleted_at, kind, sort_order)',
  'CREATE INDEX ix_entry_site ON day_entries(site_id, deleted_at, date)',
  'CREATE INDEX ix_entry_kind ON day_entries(site_id, kind, deleted_at, date)',
  // A named worker can only be marked once per day — the attendance register
  // and the money ledger are the same rows, so they can never disagree.
  'CREATE UNIQUE INDEX ux_entry_labour_day ON day_entries(site_day_id, labour_id) WHERE labour_id IS NOT NULL AND deleted_at IS NULL',

  // ----- masters ----------------------------------------------------------
  '''
  CREATE TABLE labour (
    id TEXT PRIMARY KEY,
    site_id TEXT,
    name TEXT NOT NULL,
    phone TEXT,
    category TEXT NOT NULL DEFAULT 'Helper',  -- Mason, Helper, Welder, Fitter...
    daily_rate_paise INTEGER NOT NULL DEFAULT 0,
    id_proof TEXT,
    active INTEGER NOT NULL DEFAULT 1,
    notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER
  )''',
  'CREATE INDEX ix_labour_site ON labour(site_id, deleted_at, active)',
  '''
  CREATE TABLE materials (
    id TEXT PRIMARY KEY,
    site_id TEXT,                          -- null = company wide
    name TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'General',
    unit TEXT NOT NULL DEFAULT 'nos',
    rate_paise INTEGER NOT NULL DEFAULT 0,
    opening_qty REAL NOT NULL DEFAULT 0,
    stock_qty REAL NOT NULL DEFAULT 0,
    min_qty REAL NOT NULL DEFAULT 0,       -- low-stock alert threshold
    hsn TEXT,
    notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER
  )''',
  'CREATE INDEX ix_mat_site ON materials(site_id, deleted_at, category)',
  '''
  CREATE TABLE inventory_txns (
    id TEXT PRIMARY KEY,
    material_id TEXT NOT NULL,
    site_id TEXT,
    site_day_id TEXT,
    type TEXT NOT NULL,                    -- in | out | adjust
    qty REAL NOT NULL,
    rate_paise INTEGER NOT NULL DEFAULT 0,
    amount_paise INTEGER NOT NULL DEFAULT 0,
    date INTEGER NOT NULL,
    ref TEXT,
    remark TEXT,
    created_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(material_id) REFERENCES materials(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_inv_mat ON inventory_txns(material_id, deleted_at, date DESC)',
  '''
  CREATE TABLE machinery (
    id TEXT PRIMARY KEY,
    site_id TEXT,
    name TEXT NOT NULL,
    type TEXT NOT NULL DEFAULT 'Other',    -- JCB, Crane, Mixer, Tractor...
    reg_no TEXT,
    owned INTEGER NOT NULL DEFAULT 0,      -- 1 owned, 0 hired
    hourly_rate_paise INTEGER NOT NULL DEFAULT 0,
    operator TEXT,
    active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER
  )''',
  'CREATE INDEX ix_mach_site ON machinery(site_id, deleted_at, active)',

  // ----- progress / measurement / billing --------------------------------
  '''
  CREATE TABLE work_items (
    id TEXT PRIMARY KEY,
    site_id TEXT NOT NULL,
    name TEXT NOT NULL,
    unit TEXT NOT NULL DEFAULT 'sqm',
    qty REAL NOT NULL DEFAULT 0,
    done_qty REAL NOT NULL DEFAULT 0,
    rate_paise INTEGER NOT NULL DEFAULT 0,
    planned_value_paise INTEGER NOT NULL DEFAULT 0,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(site_id) REFERENCES sites(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_wi_site ON work_items(site_id, deleted_at, sort_order)',
  '''
  CREATE TABLE measurements (
    id TEXT PRIMARY KEY,
    site_id TEXT NOT NULL,
    site_day_id TEXT,
    work_item_id TEXT,
    label TEXT NOT NULL DEFAULT '',
    shape TEXT NOT NULL DEFAULT 'cuboid',  -- rect|cuboid|circle|cylinder|triangle|trapezoid|custom
    nos REAL NOT NULL DEFAULT 1,
    length REAL NOT NULL DEFAULT 0,
    width REAL NOT NULL DEFAULT 0,
    height REAL NOT NULL DEFAULT 0,
    deduction REAL NOT NULL DEFAULT 0,
    result REAL NOT NULL DEFAULT 0,
    unit TEXT NOT NULL DEFAULT 'm3',
    date INTEGER NOT NULL,
    notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(site_id) REFERENCES sites(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_meas_site ON measurements(site_id, deleted_at, date DESC)',
  '''
  CREATE TABLE ra_bills (
    id TEXT PRIMARY KEY,
    site_id TEXT NOT NULL,
    number TEXT NOT NULL,
    from_date INTEGER,
    to_date INTEGER,
    date INTEGER NOT NULL,
    gross_paise INTEGER NOT NULL DEFAULT 0,
    previous_paise INTEGER NOT NULL DEFAULT 0,
    deduction_paise INTEGER NOT NULL DEFAULT 0,
    retention_percent REAL NOT NULL DEFAULT 0,
    retention_paise INTEGER NOT NULL DEFAULT 0,
    tax_percent REAL NOT NULL DEFAULT 18,
    tax_paise INTEGER NOT NULL DEFAULT 0,
    net_paise INTEGER NOT NULL DEFAULT 0,
    received_paise INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'draft',  -- draft|submitted|approved|paid
    notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(site_id) REFERENCES sites(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_ra_site ON ra_bills(site_id, deleted_at, date DESC)',
  '''
  CREATE TABLE ra_bill_items (
    id TEXT PRIMARY KEY,
    ra_bill_id TEXT NOT NULL,
    work_item_id TEXT,
    description TEXT NOT NULL DEFAULT '',
    qty REAL NOT NULL DEFAULT 0,
    unit TEXT NOT NULL DEFAULT 'nos',
    rate_paise INTEGER NOT NULL DEFAULT 0,
    amount_paise INTEGER NOT NULL DEFAULT 0,
    sort_order INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY(ra_bill_id) REFERENCES ra_bills(id) ON DELETE CASCADE
  )''',
  '''
  CREATE TABLE site_payments (
    id TEXT PRIMARY KEY,
    site_id TEXT NOT NULL,
    ra_bill_id TEXT,
    direction TEXT NOT NULL DEFAULT 'in',   -- in = from client, out = to vendor
    date INTEGER NOT NULL,
    amount_paise INTEGER NOT NULL DEFAULT 0,
    mode TEXT NOT NULL DEFAULT 'upi',       -- cash|cheque|upi|neft|rtgs|other
    party TEXT,
    ref TEXT,
    notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(site_id) REFERENCES sites(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_spay_site ON site_payments(site_id, deleted_at, date DESC)',

  // ----- issues / tasks ---------------------------------------------------
  '''
  CREATE TABLE issues (
    id TEXT PRIMARY KEY,
    site_id TEXT NOT NULL,
    kind TEXT NOT NULL DEFAULT 'issue',    -- issue | task
    title TEXT NOT NULL,
    description TEXT,
    priority TEXT NOT NULL DEFAULT 'medium', -- low|medium|high|critical
    status TEXT NOT NULL DEFAULT 'open',     -- open|in_progress|resolved|closed
    assignee TEXT,
    due_date INTEGER,
    resolved_at INTEGER,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(site_id) REFERENCES sites(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_issue_site ON issues(site_id, deleted_at, status, priority)',

  // ----- documents / photos ----------------------------------------------
  '''
  CREATE TABLE documents (
    id TEXT PRIMARY KEY,
    site_id TEXT,
    site_day_id TEXT,
    title TEXT NOT NULL DEFAULT '',
    type TEXT NOT NULL DEFAULT 'photo',    -- photo|pdf|drawing|other
    file_path TEXT NOT NULL,
    size_bytes INTEGER NOT NULL DEFAULT 0,
    tag TEXT,
    created_at INTEGER NOT NULL,
    deleted_at INTEGER
  )''',
  'CREATE INDEX ix_doc_site ON documents(site_id, deleted_at, created_at DESC)',
  'CREATE INDEX ix_doc_day ON documents(site_day_id, deleted_at)',

  // ----- alerts (in-app notification centre) ------------------------------
  '''
  CREATE TABLE alerts (
    id TEXT PRIMARY KEY,
    type TEXT NOT NULL,                    -- delayed_site|critical_site|abnormal_expense|outstanding|low_stock|task_deadline
    site_id TEXT,
    title TEXT NOT NULL,
    body TEXT NOT NULL DEFAULT '',
    severity TEXT NOT NULL DEFAULT 'info', -- info|warning|critical
    dedupe_key TEXT NOT NULL,
    read INTEGER NOT NULL DEFAULT 0,
    resolved INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
  )''',
  'CREATE UNIQUE INDEX ux_alert_dedupe ON alerts(dedupe_key)',
  'CREATE INDEX ix_alert_feed ON alerts(resolved, read, created_at DESC)',

  // ----- calculators ------------------------------------------------------
  '''
  CREATE TABLE calc_history (
    id TEXT PRIMARY KEY,
    calc_id TEXT NOT NULL,
    title TEXT NOT NULL DEFAULT '',
    inputs_json TEXT NOT NULL DEFAULT '{}',
    result_text TEXT NOT NULL DEFAULT '',
    site_id TEXT,
    pinned INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
  )''',
  'CREATE INDEX ix_calc_hist ON calc_history(calc_id, created_at DESC)',
  '''
  CREATE TABLE calc_favorites (
    calc_id TEXT PRIMARY KEY,
    created_at INTEGER NOT NULL
  )''',
  '''
  CREATE TABLE custom_formulas (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    expression TEXT NOT NULL,
    vars_json TEXT NOT NULL DEFAULT '[]',
    unit TEXT,
    notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER
  )''',

  // ----- key/value settings ----------------------------------------------
  '''
  CREATE TABLE settings (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
  )''',

  // ----- sync outbox (server not built yet, but every write is captured) --
  '''
  CREATE TABLE outbox (
    id TEXT PRIMARY KEY,
    entity TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    op TEXT NOT NULL,                      -- insert | update | delete
    payload_json TEXT,
    parent_entity TEXT,                    -- for parent/child ordering
    parent_id TEXT,
    created_at INTEGER NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    synced_at INTEGER,
    error TEXT
  )''',
  'CREATE INDEX ix_outbox_pending ON outbox(synced_at, created_at)',

  // ----- audit trail ------------------------------------------------------
  '''
  CREATE TABLE audit_log (
    id TEXT PRIMARY KEY,
    user_id TEXT,
    action TEXT NOT NULL,
    entity TEXT,
    entity_id TEXT,
    detail TEXT,
    created_at INTEGER NOT NULL
  )''',
  'CREATE INDEX ix_audit ON audit_log(created_at DESC)',
];

// ---------------------------------------------------------------------------
// SCHEMA v2 — agreed work rates
// ---------------------------------------------------------------------------

/// A rate agreed with a contractor, kept separate from the day ledger on purpose.
///
/// A day entry records what was actually spent. This records what was *agreed*:
/// "Rafiq, plaster, ₹22 per sq ft, 15 days". The two are different facts and
/// conflating them was the mistake to avoid — a rate stays true across many days,
/// and the whole point is to be able to check a day's bill against it.
///
/// `site_id` is nullable so a rate can be either site-specific or a standing rate
/// the same crew charges everywhere.
const _schemaV2 = <String>[
  '''
  CREATE TABLE work_rates (
    id TEXT PRIMARY KEY,
    site_id TEXT,
    party_name TEXT NOT NULL,
    work TEXT NOT NULL DEFAULT '',
    rate_paise INTEGER NOT NULL DEFAULT 0,
    unit TEXT NOT NULL DEFAULT 'sqft',
    qty REAL NOT NULL DEFAULT 0,
    days INTEGER NOT NULL DEFAULT 0,
    phone TEXT,
    note TEXT,
    agreed_on INTEGER,
    active INTEGER NOT NULL DEFAULT 1,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY(site_id) REFERENCES sites(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX ix_rate_live ON work_rates(deleted_at, active, sort_order)',
  'CREATE INDEX ix_rate_site ON work_rates(site_id, deleted_at)',
];

// ---------------------------------------------------------------------------
// SCHEMA v3 — contractor money joins the ledger
// ---------------------------------------------------------------------------

/// Until v3 an agreed rate was reference data only: money handed to a thekedaar
/// was recorded in `work_rates` and nowhere else, so a site's total spend left it
/// out. v3 fixes that by making a contractor payment an ordinary day entry.
///
///  * `contractor_paise` is one more cached rollup on the day, summed into
///    `expense_paise` exactly like labour or cement — so it reaches the site
///    total, the dashboard and every report through the existing path, with no
///    second code path that could disagree.
///  * `work_rate_id` ties a payment back to the rate it settles, which is what
///    lets a rate card show paid-versus-agreed without storing a running total
///    that could drift away from the ledger.
///
/// Added as ALTER TABLE rather than by editing the v1 statements, so an install
/// that already holds a year of days upgrades in place instead of being rebuilt.
const _schemaV3 = <String>[
  'ALTER TABLE site_days ADD COLUMN contractor_paise INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE day_entries ADD COLUMN work_rate_id TEXT',
  'CREATE INDEX ix_entry_rate ON day_entries(work_rate_id, deleted_at)',
];

/// One bank transaction may pay for one subscription.
///
/// Without this, a buyer who kept their UTR and their activation code could
/// renew for nothing for ever: both are inputs the buyer holds, and an offline
/// activation has no other way to tell a fresh purchase from a repeat of the
/// last one. `AccountRepo.submitUtr` refuses a duplicate with a sentence; this
/// index is the guarantee behind it, so a future code path that forgets to ask
/// still cannot record the same transaction twice.
///
/// Partial, because `utr IS NULL` is the normal state of a row that has been
/// created but not yet paid, and there are always several of those.
const _schemaV4 = <String>[
  'CREATE UNIQUE INDEX ux_pay_utr ON payments(utr) WHERE utr IS NOT NULL',
];

// ---------------------------------------------------------------------------
// SCHEMA v5 — take the guessable launch coupons back out
// ---------------------------------------------------------------------------

/// SITEBAHI20 / SITEBAHI50 / SITEBAHI100 / WELCOME20 shipped in every install as
/// ordinary rows. Anyone who typed the name of the app followed by 100 got the
/// paid tier for nothing, and because a ₹0 payable needs no gateway and no UTR,
/// no trace of it ever reached the owner. Replaced by signed, email-bound codes
/// (lib/services/coupon_mint.dart), which is why there is nothing to insert here.
///
/// A row that somebody has already redeemed is left alone. Deleting it would
/// cascade `coupon_redemptions` away and the code would come back to life for
/// that account; worse, a Pro subscription bought with it would lose the only
/// record of what it was discounted with. Deactivating is enough — the coupon
/// stops being usable, and the history stays readable.
const _schemaV5 = <String>[
  // A signed code is checked once and then stored as an ordinary row so the
  // redemption machinery can own it. Without this column that store would throw
  // the binding away: the next account to type the same code would get a plain
  // table hit and never be asked whose code it is. It is the row's memory of who
  // the coupon was minted for.
  'ALTER TABLE coupons ADD COLUMN bound_email TEXT',
  '''
  DELETE FROM coupons
   WHERE code IN ('SITEBAHI20', 'SITEBAHI50', 'SITEBAHI100', 'WELCOME20')
     AND redeemed_count = 0
     AND code NOT IN (SELECT code FROM coupon_redemptions)''',
  '''
  UPDATE coupons SET active = 0
   WHERE code IN ('SITEBAHI20', 'SITEBAHI50', 'SITEBAHI100', 'WELCOME20')''',
];

// ---------------------------------------------------------------------------
// SCHEMA v6 — email and password on the account itself
// ---------------------------------------------------------------------------

/// Until now an account was named by a mobile number and nothing was checked:
/// typing the number was the whole of "logging in". That is defensible while the
/// ledger never leaves the device, but it stops being defensible the moment the
/// owner can see who signed up and what they paid — a record of "9327198035
/// bought Pro" is worth nothing if anybody can type that number.
///
/// So an account now holds a password, and the columns are here rather than in
/// `settings` because they belong to one account, not to the install: two people
/// sharing a tablet get one password each.
///
/// WHAT IS STORED AND WHAT IS NOT
/// Never the password. `pw_hash` is PBKDF2-HMAC-SHA256 over the password and
/// `pw_salt`, 120,000 rounds — twice the app-lock PIN's count, because a password
/// is typed once a week rather than every launch so the extra 80 ms is free, and
/// unlike a six-digit PIN a weak password is genuinely guessable from a stolen
/// database file. The salt is per account, so two people who pick the same
/// password do not get the same hash and a precomputed table is useless.
///
/// `pw_fails` and `pw_locked_until` are the online-guessing half: five wrong
/// attempts and the account stops answering for a while. Without them 120,000
/// rounds only slows an attacker who has the file, not one who has the keyboard.
///
/// THE RESET COLUMNS
/// `pw_reset_hash` / `pw_reset_salt` hold a six-digit code the same way — hashed,
/// never in the clear, so a stolen database does not hand over a live reset.
/// `pw_reset_expires` is when it stops working and `pw_reset_fails` caps how many
/// times it can be guessed. See lib/services/password_reset.dart for who issues
/// the code and how it reaches the person.
const _schemaV6 = <String>[
  'ALTER TABLE users ADD COLUMN pw_hash TEXT',
  'ALTER TABLE users ADD COLUMN pw_salt TEXT',
  'ALTER TABLE users ADD COLUMN pw_set_at INTEGER',
  'ALTER TABLE users ADD COLUMN pw_fails INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE users ADD COLUMN pw_locked_until INTEGER',
  'ALTER TABLE users ADD COLUMN pw_reset_hash TEXT',
  'ALTER TABLE users ADD COLUMN pw_reset_salt TEXT',
  'ALTER TABLE users ADD COLUMN pw_reset_expires INTEGER',
  'ALTER TABLE users ADD COLUMN pw_reset_fails INTEGER NOT NULL DEFAULT 0',
  // Accounts that predate this migration keep working: pw_hash is NULL, which
  // logInWithEmail reads as "this account has no password yet" and answers with
  // AuthFailure.needsPassword instead of a refusal. The alternative — locking
  // people out of their own ledger on an app update — is not an option.
];

/// v7 — one table that counts attempts, for rate limiting sign-in and sign-up.
///
/// WHY A TABLE AND NOT MORE COLUMNS ON `users`
/// The counters that matter most are the ones that have no user row to hang off:
/// a guess at an address nobody has registered, and the running total for the
/// whole device. Both are the holes that per-account counting leaves open, and
/// neither fits in `users`. `scope` is the primary key, so each counter is one
/// row that gets replaced in place — the table stays a handful of rows however
/// long the app is used, and it does not need pruning.
///
/// `first_at` is not read by the limiter; it is kept because "when did this run
/// of failures start" is the question the owner will ask when they see a lockout
/// on the Master admin screen, and it cannot be reconstructed later.
///
/// See lib/data/auth_guard.dart for the rules applied over these rows.
const _schemaV7 = <String>[
  '''
  CREATE TABLE IF NOT EXISTS auth_guard (
    scope     TEXT PRIMARY KEY,
    fails     INTEGER NOT NULL DEFAULT 0,
    until     INTEGER NOT NULL DEFAULT 0,
    first_at  INTEGER NOT NULL DEFAULT 0,
    last_at   INTEGER NOT NULL DEFAULT 0
  )
  ''',
];

Future<void> _seedV1(DatabaseExecutor d) async {
  final t = nowMs();

  // No coupons are seeded, on purpose.
  //
  // This used to insert SITEBAHI20 / SITEBAHI50 / SITEBAHI100 / WELCOME20 into
  // every install. A guessable name on a 100%-off coupon is not a discount, it
  // is a free copy of the app for anyone who types the obvious thing — and
  // because a ₹0 payable activates Pro with no gateway to refuse it and no UTR
  // to check, the owner would never even find out. Schema v5 deletes them from
  // installs that already have them.
  //
  // Discounts are now minted one at a time, bound to one email address and
  // signed, by lib/services/coupon_mint.dart. Nothing has to be seeded for that
  // to work: there is no list of valid codes to seed.

  for (final (k, v) in const [
    ('theme_mode', 'system'),
    ('currency', 'INR'),
    ('date_format', 'dd MMM yyyy'),
    ('default_unit_system', 'metric'),
    ('abnormal_expense_multiplier', '2.5'),
    ('low_stock_alerts', '1'),
    ('site_delay_grace_days', '7'),
    ('db_seeded_at', ''),
  ]) {
    await d.insert('settings', {'key': k, 'value': v});
  }
  await d.update('settings', {'value': '$t'}, where: 'key = ?', whereArgs: ['db_seeded_at']);
}

// ---------------------------------------------------------------------------
// Small helpers every repository uses.
// ---------------------------------------------------------------------------

/// Records a write for future server sync. Cheap, fire-and-forget-ish.
Future<void> enqueueOutbox(
  DatabaseExecutor d, {
  required String entity,
  required String entityId,
  required String op,
  String? parentEntity,
  String? parentId,
  String? payloadJson,
}) async {
  await d.insert('outbox', {
    'id': newId(),
    'entity': entity,
    'entity_id': entityId,
    'op': op,
    'payload_json': payloadJson,
    'parent_entity': parentEntity,
    'parent_id': parentId,
    'created_at': nowMs(),
  });
}

Future<void> writeAudit(
  DatabaseExecutor d, {
  String? userId,
  required String action,
  String? entity,
  String? entityId,
  String? detail,
}) async {
  await d.insert('audit_log', {
    'id': newId(),
    'user_id': userId,
    'action': action,
    'entity': entity,
    'entity_id': entityId,
    'detail': detail,
    'created_at': nowMs(),
  });
}

int asInt(Object? v, [int fallback = 0]) => switch (v) {
      int i => i,
      num n => n.toInt(),
      String s => int.tryParse(s) ?? fallback,
      _ => fallback,
    };

double asDouble(Object? v, [double fallback = 0]) => switch (v) {
      double d => d,
      num n => n.toDouble(),
      String s => double.tryParse(s) ?? fallback,
      _ => fallback,
    };

String asStr(Object? v, [String fallback = '']) => v == null ? fallback : v.toString();
bool asBool(Object? v) => asInt(v) != 0;
int? asIntOrNull(Object? v) => v == null ? null : asInt(v);
