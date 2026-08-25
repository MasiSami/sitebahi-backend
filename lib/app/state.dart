/// SITEBAHI application state.
///
/// One [AppState] holds the things every screen needs: who is signed in, what
/// the plan allows, the site list with its money rollups, and the alert badge.
/// Detail screens talk to the repos directly and then call the matching
/// `refresh*` here, so there is exactly one cache and it can never go stale
/// behind a screen's back.
library;

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../data/account_repo.dart';
import '../data/master_repo.dart';
import '../data/site_repo.dart';
import '../services/alerts.dart';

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

  // ---- boot ---------------------------------------------------------------
  BootStage stage = BootStage.cold;
  String? bootError;

  // ---- identity -----------------------------------------------------------
  UserAccount? user;
  Subscription? subscription;
  Entitlements entitlements = const Entitlements.free();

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
      await _loadIdentity();
      if (signedIn) {
        await refreshSites();
        await refreshAlerts();
      }
      stage = BootStage.ready;
    } catch (e) {
      bootError = e.toString();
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
      entitlements = const Entitlements.free();
      return;
    }
    subscription = await accounts.ensureSubscription(u.id);
    entitlements = await accounts.entitlements(u.id);
  }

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

  Future<AuthResult> signInWithPhone({required String phone, required String otp, String name = ''}) async {
    if (!AccountRepo.validPhone(phone)) return const AuthResult.fail(AuthFailure.invalidPhone);
    final expected = AccountRepo.demoOtpFor(phone);
    if (otp.trim() != expected) return const AuthResult.fail(AuthFailure.invalidOtp, 'Wrong OTP. Try again.');
    final r = await accounts.upsertUser(phone: phone, name: name, provider: 'phone');
    if (r.ok) await _afterSignIn();
    return r;
  }

  Future<AuthResult> signInWithGoogle({required String email, String name = '', String? avatarPath}) async {
    final r = await accounts.upsertUser(email: email, name: name, provider: 'google', avatarPath: avatarPath);
    if (r.ok) await _afterSignIn();
    return r;
  }

  Future<void> _afterSignIn() async {
    await _loadIdentity();
    await refreshSites();
    await refreshAlerts();
    notifyListeners();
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
    entitlements = const Entitlements.free();
    _sites = const [];
    _totals = const {};
    grandTotal = const SiteTotals();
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
    final list = await sitesRepo.list();
    final totals = await sitesRepo.totalsBySite();
    _sites = list;
    _totals = totals;
    var g = const SiteTotals();
    for (final s in list) {
      g = g + (totals[s.id] ?? const SiteTotals());
    }
    grandTotal = g;
    sitesLoading = false;
    notifyListeners();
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
  }

  Future<void> restoreSite(String id) async {
    await sitesRepo.restore(id);
    await refreshSites(silent: true);
  }

  /// Called by day/entry editors after any write. Refreshes the rollups the
  /// home grid shows without rebuilding the whole list from scratch.
  Future<void> siteChanged(String siteId) async {
    await sitesRepo.refreshProgress(siteId);
    await refreshSites(silent: true);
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
