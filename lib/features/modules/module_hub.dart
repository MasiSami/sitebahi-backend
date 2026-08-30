/// The site's "everything else" drawer.
///
/// Days hold the money. These modules hold the things the money was spent on —
/// the crew, the stock, the machines, the measured work, the bills raised against
/// it and the problems in the way. They all hang off one site, so they all live
/// behind one door instead of six more icons on the site screen.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/master_repo.dart';
import '../../ui/widgets.dart';

/// One module: what it is called, where it goes, and what unlocks it.
class ModuleDef {
  final String route;
  final String title;
  final String blurb;
  final IconData icon;

  /// Entitlement key, or null when the module is free.
  final String? gate;

  const ModuleDef({
    required this.route,
    required this.title,
    required this.blurb,
    required this.icon,
    this.gate,
  });

  static const all = <ModuleDef>[
    ModuleDef(
      route: Routes.labour,
      title: 'Labour & Attendance',
      blurb: 'Named workers, daily rates, who was present, what they have earned and been paid',
      icon: Icons.groups_2_rounded,
    ),
    ModuleDef(
      route: Routes.materials,
      title: 'Materials & Stock',
      blurb: 'What is on site, what came in, what went out, and what is running low',
      icon: Icons.inventory_2_rounded,
      gate: 'inventory',
    ),
    ModuleDef(
      route: Routes.machinery,
      title: 'Machinery & Fuel',
      blurb: 'Owned and hired machines, running hours, fuel burnt and what it cost',
      icon: Icons.agriculture_rounded,
    ),
    ModuleDef(
      route: Routes.workItems,
      title: 'Work Items & Progress',
      blurb: 'The BOQ: quantity planned against quantity done, weighted by value',
      icon: Icons.checklist_rounded,
    ),
    ModuleDef(
      route: Routes.measurements,
      title: 'Measurement Book',
      blurb: 'Nos × L × B × H with deductions — the arithmetic behind every claim',
      icon: Icons.straighten_rounded,
      gate: 'measurements',
    ),
    ModuleDef(
      route: Routes.billing,
      title: 'RA Bills',
      blurb: 'Running account bills with retention, deductions and tax',
      icon: Icons.receipt_long_rounded,
      gate: 'billing',
    ),
    ModuleDef(
      route: Routes.payments,
      title: 'Payments',
      blurb: 'Money received from the client and paid out to parties',
      icon: Icons.account_balance_wallet_rounded,
      gate: 'billing',
    ),
    ModuleDef(
      route: Routes.issues,
      title: 'Issues & Tasks',
      blurb: 'What is blocking work, who owns it, and when it is due',
      icon: Icons.flag_rounded,
    ),
    ModuleDef(
      route: Routes.documents,
      title: 'Photos & Documents',
      blurb: 'Site photos, vendor bills, drawings and the contract — kept inside the app',
      icon: Icons.photo_library_rounded,
      gate: 'documents',
    ),
  ];
}

class ModuleHubPage extends StatefulWidget {
  final String siteId;
  const ModuleHubPage({super.key, required this.siteId});

  @override
  State<ModuleHubPage> createState() => _ModuleHubPageState();
}

class _ModuleHubPageState extends State<ModuleHubPage> {
  static const _labour = LabourRepo();
  static const _materials = MaterialRepo();
  static const _machines = MachineRepo();
  static const _work = WorkItemRepo();
  static const _measure = MeasurementRepo();
  static const _billing = BillingRepo();
  static const _issues = IssueRepo();
  static const _docs = DocumentRepo();

  /// route -> the one number worth showing on the tile
  Map<String, String> _counts = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.siteId;
    final crew = await _labour.list(siteId: id, activeOnly: true);
    final stock = await _materials.list(siteId: id);
    final low = stock.where((m) => m.lowStock).length;
    final machines = await _machines.list(siteId: id);
    final items = await _work.list(id);
    final progress = await _work.progress(id);
    final mb = await _measure.list(id, limit: 1000);
    final bills = await _billing.bills(id);
    final money = await _billing.summary(id);
    final pays = await _billing.payments(id);
    final open = await _issues.list(siteId: id, openOnly: true);
    final docs = await _docs.list(siteId: id);

    if (!mounted) return;
    setState(() {
      _loading = false;
      _counts = {
        Routes.labour: crew.isEmpty ? 'No workers yet' : '${crew.length} on the roll',
        Routes.materials: stock.isEmpty
            ? 'Nothing listed yet'
            : '${stock.length} items${low > 0 ? ' • $low low on stock' : ''}',
        Routes.machinery: machines.isEmpty ? 'No machines yet' : '${machines.length} machines',
        Routes.workItems: items.isEmpty ? 'No BOQ yet' : '${items.length} items • ${Fmt.pct(progress.percent)} done',
        Routes.measurements: mb.isEmpty ? 'No entries yet' : '${mb.length} entries',
        Routes.billing: bills.isEmpty
            ? 'No bills raised'
            : '${bills.length} bills • ${Fmt.moneyShort(money.outstanding)} outstanding',
        Routes.payments: pays.isEmpty ? 'Nothing recorded' : '${pays.length} entries',
        Routes.issues: open.isEmpty ? 'Nothing open' : '${open.length} open',
        Routes.documents: docs.isEmpty ? 'Nothing attached' : '${docs.length} attachments',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final site = app.siteById(widget.siteId);

    if (site == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Site records')),
        body: const EmptyState(
          icon: Icons.link_off_rounded,
          title: 'Site not found',
          message: 'It may have been deleted. Check Settings ▸ Recycle bin.',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Site records'),
            Text(site.name,
                style: Theme.of(context).textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
      body: RefreshWrap(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            PageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final m in ModuleDef.all)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _ModuleTile(
                        def: m,
                        note: _loading ? '' : (_counts[m.route] ?? ''),
                        locked: m.gate != null && !app.allows(m.gate!),
                        onTap: () async {
                          if (m.gate != null && !app.allows(m.gate!)) {
                            showSnack(
                              context,
                              Entitlements.lockedCopy[m.gate!] ?? 'This is a Pro feature.',
                              action: SnackBarAction(
                                label: 'See plans',
                                onPressed: () => Navigator.pushNamed(context, Routes.plans),
                              ),
                            );
                            return;
                          }
                          await Navigator.pushNamed(context, m.route, arguments: widget.siteId);
                          await _load();
                        },
                      ),
                    ),
                  Gap.m,
                  Text(
                    'These records feed the reports. A worker added here shows up in the '
                    'Labour report; a measurement here backs the quantity on an RA bill.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModuleTile extends StatelessWidget {
  final ModuleDef def;
  final String note;
  final bool locked;
  final VoidCallback onTap;
  const _ModuleTile({required this.def, required this.note, required this.locked, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: locked ? th.colorScheme.surfaceContainerHighest : Tint.primary(context),
              borderRadius: R.rInput,
            ),
            child: Icon(def.icon, size: 20, color: locked ? Tint.muted(context) : Tint.onPrimary(context)),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(def.title, style: th.textTheme.titleSmall)),
                    if (locked) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.lock_rounded, size: 12, color: Tint.muted(context)),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  locked ? 'Pro feature' : (note.isEmpty ? def.blurb : note),
                  style: th.textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 18, color: Tint.faint(context)),
        ],
      ),
    );
  }
}
