/// Reports & export.
///
/// The hub for all fourteen reports. It does three things and tries to do them
/// without ceremony: pick a scope (one site or several), pick a period, then
/// build the report — as a quick on-screen preview, a PDF, an Excel file, or
/// both at once.
///
/// The preview matters more than it looks. Building a 300-row report and only
/// then discovering it is empty because the date filter excluded everything is
/// the single most annoying thing an export screen can do, so the preview shows
/// the headline figures and the row count of every table before a file is
/// written.
///
/// Historical export sits at the bottom: site-only figures for whole years or
/// arbitrary ranges, several periods side by side in one spreadsheet.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../services/exporter.dart';
import '../../services/report_builder.dart';
import '../../services/report_doc.dart';
import '../../ui/widgets.dart';

/// Named date windows offered above the report list.
enum ReportRange { all, thisMonth, lastMonth, last30, thisFy, custom }

String _rangeLabel(ReportRange r) => switch (r) {
      ReportRange.all => 'All time',
      ReportRange.thisMonth => 'This month',
      ReportRange.lastMonth => 'Last month',
      ReportRange.last30 => 'Last 30 days',
      ReportRange.thisFy => 'This FY',
      ReportRange.custom => 'Custom',
    };

/// What the user chose from a report card's action sheet.
enum _Out { preview, pdf, excel, both }

class ReportsPage extends StatelessWidget {
  final String? siteId;
  const ReportsPage({super.key, this.siteId});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Reports'),
          actions: [
            IconButton(
              tooltip: 'Exports folder',
              onPressed: () async {
                final where = await Exporter.folder();
                final opened = await Exporter.reveal();
                if (!context.mounted || opened) return;
                showSnack(context, 'Exports are saved in $where');
              },
              icon: const Icon(Icons.folder_open_rounded),
            ),
          ],
        ),
        body: ReportsView(siteId: siteId),
      );
}

/// The body, shared by [ReportsPage] and the per-site report screen.
class ReportsView extends StatefulWidget {
  /// When set, every report is locked to this site and the scope picker hides.
  final String? siteId;

  /// Extra widgets pinned above the report list — the site snapshot card.
  final Widget? header;

  const ReportsView({super.key, this.siteId, this.header});

  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView> {
  // scope: null means every visible site
  String? _scope;
  ReportRange _range = ReportRange.all;
  int? _from;
  int? _to;

  ReportKind? _busy;
  List<File> _recent = const [];

  // historical export
  final Set<int> _years = {};
  bool _fy = true;
  final List<({String label, int from, int to})> _extra = [];

  @override
  void initState() {
    super.initState();
    _scope = widget.siteId;
    _loadRecent();
  }

  Future<void> _loadRecent() async {
    final files = await Exporter.recent(limit: 8);
    if (!mounted) return;
    setState(() => _recent = files);
  }

  // -------------------------------------------------------------------------
  // period
  // -------------------------------------------------------------------------

  /// The Indian financial year containing [now] starts on 1 April.
  static (int, int) _currentFy(DateTime now) {
    final start = now.month >= 4 ? now.year : now.year - 1;
    return ReportBuilder.financialYear(start);
  }

  void _applyRange(ReportRange r) {
    final now = DateTime.now();
    switch (r) {
      case ReportRange.all:
        _from = null;
        _to = null;
      case ReportRange.thisMonth:
        final w = ReportBuilder.monthWindow(now.year, now.month);
        _from = w.$1;
        _to = w.$2;
      case ReportRange.lastMonth:
        final prev = DateTime(now.year, now.month - 1, 1);
        final w = ReportBuilder.monthWindow(prev.year, prev.month);
        _from = w.$1;
        _to = w.$2;
      case ReportRange.last30:
        _from = dayKey(now.subtract(const Duration(days: 29)));
        _to = dayKey(now);
      case ReportRange.thisFy:
        final w = _currentFy(now);
        _from = w.$1;
        _to = w.$2;
      case ReportRange.custom:
        break;
    }
    setState(() => _range = r);
  }

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 2),
      helpText: 'Report period',
      initialDateRange: _from == null || _to == null
          ? null
          : DateTimeRange(
              start: DateTime.fromMillisecondsSinceEpoch(_from!),
              end: DateTime.fromMillisecondsSinceEpoch(_to!),
            ),
    );
    if (picked == null) return;
    setState(() {
      _range = ReportRange.custom;
      _from = dayKey(picked.start);
      _to = dayKey(picked.end);
    });
  }

  // -------------------------------------------------------------------------
  // scope
  // -------------------------------------------------------------------------

  List<Site> _sitesFor(AppState app) {
    final id = _scope;
    if (id == null) return app.allSites;
    final s = app.siteById(id);
    return s == null ? const [] : [s];
  }

  // -------------------------------------------------------------------------
  // run
  // -------------------------------------------------------------------------

  Future<void> _tap(ReportKind kind) async {
    final app = context.read<AppState>();
    if (!_gate(app, 'reports')) return;

    final out = await showActionSheet<_Out>(
      context,
      title: kind.label,
      actions: const [
        SheetAction(icon: Icons.visibility_outlined, label: 'Preview on screen', value: _Out.preview, note: 'Free — see the figures before exporting'),
        SheetAction(icon: Icons.picture_as_pdf_outlined, label: 'Export PDF', value: _Out.pdf),
        SheetAction(icon: Icons.table_chart_outlined, label: 'Export Excel', value: _Out.excel),
        SheetAction(icon: Icons.done_all_rounded, label: 'Export both', value: _Out.both),
      ],
    );
    if (out == null || !mounted) return;
    await _run(kind, out);
  }

  Future<void> _run(ReportKind kind, _Out out) async {
    final app = context.read<AppState>();
    if (out != _Out.preview && !_gate(app, 'export')) return;

    final sites = _sitesFor(app);
    if (sites.isEmpty) {
      showSnack(context, 'There is no site to report on yet.', error: true);
      return;
    }
    if (kind.needsSite && sites.length != 1) {
      showSnack(context, '${kind.label} covers one site at a time. Pick a site above.', error: true);
      return;
    }

    setState(() => _busy = kind);
    try {
      final doc = await const ReportBuilder().build(ReportRequest(
        kind: kind,
        sites: sites,
        fromDate: kind.ignoresDates ? null : _from,
        toDate: kind.ignoresDates ? null : _to,
        user: app.user,
      ));
      if (!mounted) return;
      if (out == _Out.preview) {
        await _showPreview(doc, kind);
        return;
      }
      await _deliver(doc, out);
    } on Object catch (e) {
      if (mounted) showSnack(context, friendlyError(e, 'Could not build that report'), error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _deliver(ReportDoc doc, _Out out) async {
    final res = switch (out) {
      _Out.pdf => await Exporter.share(doc, ExportFormat.pdf),
      _Out.excel => await Exporter.share(doc, ExportFormat.xlsx),
      _ => await Exporter.both(doc),
    };
    await _loadRecent();
    if (!mounted) return;
    showSnack(
      context,
      res.ok ? res.message : res.message,
      error: !res.ok,
      action: res.ok && res.file != null
          ? SnackBarAction(label: 'Send', onPressed: () => Exporter.send(res.file!, subject: doc.title))
          : null,
    );
  }

  bool _gate(AppState app, String key) {
    if (app.allows(key)) return true;
    _upgrade(Entitlements.lockedCopy[key] ?? 'That is a Pro feature.');
    return false;
  }

  void _upgrade(String message) {
    showSnack(
      context,
      message,
      action: SnackBarAction(
        label: 'See plans',
        onPressed: () => Navigator.pushNamed(context, Routes.plans),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // preview
  // -------------------------------------------------------------------------

  Future<void> _showPreview(ReportDoc doc, ReportKind kind) => showFormSheet<void>(
        context,
        title: doc.title,
        maxWidth: 640,
        builder: (c) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(doc.subtitle, style: Theme.of(c).textTheme.bodySmall),
            Gap.m,
            if (doc.figures.isNotEmpty)
              AutoGrid(
                minTileWidth: 150,
                spacing: 8,
                children: [
                  for (final f in doc.figures)
                    SbCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      color: f.emphasis ? Tint.primary(context) : null,
                      child: StatTile(
                        label: f.label,
                        value: _figureText(f),
                        valueSize: 16,
                        valueColor: f.emphasis ? Tint.onPrimary(context) : null,
                      ),
                    ),
                ],
              ),
            Gap.l,
            for (final t in doc.tables)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  t.isEmpty ? Icons.remove_circle_outline : Icons.table_rows_rounded,
                  size: 18,
                  color: t.isEmpty ? Tint.faint(context) : Tint.onSuccess(context),
                ),
                title: Text(t.title, style: Theme.of(c).textTheme.titleSmall),
                subtitle: Text(t.isEmpty
                    ? 'Nothing in this period'
                    : '${t.rows.length} row${t.rows.length == 1 ? '' : 's'} × ${t.columns.length} columns'),
              ),
            if (!doc.hasRows) ...[
              Gap.m,
              const EmptyState(
                compact: true,
                icon: Icons.filter_alt_off_rounded,
                title: 'Nothing to export',
                message: 'This report is empty for the chosen site and period. '
                    'Widen the date range and try again.',
              ),
            ],
            Gap.l,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: doc.hasRows
                        ? () {
                            Navigator.pop(c);
                            _run(kind, _Out.excel);
                          }
                        : null,
                    icon: const Icon(Icons.table_chart_outlined, size: 18),
                    label: const Text('Excel'),
                  ),
                ),
                Gap.s,
                Expanded(
                  child: FilledButton.icon(
                    onPressed: doc.hasRows
                        ? () {
                            Navigator.pop(c);
                            _run(kind, _Out.pdf);
                          }
                        : null,
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                    label: const Text('PDF'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  static String _figureText(ReportFigure f) {
    final v = f.value;
    return switch (f.type) {
      Cell.money => Fmt.moneyShort(v is num ? v.round() : 0),
      Cell.qty => Fmt.qty(v is num ? v.toDouble() : 0),
      Cell.percent => Fmt.pct(v is num ? v.toDouble() : 0),
      Cell.count => v is num ? '${v.round()}' : '$v',
      _ => '$v',
    };
  }

  // -------------------------------------------------------------------------
  // historical
  // -------------------------------------------------------------------------

  List<({String label, int from, int to})> _periods() {
    final out = <({String label, int from, int to})>[];
    final sorted = _years.toList()..sort();
    for (final y in sorted) {
      if (_fy) {
        final w = ReportBuilder.financialYear(y);
        out.add((label: 'FY $y–${(y + 1) % 100}', from: w.$1, to: w.$2));
      } else {
        final w = ReportBuilder.calendarYear(y);
        out.add((label: '$y', from: w.$1, to: w.$2));
      }
    }
    out.addAll(_extra);
    return out;
  }

  Future<void> _addMonths() async {
    final now = DateTime.now();
    final year = await showActionSheet<int>(
      context,
      title: 'Month-by-month for which year?',
      actions: [
        for (var y = now.year; y >= now.year - 6; y--)
          SheetAction(icon: Icons.calendar_month_rounded, label: '$y', value: y),
      ],
    );
    if (year == null) return;
    setState(() {
      final last = year == now.year ? now.month : 12;
      for (var m = 1; m <= last; m++) {
        final w = ReportBuilder.monthWindow(year, m);
        final label = '${Fmt.month(w.$1)} $year';
        if (_extra.any((e) => e.label == label)) continue;
        _extra.add((label: label, from: w.$1, to: w.$2));
      }
    });
  }

  Future<void> _addRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 12),
      lastDate: DateTime(now.year + 2),
      helpText: 'Add a period',
    );
    if (picked == null) return;
    final from = dayKey(picked.start);
    final to = dayKey(picked.end);
    final label = '${Fmt.dateShort(from)} – ${Fmt.dateShort(to)}';
    setState(() {
      if (!_extra.any((e) => e.label == label)) _extra.add((label: label, from: from, to: to));
    });
  }

  Future<void> _runHistory(ExportFormat format) async {
    final app = context.read<AppState>();
    if (!_gate(app, 'reports') || !_gate(app, 'export')) return;

    final periods = _periods();
    if (periods.isEmpty) {
      showSnack(context, 'Pick at least one year or period first.', error: true);
      return;
    }
    final sites = _sitesFor(app);
    if (sites.isEmpty) {
      showSnack(context, 'There is no site to report on yet.', error: true);
      return;
    }

    setState(() => _busy = ReportKind.site);
    try {
      final doc = await const ReportBuilder().history(sites: sites, periods: periods, user: app.user);
      if (!mounted) return;
      final res = await Exporter.share(doc, format);
      await _loadRecent();
      if (!mounted) return;
      showSnack(context, res.message, error: !res.ok);
    } on Object catch (e) {
      if (mounted) showSnack(context, friendlyError(e, 'History export failed'), error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  // -------------------------------------------------------------------------
  // build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final th = Theme.of(context);
    final pro = app.allows('reports');
    final sites = _sitesFor(app);

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        PageBody(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.header != null) ...[widget.header!, Gap.l],

              if (!pro) ...[
                LockedBanner(
                  message: Entitlements.lockedCopy['reports'] ?? 'The Reports suite is a Pro feature.',
                  onUpgrade: () => Navigator.pushNamed(context, Routes.plans),
                ),
                Gap.l,
              ],

              // ---- scope -------------------------------------------------
              if (widget.siteId == null && app.allSites.length > 1) ...[
                SbDropdown<String?>(
                  label: 'Sites in this report',
                  icon: Icons.apartment_rounded,
                  value: _scope,
                  items: [
                    (null, 'All sites (${app.allSites.length})'),
                    for (final s in app.allSites) (s.id, s.name),
                  ],
                  onChanged: (v) => setState(() => _scope = v),
                ),
                Gap.m,
              ],

              // ---- period ------------------------------------------------
              Text('PERIOD', style: th.textTheme.labelSmall?.copyWith(letterSpacing: .6)),
              Gap.xs,
              ChipRow<ReportRange>(
                padding: const EdgeInsets.only(bottom: 6),
                options: [for (final r in ReportRange.values) (r, _rangeLabel(r))],
                value: _range,
                onChanged: (r) => r == ReportRange.custom ? _pickCustom() : _applyRange(r),
              ),
              Text(
                _from == null && _to == null
                    ? 'Every day ever recorded'
                    : '${Fmt.date(_from) } → ${_to == null ? 'today' : Fmt.date(_to)}',
                style: th.textTheme.bodySmall,
              ),
              Gap.l,

              // ---- the fourteen ------------------------------------------
              SectionTitle(
                'Reports',
                subtitle: sites.isEmpty
                    ? 'No site selected'
                    : '${sites.length == 1 ? sites.first.name : '${sites.length} sites'} • PDF and Excel',
                icon: Icons.summarize_rounded,
              ),
              AutoGrid(
                minTileWidth: 260,
                children: [
                  for (final k in ReportKind.values)
                    _ReportCard(
                      kind: k,
                      busy: _busy == k,
                      disabled: k.needsSite && sites.length != 1,
                      onTap: () => _tap(k),
                    ),
                ],
              ),
              Gap.xl,

              // ---- historical --------------------------------------------
              SectionTitle(
                'Historical site export',
                subtitle: 'Site figures only — several years or months side by side in one file',
                icon: Icons.history_rounded,
              ),
              SbCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(_fy ? 'Financial years (Apr–Mar)' : 'Calendar years (Jan–Dec)',
                              style: th.textTheme.titleSmall),
                        ),
                        Switch(value: _fy, onChanged: (v) => setState(() => _fy = v)),
                      ],
                    ),
                    Gap.s,
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var y = DateTime.now().year; y >= 2020; y--)
                          FilterChip(
                            label: Text(_fy ? '$y–${(y + 1) % 100}' : '$y'),
                            selected: _years.contains(y),
                            showCheckmark: false,
                            onSelected: (on) => setState(() => on ? _years.add(y) : _years.remove(y)),
                          ),
                      ],
                    ),
                    if (_extra.isNotEmpty) ...[
                      Gap.m,
                      Text('ADDED PERIODS', style: th.textTheme.labelSmall?.copyWith(letterSpacing: .6)),
                      Gap.xs,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final e in _extra)
                            InputChip(
                              label: Text(e.label),
                              onDeleted: () => setState(() => _extra.remove(e)),
                            ),
                        ],
                      ),
                    ],
                    Gap.m,
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _addMonths,
                            icon: const Icon(Icons.calendar_view_month_rounded, size: 18),
                            label: const Text('Months'),
                          ),
                        ),
                        Gap.s,
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _addRange,
                            icon: const Icon(Icons.date_range_rounded, size: 18),
                            label: const Text('Range'),
                          ),
                        ),
                      ],
                    ),
                    Gap.s,
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _runHistory(ExportFormat.pdf),
                            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                            label: const Text('PDF'),
                          ),
                        ),
                        Gap.s,
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => _runHistory(ExportFormat.xlsx),
                            icon: const Icon(Icons.table_chart_outlined, size: 18),
                            label: const Text('Excel'),
                          ),
                        ),
                      ],
                    ),
                    if (_periods().isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Pick a year, or add months or a custom range.',
                            style: th.textTheme.bodySmall),
                      ),
                  ],
                ),
              ),

              // ---- recent ------------------------------------------------
              if (_recent.isNotEmpty) ...[
                Gap.xl,
                SectionTitle(
                  'Recent exports',
                  subtitle: 'Saved on this device',
                  icon: Icons.inventory_2_outlined,
                  trailing: TextButton(
                    onPressed: () async {
                      final yes = await confirm(
                        context,
                        title: 'Delete every export?',
                        message: 'The files in the exports folder are removed. '
                            'Your ledger is untouched and you can export again any time.',
                        yes: 'Delete',
                        destructive: true,
                      );
                      if (!yes) return;
                      await Exporter.deleteAll();
                      await _loadRecent();
                    },
                    child: const Text('Clear'),
                  ),
                ),
                for (final f in _recent) _ExportTile(file: f, onChanged: _loadRecent),
              ],

              Gap.xl,
              Text(
                'Exports are written to this device first, then offered to share. '
                'A report only ever contains sites and dates you selected above.',
                style: th.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _ReportCard extends StatelessWidget {
  final ReportKind kind;
  final bool busy;
  final bool disabled;
  final VoidCallback onTap;

  const _ReportCard({required this.kind, required this.busy, required this.disabled, required this.onTap});

  IconData get _icon => switch (kind) {
        ReportKind.daily => Icons.today_rounded,
        ReportKind.site => Icons.apartment_rounded,
        ReportKind.labour => Icons.groups_rounded,
        ReportKind.material => Icons.inventory_rounded,
        ReportKind.inventory => Icons.warehouse_rounded,
        ReportKind.machinery => Icons.precision_manufacturing_rounded,
        ReportKind.fuel => Icons.local_gas_station_rounded,
        ReportKind.expense => Icons.receipt_long_rounded,
        ReportKind.measurement => Icons.straighten_rounded,
        ReportKind.billing => Icons.description_rounded,
        ReportKind.payment => Icons.payments_rounded,
        ReportKind.outstanding => Icons.hourglass_bottom_rounded,
        ReportKind.profit => Icons.trending_up_rounded,
        ReportKind.completion => Icons.task_alt_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return SbCard(
      onTap: busy ? null : onTap,
      padding: const EdgeInsets.all(14),
      child: Opacity(
        opacity: disabled ? .55 : 1,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: Tint.primary(context), borderRadius: R.rInput),
              child: busy
                  ? const Padding(
                      padding: EdgeInsets.all(9),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(_icon, size: 19, color: Tint.onPrimary(context)),
            ),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kind.label, style: th.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(kind.blurb, style: th.textTheme.bodySmall, maxLines: 3),
                  if (disabled)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Pick one site for this report',
                          style: th.textTheme.labelSmall?.copyWith(color: Tint.onWarning(context))),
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

class _ExportTile extends StatelessWidget {
  final File file;
  final VoidCallback onChanged;
  const _ExportTile({required this.file, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final pdf = file.path.toLowerCase().endsWith('.pdf');
    final name = file.uri.pathSegments.last;
    final when = file.existsSync() ? file.statSync().modified : null;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(pdf ? Icons.picture_as_pdf_rounded : Icons.table_chart_rounded,
          color: pdf ? Tint.onDanger(context) : Tint.onSuccess(context)),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text([
        Exporter.sizeOf(file),
        if (when != null) Fmt.ago(when.millisecondsSinceEpoch),
      ].join(' • ')),
      trailing: IconButton(
        tooltip: 'Send',
        icon: const Icon(Icons.ios_share_rounded, size: 19),
        onPressed: () => Exporter.send(file, subject: AppConfig.appName),
      ),
      onLongPress: () async {
        final yes = await confirm(
          context,
          title: 'Delete this file?',
          message: name,
          yes: 'Delete',
          destructive: true,
        );
        if (!yes) return;
        try {
          file.deleteSync();
        } on Object {/* held open by another app */}
        onChanged();
      },
    );
  }
}
