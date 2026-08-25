/// SITEBAHI alert rules.
///
/// Six rules, one pass, no background service. Every alert carries a
/// `dedupeKey` so running the engine ten times a day cannot stack ten copies of
/// the same warning; when the underlying condition clears, the unread alert is
/// retracted instead of lingering.
library;

import '../core/config.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../data/account_repo.dart';
import '../data/master_repo.dart';
import '../data/site_repo.dart';

class AlertEngine {
  final SiteRepo sites;
  final DayRepo days;
  final AlertRepo alerts;
  final SettingsRepo settings;
  final MaterialRepo materials;
  final IssueRepo issues;

  const AlertEngine({
    required this.sites,
    required this.days,
    required this.alerts,
    required this.settings,
    this.materials = const MaterialRepo(),
    this.issues = const IssueRepo(),
  });

  /// Runs every rule. Returns how many new alerts were raised.
  Future<int> run() async {
    final now = DateTime.now();
    final today = dayKey(now);
    final graceDays = await settings.getInt(SKey.delayGraceDays, AppConfig.delayGraceDays);
    final multiplier = await settings.getDouble(SKey.abnormalMultiplier, AppConfig.abnormalExpenseMultiplier);
    final lowStockOn = await settings.getBool(SKey.lowStockAlerts, true);

    final siteList = await sites.list();
    final totalsMap = await sites.totalsBySite();

    var raised = 0;
    for (final s in siteList) {
      final t = totalsMap[s.id] ?? const SiteTotals();
      raised += await _delayedSite(s, today, graceDays);
      raised += await _criticalSite(s, t);
      raised += await _abnormalExpense(s, multiplier);
      raised += await _outstanding(s, t);
    }
    if (lowStockOn) raised += await _lowStock();
    raised += await _taskDeadlines(today);
    return raised;
  }

  // -------------------------------------------------------------------------

  Future<int> _raise({
    required String type,
    required String dedupeKey,
    required String title,
    required String body,
    String severity = 'warning',
    String? siteId,
  }) async {
    await alerts.raise(AppAlert(
      id: newId(),
      type: type,
      siteId: siteId,
      title: title,
      body: body,
      severity: severity,
      dedupeKey: dedupeKey,
      createdAt: nowMs(),
    ));
    return 1;
  }

  /// Rule 1 — the planned end date has passed (plus a grace window) and the
  /// site is neither completed nor already marked delayed.
  Future<int> _delayedSite(Site s, int today, int graceDays) async {
    final end = s.endDate;
    final key = 'delay:${s.id}';
    if (end == null || s.status == SiteStatus.completed) {
      await alerts.retract(key);
      return 0;
    }
    final overdueDays = ((today - end) / 86400000).floor();
    if (overdueDays <= graceDays) {
      await alerts.retract(key);
      return 0;
    }
    return _raise(
      type: AlertType.delayedSite,
      dedupeKey: key,
      siteId: s.id,
      title: '${s.name} is running late',
      body: 'Planned completion was ${Fmt.date(end)} — $overdueDays days ago. '
          'Update the end date or mark the site completed.',
    );
  }

  /// Rule 2 — spend has crossed the contract value or the budget. This is the
  /// one that costs real money, so it is critical.
  Future<int> _criticalSite(Site s, SiteTotals t) async {
    final key = 'critical:${s.id}';
    final ceiling = s.projectValuePaise > 0
        ? s.projectValuePaise
        : (s.budgetPaise > 0 ? s.budgetPaise : 0);
    if (ceiling <= 0 || t.investedPaise <= ceiling) {
      await alerts.retract(key);
      return 0;
    }
    final over = t.investedPaise - ceiling;
    final label = s.projectValuePaise > 0 ? 'contract value' : 'budget';
    return _raise(
      type: AlertType.criticalSite,
      dedupeKey: key,
      siteId: s.id,
      severity: 'critical',
      title: '${s.name} has crossed its $label',
      body: 'Spent ${Fmt.money(t.investedPaise)} against a $label of ${Fmt.money(ceiling)} — '
          'over by ${Fmt.money(over)}.',
    );
  }

  /// Rule 3 — a single day's expense is far above this site's own average.
  /// Compares against the site's history, not a fixed rupee figure, so a large
  /// site does not scream on every slab pour.
  Future<int> _abnormalExpense(Site s, double multiplier) async {
    final list = await days.days(s.id, ascending: false);
    final spent = list.where((d) => d.expensePaise > 0).toList();
    if (spent.length < 4) return 0; // not enough history to judge

    final total = spent.fold<int>(0, (a, d) => a + d.expensePaise);
    final avg = total / spent.length;
    if (avg <= 0) return 0;

    var raised = 0;
    // Only the most recent few days are worth flagging; older ones are history.
    for (final d in spent.take(5)) {
      final key = 'abnormal:${d.id}';
      if (d.expensePaise <= avg * multiplier) {
        await alerts.retract(key);
        continue;
      }
      raised += await _raise(
        type: AlertType.abnormalExpense,
        dedupeKey: key,
        siteId: s.id,
        title: 'Unusual spend on Day ${d.dayNumber} at ${s.name}',
        body: '${Fmt.money(d.expensePaise)} on ${Fmt.date(d.date)} against a site average of '
            '${Fmt.money(avg.round())} — ${(d.expensePaise / avg).toStringAsFixed(1)}× the norm.',
      );
    }
    return raised;
  }

  /// Rule 4 — money billed to the client that has not arrived, or wages
  /// recorded but not yet paid out.
  Future<int> _outstanding(Site s, SiteTotals t) async {
    var raised = 0;

    final clientKey = 'outstanding:${s.id}';
    if (t.projectValuePaise > 0 && t.outstandingPaise > 0 && t.investedPaise > 0) {
      // Flag only once the site has genuinely delivered value: spend has passed
      // what has been received.
      if (t.investedPaise > t.receivedPaise) {
        raised += await _raise(
          type: AlertType.outstanding,
          dedupeKey: clientKey,
          siteId: s.id,
          title: '${Fmt.moneyShort(t.investedPaise - t.receivedPaise)} of your money is stuck in ${s.name}',
          body: 'Spent ${Fmt.money(t.investedPaise)}, received ${Fmt.money(t.receivedPaise)}. '
              'Outstanding against the contract: ${Fmt.money(t.outstandingPaise)}.',
        );
      } else {
        await alerts.retract(clientKey);
      }
    } else {
      await alerts.retract(clientKey);
    }

    final unpaidKey = 'unpaid:${s.id}';
    if (t.unpaidPaise > 0) {
      raised += await _raise(
        type: AlertType.outstanding,
        dedupeKey: unpaidKey,
        siteId: s.id,
        severity: 'info',
        title: 'Unpaid dues at ${s.name}',
        body: '${Fmt.money(t.unpaidPaise)} is recorded but not yet paid out to workers or vendors.',
      );
    } else {
      await alerts.retract(unpaidKey);
    }
    return raised;
  }

  /// Rule 5 — stock at or below the minimum level.
  Future<int> _lowStock() async {
    final low = await materials.list(lowStockOnly: true);
    var raised = 0;
    for (final m in low) {
      raised += await _raise(
        type: AlertType.lowStock,
        dedupeKey: 'lowstock:${m.id}',
        siteId: m.siteId,
        severity: 'info',
        title: '${m.name} is running out',
        body: 'Stock ${Fmt.qty(m.stockQty)} ${m.unit} against a minimum of ${Fmt.qty(m.minQty)} ${m.unit}. '
            'Reorder before work stops.',
      );
    }
    return raised;
  }

  /// Rule 6 — tasks due within two days, or already overdue.
  Future<int> _taskDeadlines(int today) async {
    final open = await issues.list(openOnly: true);
    var raised = 0;
    for (final i in open) {
      final due = i.dueDate;
      final key = 'task:${i.id}';
      if (due == null) continue;
      final daysLeft = ((due - today) / 86400000).round();
      if (daysLeft > 2) {
        await alerts.retract(key);
        continue;
      }
      final overdue = daysLeft < 0;
      raised += await _raise(
        type: AlertType.taskDeadline,
        dedupeKey: key,
        siteId: i.siteId,
        severity: overdue ? 'critical' : 'warning',
        title: overdue ? 'Overdue: ${i.title}' : 'Due soon: ${i.title}',
        body: overdue
            ? 'Was due ${Fmt.date(due)} — ${-daysLeft} days ago.'
            : daysLeft == 0
                ? 'Due today, ${Fmt.date(due)}.'
                : 'Due in $daysLeft day(s), on ${Fmt.date(due)}.',
      );
    }
    return raised;
  }
}
