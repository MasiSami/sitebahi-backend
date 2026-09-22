/// SITEBAHI application state.
///
/// One [AppState] holds the things every screen needs: who is signed in, what
/// the plan allows, the site list with its money rollups, and the alert badge.
/// Detail screens talk to the repos directly and then call the matching
/// `refresh*` here, so there is exactly one cache and it can never go stale
/// behind a screen's back.
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/db.dart';
import '../core/errors.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../data/account_repo.dart';
import '../data/master_repo.dart';
import '../data/site_repo.dart';
import '../services/alerts.dart';
import '../services/cloud_ledger.dart';

enum BootStage { cold, opening, ready, failed }

/// Which screen the router should land on after boot.
enum Landing { auth, onboarding, home }

class AppState extends ChangeNotifier {
  AppState();

  // ---- repos (const, stateless) -------------------------------------------
  final settings = const SettingsRepo();
  final accounts = const AccountRepo();
  final sitesRepo = const SiteRepo();
  final daysRepo = const DayRepo();
  final alertsRepo = const AlertRepo();
  final calcRepo = const CalcRepo();
  final ratesRepo = const WorkRateRepo();
  final docsRepo = const DocumentRepo();

  // ---- boot ---------------------------------------------------------------
  BootStage stage = BootStage.cold;
  String? bootError;

  // ---- identity -----------------------------------------------------------
  UserAccount? user;
  Subscription? subscription;
  Entitlements entitlements = Entitlements.initial;

  bool get signedIn => user != null;
  bool get isPro => entitlements.isPro;
  String get userId => user?.id ?? '';

  Landing get landing {
    final u = user;
    if (u == null) return Landing.auth;
    if (!u.onboarded || u.name.trim().isEmpty) return Landing.onboarding;
    return Landing.home;
  }

  // ---- preferences --------------------------------------------------------
  ThemeMode themeMode = ThemeMode.system;
  Map<String, String> prefs = const {};

  // ---- sites --------------------------------------------------------------
  List<Site> _sites = const [];
  Map<String, SiteTotals> _totals = const {};
  String query = '';
  String statusFilter = 'all';
  SiteTotals grandTotal = const SiteTotals();
  bool sitesLoading = false;

  /// How many days the home spend chart covers.
  static const int spendWindowDays = 14;

  /// Daily spend across every site for the last [spendWindowDays] days, oldest
  /// first, with days that had no spend left out. Cached alongside the rollups
  /// because the chart sits above the site grid — querying it on every rebuild
  /// would put a database round trip in the scroll path.
  List<({int date, int paise})> spendSeries = const [];

  /// Live (non-deleted) site count, used for the free-plan gate.
  int get liveSiteCount => _sites.length;
  int get activeSiteCount => _sites.where((s) => s.status == SiteStatus.active).length;

  List<Site> get allSites => _sites;

  /// The list the home grid renders: filtered by search text and status, with
  /// pinned sites first. Filtering in memory keeps typing at 0 lag.
  List<Site> get visibleSites {
    final q = query.trim().toLowerCase();
    var out = _sites.where((s) {
      if (statusFilter != 'all' && s.status != statusFilter) return false;
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          (s.code ?? '').toLowerCase().contains(q) ||
          (s.city ?? '').toLowerCase().contains(q) ||
          (s.state ?? '').toLowerCase().contains(q) ||
          (s.clientName ?? '').toLowerCase().contains(q) ||
          (s.incharge ?? '').toLowerCase().contains(q);
    }).toList();
    out.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (a.sortOrder != b.sortOrder) return a.sortOrder.compareTo(b.sortOrder);
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return out;
  }

  SiteTotals totalsFor(String siteId) => _totals[siteId] ?? const SiteTotals();

  Site? siteById(String id) {
    for (final s in _sites) {
      if (s.id == id) return s;
    }
    return null;
  }

  // ---- alerts -------------------------------------------------------------
  int unreadAlerts = 0;

  // ---- agreed work rates --------------------------------------------------
  /// Cached because the home screen shows them above the site grid: querying on
  /// every rebuild would put a database round trip in the scroll path.
  List<WorkRate> _rates = const [];

  List<WorkRate> get rates => _rates;

  /// `rateId -> siteId -> paise actually paid`, refreshed with the rates.
  Map<String, Map<String, int>> _paidByRate = const {};

  /// The rates that apply to one site: its own, plus the standing ones.
  List<WorkRate> ratesFor(String siteId) =>
      _rates.where((r) => r.siteId == null || r.siteId == siteId).toList();

  /// Money already handed over against [rateId].
  ///
  /// [siteId] narrows it to one site, which is what a rate card inside a site
  /// shows — a standing rate used on three sites would otherwise read as if all
  /// three sites had paid the same money.
  int paidForRate(String rateId, {String? siteId}) {
    final m = _paidByRate[rateId];
    if (m == null) return 0;
    if (siteId == null) return m.values.fold<int>(0, (a, b) => a + b);
    return m[siteId] ?? 0;
  }

  /// Total paid against every rate that applies to one site.
  int paidToContractors(String siteId) =>
      ratesFor(siteId).fold<int>(0, (sum, r) => sum + paidForRate(r.id, siteId: siteId));

  // =========================================================================
  // boot
  // =========================================================================

  Future<void> boot() async {
    if (stage == BootStage.opening) return;
    stage = BootStage.opening;
    bootError = null;
    notifyListeners();
    try {
      await AppDb.instance.open();
      await _loadPrefs();
      locked = lockEnabled;
      await _loadIdentity();
      if (signedIn) {
        await refreshSites();
        await refreshRates();
        await refreshAlerts();
      }
      stage = BootStage.ready;
    } catch (e) {
      // A sentence, not the SQLite text. This one lands on the boot screen —
      // where the app has no other content and nothing else to look at — so
      // "database or disk is full" needs to arrive as "free some space".
      bootError = friendlyError(e, 'SITEBAHI could not open its data file');
      stage = BootStage.failed;
    }
    notifyListeners();
  }

  Future<void> _loadPrefs() async {
    prefs = await settings.all();
    themeMode = switch (prefs[SKey.themeMode]) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> _loadIdentity() async {
    user = await accounts.activeUser();
    final u = user;
    if (u == null) {
      subscription = null;
      entitlements = Entitlements.initial;
      return;
    }
    // Restore backend session if available
    final savedToken = await accounts.getAuthToken();
    if (savedToken != null) _sessionToken = savedToken;
    subscription = await accounts.ensureSubscription(u.id);
    entitlements = await accounts.entitlements(u.id);
  }

  /// The JWT token from the backend, set at login and restored on boot.
  String? _sessionToken;

  /// Returns the active backend JWT for the email/password session.
  String? getSessionToken() => _sessionToken;

  // =========================================================================
  // preferences
  // =========================================================================

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    await settings.set(SKey.themeMode, switch (m) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    });
    prefs = await settings.all();
    notifyListeners();
  }

  Future<void> setPref(String key, String value) async {
    await settings.set(key, value);
    prefs = await settings.all();
    notifyListeners();
  }

  String pref(String key, [String fallback = '']) => prefs[key] ?? fallback;

  bool prefFlag(String key, {bool fallback = false}) {
    final v = prefs[key];
    if (v == null) return fallback;
    return v == '1' || v == 'true';
  }

  /// Re-reads the whole settings table. Used after a screen writes settings
  /// through a repo instead of through [setPref].
  Future<void> reloadPrefs() async {
    await _loadPrefs();
    notifyListeners();
  }

  // =========================================================================
  // auth
  // =========================================================================

  /// Sign-up: a name, a password, then the email address it belongs to.
  Future<AuthResult> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    final r = await accounts.signUpWithEmail(name: name, email: email, password: password, phone: phone);
    if (r.ok) {
      final token = await accounts.getAuthToken();
      if (token != null) _sessionToken = token;
      await afterSignIn();
    }
    return r;
  }

  /// Log in: the address on top, the password below it.
  Future<AuthResult> logInWithEmail({required String email, required String password}) async {
    final r = await accounts.logInWithEmail(email: email, password: password);
    if (r.ok) {
      // Set session token from backend if available
      final token = await accounts.getAuthToken();
      if (token != null) _sessionToken = token;
      await afterSignIn();
    }
    return r;
  }

  /// Starts the server-issued email OTP password-recovery flow.
  Future<ResetStart> beginPasswordReset(String email) => accounts.beginPasswordReset(email);

  /// Finishes the email OTP recovery flow. The UI then returns to Login.
  Future<AuthResult> completePasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    return accounts.completePasswordReset(email: email, code: code, newPassword: newPassword);
  }

  /// For an account made before schema v6, which has no password to check. The
  /// person is not locked out — they are asked to choose one.
  Future<AuthResult> adoptPassword({required String email, required String password}) async {
    final u = await accounts.byEmail(email);
    if (u == null) return const AuthResult.fail(AuthFailure.noAccount);
    if (await accounts.hasPassword(u.id)) {
      return const AuthResult.fail(AuthFailure.wrongPassword);
    }
    final r = await accounts.setPassword(userId: u.id, password: password);
    if (r.ok) {
      await accounts.makeActive(u.id);
      await afterSignIn();
    }
    return r;
  }

  /// Brings the app up to date after somebody signs in, and — the important part
  /// — tells the router they are in before doing any of the rest.
  ///
  /// The order here is a bug fix, not a preference. [landing] reads nothing but
  /// [user], so the identity load is the only step that decides which screen is
  /// shown; sites, rates and the alert badge are what that screen fills itself
  /// with afterwards. When all four were awaited before the single
  /// `notifyListeners`, anything that threw in the last three — one bad row, a
  /// column a migration had not reached yet — meant the notify never ran, the
  /// router never rebuilt, and the Log in button span for ever on a sign-in that
  /// had in fact already succeeded and written itself to the database. Closing
  /// the app and opening it again went straight to the home screen, which is the
  /// clearest possible proof that the only thing broken was this notification.
  ///
  /// So: identity, notify, then the decoration, each guarded on its own. A
  /// failure now costs an empty list on a screen that has a refresh on it, which
  /// is recoverable, instead of a door that will not open.
  ///
  /// The notify is issued synchronously after identity is loaded, and the
  /// post-frame callback below is belt-and-braces: on some devices the first
  /// notify after a long async chain can arrive before the router's first
  /// build has registered its listener, and the result is a screen that never
  /// switches. Scheduling a second notify on the next frame costs nothing when
  /// the router has already moved and guarantees it when it has not.
  Future<void> afterSignIn() async {
    await _loadIdentity();
    notifyListeners();
    // Navigation depends only on identity. The dashboard's secondary reads are
    // deliberately detached so neither a slow/bad local row nor a refresh error
    // can keep the authenticated UI's loader spinning.
    unawaited(_refreshAfterSignIn());
    // Belt-and-braces: ensure the router sees the authenticated state even if
    // the first notify was dropped or arrived before the listener registered.
    // Guarded for pure-Dart test contexts where there is no widget binding or
    // the binding is not yet initialized.
    try {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (user != null) notifyListeners();
      });
    } catch (_) {
      // No widget binding or not initialized (pure-Dart test): the synchronous
      // notify above is already enough, and there is no frame to schedule for.
    }
  }

  /// The three secondary loads, each allowed to fail without taking the other two
  /// or the sign-in with it. Errors are swallowed rather than logged because
  /// every one of these screens has its own retry and its own empty state.
  Future<void> _refreshAfterSignIn() async {
    for (final load in <Future<void> Function()>[
      refreshSites,
      refreshRates,
      refreshAlerts,
    ]) {
      try {
        await load();
      } catch (_) {
        // Deliberately ignored — see above.
      }
    }
  }

  Future<void> saveProfile({
    String? name,
    String? companyName,
    String? companyPhone,
    String? companyEmail,
    String? companyGstin,
    String? companyAddress,
    String? companyLogoPath,
    String? avatarPath,
    bool markOnboarded = false,
  }) async {
    final u = user;
    if (u == null) return;
    final updated = u.copyWith(
      name: name,
      companyName: companyName,
      companyPhone: companyPhone,
      companyEmail: companyEmail,
      companyGstin: companyGstin,
      companyAddress: companyAddress,
      companyLogoPath: companyLogoPath,
      avatarPath: avatarPath,
      onboarded: markOnboarded ? true : null,
    );
    await accounts.updateUser(updated);
    user = updated;
    notifyListeners();
  }

  Future<void> signOut() async {
    await accounts.signOut();
    user = null;
    subscription = null;
    entitlements = Entitlements.initial;
    _sessionToken = null;
    _sites = const [];
    _totals = const {};
    _rates = const [];
    _paidByRate = const {};
    grandTotal = const SiteTotals();
    spendSeries = const [];
    unreadAlerts = 0;
    query = '';
    notifyListeners();
  }

  Future<void> deleteAccount() async {
    final u = user;
    if (u == null) return;
    await accounts.deleteAccount(u.id);
    await signOut();
  }

  /// Erases the account book and keeps the account.
  ///
  /// The other half of what [deleteAccount] does not do. Nothing in the ledger
  /// belongs to a user — there is no `user_id` on `sites` — so deleting an account
  /// leaves every site, day and photo behind, and the Profile screen says as much:
  /// "site data stays until you uninstall or clear it from Settings". This is the
  /// thing that sentence points at. Without it the sentence named a screen that
  /// had no such button, and the only way to be rid of the data was to uninstall.
  ///
  /// The sign-in, the subscription, the payment records and the backup files all
  /// survive, because none of them is site data and losing a paid plan to a
  /// spring-clean would be its own bug.
  Future<void> eraseSiteData() async {
    await AppDb.instance.wipe(keep: AppDb.identityTables);
    // The caches the home screen reads. They still hold the sites that no longer
    // exist, and nothing else clears them.
    await refreshSites();
    await refreshRates();
    await refreshAlerts();
    notifyListeners();
  }

  // =========================================================================
  // app lock
  // =========================================================================
  //
  // [locked] is the flag the router honours. It starts true whenever a PIN is
  // set, so the ledger is never briefly on screen between boot finishing and
  // the lock screen being pushed. It is a gate on the screen and not encryption
  // — the note above the app-lock section of AccountRepo says why, and the UI
  // repeats it rather than implying a promise the file format cannot keep.

  bool locked = false;

  bool get lockEnabled => (prefs[SKey.appLockHash] ?? '').isNotEmpty;

  /// When the app last went to the background. See [onForeground].
  int? _leftAt;

  void unlock() {
    locked = false;
    notifyListeners();
  }

  /// How long the app may sit in the background before it re-locks.
  ///
  /// Not zero, on purpose. Taking a bill photo, picking a file, answering a call
  /// mid-entry — all of those background the app on Android, and a lock screen
  /// on the way back from each one would have the user turning the lock off
  /// within a day. Thirty seconds covers the round trip and still closes the
  /// ledger on a phone that has been put down.
  static const lockGrace = Duration(seconds: 30);

  void onBackground() => _leftAt = nowMs();

  void onForeground() {
    final left = _leftAt;
    _leftAt = null;
    if (!lockEnabled || locked || left == null) return;
    if (nowMs() - left < lockGrace.inMilliseconds) return;
    locked = true;
    notifyListeners();
  }

  Future<void> setAppLockPin(String pin) async {
    await accounts.setPin(pin);
    await _loadPrefs();
    locked = false;
    notifyListeners();
  }

  Future<void> clearAppLockPin() async {
    await accounts.clearPin();
    await _loadPrefs();
    locked = false;
    notifyListeners();
  }

  Future<PinCheck> tryUnlock(String pin) async {
    final r = await accounts.checkPin(pin);
    if (r.ok) {
      locked = false;
      notifyListeners();
    }
    return r;
  }

  /// The only way past a forgotten PIN: erase this device's SITEBAHI data.
  ///
  /// There is deliberately no gentler escape. A "forgot PIN, just sign me out"
  /// button would be the lock's own bypass — the ledger stays in the database
  /// either way, and signing back in needs only the mobile number, which
  /// whoever is holding the phone can usually guess. Since the PIN is stored as
  /// a one-way digest and there is no server to reset it against, forgetting it
  /// is the same as having uninstalled the app, and the UI says exactly that
  /// while pointing at Backup.
  Future<void> forgetPinAndErase() async {
    // Read the identity before anything is destroyed: the tombstone at the bottom
    // has to name whose account is gone, and after the wipe there is no row left
    // to read it from.
    final u = user;

    // THE ORDER BELOW IS THE SECURITY OF THE SCREEN THAT CALLS THIS.
    //
    // The data goes first, and nothing else happens until it has. This method
    // used to clear the PIN and then call `deleteAccount`, which removes the
    // identity and the billing rows and — because nothing in the ledger is owned
    // by a user — left every site, day, entry and photo exactly where they were.
    // So the one documented escape from a forgotten PIN erased the sign-in,
    // dropped the lock, and handed the intact account book to whoever was holding
    // the phone: they signed up with their own address and read all of it. An
    // escape hatch that leaves the data behind is not an escape hatch, it is the
    // lock's own bypass, and it was worse than no "Forgot PIN?" button at all.
    //
    // `wipe` also clears `settings`, which is where the PIN digest and the
    // signed-in account id live, so clearing the PIN separately is no longer a
    // step — it is a consequence of the erase rather than a thing that can
    // succeed while the erase fails.
    await AppDb.instance.wipe();

    // Only now, and this is the boundary the try/catch in AppLockScreen exists
    // for: if `wipe` threw, this line is not reached, the screen stays locked over
    // data that is still there, and the caller tells them to uninstall instead.
    // Lifting the lock on a failed erase is the bypass all over again.
    locked = false;

    // The seeded defaults the wipe put back — theme, currency, date format.
    await _loadPrefs();

    // The tombstone is queued after the wipe, never before: it waits in `outbox`,
    // which the wipe empties, so an event recorded first would be erased by the
    // very thing it reports. `CloudLedger.record` does not throw.
    if (u != null) {
      await CloudLedger.record(
        CloudEventKind.accountDeleted,
        accountId: u.id,
        phone: u.phone,
        email: u.email,
        name: u.name,
      );
    }

    // Clears the in-memory copies of everything just erased and notifies once,
    // with `locked` already false, so the router makes a single clean move to the
    // sign-up screen rather than flashing the lock on the way.
    await signOut();
  }

  // =========================================================================
  // subscription
  // =========================================================================

  /// Re-derives the plan from the database. Called after every payment step and
  /// whenever the app resumes, so an expired plan cannot linger in memory.
  Future<void> refreshEntitlements() async {
    final u = user;
    if (u == null) return;
    subscription = await accounts.ensureSubscription(u.id);
    entitlements = await accounts.entitlements(u.id);
    notifyListeners();
  }

  /// True once this account has taken its one free trial. Read from settings so
  /// reinstalling the UI cannot hand out a second one.
  bool get trialUsed => prefFlag('${SKey.trialUsed}_$userId');

  Future<({bool ok, String message})> startTrial() async {
    final u = user;
    if (u == null) return (ok: false, message: 'Sign in first.');
    final r = await accounts.startTrial(u.id);
    await _loadPrefs();
    await refreshEntitlements();
    return r;
  }

  /// True when the feature is allowed. [key] is an [Entitlements.lockedCopy] key.
  bool allows(String key) => switch (key) {
        'reports' => entitlements.reports,
        'export' => entitlements.exportPdf,
        'billing' => entitlements.billing,
        'inventory' => entitlements.inventory,
        'measurements' => entitlements.measurements,
        'documents' => entitlements.documents,
        'alerts' => entitlements.alerts,
        'backup' => entitlements.backup,
        'formula' => entitlements.customFormula,
        _ => entitlements.isPro,
      };

  bool allowsCalculator(String calcId) => entitlements.calculator(calcId);

  bool get canAddSite => entitlements.canAddSite(liveSiteCount);

  // =========================================================================
  // sites
  // =========================================================================

  Future<void> refreshSites({bool silent = false}) async {
    if (!signedIn) return;
    if (!silent) {
      sitesLoading = true;
      notifyListeners();
    }
    // try/finally for the flag, because the three reads below can throw and
    // `sitesLoading` left true is a spinner that never stops on the app's main
    // screen. The exception is still allowed out — the caller decides whether an
    // empty list is worth a message — but the screen it lands on is a screen a
    // person can pull down to refresh rather than one that has hung.
    try {
      final list = await sitesRepo.list();
      final totals = await sitesRepo.totalsBySite();
      final trend = await sitesRepo.expenseTrend(days: spendWindowDays);
      _sites = list;
      _totals = totals;
      spendSeries = trend;
      var g = const SiteTotals();
      for (final s in list) {
        g = g + (totals[s.id] ?? const SiteTotals());
      }
      grandTotal = g;
    } finally {
      sitesLoading = false;
      notifyListeners();
    }
  }

  void setQuery(String q) {
    if (q == query) return;
    query = q;
    notifyListeners();
  }

  void setStatusFilter(String s) {
    if (s == statusFilter) return;
    statusFilter = s;
    notifyListeners();
  }

  Future<({Site? site, String? error})> createSite(Site draft) async {
    if (!canAddSite) {
      return (site: null, error: Entitlements.lockedCopy['site']);
    }
    if (draft.name.trim().isEmpty) return (site: null, error: 'Give the site a name.');
    final created = await sitesRepo.create(draft);
    await refreshSites(silent: true);
    return (site: created, error: null);
  }

  Future<void> updateSite(Site s) async {
    await sitesRepo.update(s);
    await refreshSites(silent: true);
  }

  Future<void> setSiteStatus(String id, String status) async {
    await sitesRepo.setStatus(id, status);
    await refreshSites(silent: true);
  }

  Future<void> togglePin(Site s) async {
    await sitesRepo.togglePin(s.id, !s.pinned);
    await refreshSites(silent: true);
  }

  Future<void> deleteSite(String id) async {
    await sitesRepo.delete(id);
    await refreshSites(silent: true);
    await refreshRates();
  }

  Future<void> restoreSite(String id) async {
    await sitesRepo.restore(id);
    await refreshSites(silent: true);
    await refreshRates();
  }

  /// The recycle bin's "Erase forever". Goes through here rather than straight to
  /// the repo because a purge takes the site's alerts with it, and the unread
  /// badge is cached on this object — leave it stale and the bell keeps counting
  /// an alert that can no longer be opened.
  Future<void> purgeSite(String id) async {
    await sitesRepo.purge(id);
    await refreshSites(silent: true);
    await refreshRates();
    await refreshAlerts();
  }

  /// Called by day/entry editors after any write. Refreshes the rollups the
  /// home grid shows without rebuilding the whole list from scratch.
  Future<void> siteChanged(String siteId) async {
    await sitesRepo.refreshProgress(siteId);
    await refreshSites(silent: true);
  }

  // =========================================================================
  // agreed work rates
  // =========================================================================

  Future<void> refreshRates() async {
    if (!signedIn) return;
    final all = await ratesRepo.list();
    // A rate pinned to a site that has been deleted is hidden rather than
    // removed: sites are soft-deleted, so restoring the site brings its agreed
    // rates back with it instead of leaving the user to retype them.
    final live = _sites.map((s) => s.id).toSet();
    _rates = all.where((r) => r.siteId == null || live.contains(r.siteId)).toList();
    _paidByRate = await ratesRepo.paidByRate();
    notifyListeners();
  }

  /// Saves a rate and refreshes the cache. Validation lives here rather than in
  /// the form so a rate written from anywhere gets the same checks.
  Future<({WorkRate? rate, String? error})> saveRate(WorkRate draft) async {
    if (draft.partyName.trim().isEmpty) {
      return (rate: null, error: 'Enter the contractor or party name.');
    }
    if (draft.partyName.trim().length > 80) {
      return (rate: null, error: 'That name is too long.');
    }
    if (!RateUnit.valid(draft.unit)) {
      return (rate: null, error: 'Pick a unit for the rate.');
    }
    if (draft.ratePaise <= 0) {
      return (rate: null, error: 'Enter the agreed rate.');
    }
    if (draft.ratePaise > 99999999999) {
      return (rate: null, error: 'That rate is out of range.');
    }
    if (draft.qty < 0 || draft.qty > 99999999) {
      return (rate: null, error: 'Check the quantity.');
    }
    if (draft.days < 0 || draft.days > 36500) {
      return (rate: null, error: 'Check the number of days.');
    }
    final saved = await ratesRepo.save(draft.copyWith(partyName: draft.partyName.trim()));
    await refreshRates();
    return (rate: saved, error: null);
  }

  Future<void> deleteRate(String id) async {
    await ratesRepo.softDelete(id);
    await refreshRates();
  }

  Future<void> setRateActive(String id, bool active) async {
    await ratesRepo.setActive(id, active);
    await refreshRates();
  }

  /// Records money handed to a contractor against an agreed rate.
  ///
  /// This is what turns a rate from a note into money. The payment is written as
  /// an ordinary `contractor` day entry, so the day rollup, the site total, the
  /// dashboard and every report pick it up through the same path as labour or
  /// cement — there is deliberately no separate contractor total that could
  /// disagree with the ledger.
  ///
  /// `paidPaise` is set equal to the amount because this row records money that
  /// has already left; leaving it at zero would show the payment again under
  /// "recorded but not paid out".
  Future<({String? error, DayEntry? entry, int dayNumber})> payAgainstRate({
    required WorkRate rate,
    required String siteId,
    required int amountPaise,
    required int dateKey,
    String? category,
    String? remark,
  }) async {
    if (siteId.isEmpty) {
      return (error: 'Open the site first — a payment has to belong to one.', entry: null, dayNumber: 0);
    }
    if (amountPaise <= 0) {
      return (error: 'Enter the amount paid.', entry: null, dayNumber: 0);
    }
    if (amountPaise > 99999999999999) {
      return (error: 'That amount is out of range.', entry: null, dayNumber: 0);
    }
    if ((remark ?? '').length > 500) {
      return (error: 'That note is too long.', entry: null, dayNumber: 0);
    }
    // A payment lands on the day it was made, creating that day if the site has
    // no record for it yet — otherwise back-dating a payment would be impossible
    // on any day the user had not already opened.
    final day = await daysRepo.addDay(siteId, dateKey: dateKey);
    if (day.locked) {
      return (
        error: 'Day ${day.dayNumber} is locked. Unlock it to record this payment.',
        entry: null,
        dayNumber: day.dayNumber,
      );
    }
    final entry = await daysRepo.addEntry(DayEntry(
      id: '',
      siteDayId: day.id,
      siteId: siteId,
      date: day.date,
      kind: EntryKind.contractor,
      category: (category ?? '').trim().isEmpty ? 'Running payment' : category!.trim(),
      title: rate.work.isEmpty ? rate.partyName : '${rate.partyName} — ${rate.work}',
      qty: 1,
      unit: 'lump',
      ratePaise: amountPaise,
      amountPaise: amountPaise,
      paidPaise: amountPaise,
      vendor: rate.partyName,
      remark: (remark ?? '').trim().isEmpty ? null : remark!.trim(),
      workRateId: rate.id,
      createdAt: 0,
      updatedAt: 0,
    ));
    await siteChanged(siteId);
    await refreshRates();
    return (error: null, entry: entry, dayNumber: day.dayNumber);
  }

  // =========================================================================
  // alerts
  // =========================================================================

  Future<void> refreshAlerts() async {
    if (!signedIn) return;
    unreadAlerts = await alertsRepo.unreadCount();
    notifyListeners();
  }

  /// Runs the rule engine, then refreshes the badge. Cheap enough to call on
  /// resume and after a day is saved.
  Future<int> runAlertRules() async {
    if (!signedIn || !entitlements.alerts) return 0;
    final raised = await AlertEngine(
      sites: sitesRepo,
      days: daysRepo,
      alerts: alertsRepo,
      settings: settings,
    ).run();
    await refreshAlerts();
    return raised;
  }

  Future<void> markAlertRead(String id) async {
    await alertsRepo.markRead(id);
    await refreshAlerts();
  }

  Future<void> markAllAlertsRead() async {
    await alertsRepo.markAllRead();
    await refreshAlerts();
  }

  Future<void> resolveAlert(String id) async {
    await alertsRepo.resolve(id);
    await refreshAlerts();
  }

  // =========================================================================
  // dashboard helpers
  // =========================================================================

  /// Today's spend across every site — the number on the home header.
  Future<int> todaySpend() => sitesRepo.expenseOn(todayKey());

  Future<List<({int date, int paise})>> spendTrend({String? siteId, int days = 14}) =>
      sitesRepo.expenseTrend(siteId: siteId, days: days);
}
