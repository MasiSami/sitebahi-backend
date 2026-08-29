/// Turns ledger data into [ReportDoc]s.
///
/// One builder per report kind, all reading the same repos the screens read, so
/// a printed report and the screen it came from can never disagree. Nothing here
/// touches Flutter — it is pure data in, [ReportDoc] out — which is what lets
/// both writers (PDF, XLSX) consume the result unchanged.
///
/// Scope rules, applied without exception:
///   * a report is built from the site ids the caller passes in, and the caller
///     passes only sites the signed-in user can already see on screen;
///   * a date filter is pushed down into SQL, never applied after the fact;
///   * money stays integer paise until a writer formats it.
library;

import '../core/config.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../data/master_repo.dart';
import '../data/site_repo.dart';
import 'report_doc.dart';

/// The fourteen reports the app produces.
enum ReportKind {
  daily,
  site,
  labour,
  material,
  inventory,
  machinery,
  fuel,
  expense,
  measurement,
  billing,
  payment,
  outstanding,
  profit,
  completion,
}

extension ReportKindX on ReportKind {
  String get id => name;

  String get label => switch (this) {
        ReportKind.daily => 'Daily Report',
        ReportKind.site => 'Site Report',
        ReportKind.labour => 'Labour Report',
        ReportKind.material => 'Material Report',
        ReportKind.inventory => 'Inventory Report',
        ReportKind.machinery => 'Machinery Report',
        ReportKind.fuel => 'Fuel Report',
        ReportKind.expense => 'Expense Report',
        ReportKind.measurement => 'Measurement Report',
        ReportKind.billing => 'Billing Report',
        ReportKind.payment => 'Payment Report',
        ReportKind.outstanding => 'Outstanding Report',
        ReportKind.profit => 'Profit & Loss',
        ReportKind.completion => 'Completion Report',
      };

  String get blurb => switch (this) {
        ReportKind.daily => 'Day-by-day spend with the seven expense heads side by side.',
        ReportKind.site => 'One line per site: invested, received, profit, progress.',
        ReportKind.labour => 'Worker-wise days, earnings and payments made.',
        ReportKind.material => 'Material purchased by category, quantity and value.',
        ReportKind.inventory => 'Current stock on hand, value and low-stock warnings.',
        ReportKind.machinery => 'Machine hours, running cost and fuel drawn.',
        ReportKind.fuel => 'Every fuel entry with litres, rate and machine.',
        ReportKind.expense => 'All expense entries grouped under their head.',
        ReportKind.measurement => 'Measurement sheet — nos × L × W × H with deductions.',
        ReportKind.billing => 'RA bills with deductions, retention, tax and net.',
        ReportKind.payment => 'Money in and money out, by mode and party.',
        ReportKind.outstanding => 'What is still to be received and still to be paid.',
        ReportKind.profit => 'Received against invested, head by head, with margin.',
        ReportKind.completion => 'Work items, quantity done and earned value.',
      };

  /// Reports that make no sense across the whole portfolio.
  bool get needsSite => switch (this) {
        ReportKind.measurement ||
        ReportKind.billing ||
        ReportKind.completion =>
          true,
        _ => false,
      };

  /// Reports whose numbers are a snapshot of *now*, not of a period. The date
  /// pickers are hidden for these so the header cannot claim a range it ignored.
  bool get ignoresDates => switch (this) {
        ReportKind.inventory || ReportKind.completion => true,
        _ => false,
      };
}

/// What the user picked on the Reports screen.
class ReportRequest {
  final ReportKind kind;

  /// Empty means every site the caller handed over.
  final List<Site> sites;

  final int? fromDate;
  final int? toDate;

  /// Letterhead source. Null prints without one.
  final UserAccount? user;

  /// Free-text describing the period, e.g. `FY 2023-24`. Overrides the derived
  /// "1 Apr 2023 – 31 Mar 2024" text in the header.
  final String? periodLabel;

  const ReportRequest({
    required this.kind,
    required this.sites,
    this.fromDate,
    this.toDate,
    this.user,
    this.periodLabel,
  });

  bool get single => sites.length == 1;
  Site? get site => sites.length == 1 ? sites.first : null;
  List<String> get siteIds => [for (final s in sites) s.id];
}

class ReportBuilder {
  const ReportBuilder();

  static const _sites = SiteRepo();
  static const _days = DayRepo();
  static const _labour = LabourRepo();
  static const _materials = MaterialRepo();
  static const _machines = MachineRepo();
  static const _work = WorkItemRepo();
  static const _measure = MeasurementRepo();
  static const _billing = BillingRepo();
  static const _issues = IssueRepo();

  Future<ReportDoc> build(ReportRequest r) => switch (r.kind) {
        ReportKind.daily => _daily(r),
        ReportKind.site => _site(r),
        ReportKind.labour => _labourReport(r),
        ReportKind.material => _material(r),
        ReportKind.inventory => _inventory(r),
        ReportKind.machinery => _machinery(r),
        ReportKind.fuel => _fuel(r),
        ReportKind.expense => _expense(r),
        ReportKind.measurement => _measurement(r),
        ReportKind.billing => _billingReport(r),
        ReportKind.payment => _payment(r),
        ReportKind.outstanding => _outstanding(r),
        ReportKind.profit => _profit(r),
        ReportKind.completion => _completion(r),
      };

  // =========================================================================
  // header plumbing
  // =========================================================================

  List<String> _letterhead(ReportRequest r) {
    final u = r.user;
    if (u == null) return const [];
    final name = u.companyName.trim();
    final out = <String>[name.isEmpty ? AppConfig.appName : name];
    final addr = (u.companyAddress ?? '').trim();
    if (addr.isNotEmpty) out.add(addr.replaceAll('\n', ', '));
    final line = <String>[
      if ((u.companyPhone ?? '').trim().isNotEmpty) 'Ph ${u.companyPhone!.trim()}',
      if ((u.companyEmail ?? '').trim().isNotEmpty) u.companyEmail!.trim(),
      if ((u.companyGstin ?? '').trim().isNotEmpty) 'GSTIN ${u.companyGstin!.trim()}',
    ];
    if (line.isNotEmpty) out.add(line.join('  •  '));
    return out;
  }

  String _period(ReportRequest r) {
    if (r.kind.ignoresDates) return 'As on ${Fmt.date(DateTime.now().millisecondsSinceEpoch)}';
    if (r.periodLabel != null) return r.periodLabel!;
    final f = r.fromDate, t = r.toDate;
    if (f == null && t == null) return 'All dates';
    if (f != null && t != null) return '${Fmt.dateNum(f)} – ${Fmt.dateNum(t)}';
    if (f != null) return 'From ${Fmt.dateNum(f)}';
    return 'Up to ${Fmt.dateNum(t!)}';
  }

  String _scope(ReportRequest r) {
    if (r.sites.isEmpty) return 'No site selected';
    if (r.single) return r.site!.name;
    return '${r.sites.length} sites';
  }

  List<(String, String)> _meta(ReportRequest r, [List<(String, String)> extra = const []]) {
    final s = r.site;
    return [
      ('Site', _scope(r)),
      if (s != null && (s.code ?? '').trim().isNotEmpty) ('Code', s.code!.trim()),
      if (s != null && (s.clientName ?? '').trim().isNotEmpty) ('Client', s.clientName!.trim()),
      if (s != null && [s.city, s.state].any((v) => (v ?? '').trim().isNotEmpty))
        ('Location', [s.city, s.state].where((v) => (v ?? '').trim().isNotEmpty).join(', ')),
      ('Period', _period(r)),
      ...extra,
    ];
  }

  ReportDoc _doc(
    ReportRequest r, {
    required List<ReportTable> tables,
    List<ReportFigure> figures = const [],
    List<(String, String)> meta = const [],
    String? footnote,
    String? title,
  }) =>
      ReportDoc(
        title: title ?? r.kind.label,
        subtitle: '${_scope(r)}  •  ${_period(r)}',
        letterhead: _letterhead(r),
        meta: _meta(r, meta),
        figures: figures,
        tables: tables,
        footnote: footnote,
      );

  /// Every site name, for the multi-site reports that print an id column.
  Map<String, String> _names(ReportRequest r) => {for (final s in r.sites) s.id: s.name};

  // =========================================================================
  // 1. Daily
  // =========================================================================

  Future<ReportDoc> _daily(ReportRequest r) async {
    final names = _names(r);
    final rows = <List<Object?>>[];
    var workerDays = 0;

    for (final s in r.sites) {
      final days = await _days.days(s.id, fromDate: r.fromDate, toDate: r.toDate, ascending: true);
      for (final d in days) {
        workerDays += d.workerCount;
        rows.add([
          if (!r.single) names[s.id] ?? '—',
          d.dayNumber,
          d.date,
          d.workerCount,
          d.labourPaise,
          d.contractorPaise,
          d.materialPaise,
          d.machineryPaise + d.fuelPaise,
          d.transportPaise,
          d.managementPaise,
          d.otherPaise,
          d.expensePaise,
          d.receivedPaise,
        ]);
      }
    }
    // Across sites the day numbers interleave, so order by calendar date. The
    // date column sits at index 2 when a site column is present, 1 when not.
    if (!r.single) {
      final di = 2;
      rows.sort((a, b) => (a[di] as int).compareTo(b[di] as int));
    }

    final totals = await _sites.totalsAll(fromDate: r.fromDate, toDate: r.toDate, siteIds: r.siteIds);

    return _doc(
      r,
      figures: [
        ReportFigure('Days recorded', rows.length, type: Cell.count),
        ReportFigure('Worker days', workerDays, type: Cell.count),
        ReportFigure('Total spend', totals.investedPaise, emphasis: true),
        ReportFigure('Received', totals.receivedPaise),
        ReportFigure('Avg / day', rows.isEmpty ? 0 : (totals.investedPaise / rows.length).round()),
      ],
      tables: [
        ReportTable(
          title: 'Day-wise spend',
          note: 'Machinery column includes fuel drawn by that machine.',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.6),
            const ReportColumn('Day', type: Cell.count, width: .55),
            const ReportColumn('Date', type: Cell.date, width: 1.1),
            const ReportColumn('Men', type: Cell.count, width: .6),
            const ReportColumn('Labour', type: Cell.money, width: 1.2),
            const ReportColumn('Contractor', type: Cell.money, width: 1.2),
            const ReportColumn('Material', type: Cell.money, width: 1.2),
            const ReportColumn('Machine', type: Cell.money, width: 1.2),
            const ReportColumn('Transport', type: Cell.money, width: 1.2),
            const ReportColumn('Mgmt', type: Cell.money, width: 1.1),
            const ReportColumn('Other', type: Cell.money, width: 1.1),
            const ReportColumn('Day total', type: Cell.money, width: 1.3),
            const ReportColumn('Received', type: Cell.money, width: 1.2),
          ],
          rows: rows,
        ),
      ],
    );
  }

  // =========================================================================
  // 2. Site
  // =========================================================================

  Future<ReportDoc> _site(ReportRequest r) async {
    final byId = await _sites.totalsBySite(fromDate: r.fromDate, toDate: r.toDate);
    final rows = <List<Object?>>[];
    var grand = const SiteTotals();

    for (final s in r.sites) {
      final t = byId[s.id] ?? const SiteTotals();
      grand = grand + t;
      rows.add([
        s.name,
        SiteStatus.label(s.status),
        s.startDate,
        s.projectValuePaise,
        t.investedPaise,
        t.receivedPaise,
        t.receivedPaise - t.investedPaise,
        s.progressPercent,
        t.dayCount,
      ]);
    }
    rows.sort((a, b) => (b[4] as int).compareTo(a[4] as int)); // heaviest spend first

    return _doc(
      r,
      figures: [
        ReportFigure('Sites', r.sites.length, type: Cell.count),
        ReportFigure('Contract value', grand.projectValuePaise),
        ReportFigure('Invested', grand.investedPaise, emphasis: true),
        ReportFigure('Received', grand.receivedPaise),
        ReportFigure('Profit', grand.profitPaise, emphasis: true),
      ],
      tables: [
        ReportTable(
          title: 'Site summary',
          columns: const [
            ReportColumn('Site', width: 2),
            ReportColumn('Status', width: .9),
            ReportColumn('Started', type: Cell.date, width: 1.1),
            ReportColumn('Contract', type: Cell.money, width: 1.3),
            ReportColumn('Invested', type: Cell.money, width: 1.3),
            ReportColumn('Received', type: Cell.money, width: 1.3),
            ReportColumn('Profit', type: Cell.money, width: 1.3),
            ReportColumn('Progress', type: Cell.percent, width: .9),
            ReportColumn('Days', type: Cell.count, width: .6),
          ],
          rows: rows,
        ),
        ReportTable(
          title: 'Spend by head',
          columns: const [
            ReportColumn('Head', width: 2),
            ReportColumn('Amount', type: Cell.money, width: 1.4),
            ReportColumn('Share', type: Cell.percent, width: 1),
          ],
          rows: [
            for (final k in EntryKind.expenses)
              if (grand.kind(k) != 0)
                [
                  EntryKind.label(k),
                  grand.kind(k),
                  grand.investedPaise == 0 ? 0.0 : grand.kind(k) / grand.investedPaise * 100,
                ],
          ],
        ),
      ],
    );
  }

  // =========================================================================
  // 3. Labour
  // =========================================================================

  Future<ReportDoc> _labourReport(ReportRequest r) async {
    final names = _names(r);
    final rows = <List<Object?>>[];

    // The named-worker ledger is per site and covers the whole site history.
    for (final s in r.sites) {
      for (final l in await _labour.ledger(s.id)) {
        rows.add([
          if (!r.single) names[s.id] ?? '—',
          l.worker.name,
          l.worker.category,
          l.worker.dailyRatePaise,
          l.days,
          l.earned,
          l.paid,
          l.earned - l.paid,
        ]);
      }
    }
    rows.sort((a, b) => (b[r.single ? 5 : 6] as int).compareTo(a[r.single ? 5 : 6] as int));

    // Gang / unnamed labour comes from the entries themselves.
    final gang = <List<Object?>>[];
    var men = 0, gangAmount = 0;
    for (final s in r.sites) {
      for (final e in await _days.entriesOfKind(s.id, EntryKind.labour,
          fromDate: r.fromDate, toDate: r.toDate)) {
        men += e.people;
        gangAmount += e.amountPaise;
        gang.add([
          if (!r.single) names[s.id] ?? '—',
          e.date,
          e.displayTitle,
          e.category,
          e.people,
          e.ratePaise,
          e.amountPaise,
          e.paidPaise,
        ]);
      }
    }

    return _doc(
      r,
      figures: [
        ReportFigure('Workers on roll', rows.length, type: Cell.count),
        ReportFigure('Worker days', men, type: Cell.count),
        ReportFigure('Labour cost', gangAmount, emphasis: true),
        ReportFigure('Avg / worker day', men == 0 ? 0 : (gangAmount / men).round()),
      ],
      tables: [
        ReportTable(
          title: 'Worker ledger',
          note: 'Balance is what the worker has earned but not yet been paid.',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.4),
            const ReportColumn('Worker', width: 1.8),
            const ReportColumn('Trade', width: 1.1),
            const ReportColumn('Day rate', type: Cell.money, width: 1.1),
            const ReportColumn('Days', type: Cell.count, width: .6),
            const ReportColumn('Earned', type: Cell.money, width: 1.3),
            const ReportColumn('Paid', type: Cell.money, width: 1.3),
            const ReportColumn('Balance', type: Cell.money, width: 1.3),
          ],
          rows: rows,
        ),
        ReportTable(
          title: 'Labour entries',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.4),
            const ReportColumn('Date', type: Cell.date, width: 1.1),
            const ReportColumn('Detail', width: 2),
            const ReportColumn('Trade', width: 1.1),
            const ReportColumn('Men', type: Cell.count, width: .6),
            const ReportColumn('Rate', type: Cell.money, width: 1.1),
            const ReportColumn('Amount', type: Cell.money, width: 1.3),
            const ReportColumn('Paid', type: Cell.money, width: 1.2),
          ],
          rows: gang,
        ),
      ],
    );
  }

  // =========================================================================
  // 4. Material
  // =========================================================================

  Future<ReportDoc> _material(ReportRequest r) async {
    final names = _names(r);
    final rows = <List<Object?>>[];
    for (final s in r.sites) {
      for (final e in await _days.entriesOfKind(s.id, EntryKind.material,
          fromDate: r.fromDate, toDate: r.toDate)) {
        rows.add([
          if (!r.single) names[s.id] ?? '—',
          e.date,
          e.displayTitle,
          e.category,
          e.qty,
          e.unit,
          e.ratePaise,
          e.amountPaise,
          e.vendor ?? '',
          e.billNo ?? '',
        ]);
      }
    }

    final breakdown = await _days.categoryBreakdown(
      EntryKind.material,
      siteId: r.single ? r.site!.id : null,
      fromDate: r.fromDate,
      toDate: r.toDate,
    );

    final spent = rows.fold<int>(0, (m, row) => m + ((row[r.single ? 6 : 7] as int?) ?? 0));

    return _doc(
      r,
      figures: [
        ReportFigure('Purchase entries', rows.length, type: Cell.count),
        ReportFigure('Categories', breakdown.length, type: Cell.count),
        ReportFigure('Material spend', spent, emphasis: true),
      ],
      tables: [
        ReportTable(
          title: 'Category summary',
          note: r.single ? null : 'Category summary covers every selected site together.',
          columns: const [
            ReportColumn('Category', width: 1.8),
            ReportColumn('Entries', type: Cell.count, width: .8),
            ReportColumn('Quantity', type: Cell.qty, width: 1.1),
            ReportColumn('Amount', type: Cell.money, width: 1.4),
          ],
          rows: [
            for (final b in breakdown) [b.category, b.count, b.qty, b.amount],
          ],
        ),
        ReportTable(
          title: 'Material purchases',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.4),
            const ReportColumn('Date', type: Cell.date, width: 1.1),
            const ReportColumn('Item', width: 2),
            const ReportColumn('Category', width: 1.2),
            const ReportColumn('Qty', type: Cell.qty, width: .9),
            const ReportColumn('Unit', width: .6),
            const ReportColumn('Rate', type: Cell.money, width: 1.1),
            const ReportColumn('Amount', type: Cell.money, width: 1.3),
            const ReportColumn('Vendor', width: 1.4),
            const ReportColumn('Bill no', width: 1),
          ],
          rows: rows,
        ),
      ],
    );
  }

  // =========================================================================
  // 5. Inventory
  // =========================================================================

  Future<ReportDoc> _inventory(ReportRequest r) async {
    final names = _names(r);
    final rows = <List<Object?>>[];
    var value = 0, low = 0;

    for (final s in r.sites) {
      for (final m in await _materials.list(siteId: s.id)) {
        final v = m.stockValuePaise;
        value += v;
        if (m.lowStock) low++;
        rows.add([
          if (!r.single) names[s.id] ?? '—',
          m.name,
          m.category,
          m.unit,
          m.openingQty,
          m.stockQty,
          m.minQty,
          m.ratePaise,
          v,
          m.lowStock ? 'LOW' : 'OK',
        ]);
      }
    }
    rows.sort((a, b) => (b[r.single ? 7 : 8] as int).compareTo(a[r.single ? 7 : 8] as int));

    return _doc(
      r,
      figures: [
        ReportFigure('Items tracked', rows.length, type: Cell.count),
        ReportFigure('Below minimum', low, type: Cell.count),
        ReportFigure('Stock value', value, emphasis: true),
      ],
      tables: [
        ReportTable(
          title: 'Stock on hand',
          note: 'A snapshot taken now. Stock does not carry a date range.',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.4),
            const ReportColumn('Item', width: 2),
            const ReportColumn('Category', width: 1.2),
            const ReportColumn('Unit', width: .6),
            const ReportColumn('Opening', type: Cell.qty, width: .9),
            const ReportColumn('In stock', type: Cell.qty, width: .9),
            const ReportColumn('Minimum', type: Cell.qty, width: .9),
            const ReportColumn('Rate', type: Cell.money, width: 1.1),
            const ReportColumn('Value', type: Cell.money, width: 1.3),
            const ReportColumn('Flag', width: .7),
          ],
          rows: rows,
        ),
      ],
    );
  }

  // =========================================================================
  // 6. Machinery
  // =========================================================================

  Future<ReportDoc> _machinery(ReportRequest r) async {
    final names = _names(r);
    final rows = <List<Object?>>[];
    var hours = 0.0, cost = 0, litres = 0.0, fuelCost = 0;

    for (final s in r.sites) {
      for (final u in await _machines.usage(s.id)) {
        hours += u.hours;
        cost += u.cost;
        litres += u.fuelLitres;
        fuelCost += u.fuelCost;
        rows.add([
          if (!r.single) names[s.id] ?? '—',
          u.machine.name,
          u.machine.type,
          u.machine.regNo ?? '',
          u.machine.owned ? 'Own' : 'Hired',
          u.machine.hourlyRatePaise,
          u.hours,
          u.cost,
          u.fuelLitres,
          u.fuelCost,
          u.cost + u.fuelCost,
        ]);
      }
    }
    rows.sort((a, b) => (b.last as int).compareTo(a.last as int));

    return _doc(
      r,
      figures: [
        ReportFigure('Machines', rows.length, type: Cell.count),
        ReportFigure('Hours run', hours, type: Cell.qty),
        ReportFigure('Running cost', cost),
        ReportFigure('Fuel (L)', litres, type: Cell.qty),
        ReportFigure('Total', cost + fuelCost, emphasis: true),
      ],
      tables: [
        ReportTable(
          title: 'Machine usage',
          note: 'Fuel is what was booked against that machine, not total site fuel.',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.4),
            const ReportColumn('Machine', width: 1.8),
            const ReportColumn('Type', width: 1.1),
            const ReportColumn('Reg no', width: 1.1),
            const ReportColumn('Own/Hired', width: .9),
            const ReportColumn('Rate/hr', type: Cell.money, width: 1.1),
            const ReportColumn('Hours', type: Cell.qty, width: .9),
            const ReportColumn('Cost', type: Cell.money, width: 1.2),
            const ReportColumn('Fuel L', type: Cell.qty, width: .8),
            const ReportColumn('Fuel ₹', type: Cell.money, width: 1.2),
            const ReportColumn('Total', type: Cell.money, width: 1.3),
          ],
          rows: rows,
        ),
      ],
    );
  }

  // =========================================================================
  // 7. Fuel
  // =========================================================================

  Future<ReportDoc> _fuel(ReportRequest r) async {
    final names = _names(r);
    final rows = <List<Object?>>[];
    var litres = 0.0, amount = 0;

    for (final s in r.sites) {
      for (final e in await _days.entriesOfKind(s.id, EntryKind.fuel,
          fromDate: r.fromDate, toDate: r.toDate)) {
        litres += e.qty;
        amount += e.amountPaise;
        rows.add([
          if (!r.single) names[s.id] ?? '—',
          e.date,
          e.displayTitle,
          e.category,
          e.qty,
          e.unit,
          e.ratePaise,
          e.amountPaise,
          e.vendor ?? '',
        ]);
      }
    }

    final breakdown = await _days.categoryBreakdown(
      EntryKind.fuel,
      siteId: r.single ? r.site!.id : null,
      fromDate: r.fromDate,
      toDate: r.toDate,
    );

    return _doc(
      r,
      figures: [
        ReportFigure('Fuel entries', rows.length, type: Cell.count),
        ReportFigure('Litres', litres, type: Cell.qty),
        ReportFigure('Fuel cost', amount, emphasis: true),
        ReportFigure('Avg rate', litres == 0 ? 0 : (amount / litres).round()),
      ],
      tables: [
        ReportTable(
          title: 'By fuel type',
          columns: const [
            ReportColumn('Type', width: 1.6),
            ReportColumn('Entries', type: Cell.count, width: .8),
            ReportColumn('Quantity', type: Cell.qty, width: 1),
            ReportColumn('Amount', type: Cell.money, width: 1.3),
          ],
          rows: [for (final b in breakdown) [b.category, b.count, b.qty, b.amount]],
        ),
        ReportTable(
          title: 'Fuel entries',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.4),
            const ReportColumn('Date', type: Cell.date, width: 1.1),
            const ReportColumn('Detail', width: 2),
            const ReportColumn('Type', width: 1),
            const ReportColumn('Qty', type: Cell.qty, width: .8),
            const ReportColumn('Unit', width: .6),
            const ReportColumn('Rate', type: Cell.money, width: 1.1),
            const ReportColumn('Amount', type: Cell.money, width: 1.3),
            const ReportColumn('Filled by', width: 1.4),
          ],
          rows: rows,
        ),
      ],
    );
  }

  // =========================================================================
  // 8. Expense
  // =========================================================================

  Future<ReportDoc> _expense(ReportRequest r) async {
    final names = _names(r);
    final totals = await _sites.totalsAll(fromDate: r.fromDate, toDate: r.toDate, siteIds: r.siteIds);

    // One table per head keeps a 400-row expense dump readable.
    final tables = <ReportTable>[
      ReportTable(
        title: 'Expense by head',
        columns: const [
          ReportColumn('Head', width: 2),
          ReportColumn('Amount', type: Cell.money, width: 1.4),
          ReportColumn('Share', type: Cell.percent, width: 1),
        ],
        rows: [
          for (final k in EntryKind.expenses)
            [
              EntryKind.label(k),
              totals.kind(k),
              totals.investedPaise == 0 ? 0.0 : totals.kind(k) / totals.investedPaise * 100,
            ],
        ],
      ),
    ];

    for (final k in EntryKind.expenses) {
      final rows = <List<Object?>>[];
      for (final s in r.sites) {
        for (final e in await _days.entriesOfKind(s.id, k, fromDate: r.fromDate, toDate: r.toDate)) {
          rows.add([
            if (!r.single) names[s.id] ?? '—',
            e.date,
            e.displayTitle,
            e.category,
            e.qty == 0 ? null : e.qty,
            e.unit,
            e.amountPaise,
            e.paidPaise,
            e.vendor ?? '',
            e.remark ?? '',
          ]);
        }
      }
      if (rows.isEmpty) continue;
      tables.add(ReportTable(
        title: EntryKind.label(k),
        columns: [
          if (!r.single) const ReportColumn('Site', width: 1.4),
          const ReportColumn('Date', type: Cell.date, width: 1.1),
          const ReportColumn('Detail', width: 2),
          const ReportColumn('Category', width: 1.2),
          const ReportColumn('Qty', type: Cell.qty, width: .8),
          const ReportColumn('Unit', width: .6),
          const ReportColumn('Amount', type: Cell.money, width: 1.3),
          const ReportColumn('Paid', type: Cell.money, width: 1.2),
          const ReportColumn('Vendor', width: 1.3),
          const ReportColumn('Remark', width: 1.6),
        ],
        rows: rows,
      ));
    }

    return _doc(
      r,
      figures: [
        ReportFigure('Total expense', totals.investedPaise, emphasis: true),
        ReportFigure('Received', totals.receivedPaise),
        ReportFigure('Still to pay', totals.unpaidPaise),
        ReportFigure('Days', totals.dayCount, type: Cell.count),
      ],
      tables: tables,
      footnote: 'Amounts are what was booked. "Paid" is what has actually gone out.',
    );
  }

  // =========================================================================
  // 9. Measurement
  // =========================================================================

  Future<ReportDoc> _measurement(ReportRequest r) async {
    final s = r.site;
    if (s == null) return _needSite(r);

    final list = await _measure.list(s.id);
    final items = {for (final w in await _work.list(s.id)) w.id: w.name};
    final inRange = list.where((m) {
      if (r.fromDate != null && m.date < r.fromDate!) return false;
      if (r.toDate != null && m.date > r.toDate!) return false;
      return true;
    }).toList();

    // Group the totals by unit — you cannot add m² to m³.
    final byUnit = <String, double>{};
    for (final m in inRange) {
      byUnit[m.unit] = (byUnit[m.unit] ?? 0) + m.result;
    }

    return _doc(
      r,
      figures: [
        ReportFigure('Entries', inRange.length, type: Cell.count),
        for (final e in byUnit.entries) ReportFigure('Total ${e.key}', e.value, type: Cell.qty),
      ],
      tables: [
        ReportTable(
          title: 'Measurement sheet',
          note: 'Result already has the deduction removed.',
          total: false,
          columns: const [
            ReportColumn('Date', type: Cell.date, width: 1.1),
            ReportColumn('Description', width: 2.2),
            ReportColumn('Work item', width: 1.6),
            ReportColumn('Shape', width: 1),
            ReportColumn('Nos', type: Cell.qty, width: .7),
            ReportColumn('Length', type: Cell.qty, width: .85),
            ReportColumn('Width', type: Cell.qty, width: .85),
            ReportColumn('Height', type: Cell.qty, width: .85),
            ReportColumn('Deduct', type: Cell.qty, width: .85),
            ReportColumn('Result', type: Cell.qty, width: 1),
            ReportColumn('Unit', width: .6),
          ],
          rows: [
            for (final m in inRange)
              [
                m.date,
                m.label,
                items[m.workItemId] ?? '',
                MeasurementRepo.shapeLabel(m.shape),
                m.nos,
                m.length,
                m.width,
                m.height,
                m.deduction,
                m.result,
                m.unit,
              ],
          ],
        ),
        ReportTable(
          title: 'Totals by unit',
          total: false,
          columns: const [
            ReportColumn('Unit', width: 1),
            ReportColumn('Quantity', type: Cell.qty, width: 1.4),
          ],
          rows: [for (final e in byUnit.entries) [e.key, e.value]],
        ),
      ],
    );
  }

  // =========================================================================
  // 10. Billing
  // =========================================================================

  Future<ReportDoc> _billingReport(ReportRequest r) async {
    final s = r.site;
    if (s == null) return _needSite(r);

    final bills = await _billing.bills(s.id);
    final kept = bills.where((b) {
      if (r.fromDate != null && b.date < r.fromDate!) return false;
      if (r.toDate != null && b.date > r.toDate!) return false;
      return true;
    }).toList();
    final sum = await _billing.summary(s.id);

    final tables = <ReportTable>[
      ReportTable(
        title: 'RA bills',
        columns: const [
          ReportColumn('Bill no', width: 1.1),
          ReportColumn('Date', type: Cell.date, width: 1.1),
          ReportColumn('From', type: Cell.date, width: 1.1),
          ReportColumn('To', type: Cell.date, width: 1.1),
          ReportColumn('Gross', type: Cell.money, width: 1.3),
          ReportColumn('Previous', type: Cell.money, width: 1.2),
          ReportColumn('Deduction', type: Cell.money, width: 1.2),
          ReportColumn('Retention', type: Cell.money, width: 1.2),
          ReportColumn('Tax', type: Cell.money, width: 1.1),
          ReportColumn('Net', type: Cell.money, width: 1.3),
          ReportColumn('Received', type: Cell.money, width: 1.3),
          ReportColumn('Balance', type: Cell.money, width: 1.3),
          ReportColumn('Status', width: .9),
        ],
        rows: [
          for (final b in kept)
            [
              b.number,
              b.date,
              b.fromDate,
              b.toDate,
              b.grossPaise,
              b.previousPaise,
              b.deductionPaise,
              b.retentionPaise,
              b.taxPaise,
              b.netPaise,
              b.receivedPaise,
              b.outstandingPaise,
              b.status,
            ],
        ],
      ),
    ];

    // Line items, bill by bill, so the client can check what was certified.
    for (final b in kept) {
      final lines = await _billing.items(b.id);
      if (lines.isEmpty) continue;
      tables.add(ReportTable(
        title: 'Bill ${b.number} — line items',
        columns: const [
          ReportColumn('Description', width: 2.4),
          ReportColumn('Unit', width: .6),
          ReportColumn('Qty', type: Cell.qty, width: .9),
          ReportColumn('Rate', type: Cell.money, width: 1.1),
          ReportColumn('Amount', type: Cell.money, width: 1.3),
        ],
        rows: [
          for (final l in lines) [l.description, l.unit, l.qty, l.ratePaise, l.amountPaise],
        ],
      ));
    }

    return _doc(
      r,
      figures: [
        ReportFigure('Bills', kept.length, type: Cell.count),
        ReportFigure('Contract value', s.projectValuePaise),
        ReportFigure('Billed', sum.billed, emphasis: true),
        ReportFigure('Received', sum.received),
        ReportFigure('Outstanding', sum.outstanding, emphasis: true),
      ],
      tables: tables,
      footnote: 'Retention and tax are shown as certified on each bill. '
          'Figures above cover every bill on the site, not just the filtered range.',
    );
  }

  // =========================================================================
  // 11. Payment
  // =========================================================================

  Future<ReportDoc> _payment(ReportRequest r) async {
    final names = _names(r);
    final rows = <List<Object?>>[];
    var inSum = 0, outSum = 0;
    final byMode = <String, int>{};

    for (final s in r.sites) {
      for (final p in await _billing.payments(s.id)) {
        if (r.fromDate != null && p.date < r.fromDate!) continue;
        if (r.toDate != null && p.date > r.toDate!) continue;
        final incoming = p.direction == 'in';
        if (incoming) {
          inSum += p.amountPaise;
        } else {
          outSum += p.amountPaise;
        }
        byMode[p.mode] = (byMode[p.mode] ?? 0) + (incoming ? p.amountPaise : -p.amountPaise);
        rows.add([
          if (!r.single) names[s.id] ?? '—',
          p.date,
          incoming ? 'Received' : 'Paid out',
          p.party ?? '',
          p.mode,
          p.ref ?? '',
          incoming ? p.amountPaise : null,
          incoming ? null : p.amountPaise,
          p.notes ?? '',
        ]);
      }
    }
    final di = r.single ? 0 : 1;
    rows.sort((a, b) => (a[di] as int).compareTo(b[di] as int));

    return _doc(
      r,
      figures: [
        ReportFigure('Transactions', rows.length, type: Cell.count),
        ReportFigure('Money in', inSum),
        ReportFigure('Money out', outSum),
        ReportFigure('Net', inSum - outSum, emphasis: true),
      ],
      tables: [
        ReportTable(
          title: 'Payment register',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.4),
            const ReportColumn('Date', type: Cell.date, width: 1.1),
            const ReportColumn('Direction', width: 1),
            const ReportColumn('Party', width: 1.8),
            const ReportColumn('Mode', width: 1),
            const ReportColumn('Reference', width: 1.4),
            const ReportColumn('In', type: Cell.money, width: 1.3),
            const ReportColumn('Out', type: Cell.money, width: 1.3),
            const ReportColumn('Note', width: 1.6),
          ],
          rows: rows,
        ),
        ReportTable(
          title: 'Net by mode',
          note: 'Money in minus money out for each payment mode.',
          columns: const [
            ReportColumn('Mode', width: 1.6),
            ReportColumn('Net', type: Cell.money, width: 1.4),
          ],
          rows: [for (final e in byMode.entries) [e.key, e.value]],
        ),
      ],
    );
  }

  // =========================================================================
  // 12. Outstanding
  // =========================================================================

  Future<ReportDoc> _outstanding(ReportRequest r) async {
    final names = _names(r);

    // To receive, per site.
    final receivable = <List<Object?>>[];
    var toReceive = 0;
    for (final s in r.sites) {
      final sum = await _billing.summary(s.id);
      final t = await _sites.totals(s.id);
      // A site with no bills raised still has contract value yet to be billed.
      final unbilled = s.projectValuePaise - sum.billed;
      toReceive += sum.outstanding;
      if (sum.billed == 0 && s.projectValuePaise == 0 && t.receivedPaise == 0) continue;
      receivable.add([
        s.name,
        s.clientName ?? '',
        s.projectValuePaise,
        sum.billed,
        sum.received,
        sum.outstanding,
        unbilled < 0 ? 0 : unbilled,
      ]);
    }

    // To pay: entries booked but not fully paid.
    final payable = <List<Object?>>[];
    var toPay = 0;
    for (final s in r.sites) {
      for (final e in await _days.outstandingEntries(siteId: s.id)) {
        toPay += e.outstandingPaise;
        payable.add([
          if (!r.single) names[s.id] ?? '—',
          e.date,
          EntryKind.shortLabel(e.kind),
          e.displayTitle,
          e.vendor ?? '',
          e.billNo ?? '',
          e.amountPaise,
          e.paidPaise,
          e.outstandingPaise,
        ]);
      }
    }
    final pi = r.single ? 0 : 1;
    payable.sort((a, b) => (a[pi] as int).compareTo(b[pi] as int));

    return _doc(
      r,
      figures: [
        ReportFigure('To receive', toReceive, emphasis: true),
        ReportFigure('To pay', toPay, emphasis: true),
        ReportFigure('Net position', toReceive - toPay),
        ReportFigure('Open items', payable.length, type: Cell.count),
      ],
      tables: [
        ReportTable(
          title: 'Receivable from clients',
          columns: const [
            ReportColumn('Site', width: 1.8),
            ReportColumn('Client', width: 1.6),
            ReportColumn('Contract', type: Cell.money, width: 1.3),
            ReportColumn('Billed', type: Cell.money, width: 1.3),
            ReportColumn('Received', type: Cell.money, width: 1.3),
            ReportColumn('Outstanding', type: Cell.money, width: 1.3),
            ReportColumn('Yet to bill', type: Cell.money, width: 1.3),
          ],
          rows: receivable,
        ),
        ReportTable(
          title: 'Payable to vendors and labour',
          note: 'Every entry where the booked amount is more than what has been paid.',
          columns: [
            if (!r.single) const ReportColumn('Site', width: 1.4),
            const ReportColumn('Date', type: Cell.date, width: 1.1),
            const ReportColumn('Head', width: 1),
            const ReportColumn('Detail', width: 2),
            const ReportColumn('Vendor', width: 1.5),
            const ReportColumn('Bill no', width: 1),
            const ReportColumn('Amount', type: Cell.money, width: 1.3),
            const ReportColumn('Paid', type: Cell.money, width: 1.2),
            const ReportColumn('Balance', type: Cell.money, width: 1.3),
          ],
          rows: payable,
        ),
      ],
      footnote: 'Payable is derived from day entries, receivable from RA bills. '
          'Both ignore the date filter deliberately — an old unpaid bill is still unpaid.',
    );
  }

  // =========================================================================
  // 13. Profit & Loss
  // =========================================================================

  Future<ReportDoc> _profit(ReportRequest r) async {
    final byId = await _sites.totalsBySite(fromDate: r.fromDate, toDate: r.toDate);
    var grand = const SiteTotals();
    final rows = <List<Object?>>[];

    for (final s in r.sites) {
      final t = byId[s.id] ?? const SiteTotals();
      grand = grand + t;
      final margin = t.receivedPaise == 0 ? 0.0 : t.profitPaise / t.receivedPaise * 100;
      rows.add([
        s.name,
        s.projectValuePaise,
        t.receivedPaise,
        t.investedPaise,
        t.profitPaise,
        margin,
        s.projectValuePaise - t.investedPaise,
      ]);
    }
    rows.sort((a, b) => (b[4] as int).compareTo(a[4] as int));

    final realised = grand.profitPaise;
    final projected = grand.projectValuePaise - grand.investedPaise;

    return _doc(
      r,
      figures: [
        ReportFigure('Received', grand.receivedPaise),
        ReportFigure('Invested', grand.investedPaise),
        ReportFigure('Realised profit', realised, emphasis: true),
        ReportFigure('Projected profit', projected, emphasis: true),
        ReportFigure(
          'Margin',
          grand.projectValuePaise == 0 ? 0.0 : projected / grand.projectValuePaise * 100,
          type: Cell.percent,
        ),
      ],
      tables: [
        ReportTable(
          title: 'Site-wise profit',
          note: 'Realised profit is money received minus money spent. '
              'Projected is contract value minus money spent.',
          columns: const [
            ReportColumn('Site', width: 2),
            ReportColumn('Contract', type: Cell.money, width: 1.3),
            ReportColumn('Received', type: Cell.money, width: 1.3),
            ReportColumn('Invested', type: Cell.money, width: 1.3),
            ReportColumn('Realised', type: Cell.money, width: 1.3),
            ReportColumn('Margin', type: Cell.percent, width: .9),
            ReportColumn('Projected', type: Cell.money, width: 1.3),
          ],
          rows: rows,
        ),
        ReportTable(
          title: 'Cost structure',
          columns: const [
            ReportColumn('Head', width: 2),
            ReportColumn('Amount', type: Cell.money, width: 1.4),
            ReportColumn('Of total cost', type: Cell.percent, width: 1.1),
            ReportColumn('Of receipts', type: Cell.percent, width: 1.1),
          ],
          rows: [
            for (final k in EntryKind.expenses)
              if (grand.kind(k) != 0)
                [
                  EntryKind.label(k),
                  grand.kind(k),
                  grand.investedPaise == 0 ? 0.0 : grand.kind(k) / grand.investedPaise * 100,
                  grand.receivedPaise == 0 ? 0.0 : grand.kind(k) / grand.receivedPaise * 100,
                ],
          ],
        ),
      ],
      footnote: 'Cash basis. Money booked but not yet paid is not deducted here — '
          'see the Outstanding report for that.',
    );
  }

  // =========================================================================
  // 14. Completion
  // =========================================================================

  Future<ReportDoc> _completion(ReportRequest r) async {
    final s = r.site;
    if (s == null) return _needSite(r);

    final items = await _work.list(s.id);
    final prog = await _work.progress(s.id);
    final totals = await _sites.totals(s.id);
    final open = await _issues.openCount(siteId: s.id);
    final issues = await _issues.list(siteId: s.id, openOnly: true);

    return _doc(
      r,
      figures: [
        ReportFigure('Work items', items.length, type: Cell.count),
        ReportFigure('Weighted progress', prog.percent, type: Cell.percent, emphasis: true),
        ReportFigure('Planned value', prog.planned),
        ReportFigure('Earned value', prog.earned, emphasis: true),
        ReportFigure('Spent', totals.investedPaise),
        ReportFigure('Open issues', open, type: Cell.count),
      ],
      tables: [
        ReportTable(
          title: 'Work items',
          note: 'Progress is weighted by planned value, so a ₹10 L item counts '
              'ten times a ₹1 L item.',
          columns: const [
            ReportColumn('Item', width: 2.4),
            ReportColumn('Unit', width: .6),
            ReportColumn('Planned qty', type: Cell.qty, width: 1),
            ReportColumn('Done qty', type: Cell.qty, width: 1),
            ReportColumn('Balance', type: Cell.qty, width: 1),
            ReportColumn('Rate', type: Cell.money, width: 1.1),
            ReportColumn('Planned value', type: Cell.money, width: 1.3),
            ReportColumn('Earned', type: Cell.money, width: 1.3),
            ReportColumn('Done', type: Cell.percent, width: .8),
          ],
          rows: [
            for (final w in items)
              [
                w.name,
                w.unit,
                w.qty,
                w.doneQty,
                (w.qty - w.doneQty) < 0 ? 0.0 : w.qty - w.doneQty,
                w.ratePaise,
                w.weightPaise,
                w.earnedPaise,
                w.percent,
              ],
          ],
        ),
        ReportTable(
          title: 'Open issues and pending tasks',
          total: false,
          columns: const [
            ReportColumn('Kind', width: .8),
            ReportColumn('Title', width: 2.4),
            ReportColumn('Priority', width: .9),
            ReportColumn('Assigned to', width: 1.3),
            ReportColumn('Due', type: Cell.date, width: 1.1),
            ReportColumn('Status', width: 1),
          ],
          rows: [
            for (final i in issues)
              [
                i.kind == 'task' ? 'Task' : 'Issue',
                i.title,
                i.priority,
                i.assignee ?? '',
                i.dueDate,
                i.overdue ? 'OVERDUE' : i.status,
              ],
          ],
        ),
      ],
      footnote: 'Earned value is done quantity × rate. Compare it against spend '
          'to see whether the site is ahead of or behind its money.',
    );
  }

  // =========================================================================

  ReportDoc _needSite(ReportRequest r) => ReportDoc(
        title: r.kind.label,
        subtitle: 'No site selected',
        letterhead: _letterhead(r),
        meta: _meta(r),
        tables: const [],
        footnote: 'This report covers one site at a time. Pick a site and export again.',
      );

  // =========================================================================
  // Historical export — site figures only, year by year
  // =========================================================================

  /// A financial-year or calendar-year window, used by the history export.
  static (int from, int to) financialYear(int startYear) => (
        dayKey(DateTime(startYear, 4, 1)),
        dayKey(DateTime(startYear + 1, 3, 31)),
      );

  static (int from, int to) calendarYear(int year) => (
        dayKey(DateTime(year, 1, 1)),
        dayKey(DateTime(year, 12, 31)),
      );

  static (int from, int to) monthWindow(int year, int month) => (
        dayKey(DateTime(year, month, 1)),
        // Day 0 of the next month is the last day of this one — no leap-year table.
        dayKey(DateTime(year, month + 1, 0)),
      );

  /// Site-only figures for a list of named periods, one table per period plus a
  /// comparison table. This is what the user asked for when they wanted 2022,
  /// 2023-24 and 2026 side by side in a single spreadsheet.
  Future<ReportDoc> history({
    required List<Site> sites,
    required List<({String label, int from, int to})> periods,
    UserAccount? user,
  }) async {
    final tables = <ReportTable>[];
    final compare = <List<Object?>>[];
    final figures = <ReportFigure>[];

    for (final p in periods) {
      final byId = await _sites.totalsBySite(fromDate: p.from, toDate: p.to);
      var sum = const SiteTotals();
      final rows = <List<Object?>>[];

      for (final s in sites) {
        final t = byId[s.id] ?? const SiteTotals();
        if (t.dayCount == 0 && t.investedPaise == 0 && t.receivedPaise == 0) continue;
        sum = sum + t;
        rows.add([
          s.name,
          s.city ?? '',
          SiteStatus.label(s.status),
          t.dayCount,
          t.workerDays,
          t.investedPaise,
          t.receivedPaise,
          t.receivedPaise - t.investedPaise,
        ]);
      }
      rows.sort((a, b) => (b[5] as int).compareTo(a[5] as int));

      tables.add(ReportTable(
        title: p.label,
        note: '${Fmt.dateNum(p.from)} to ${Fmt.dateNum(p.to)}'
            '${rows.isEmpty ? ' — nothing recorded' : ''}',
        columns: const [
          ReportColumn('Site', width: 2),
          ReportColumn('City', width: 1.2),
          ReportColumn('Status', width: .9),
          ReportColumn('Days', type: Cell.count, width: .6),
          ReportColumn('Worker days', type: Cell.count, width: .9),
          ReportColumn('Invested', type: Cell.money, width: 1.4),
          ReportColumn('Received', type: Cell.money, width: 1.4),
          ReportColumn('Profit', type: Cell.money, width: 1.4),
        ],
        rows: rows,
      ));

      compare.add([
        p.label,
        rows.length,
        sum.dayCount,
        sum.workerDays,
        sum.investedPaise,
        sum.receivedPaise,
        sum.profitPaise,
      ]);
      figures.add(ReportFigure(p.label, sum.investedPaise));
    }

    return ReportDoc(
      title: 'Historical Site Report',
      subtitle: periods.isEmpty
          ? 'No period selected'
          : '${periods.length} periods  •  ${sites.length} sites',
      letterhead: _letterhead(ReportRequest(kind: ReportKind.site, sites: sites, user: user)),
      meta: [
        ('Sites', '${sites.length}'),
        ('Periods', periods.map((p) => p.label).join(', ')),
      ],
      figures: figures,
      tables: [
        ReportTable(
          title: 'Period comparison',
          columns: const [
            ReportColumn('Period', width: 1.6),
            ReportColumn('Sites active', type: Cell.count, width: .9),
            ReportColumn('Days', type: Cell.count, width: .7),
            ReportColumn('Worker days', type: Cell.count, width: .9),
            ReportColumn('Invested', type: Cell.money, width: 1.4),
            ReportColumn('Received', type: Cell.money, width: 1.4),
            ReportColumn('Profit', type: Cell.money, width: 1.4),
          ],
          rows: compare,
        ),
        ...tables,
      ],
      footnote: 'Site figures only. A site appears in a period only if it has '
          'activity inside that period.',
    );
  }
}
