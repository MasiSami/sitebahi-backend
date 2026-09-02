/// Alerts — the one place the app speaks up on its own.
///
/// Nothing here is typed by hand. Every row was raised by the rule engine
/// ([AlertEngine]) from the ledger itself: a site running past its date, a day
/// that cost far more than the site's average, an outstanding payment, stock
/// under its reorder level. Reading a row marks it read; resolving it says "I
/// have dealt with this" and takes it out of the badge for good.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key});

  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  bool _loading = true;
  bool _showResolved = false;
  List<AppAlert> _alerts = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final app = context.read<AppState>();
    // try/finally for the flag. This page shows a full-screen LoadingState and
    // has no pull-to-refresh, so `_loading` left true by a throw is a spinner
    // that never stops with nothing on the screen but the back button — and
    // `runAlertRules` walks the whole ledger, which is the most likely thing here
    // to meet a row it cannot read.
    try {
      // Re-run the rules on open so the list reflects the ledger as it is now,
      // then read the feed back.
      await app.runAlertRules();
      final list = await app.alertsRepo.feed(includeResolved: _showResolved, limit: 200);
      if (!mounted) return;
      setState(() => _alerts = list);
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Could not load the alerts just now. Go back and open '
            'this again.', error: true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markAllRead() async {
    await context.read<AppState>().markAllAlertsRead();
    await _load();
  }

  Future<void> _resolve(AppAlert a) async {
    await context.read<AppState>().resolveAlert(a.id);
    await _load();
  }

  Future<void> _open(AppAlert a) async {
    final app = context.read<AppState>();
    if (!a.read) await app.markAlertRead(a.id);
    if (!mounted) return;
    if (a.siteId != null && app.siteById(a.siteId!) != null) {
      await Navigator.pushNamed(context, Routes.siteDetail, arguments: a.siteId);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final unread = _alerts.where((a) => !a.read && !a.resolved).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerts'),
        actions: [
          IconButton(
            tooltip: _showResolved ? 'Hide resolved' : 'Show resolved',
            onPressed: () async {
              setState(() => _showResolved = !_showResolved);
              await _load();
            },
            icon: Icon(_showResolved ? Icons.visibility_off_outlined : Icons.history_rounded),
          ),
          if (unread > 0)
            TextButton(onPressed: _markAllRead, child: const Text('Mark all read')),
        ],
      ),
      body: !app.entitlements.alerts
          ? _LockedAlerts(app: app)
          : _loading
              ? const LoadingState(message: 'Checking every site…')
              : _alerts.isEmpty
                  ? const EmptyState(
                      icon: Icons.notifications_none_rounded,
                      title: 'Nothing needs attention',
                      message: 'When a site runs late, a day costs far more than usual, '
                          'a payment is overdue or stock runs low, it shows up here.',
                    )
                  : RefreshWrap(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
                        children: [
                          PageBody(
                            maxWidth: 820,
                            padding: EdgeInsets.zero,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final a in _alerts) ...[
                                  _AlertCard(alert: a, onOpen: () => _open(a), onResolve: () => _resolve(a)),
                                  Gap.s,
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
    );
  }
}

class _AlertCard extends StatelessWidget {
  final AppAlert alert;
  final VoidCallback onOpen;
  final VoidCallback onResolve;
  const _AlertCard({required this.alert, required this.onOpen, required this.onResolve});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final (color, tint, icon) = _look(context, alert);
    final resolved = alert.resolved;

    return Opacity(
      opacity: resolved ? 0.6 : 1,
      child: SbCard(
        onTap: onOpen,
        borderColor: alert.read || resolved ? null : color.withValues(alpha: .4),
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: tint, borderRadius: R.rInput),
              child: Icon(icon, size: 20, color: Tint.inkOf(context, color)),
            ),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(alert.title,
                            style: th.textTheme.titleSmall?.copyWith(
                                fontWeight: alert.read ? FontWeight.w500 : FontWeight.w700)),
                      ),
                      if (!alert.read && !resolved)
                        Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.only(left: 6, top: 4),
                          decoration: const BoxDecoration(color: AppColor.primary, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                  if (alert.body.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(alert.body, style: th.textTheme.bodyMedium?.copyWith(color: Tint.body(context))),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(Fmt.ago(alert.createdAt), style: th.textTheme.labelSmall),
                      const Spacer(),
                      if (resolved)
                        const TagChip('Resolved', icon: Icons.check_circle_outline_rounded, color: AppColor.success)
                      else
                        TextButton.icon(
                          onPressed: onResolve,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 16),
                          label: const Text('Resolve'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  (Color, Color, IconData) _look(BuildContext context, AppAlert a) {
    if (a.severity == 'critical') return (AppColor.danger, Tint.danger(context), _typeIcon(a.type));
    if (a.severity == 'warning') return (AppColor.warning, Tint.warning(context), _typeIcon(a.type));
    return (AppColor.info, Tint.info(context), _typeIcon(a.type));
  }

  IconData _typeIcon(String type) => switch (type) {
        AlertType.delayedSite => Icons.schedule_rounded,
        AlertType.criticalSite => Icons.error_outline_rounded,
        AlertType.abnormalExpense => Icons.trending_up_rounded,
        AlertType.outstanding => Icons.account_balance_wallet_outlined,
        AlertType.lowStock => Icons.inventory_2_outlined,
        AlertType.taskDeadline => Icons.event_busy_outlined,
        _ => Icons.notifications_none_rounded,
      };
}

class _LockedAlerts extends StatelessWidget {
  final AppState app;
  const _LockedAlerts({required this.app});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: PageBody(
        maxWidth: 480,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.notifications_active_outlined, size: 56, color: Tint.faint(context)),
            Gap.l,
            Text('Alerts are a Pro feature', style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            Gap.s,
            Text(
              'Pro watches every site for you — delays, runaway spend, overdue '
              'payments and low stock — and tells you before they become a problem.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            Gap.l,
            FilledButton.icon(
              onPressed: () => Navigator.pushNamed(context, Routes.plans),
              icon: const Icon(Icons.workspace_premium_outlined, size: 18),
              label: const Text('See Pro'),
            ),
          ],
        ),
      ),
    );
  }
}
