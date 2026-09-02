/// Sites / days / line-items — the core ledger.
///
/// The one rule that keeps the app fast AND always correct: `site_days` carries
/// cached per-bucket rollups, and [DayRepo.recompute] is the *only* thing that
/// writes them. Every entry insert/update/delete calls it inside the same
/// transaction, so a day total, a site total and the all-sites dashboard can
/// never drift from the line items.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';

class SiteRepo {
  const SiteRepo();

  Database get _d => AppDb.instance.db;

  Future<List<Site>> list({String? query, String? status, bool includeDeleted = false}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (!includeDeleted) where.add('deleted_at IS NULL');
    if (status != null && status.isNotEmpty && status != 'all') {
      where.add('status = ?');
      args.add(status);
    }
    if (query != null && query.trim().isNotEmpty) {
      final q = '%${query.trim().toLowerCase()}%';
      where.add('(lower(name) LIKE ? OR lower(ifnull(city,\'\')) LIKE ? OR lower(ifnull(client_name,\'\')) LIKE ? '
          'OR lower(ifnull(code,\'\')) LIKE ? OR lower(ifnull(state,\'\')) LIKE ? OR lower(ifnull(incharge,\'\')) LIKE ?)');
      args.addAll([q, q, q, q, q, q]);
    }
    final rows = await _d.query(
      'sites',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'pinned DESC, sort_order ASC, created_at DESC',
    );
    return rows.map(Site.fromMap).toList();
  }

  Future<int> countActive() async {
    final r = await _d.rawQuery(
      "SELECT COUNT(*) c FROM sites WHERE deleted_at IS NULL AND status IN ('active','delayed')",
    );
    return asInt(r.first['c']);
  }

  Future<int> countLive() async {
    final r = await _d.rawQuery('SELECT COUNT(*) c FROM sites WHERE deleted_at IS NULL');
    return asInt(r.first['c']);
  }

  Future<Site?> byId(String id) async {
    final rows = await _d.query('sites', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Site.fromMap(rows.first);
  }

  Future<Site> create(Site draft) async {
    final t = nowMs();
    final site = Site(
      id: draft.id.isEmpty ? newId() : draft.id,
      name: draft.name.trim(),
      code: draft.code,
      clientName: draft.clientName,
      city: draft.city,
      state: draft.state,
      address: draft.address,
      status: draft.status,
      projectValuePaise: draft.projectValuePaise,
      budgetPaise: draft.budgetPaise,
      startDate: draft.startDate ?? todayKey(),
      endDate: draft.endDate,
      progressPercent: draft.progressPercent,
      progressManual: draft.progressManual,
      incharge: draft.incharge,
      contact: draft.contact,
      notes: draft.notes,
      pinned: draft.pinned,
      sortOrder: draft.sortOrder,
      createdAt: t,
      updatedAt: t,
    );
    await _d.transaction((tx) async {
      await tx.insert('sites', site.toMap());
      await enqueueOutbox(tx, entity: 'sites', entityId: site.id, op: 'insert');
      await writeAudit(tx, action: 'site.create', entity: 'sites', entityId: site.id, detail: site.name);
    });
    return site;
  }

  Future<void> update(Site site) async {
    final m = site.copyWith(updatedAt: nowMs()).toMap();
    await _d.transaction((tx) async {
      await tx.update('sites', m, where: 'id = ?', whereArgs: [site.id]);
      await enqueueOutbox(tx, entity: 'sites', entityId: site.id, op: 'update');
      await writeAudit(tx, action: 'site.update', entity: 'sites', entityId: site.id, detail: site.name);
    });
  }

  Future<void> setStatus(String id, String status) async {
    await _d.transaction((tx) async {
      await tx.update('sites', {'status': status, 'updated_at': nowMs()}, where: 'id = ?', whereArgs: [id]);
      await enqueueOutbox(tx, entity: 'sites', entityId: id, op: 'update');
      await writeAudit(tx, action: 'site.status', entity: 'sites', entityId: id, detail: status);
    });
  }

  Future<void> togglePin(String id, bool pinned) => _d.update(
        'sites',
        {'pinned': pinned ? 1 : 0, 'updated_at': nowMs()},
        where: 'id = ?',
        whereArgs: [id],
      );

  /// Soft delete — the site vanishes from every list but the ledger survives
  /// for the audit trail and can be restored.
  Future<void> delete(String id) async {
    final t = nowMs();
    await _d.transaction((tx) async {
      await tx.update('sites', {'deleted_at': t, 'updated_at': t}, where: 'id = ?', whereArgs: [id]);
      await tx.update('site_days', {'deleted_at': t}, where: 'site_id = ? AND deleted_at IS NULL', whereArgs: [id]);
      await tx.update('day_entries', {'deleted_at': t}, where: 'site_id = ? AND deleted_at IS NULL', whereArgs: [id]);
      await enqueueOutbox(tx, entity: 'sites', entityId: id, op: 'delete');
      await writeAudit(tx, action: 'site.delete', entity: 'sites', entityId: id);
    });
  }

  /// Undo of [delete], and only of [delete].
  ///
  /// `delete` stamps the site, its days and its entries with one timestamp, so
  /// the undo matches on that exact value rather than clearing `deleted_at`
  /// wholesale. A day the user had already removed by hand, and every entry
  /// inside it, was stamped earlier and stays removed — which is the difference
  /// between undoing a delete and undoing every delete that ever happened to
  /// this site. Restoring used to bring all of them back.
  Future<void> restore(String id) async {
    final rows = await _d.query('sites', columns: ['deleted_at'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    final stamp = asIntOrNull(rows.first['deleted_at']);
    if (stamp == null) return; // not deleted — nothing to undo
    await _d.transaction((tx) async {
      await tx.update('sites', {'deleted_at': null, 'updated_at': nowMs()}, where: 'id = ?', whereArgs: [id]);
      await tx.update('site_days', {'deleted_at': null},
          where: 'site_id = ? AND deleted_at = ?', whereArgs: [id, stamp]);
      await tx.update('day_entries', {'deleted_at': null},
          where: 'site_id = ? AND deleted_at = ?', whereArgs: [id, stamp]);
      await writeAudit(tx, action: 'site.restore', entity: 'sites', entityId: id);
    });
  }

  /// Tables that hold a site's rows behind a *nullable* `site_id` and no foreign
  /// key, so SQLite will not take them when the site row goes. `NULL` means
  /// "company wide" in every one of them, which is exactly why the column had to
  /// stay nullable — and exactly why `WHERE site_id = ?` is the right sweep: it
  /// takes the rows that were created for this site and leaves the company-wide
  /// ones alone.
  static const _orphanTables = <String>[
    'labour',
    'materials', // its `inventory_txns` follow via ON DELETE CASCADE
    'machinery',
    'documents', // files handled separately below
    'alerts',
    'calc_history',
  ];

  /// Permanent, and it has to mean it: the recycle bin promises "erased for
  /// good", there is no undo, and a purge that leaves rows behind is a promise
  /// broken about somebody's data.
  ///
  /// This used to be a single `DELETE FROM sites`, on the belief — written in the
  /// comment — that every child table cascaded. Seven of them do: `site_days`
  /// (and `day_entries` under it), `work_items`, `measurements`, `ra_bills` (and
  /// `ra_bill_items`), `site_payments`, `issues` and `work_rates` all declare
  /// `FOREIGN KEY(site_id) REFERENCES sites(id) ON DELETE CASCADE`. The six in
  /// [_orphanTables] do not, so every worker, material, machine, document and
  /// alert recorded against the site stayed in the database pointing at an id
  /// that no longer existed — the alerts even kept counting towards the unread
  /// badge while refusing to open, and the photos kept their bytes on the phone.
  ///
  /// The file deletion lives here rather than in a caller because there is only
  /// one honest place for it: one call, one promise. `lib/data` otherwise touches
  /// no files, and this is the deliberate exception.
  Future<void> purge(String id) async {
    // Read before the rows go. Attachments are stored under `docs/<siteId>/`, so
    // the directory covers the normal case; the paths cover anything that was
    // ever stored elsewhere.
    final docs = await _d.query('documents',
        columns: ['file_path'], where: 'site_id = ?', whereArgs: [id]);

    await _d.transaction((tx) async {
      for (final t in _orphanTables) {
        await tx.delete(t, where: 'site_id = ?', whereArgs: [id]);
      }
      await tx.delete('sites', where: 'id = ?', whereArgs: [id]);
      await enqueueOutbox(tx, entity: 'sites', entityId: id, op: 'purge');
      await writeAudit(tx, action: 'site.purge', entity: 'sites', entityId: id);
    });

    // Rows first, files second, and a failure to unlink is swallowed: the ledger
    // is already gone, and refusing the whole purge over one file locked by the
    // OS would leave the user staring at a site they were told was erased.
    for (final r in docs) {
      final path = asStr(r['file_path']);
      if (path.isEmpty) continue;
      try {
        final f = File(path);
        if (f.existsSync()) await f.delete();
      } on Object {
        // Nothing to do about it, and nothing worth failing for.
      }
    }
    try {
      final dir = Directory(p.join((await AppDb.instance.filesDir('docs')).path, id));
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on Object {
      // Same reasoning.
    }
  }

  Future<List<Site>> recycleBin() async {
    final rows = await _d.query('sites', where: 'deleted_at IS NOT NULL', orderBy: 'deleted_at DESC');
    return rows.map(Site.fromMap).toList();
  }

  // -------------------------------------------------------------------------
  // totals
  // -------------------------------------------------------------------------

  static const _sumCols = '''
      COALESCE(SUM(expense_paise),0)     AS expense,
      COALESCE(SUM(received_paise),0)    AS received,
      COALESCE(SUM(unpaid_paise),0)      AS unpaid,
      COALESCE(SUM(worker_count),0)      AS workers,
      COUNT(*)                           AS days,
      COALESCE(SUM(labour_paise),0)      AS labour,
      COALESCE(SUM(contractor_paise),0)  AS contractor,
      COALESCE(SUM(material_paise),0)    AS material,
      COALESCE(SUM(machinery_paise),0)   AS machinery,
      COALESCE(SUM(fuel_paise),0)        AS fuel,
      COALESCE(SUM(transport_paise),0)   AS transport,
      COALESCE(SUM(management_paise),0)  AS management,
      COALESCE(SUM(other_paise),0)       AS other''';

  static SiteTotals _totalsFrom(Map<String, Object?> r, int projectValue) {
    final received = asInt(r['received']);
    return SiteTotals(
      investedPaise: asInt(r['expense']),
      receivedPaise: received,
      projectValuePaise: projectValue,
      outstandingPaise: (projectValue - received).clamp(0, projectValue == 0 ? 0 : projectValue),
      unpaidPaise: asInt(r['unpaid']),
      dayCount: asInt(r['days']),
      workerDays: asInt(r['workers']),
      byKind: {
        EntryKind.labour: asInt(r['labour']),
        EntryKind.contractor: asInt(r['contractor']),
        EntryKind.material: asInt(r['material']),
        EntryKind.machinery: asInt(r['machinery']),
        EntryKind.fuel: asInt(r['fuel']),
        EntryKind.transport: asInt(r['transport']),
        EntryKind.management: asInt(r['management']),
        EntryKind.other: asInt(r['other']),
        EntryKind.received: received,
      },
    );
  }

  Future<SiteTotals> totals(String siteId, {int? fromDate, int? toDate}) async {
    final args = <Object?>[siteId];
    var where = 'site_id = ? AND deleted_at IS NULL';
    if (fromDate != null) {
      where += ' AND date >= ?';
      args.add(fromDate);
    }
    if (toDate != null) {
      where += ' AND date <= ?';
      args.add(toDate);
    }
    final rows = await _d.rawQuery('SELECT $_sumCols FROM site_days WHERE $where', args);
    final site = await byId(siteId);
    return _totalsFrom(rows.first, site?.projectValuePaise ?? 0);
  }

  /// Company-wide roll-up for the dashboard. Single aggregate query.
  Future<SiteTotals> totalsAll({int? fromDate, int? toDate, List<String>? siteIds}) async {
    final args = <Object?>[];
    var where = 'd.deleted_at IS NULL AND s.deleted_at IS NULL';
    if (fromDate != null) {
      where += ' AND d.date >= ?';
      args.add(fromDate);
    }
    if (toDate != null) {
      where += ' AND d.date <= ?';
      args.add(toDate);
    }
    if (siteIds != null && siteIds.isNotEmpty) {
      where += ' AND d.site_id IN (${List.filled(siteIds.length, '?').join(',')})';
      args.addAll(siteIds);
    }
    final cols = _sumCols.replaceAllMapped(RegExp(r'SUM\((\w+)\)'), (m) => 'SUM(d.${m[1]})');
    final rows = await _d.rawQuery(
      'SELECT $cols FROM site_days d JOIN sites s ON s.id = d.site_id WHERE $where',
      args,
    );
    final pv = await _d.rawQuery(
      'SELECT COALESCE(SUM(project_value_paise),0) v FROM sites WHERE deleted_at IS NULL'
      '${siteIds != null && siteIds.isNotEmpty ? ' AND id IN (${List.filled(siteIds.length, '?').join(',')})' : ''}',
      siteIds != null && siteIds.isNotEmpty ? siteIds : null,
    );
    return _totalsFrom(rows.first, asInt(pv.first['v']));
  }

  /// Totals for EVERY site in one query — this is what the home grid uses so
  /// that N sites cost 1 query, not N.
  Future<Map<String, SiteTotals>> totalsBySite({int? fromDate, int? toDate}) async {
    final args = <Object?>[];
    var where = 'deleted_at IS NULL';
    if (fromDate != null) {
      where += ' AND date >= ?';
      args.add(fromDate);
    }
    if (toDate != null) {
      where += ' AND date <= ?';
      args.add(toDate);
    }
    final rows = await _d.rawQuery('SELECT site_id, $_sumCols FROM site_days WHERE $where GROUP BY site_id', args);
    final pvRows = await _d.rawQuery('SELECT id, project_value_paise FROM sites WHERE deleted_at IS NULL');
    final pv = {for (final r in pvRows) asStr(r['id']): asInt(r['project_value_paise'])};

    final out = <String, SiteTotals>{};
    for (final r in rows) {
      final id = asStr(r['site_id']);
      out[id] = _totalsFrom(r, pv[id] ?? 0);
    }
    // sites with zero days still need a (zeroed) entry
    for (final entry in pv.entries) {
      out.putIfAbsent(entry.key, () => SiteTotals(projectValuePaise: entry.value, outstandingPaise: entry.value));
    }
    return out;
  }

  /// Daily expense across all sites for a single date (dashboard "today" tile).
  Future<int> expenseOn(int dateKey) async {
    final r = await _d.rawQuery(
      'SELECT COALESCE(SUM(d.expense_paise),0) v FROM site_days d JOIN sites s ON s.id = d.site_id '
      'WHERE d.date = ? AND d.deleted_at IS NULL AND s.deleted_at IS NULL',
      [dateKey],
    );
    return asInt(r.first['v']);
  }

  /// Expense per day for the last [days] days — feeds the dashboard sparkline.
  Future<List<({int date, int paise})>> expenseTrend({String? siteId, int days = 30}) async {
    final from = dayKey(DateTime.now().subtract(Duration(days: days - 1)));
    final args = <Object?>[from];
    var where = 'd.date >= ? AND d.deleted_at IS NULL AND s.deleted_at IS NULL';
    if (siteId != null) {
      where += ' AND d.site_id = ?';
      args.add(siteId);
    }
    final rows = await _d.rawQuery(
      'SELECT d.date dt, COALESCE(SUM(d.expense_paise),0) v FROM site_days d '
      'JOIN sites s ON s.id = d.site_id WHERE $where GROUP BY d.date ORDER BY d.date',
      args,
    );
    return rows.map((r) => (date: asInt(r['dt']), paise: asInt(r['v']))).toList();
  }

  /// Recomputes weighted progress from work items when the site is not manual.
  Future<void> refreshProgress(String siteId) async {
    final site = await byId(siteId);
    if (site == null || site.progressManual) return;
    final rows = await _d.query('work_items', where: 'site_id = ? AND deleted_at IS NULL', whereArgs: [siteId]);
    var planned = 0.0, earned = 0.0;
    for (final r in rows) {
      final wi = WorkItem.fromMap(r);
      planned += wi.weightPaise;
      earned += wi.earnedPaise;
    }
    final pct = planned == 0 ? 0.0 : (earned / planned * 100).clamp(0, 100).toDouble();
    await _d.update('sites', {'progress_percent': pct, 'updated_at': nowMs()}, where: 'id = ?', whereArgs: [siteId]);
  }
}

// ---------------------------------------------------------------------------

class DayRepo {
  const DayRepo();

  Database get _d => AppDb.instance.db;

  Future<List<SiteDay>> days(String siteId, {int? fromDate, int? toDate, bool ascending = false}) async {
    final args = <Object?>[siteId];
    var where = 'site_id = ? AND deleted_at IS NULL';
    if (fromDate != null) {
      where += ' AND date >= ?';
      args.add(fromDate);
    }
    if (toDate != null) {
      where += ' AND date <= ?';
      args.add(toDate);
    }
    final rows = await _d.query(
      'site_days',
      where: where,
      whereArgs: args,
      orderBy: ascending ? 'date ASC' : 'date DESC',
    );
    return rows.map(SiteDay.fromMap).toList();
  }

  Future<SiteDay?> day(String id) async {
    final rows = await _d.query('site_days', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : SiteDay.fromMap(rows.first);
  }

  Future<SiteDay?> byDate(String siteId, int dateKey) async {
    final rows = await _d.query(
      'site_days',
      where: 'site_id = ? AND date = ? AND deleted_at IS NULL',
      whereArgs: [siteId, dateKey],
      limit: 1,
    );
    return rows.isEmpty ? null : SiteDay.fromMap(rows.first);
  }

  /// Adds (or revives) the day for [dateKey]. Idempotent: calling twice for the
  /// same date returns the same row rather than creating a duplicate.
  Future<SiteDay> addDay(String siteId, {int? dateKey}) async {
    final date = dateKey ?? await _nextFreeDate(siteId);
    final existing = await _d.query('site_days', where: 'site_id = ? AND date = ?', whereArgs: [siteId, date], limit: 1);
    if (existing.isNotEmpty) {
      final row = existing.first;
      if (row['deleted_at'] != null) {
        await _d.transaction((tx) async {
          await tx.update('site_days', {'deleted_at': null, 'updated_at': nowMs()},
              where: 'id = ?', whereArgs: [row['id']]);
          // The day comes back empty, because that is what "Add new day" means:
          // the entries that went with it stay removed. The rollups are
          // recomputed rather than trusted — a row soft-deleted by an older
          // build still carries the totals it had at the time, and `recomputeAll`
          // never repairs them because it skips deleted days.
          await _recomputeTx(tx, asStr(row['id']));
          await _renumberTx(tx, siteId);
        });
      }
      return (await day(asStr(row['id'])))!;
    }

    final t = nowMs();
    final d = SiteDay(id: newId(), siteId: siteId, dayNumber: 0, date: date, createdAt: t, updatedAt: t);
    await _d.transaction((tx) async {
      await tx.insert('site_days', d.toMap());
      await enqueueOutbox(tx, entity: 'site_days', entityId: d.id, op: 'insert', parentEntity: 'sites', parentId: siteId);
      await _renumberTx(tx, siteId);
    });
    return (await day(d.id))!;
  }

  /// Next unused calendar day: the day after the latest recorded one, or today.
  Future<int> _nextFreeDate(String siteId) async {
    final r = await _d.rawQuery(
      'SELECT MAX(date) m FROM site_days WHERE site_id = ? AND deleted_at IS NULL',
      [siteId],
    );
    final maxDate = asIntOrNull(r.first['m']);
    final today = todayKey();
    if (maxDate == null) return today;
    final next = dayKey(DateTime.fromMillisecondsSinceEpoch(maxDate).add(const Duration(days: 1)));
    return next > today ? next : (next == today ? today : next);
  }

  Future<void> updateDay(SiteDay d) async {
    await _d.transaction((tx) async {
      await tx.update(
        'site_days',
        {
          'date': d.date,
          'weather': d.weather,
          'work_done': d.workDone,
          'notes': d.notes,
          'locked': d.locked ? 1 : 0,
          'updated_at': nowMs(),
        },
        where: 'id = ?',
        whereArgs: [d.id],
      );
      // date may have moved — keep entries and numbering aligned
      await tx.update('day_entries', {'date': d.date}, where: 'site_day_id = ?', whereArgs: [d.id]);
      await enqueueOutbox(tx, entity: 'site_days', entityId: d.id, op: 'update');
      await _renumberTx(tx, d.siteId);
    });
  }

  Future<void> deleteDay(String id) async {
    final d = await day(id);
    if (d == null) return;
    final t = nowMs();
    await _d.transaction((tx) async {
      await tx.update('site_days', {'deleted_at': t, 'updated_at': t}, where: 'id = ?', whereArgs: [id]);
      // `AND deleted_at IS NULL` so an entry the user had already removed keeps
      // its own stamp. [restore] tells "removed with its parent" from "removed by
      // hand" by comparing stamps, and overwriting them here made every earlier
      // deletion look like part of this one.
      await tx.update('day_entries', {'deleted_at': t},
          where: 'site_day_id = ? AND deleted_at IS NULL', whereArgs: [id]);
      // The rollups on this row are a cache, and nothing else recomputes a
      // deleted day — `recomputeAll` skips them. Left alone they kept the money
      // the day held, and `addDay` revives this very row for the same date one
      // tap later: remove the last day, press Add new day, and the day came back
      // showing a total with no line items behind it.
      await _recomputeTx(tx, id);
      await enqueueOutbox(tx, entity: 'site_days', entityId: id, op: 'delete');
      await writeAudit(tx, action: 'day.delete', entity: 'site_days', entityId: id, detail: Fmt.date(d.date));
      await _renumberTx(tx, d.siteId);
    });
  }

  /// Day 1, Day 2, Day 3 … always follow calendar order, even when the user
  /// back-fills a missed date.
  Future<void> _renumberTx(DatabaseExecutor tx, String siteId) async {
    final rows = await tx.query(
      'site_days',
      columns: ['id', 'day_number'],
      where: 'site_id = ? AND deleted_at IS NULL',
      whereArgs: [siteId],
      orderBy: 'date ASC',
    );
    for (var i = 0; i < rows.length; i++) {
      if (asInt(rows[i]['day_number']) != i + 1) {
        await tx.update('site_days', {'day_number': i + 1}, where: 'id = ?', whereArgs: [rows[i]['id']]);
      }
    }
  }

  // ----- line items --------------------------------------------------------

  Future<List<DayEntry>> entries(String dayId, {String? kind}) async {
    final args = <Object?>[dayId];
    var where = 'site_day_id = ? AND deleted_at IS NULL';
    if (kind != null) {
      where += ' AND kind = ?';
      args.add(kind);
    }
    final rows = await _d.query('day_entries', where: where, whereArgs: args, orderBy: 'kind ASC, sort_order ASC, created_at ASC');
    return rows.map(DayEntry.fromMap).toList();
  }

  /// Grouped by bucket, ready for the Day Details sections.
  Future<Map<String, List<DayEntry>>> entriesByKind(String dayId) async {
    final all = await entries(dayId);
    final out = <String, List<DayEntry>>{};
    for (final e in all) {
      (out[e.kind] ??= []).add(e);
    }
    return out;
  }

  Future<DayEntry> addEntry(DayEntry draft) async {
    final t = nowMs();
    final orderRow = await _d.rawQuery(
      'SELECT COALESCE(MAX(sort_order),0)+1 n FROM day_entries WHERE site_day_id = ? AND kind = ?',
      [draft.siteDayId, draft.kind],
    );
    final e = DayEntry(
      id: draft.id.isEmpty ? newId() : draft.id,
      siteDayId: draft.siteDayId,
      siteId: draft.siteId,
      date: draft.date,
      kind: draft.kind,
      category: draft.category,
      title: draft.title,
      qty: draft.qty,
      unit: draft.unit,
      ratePaise: draft.ratePaise,
      amountPaise: draft.amountPaise,
      paidPaise: draft.paidPaise,
      people: draft.people,
      hours: draft.hours,
      vendor: draft.vendor,
      billNo: draft.billNo,
      remark: draft.remark,
      materialId: draft.materialId,
      labourId: draft.labourId,
      machineryId: draft.machineryId,
      workRateId: draft.workRateId,
      sortOrder: draft.sortOrder > 0 ? draft.sortOrder : asInt(orderRow.first['n'], 1),
      createdAt: t,
      updatedAt: t,
    );
    await _d.transaction((tx) async {
      await tx.insert('day_entries', e.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await enqueueOutbox(tx, entity: 'day_entries', entityId: e.id, op: 'insert',
          parentEntity: 'site_days', parentId: e.siteDayId);
      await _recomputeTx(tx, e.siteDayId);
    });
    return e;
  }

  Future<void> updateEntry(DayEntry e) async {
    await _d.transaction((tx) async {
      await tx.update('day_entries', e.toMap()..['updated_at'] = nowMs(), where: 'id = ?', whereArgs: [e.id]);
      await enqueueOutbox(tx, entity: 'day_entries', entityId: e.id, op: 'update');
      await _recomputeTx(tx, e.siteDayId);
    });
  }

  Future<void> deleteEntry(String id) async {
    final rows = await _d.query('day_entries', columns: ['site_day_id'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    final dayId = asStr(rows.first['site_day_id']);
    await _d.transaction((tx) async {
      await tx.update('day_entries', {'deleted_at': nowMs()}, where: 'id = ?', whereArgs: [id]);
      await enqueueOutbox(tx, entity: 'day_entries', entityId: id, op: 'delete');
      await _recomputeTx(tx, dayId);
    });
  }

  /// Copies every line item of [fromDayId] onto [toDayId] — "same crew as
  /// yesterday" is the single most common data entry action on a site.
  Future<int> copyEntries({required String fromDayId, required String toDayId}) async {
    final target = await day(toDayId);
    if (target == null) return 0;
    final src = await entries(fromDayId);
    if (src.isEmpty) return 0;
    final t = nowMs();
    await _d.transaction((tx) async {
      for (final e in src) {
        final copy = DayEntry(
          id: newId(),
          siteDayId: toDayId,
          siteId: target.siteId,
          date: target.date,
          kind: e.kind,
          category: e.category,
          title: e.title,
          qty: e.qty,
          unit: e.unit,
          ratePaise: e.ratePaise,
          amountPaise: e.amountPaise,
          paidPaise: 0,
          people: e.people,
          hours: e.hours,
          vendor: e.vendor,
          billNo: null,
          remark: e.remark,
          materialId: e.materialId,
          labourId: e.labourId,
          machineryId: e.machineryId,
          workRateId: e.workRateId,
          sortOrder: e.sortOrder,
          createdAt: t,
          updatedAt: t,
        );
        await tx.insert('day_entries', copy.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await _recomputeTx(tx, toDayId);
    });
    return src.length;
  }

  /// Marks a whole crew for one day in a single pass.
  ///
  /// One `day_entries` row per worker, which is exactly what
  /// `ux_entry_labour_day` allows — so this upserts by `labour_id` instead of
  /// inserting blindly. A worker who was marked earlier and is missing from
  /// [marks] is treated as removed from the day and soft-deleted, which is what
  /// makes the screen a register rather than an append-only list.
  ///
  /// [shift] scales the worker's agreed rate: 1 for a full day, 0.5 for a half
  /// day, 1.5 for a day plus overtime.
  Future<({int added, int changed, int removed})> markAttendance({
    required String dayId,
    required List<({Labour worker, double shift, int ratePaise})> marks,
  }) async {
    final d = await day(dayId);
    if (d == null) return (added: 0, changed: 0, removed: 0);

    final existing = await _d.query('day_entries',
        columns: ['id', 'labour_id'],
        where: 'site_day_id = ? AND labour_id IS NOT NULL AND deleted_at IS NULL',
        whereArgs: [dayId]);
    final byLabour = {for (final r in existing) asStr(r['labour_id']): asStr(r['id'])};

    final t = nowMs();
    var added = 0, changed = 0, removed = 0;

    await _d.transaction((tx) async {
      final orderRow = await tx.rawQuery(
        'SELECT COALESCE(MAX(sort_order),0) n FROM day_entries WHERE site_day_id = ? AND kind = ?',
        [dayId, EntryKind.labour],
      );
      var order = asInt(orderRow.first['n']);

      for (final m in marks) {
        final rate = m.ratePaise > 0 ? m.ratePaise : m.worker.dailyRatePaise;
        final amount = (rate * m.shift).round();
        final priorId = byLabour.remove(m.worker.id);
        final row = DayEntry(
          id: priorId ?? newId(),
          siteDayId: dayId,
          siteId: d.siteId,
          date: d.date,
          kind: EntryKind.labour,
          category: m.worker.category,
          title: m.worker.name,
          qty: m.shift,
          unit: 'day',
          ratePaise: rate,
          amountPaise: amount,
          people: 1,
          labourId: m.worker.id,
          sortOrder: priorId != null ? 0 : ++order,
          createdAt: t,
          updatedAt: t,
        ).toMap();
        if (priorId == null) {
          await tx.insert('day_entries', row);
          await enqueueOutbox(tx, entity: 'day_entries', entityId: asStr(row['id']), op: 'insert',
              parentEntity: 'site_days', parentId: dayId);
          added++;
        } else {
          // Keep the row's own place in the list and whatever was already paid
          // against it — only the marked figures change.
          row.remove('sort_order');
          row.remove('created_at');
          row.remove('paid_paise');
          await tx.update('day_entries', row, where: 'id = ?', whereArgs: [priorId]);
          await enqueueOutbox(tx, entity: 'day_entries', entityId: priorId, op: 'update');
          changed++;
        }
      }

      for (final id in byLabour.values) {
        await tx.update('day_entries', {'deleted_at': t, 'updated_at': t}, where: 'id = ?', whereArgs: [id]);
        await enqueueOutbox(tx, entity: 'day_entries', entityId: id, op: 'delete');
        removed++;
      }

      await _recomputeTx(tx, dayId);
    });

    return (added: added, changed: changed, removed: removed);
  }

  /// Who is already marked on this day, by worker id — the register's starting
  /// state.
  Future<Map<String, DayEntry>> attendance(String dayId) async {
    final rows = await _d.query('day_entries',
        where: 'site_day_id = ? AND labour_id IS NOT NULL AND deleted_at IS NULL', whereArgs: [dayId]);
    final out = <String, DayEntry>{};
    for (final r in rows) {
      final e = DayEntry.fromMap(r);
      if (e.labourId != null) out[e.labourId!] = e;
    }
    return out;
  }

  Future<void> recompute(String dayId) => _d.transaction((tx) => _recomputeTx(tx, dayId));


  /// The single writer of the cached rollups.
  Future<void> _recomputeTx(DatabaseExecutor tx, String dayId) async {
    final rows = await tx.rawQuery(
      '''SELECT kind,
              COALESCE(SUM(amount_paise),0) amt,
              COALESCE(SUM(paid_paise),0)   paid,
              COALESCE(SUM(CASE WHEN people > 0 THEN people ELSE 0 END),0) ppl
         FROM day_entries
         WHERE site_day_id = ? AND deleted_at IS NULL
         GROUP BY kind''',
      [dayId],
    );

    final byKind = <String, int>{};
    var unpaid = 0, workers = 0;
    for (final r in rows) {
      final k = asStr(r['kind']);
      final amt = asInt(r['amt']);
      byKind[k] = amt;
      if (k != EntryKind.received) unpaid += (amt - asInt(r['paid'])).clamp(0, amt);
      if (k == EntryKind.labour) workers += asInt(r['ppl']);
    }
    final expense = EntryKind.expenses.fold<int>(0, (s, k) => s + (byKind[k] ?? 0));

    await tx.update(
      'site_days',
      {
        'labour_paise': byKind[EntryKind.labour] ?? 0,
        'contractor_paise': byKind[EntryKind.contractor] ?? 0,
        'material_paise': byKind[EntryKind.material] ?? 0,
        'machinery_paise': byKind[EntryKind.machinery] ?? 0,
        'fuel_paise': byKind[EntryKind.fuel] ?? 0,
        'transport_paise': byKind[EntryKind.transport] ?? 0,
        'management_paise': byKind[EntryKind.management] ?? 0,
        'other_paise': byKind[EntryKind.other] ?? 0,
        'expense_paise': expense,
        'received_paise': byKind[EntryKind.received] ?? 0,
        'unpaid_paise': unpaid,
        'worker_count': workers,
        'updated_at': nowMs(),
      },
      where: 'id = ?',
      whereArgs: [dayId],
    );
  }

  /// Repairs every cached rollup in the database. Cheap insurance, run on boot
  /// after a crash or a restore.
  Future<int> recomputeAll() async {
    final rows = await _d.query('site_days', columns: ['id'], where: 'deleted_at IS NULL');
    await _d.transaction((tx) async {
      for (final r in rows) {
        await _recomputeTx(tx, asStr(r['id']));
      }
    });
    return rows.length;
  }

  // ----- cross-day queries used by reports & the labour/material screens ----

  /// Every line item of one bucket across a site, newest first.
  Future<List<DayEntry>> entriesOfKind(String siteId, String kind, {int? fromDate, int? toDate, int? limit}) async {
    final args = <Object?>[siteId, kind];
    var where = 'site_id = ? AND kind = ? AND deleted_at IS NULL';
    if (fromDate != null) {
      where += ' AND date >= ?';
      args.add(fromDate);
    }
    if (toDate != null) {
      where += ' AND date <= ?';
      args.add(toDate);
    }
    final rows = await _d.query('day_entries', where: where, whereArgs: args, orderBy: 'date DESC', limit: limit);
    return rows.map(DayEntry.fromMap).toList();
  }

  /// Category totals inside one bucket — "which material ate the money".
  Future<List<({String category, double qty, int amount, int count})>> categoryBreakdown(
    String kind, {
    String? siteId,
    int? fromDate,
    int? toDate,
  }) async {
    final args = <Object?>[kind];
    var where = 'e.kind = ? AND e.deleted_at IS NULL AND s.deleted_at IS NULL';
    if (siteId != null) {
      where += ' AND e.site_id = ?';
      args.add(siteId);
    }
    if (fromDate != null) {
      where += ' AND e.date >= ?';
      args.add(fromDate);
    }
    if (toDate != null) {
      where += ' AND e.date <= ?';
      args.add(toDate);
    }
    final rows = await _d.rawQuery(
      '''SELECT CASE WHEN e.category = '' THEN 'Uncategorised' ELSE e.category END cat,
                COALESCE(SUM(e.qty),0) q, COALESCE(SUM(e.amount_paise),0) amt, COUNT(*) c
         FROM day_entries e JOIN sites s ON s.id = e.site_id
         WHERE $where GROUP BY cat ORDER BY amt DESC''',
      args,
    );
    return rows
        .map((r) => (category: asStr(r['cat']), qty: asDouble(r['q']), amount: asInt(r['amt']), count: asInt(r['c'])))
        .toList();
  }

  /// Unpaid line items across a site — the vendor/labour outstanding list.
  Future<List<DayEntry>> outstandingEntries({String? siteId, int? limit}) async {
    final args = <Object?>[];
    var where = "e.deleted_at IS NULL AND e.kind != 'received' AND e.paid_paise < e.amount_paise AND s.deleted_at IS NULL";
    if (siteId != null) {
      where += ' AND e.site_id = ?';
      args.add(siteId);
    }
    // Bound, not interpolated. An int cannot carry SQL today, but the moment
    // someone widens the parameter to accept a String — a page size read off a
    // setting, say — an interpolated LIMIT becomes an injection point, and it
    // would not look like one. A placeholder cannot become one.
    if (limit != null) args.add(limit);
    final rows = await _d.rawQuery(
      'SELECT e.* FROM day_entries e JOIN sites s ON s.id = e.site_id WHERE $where '
      'ORDER BY (e.amount_paise - e.paid_paise) DESC${limit != null ? ' LIMIT ?' : ''}',
      args,
    );
    return rows.map(DayEntry.fromMap).toList();
  }

  /// Distinct titles the user has typed before, for autocomplete.
  Future<List<String>> titleSuggestions(String kind, {String? category, int limit = 12}) async {
    final args = <Object?>[kind];
    var where = "kind = ? AND title != '' AND deleted_at IS NULL";
    if (category != null && category.isNotEmpty) {
      where += ' AND category = ?';
      args.add(category);
    }
    args.add(limit);
    final rows = await _d.rawQuery(
      'SELECT title, COUNT(*) c FROM day_entries WHERE $where GROUP BY title ORDER BY c DESC LIMIT ?',
      args,
    );
    return rows.map((r) => asStr(r['title'])).toList();
  }

  /// The rate this item was last bought at — prefills the rate field.
  Future<int?> lastRate(String kind, String category, {String? title}) async {
    final args = <Object?>[kind, category];
    var where = 'kind = ? AND category = ? AND rate_paise > 0 AND deleted_at IS NULL';
    if (title != null && title.isNotEmpty) {
      where += ' AND title = ?';
      args.add(title);
    }
    final rows = await _d.query('day_entries',
        columns: ['rate_paise'], where: where, whereArgs: args, orderBy: 'date DESC', limit: 1);
    return rows.isEmpty ? null : asInt(rows.first['rate_paise']);
  }
}
