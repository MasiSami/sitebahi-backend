/// Masters and side ledgers: labour, materials + inventory, machinery,
/// work items, measurements, RA bills, site payments, issues/tasks, documents.
library;

import 'package:sqflite/sqflite.dart';

import '../core/db.dart';
import '../core/models.dart';

/// Shared soft-delete plumbing so each master repo stays a few lines long.
mixin _Soft {
  Database get d => AppDb.instance.db;
  String get table;

  Future<void> softDelete(String id) async {
    await d.transaction((tx) async {
      await tx.update(table, {'deleted_at': nowMs()}, where: 'id = ?', whereArgs: [id]);
      await enqueueOutbox(tx, entity: table, entityId: id, op: 'delete');
    });
  }

  Future<void> purge(String id) => d.delete(table, where: 'id = ?', whereArgs: [id]);
}

// ---------------------------------------------------------------------------

class LabourRepo with _Soft {
  const LabourRepo();

  @override
  String get table => 'labour';

  Future<List<Labour>> list({String? siteId, bool activeOnly = true, String? query}) async {
    final where = <String>['deleted_at IS NULL'];
    final args = <Object?>[];
    if (activeOnly) where.add('active = 1');
    if (siteId != null) {
      where.add('(site_id = ? OR site_id IS NULL)');
      args.add(siteId);
    }
    if (query != null && query.trim().isNotEmpty) {
      where.add('(lower(name) LIKE ? OR lower(category) LIKE ? OR ifnull(phone,\'\') LIKE ?)');
      final q = '%${query.trim().toLowerCase()}%';
      args.addAll([q, q, q]);
    }
    final rows = await d.query(table,
        where: where.join(' AND '), whereArgs: args.isEmpty ? null : args, orderBy: 'category ASC, name ASC');
    return rows.map(Labour.fromMap).toList();
  }

  Future<Labour> save(Labour l) async {
    final t = nowMs();
    final id = l.id.isEmpty ? newId() : l.id;
    final map = l.toMap()
      ..['id'] = id
      ..['updated_at'] = t;
    final exists = await d.query(table, columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    await d.transaction((tx) async {
      if (exists.isEmpty) {
        map['created_at'] = t;
        await tx.insert(table, map);
        await enqueueOutbox(tx, entity: table, entityId: id, op: 'insert');
      } else {
        await tx.update(table, map, where: 'id = ?', whereArgs: [id]);
        await enqueueOutbox(tx, entity: table, entityId: id, op: 'update');
      }
    });
    return Labour.fromMap(map);
  }

  /// Per-worker paid / outstanding across the whole site, from the ledger.
  Future<List<({Labour worker, int days, int earned, int paid})>> ledger(String siteId) async {
    final rows = await d.rawQuery(
      '''SELECT l.*, COUNT(e.id) dcount,
                COALESCE(SUM(e.amount_paise),0) earned,
                COALESCE(SUM(e.paid_paise),0)   paid
         FROM labour l
         LEFT JOIN day_entries e ON e.labour_id = l.id AND e.deleted_at IS NULL AND e.site_id = ?
         WHERE l.deleted_at IS NULL AND (l.site_id = ? OR l.site_id IS NULL)
         GROUP BY l.id ORDER BY earned DESC, l.name ASC''',
      [siteId, siteId],
    );
    return rows
        .map((r) => (
              worker: Labour.fromMap(r),
              days: asInt(r['dcount']),
              earned: asInt(r['earned']),
              paid: asInt(r['paid']),
            ))
        .toList();
  }
}

// ---------------------------------------------------------------------------

class MaterialRepo with _Soft {
  const MaterialRepo();

  @override
  String get table => 'materials';

  Future<List<MaterialItem>> list({String? siteId, String? query, String? category, bool lowStockOnly = false}) async {
    final where = <String>['deleted_at IS NULL'];
    final args = <Object?>[];
    if (siteId != null) {
      where.add('(site_id = ? OR site_id IS NULL)');
      args.add(siteId);
    }
    if (category != null && category.isNotEmpty && category != 'all') {
      where.add('category = ?');
      args.add(category);
    }
    if (query != null && query.trim().isNotEmpty) {
      where.add('(lower(name) LIKE ? OR lower(category) LIKE ?)');
      final q = '%${query.trim().toLowerCase()}%';
      args.addAll([q, q]);
    }
    if (lowStockOnly) where.add('min_qty > 0 AND stock_qty <= min_qty');
    final rows = await d.query(table,
        where: where.join(' AND '), whereArgs: args.isEmpty ? null : args, orderBy: 'category ASC, name ASC');
    return rows.map(MaterialItem.fromMap).toList();
  }

  Future<MaterialItem?> byId(String id) async {
    final rows = await d.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : MaterialItem.fromMap(rows.first);
  }

  Future<MaterialItem> save(MaterialItem m) async {
    final t = nowMs();
    final id = m.id.isEmpty ? newId() : m.id;
    final map = m.toMap()
      ..['id'] = id
      ..['updated_at'] = t;
    final exists = await d.query(table, columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    await d.transaction((tx) async {
      if (exists.isEmpty) {
        map['created_at'] = t;
        map['stock_qty'] = m.stockQty != 0 ? m.stockQty : m.openingQty;
        await tx.insert(table, map);
        await enqueueOutbox(tx, entity: table, entityId: id, op: 'insert');
      } else {
        await tx.update(table, map, where: 'id = ?', whereArgs: [id]);
        await enqueueOutbox(tx, entity: table, entityId: id, op: 'update');
      }
    });
    return MaterialItem.fromMap(map);
  }

  /// Stock movement. `in` for a purchase / delivery, `out` for consumption,
  /// `adjust` to set an absolute correction (delta is derived by the caller).
  Future<void> move({
    required String materialId,
    required String type,
    required double qty,
    int ratePaise = 0,
    String? siteId,
    String? siteDayId,
    int? date,
    String? ref,
    String? remark,
  }) async {
    final t = nowMs();
    final delta = switch (type) {
      'in' => qty,
      'out' => -qty,
      _ => qty,
    };
    await d.transaction((tx) async {
      await tx.insert('inventory_txns', {
        'id': newId(),
        'material_id': materialId,
        'site_id': siteId,
        'site_day_id': siteDayId,
        'type': type,
        'qty': qty,
        'rate_paise': ratePaise,
        'amount_paise': (qty * ratePaise).round(),
        'date': date ?? t,
        'ref': ref,
        'remark': remark,
        'created_at': t,
      });
      await tx.rawUpdate(
        'UPDATE materials SET stock_qty = stock_qty + ?, updated_at = ? WHERE id = ?',
        [delta, t, materialId],
      );
    });
  }

  Future<List<Map<String, Object?>>> txns(String materialId, {int limit = 200}) => d.query(
        'inventory_txns',
        where: 'material_id = ? AND deleted_at IS NULL',
        whereArgs: [materialId],
        orderBy: 'date DESC, created_at DESC',
        limit: limit,
      );

  Future<int> stockValue({String? siteId}) async {
    final r = await d.rawQuery(
      'SELECT COALESCE(SUM(stock_qty * rate_paise),0) v FROM materials WHERE deleted_at IS NULL'
      '${siteId != null ? ' AND (site_id = ? OR site_id IS NULL)' : ''}',
      siteId != null ? [siteId] : null,
    );
    return asInt(r.first['v']);
  }

  Future<List<String>> categories() async {
    final rows = await d.rawQuery('SELECT DISTINCT category FROM materials WHERE deleted_at IS NULL ORDER BY category');
    return rows.map((r) => asStr(r['category'])).where((e) => e.isNotEmpty).toList();
  }
}

// ---------------------------------------------------------------------------

class MachineRepo with _Soft {
  const MachineRepo();

  @override
  String get table => 'machinery';

  Future<List<Machine>> list({String? siteId, bool activeOnly = true, String? query}) async {
    final where = <String>['deleted_at IS NULL'];
    final args = <Object?>[];
    if (activeOnly) where.add('active = 1');
    if (siteId != null) {
      where.add('(site_id = ? OR site_id IS NULL)');
      args.add(siteId);
    }
    if (query != null && query.trim().isNotEmpty) {
      where.add('(lower(name) LIKE ? OR lower(type) LIKE ? OR lower(ifnull(reg_no,\'\')) LIKE ?)');
      final q = '%${query.trim().toLowerCase()}%';
      args.addAll([q, q, q]);
    }
    final rows = await d.query(table,
        where: where.join(' AND '), whereArgs: args.isEmpty ? null : args, orderBy: 'type ASC, name ASC');
    return rows.map(Machine.fromMap).toList();
  }

  Future<Machine> save(Machine m) async {
    final t = nowMs();
    final id = m.id.isEmpty ? newId() : m.id;
    final map = m.toMap()
      ..['id'] = id
      ..['updated_at'] = t;
    final exists = await d.query(table, columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    await d.transaction((tx) async {
      if (exists.isEmpty) {
        map['created_at'] = t;
        await tx.insert(table, map);
        await enqueueOutbox(tx, entity: table, entityId: id, op: 'insert');
      } else {
        await tx.update(table, map, where: 'id = ?', whereArgs: [id]);
        await enqueueOutbox(tx, entity: table, entityId: id, op: 'update');
      }
    });
    return Machine.fromMap(map);
  }

  /// Hours, running cost and fuel per machine, straight from the day ledger.
  Future<List<({Machine machine, double hours, int cost, double fuelLitres, int fuelCost})>> usage(String siteId) async {
    final rows = await d.rawQuery(
      '''SELECT m.*,
           COALESCE(SUM(CASE WHEN e.kind = 'machinery' THEN e.hours ELSE 0 END),0)        hrs,
           COALESCE(SUM(CASE WHEN e.kind = 'machinery' THEN e.amount_paise ELSE 0 END),0) cost,
           COALESCE(SUM(CASE WHEN e.kind = 'fuel' THEN e.qty ELSE 0 END),0)               ltr,
           COALESCE(SUM(CASE WHEN e.kind = 'fuel' THEN e.amount_paise ELSE 0 END),0)      fcost
         FROM machinery m
         LEFT JOIN day_entries e ON e.machinery_id = m.id AND e.deleted_at IS NULL AND e.site_id = ?
         WHERE m.deleted_at IS NULL AND (m.site_id = ? OR m.site_id IS NULL)
         GROUP BY m.id ORDER BY cost DESC, m.name ASC''',
      [siteId, siteId],
    );
    return rows
        .map((r) => (
              machine: Machine.fromMap(r),
              hours: asDouble(r['hrs']),
              cost: asInt(r['cost']),
              fuelLitres: asDouble(r['ltr']),
              fuelCost: asInt(r['fcost']),
            ))
        .toList();
  }
}

// ---------------------------------------------------------------------------

class WorkItemRepo with _Soft {
  const WorkItemRepo();

  @override
  String get table => 'work_items';

  Future<List<WorkItem>> list(String siteId) async {
    final rows = await d.query(table,
        where: 'site_id = ? AND deleted_at IS NULL', whereArgs: [siteId], orderBy: 'sort_order ASC, name ASC');
    return rows.map(WorkItem.fromMap).toList();
  }

  Future<WorkItem> save(WorkItem w) async {
    final t = nowMs();
    final id = w.id.isEmpty ? newId() : w.id;
    final map = w.toMap()
      ..['id'] = id
      ..['updated_at'] = t;
    final exists = await d.query(table, columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (exists.isEmpty) {
      map['created_at'] = t;
      final n = await d.rawQuery('SELECT COALESCE(MAX(sort_order),0)+1 n FROM $table WHERE site_id = ?', [w.siteId]);
      map['sort_order'] = w.sortOrder > 0 ? w.sortOrder : asInt(n.first['n'], 1);
      await d.insert(table, map);
    } else {
      await d.update(table, map, where: 'id = ?', whereArgs: [id]);
    }
    return WorkItem.fromMap(map);
  }

  Future<void> setDone(String id, double doneQty) =>
      d.update(table, {'done_qty': doneQty, 'updated_at': nowMs()}, where: 'id = ?', whereArgs: [id]);

  /// Planned-value weighted progress for the site.
  Future<({double percent, int planned, int earned})> progress(String siteId) async {
    final items = await list(siteId);
    var planned = 0, earned = 0;
    for (final w in items) {
      planned += w.weightPaise;
      earned += w.earnedPaise;
    }
    final double pct = planned == 0 ? 0 : (earned / planned * 100).clamp(0, 100).toDouble();
    return (percent: pct, planned: planned, earned: earned);
  }
}

// ---------------------------------------------------------------------------

class MeasurementRepo with _Soft {
  const MeasurementRepo();

  @override
  String get table => 'measurements';

  /// Geometry for every supported shape. Single source of truth so the
  /// Measurement Book and the Calculators agree to the last decimal.
  static double compute({
    required String shape,
    double nos = 1,
    double length = 0,
    double width = 0,
    double height = 0,
    double deduction = 0,
  }) {
    final base = switch (shape) {
      'rect' => length * width,
      'square' => length * length,
      'triangle' => 0.5 * length * width,
      'circle' => 3.141592653589793 * length * length, // length = radius
      'cuboid' => length * width * height,
      'cylinder' => 3.141592653589793 * length * length * height,
      'trapezoid' => 0.5 * (length + width) * height,
      'linear' => length,
      _ => length * width * height,
    };
    return (nos * base) - deduction;
  }

  static String unitFor(String shape) => switch (shape) {
        'rect' || 'square' || 'triangle' || 'circle' || 'trapezoid' => 'm²',
        'cuboid' || 'cylinder' => 'm³',
        'linear' => 'm',
        _ => 'm³',
      };

  static const shapes = ['rect', 'square', 'triangle', 'circle', 'trapezoid', 'cuboid', 'cylinder', 'linear'];

  static String shapeLabel(String s) => switch (s) {
        'rect' => 'Rectangle (L × W)',
        'square' => 'Square (L × L)',
        'triangle' => 'Triangle (½ × B × H)',
        'circle' => 'Circle (π r²)',
        'trapezoid' => 'Trapezoid (½ (a+b) h)',
        'cuboid' => 'Cuboid (L × W × H)',
        'cylinder' => 'Cylinder (π r² h)',
        'linear' => 'Running length',
        _ => s,
      };

  Future<List<Measurement>> list(String siteId, {String? siteDayId, String? workItemId, int? limit}) async {
    final where = <String>['site_id = ?', 'deleted_at IS NULL'];
    final args = <Object?>[siteId];
    if (siteDayId != null) {
      where.add('site_day_id = ?');
      args.add(siteDayId);
    }
    if (workItemId != null) {
      where.add('work_item_id = ?');
      args.add(workItemId);
    }
    final rows = await d.query(table,
        where: where.join(' AND '), whereArgs: args, orderBy: 'date DESC, created_at DESC', limit: limit);
    return rows.map(Measurement.fromMap).toList();
  }

  Future<Measurement> save(Measurement m) async {
    final t = nowMs();
    final id = m.id.isEmpty ? newId() : m.id;
    final result = compute(
      shape: m.shape,
      nos: m.nos,
      length: m.length,
      width: m.width,
      height: m.height,
      deduction: m.deduction,
    );
    final map = m.toMap()
      ..['id'] = id
      ..['result'] = result
      ..['unit'] = m.unit.isEmpty ? unitFor(m.shape) : m.unit
      ..['updated_at'] = t;
    final exists = await d.query(table, columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (exists.isEmpty) {
      map['created_at'] = t;
      await d.insert(table, map);
    } else {
      await d.update(table, map, where: 'id = ?', whereArgs: [id]);
    }
    return Measurement.fromMap(map);
  }

  Future<double> totalFor(String siteId, {String? workItemId}) async {
    final rows = await d.rawQuery(
      'SELECT COALESCE(SUM(result),0) v FROM $table WHERE site_id = ? AND deleted_at IS NULL'
      '${workItemId != null ? ' AND work_item_id = ?' : ''}',
      workItemId != null ? [siteId, workItemId] : [siteId],
    );
    return asDouble(rows.first['v']);
  }
}

// ---------------------------------------------------------------------------

class BillingRepo with _Soft {
  const BillingRepo();

  @override
  String get table => 'ra_bills';

  Future<List<RaBill>> bills(String siteId) async {
    final rows = await d.query(table,
        where: 'site_id = ? AND deleted_at IS NULL', whereArgs: [siteId], orderBy: 'date DESC, created_at DESC');
    return rows.map(RaBill.fromMap).toList();
  }

  Future<RaBill?> bill(String id) async {
    final rows = await d.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : RaBill.fromMap(rows.first);
  }

  Future<List<RaBillItem>> items(String billId) async {
    final rows = await d.query('ra_bill_items', where: 'ra_bill_id = ?', whereArgs: [billId], orderBy: 'sort_order ASC');
    return rows.map(RaBillItem.fromMap).toList();
  }

  Future<String> nextNumber(String siteId) async {
    final r = await d.rawQuery('SELECT COUNT(*) c FROM $table WHERE site_id = ? AND deleted_at IS NULL', [siteId]);
    return 'RA-${asInt(r.first['c']) + 1}';
  }

  /// Saves the bill and its items, recomputing gross/tax/net from the items so
  /// the stored totals can never contradict the lines.
  Future<RaBill> save(RaBill bill, List<RaBillItem> lines) async {
    final t = nowMs();
    final id = bill.id.isEmpty ? newId() : bill.id;
    final gross = lines.fold<int>(0, (s, l) => s + l.amountPaise);
    final thisBill = gross - bill.previousPaise;
    final retention = (thisBill * bill.retentionPercent / 100).round();
    final taxable = thisBill - bill.deductionPaise - retention;
    final tax = (taxable * bill.taxPercent / 100).round();
    final net = taxable + tax;

    final map = bill.toMap()
      ..['id'] = id
      ..['gross_paise'] = gross
      ..['retention_paise'] = retention
      ..['tax_paise'] = tax
      ..['net_paise'] = net
      ..['updated_at'] = t;

    await d.transaction((tx) async {
      final exists = await tx.query(table, columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
      if (exists.isEmpty) {
        map['created_at'] = t;
        await tx.insert(table, map);
      } else {
        await tx.update(table, map, where: 'id = ?', whereArgs: [id]);
      }
      await tx.delete('ra_bill_items', where: 'ra_bill_id = ?', whereArgs: [id]);
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        await tx.insert('ra_bill_items', l.toMap()
          ..['id'] = l.id.isEmpty ? newId() : l.id
          ..['ra_bill_id'] = id
          ..['sort_order'] = i);
      }
      await enqueueOutbox(tx, entity: table, entityId: id, op: exists.isEmpty ? 'insert' : 'update');
    });
    return RaBill.fromMap(map);
  }

  Future<void> setStatus(String id, String status) =>
      d.update(table, {'status': status, 'updated_at': nowMs()}, where: 'id = ?', whereArgs: [id]);

  // ----- site payments -----------------------------------------------------

  Future<List<SitePayment>> payments(String siteId, {String? direction}) async {
    final where = <String>['site_id = ?', 'deleted_at IS NULL'];
    final args = <Object?>[siteId];
    if (direction != null) {
      where.add('direction = ?');
      args.add(direction);
    }
    final rows = await d.query('site_payments', where: where.join(' AND '), whereArgs: args, orderBy: 'date DESC');
    return rows.map(SitePayment.fromMap).toList();
  }

  /// A payment against a bill can never exceed the bill's outstanding amount.
  Future<({bool ok, String? error})> savePayment(SitePayment p) async {
    if (p.raBillId != null) {
      final b = await bill(p.raBillId!);
      if (b != null) {
        final already = asInt((await d.rawQuery(
          'SELECT COALESCE(SUM(amount_paise),0) v FROM site_payments WHERE ra_bill_id = ? AND deleted_at IS NULL AND id != ?',
          [p.raBillId, p.id],
        ))
            .first['v']);
        if (already + p.amountPaise > b.netPaise) {
          return (ok: false, error: 'Total received would exceed the bill net of ${b.netPaise ~/ 100}.');
        }
      }
    }

    final t = nowMs();
    final id = p.id.isEmpty ? newId() : p.id;
    final map = p.toMap()
      ..['id'] = id
      ..['updated_at'] = t;
    await d.transaction((tx) async {
      final exists = await tx.query('site_payments', columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
      if (exists.isEmpty) {
        map['created_at'] = t;
        await tx.insert('site_payments', map);
      } else {
        await tx.update('site_payments', map, where: 'id = ?', whereArgs: [id]);
      }
      if (p.raBillId != null) {
        await tx.rawUpdate(
          'UPDATE ra_bills SET received_paise = (SELECT COALESCE(SUM(amount_paise),0) FROM site_payments '
          'WHERE ra_bill_id = ? AND deleted_at IS NULL), updated_at = ? WHERE id = ?',
          [p.raBillId, t, p.raBillId],
        );
      }
    });
    return (ok: true, error: null);
  }

  /// One transaction, like [savePayment], because the bill's `received_paise` is
  /// a cached column and this is the only other thing that writes it. Two
  /// separate statements left a window where the receipt was gone and the bill
  /// still claimed the money.
  Future<void> deletePayment(String id) async {
    await d.transaction((tx) async {
      final rows = await tx.query('site_payments',
          columns: ['ra_bill_id'], where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return;
      await tx.update('site_payments', {'deleted_at': nowMs()}, where: 'id = ?', whereArgs: [id]);
      final billId = rows.first['ra_bill_id'] as String?;
      if (billId != null) {
        await tx.rawUpdate(
          'UPDATE ra_bills SET received_paise = (SELECT COALESCE(SUM(amount_paise),0) FROM site_payments '
          'WHERE ra_bill_id = ? AND deleted_at IS NULL) WHERE id = ?',
          [billId, billId],
        );
      }
    });
  }

  Future<({int billed, int received, int outstanding})> summary(String siteId) async {
    final r = await d.rawQuery(
      'SELECT COALESCE(SUM(net_paise),0) billed, COALESCE(SUM(received_paise),0) recd '
      'FROM ra_bills WHERE site_id = ? AND deleted_at IS NULL',
      [siteId],
    );
    final billed = asInt(r.first['billed']);
    final recd = asInt(r.first['recd']);
    return (billed: billed, received: recd, outstanding: (billed - recd).clamp(0, billed));
  }
}

// ---------------------------------------------------------------------------

class IssueRepo with _Soft {
  const IssueRepo();

  @override
  String get table => 'issues';

  Future<List<Issue>> list({String? siteId, String? kind, String? status, bool openOnly = false}) async {
    final where = <String>['i.deleted_at IS NULL'];
    final args = <Object?>[];
    if (siteId != null) {
      where.add('i.site_id = ?');
      args.add(siteId);
    }
    if (kind != null) {
      where.add('i.kind = ?');
      args.add(kind);
    }
    if (status != null && status != 'all') {
      where.add('i.status = ?');
      args.add(status);
    }
    if (openOnly) where.add("i.status IN ('open','in_progress')");
    final rows = await d.rawQuery(
      '''SELECT i.* FROM issues i JOIN sites s ON s.id = i.site_id
         WHERE ${where.join(' AND ')} AND s.deleted_at IS NULL
         ORDER BY CASE i.priority WHEN 'critical' THEN 0 WHEN 'high' THEN 1 WHEN 'medium' THEN 2 ELSE 3 END,
                  ifnull(i.due_date, 9e18) ASC, i.created_at DESC''',
      args,
    );
    return rows.map(Issue.fromMap).toList();
  }

  Future<Issue> save(Issue i) async {
    final t = nowMs();
    final id = i.id.isEmpty ? newId() : i.id;
    final map = i.toMap()
      ..['id'] = id
      ..['updated_at'] = t;
    final exists = await d.query(table, columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (exists.isEmpty) {
      map['created_at'] = i.createdAt == 0 ? t : i.createdAt;
      await d.insert(table, map);
    } else {
      await d.update(table, map, where: 'id = ?', whereArgs: [id]);
    }
    return Issue.fromMap(map);
  }

  Future<void> setStatus(String id, String status) => d.update(
        table,
        {
          'status': status,
          'resolved_at': (status == 'resolved' || status == 'closed') ? nowMs() : null,
          'updated_at': nowMs(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<int> openCount({String? siteId}) async {
    final r = await d.rawQuery(
      "SELECT COUNT(*) c FROM issues WHERE deleted_at IS NULL AND status IN ('open','in_progress')"
      '${siteId != null ? ' AND site_id = ?' : ''}',
      siteId != null ? [siteId] : null,
    );
    return asInt(r.first['c']);
  }
}

// ---------------------------------------------------------------------------

class DocumentRepo with _Soft {
  const DocumentRepo();

  @override
  String get table => 'documents';

  Future<List<DocumentFile>> list({String? siteId, String? siteDayId, String? type, int? limit}) async {
    final where = <String>['deleted_at IS NULL'];
    final args = <Object?>[];
    if (siteId != null) {
      where.add('site_id = ?');
      args.add(siteId);
    }
    if (siteDayId != null) {
      where.add('site_day_id = ?');
      args.add(siteDayId);
    }
    if (type != null && type != 'all') {
      where.add('type = ?');
      args.add(type);
    }
    final rows = await d.query(table,
        where: where.join(' AND '), whereArgs: args.isEmpty ? null : args, orderBy: 'created_at DESC', limit: limit);
    return rows.map(DocumentFile.fromMap).toList();
  }

  Future<DocumentFile> add(DocumentFile f) async {
    final map = f.toMap()
      ..['id'] = f.id.isEmpty ? newId() : f.id
      ..['created_at'] = f.createdAt == 0 ? nowMs() : f.createdAt;
    // Enqueued like every other write. A day photo that exists only on the phone
    // that took it is the exact complaint this app is meant to answer, so the row
    // has to be in the outbox for the sync to have anything to send.
    await d.transaction((tx) async {
      await tx.insert(table, map);
      await enqueueOutbox(tx, entity: table, entityId: asStr(map['id']), op: 'insert');
    });
    return DocumentFile.fromMap(map);
  }

  Future<int> count({String? siteDayId}) async {
    final r = await d.rawQuery(
      'SELECT COUNT(*) c FROM documents WHERE deleted_at IS NULL${siteDayId != null ? ' AND site_day_id = ?' : ''}',
      siteDayId != null ? [siteDayId] : null,
    );
    return asInt(r.first['c']);
  }
}

// ---------------------------------------------------------------------------

/// Rates agreed with contractors — the "what we said we'd pay" book.
///
/// Kept beside the masters rather than inside [DayRepo] because a rate is not a
/// day's fact: it outlives the day, and the point of storing it is to be able to
/// check a day's bill against what was agreed weeks earlier.
class WorkRateRepo with _Soft {
  const WorkRateRepo();

  @override
  String get table => 'work_rates';

  /// [siteId] null returns everything; a site id returns that site's rates plus
  /// the standing rates that apply everywhere.
  Future<List<WorkRate>> list({String? siteId, bool activeOnly = false, String? query}) async {
    final where = <String>['deleted_at IS NULL'];
    final args = <Object?>[];
    if (activeOnly) where.add('active = 1');
    if (siteId != null) {
      where.add('(site_id = ? OR site_id IS NULL)');
      args.add(siteId);
    }
    if (query != null && query.trim().isNotEmpty) {
      where.add("(lower(party_name) LIKE ? OR lower(work) LIKE ?)");
      final q = '%${query.trim().toLowerCase()}%';
      args.addAll([q, q]);
    }
    final rows = await d.query(
      table,
      where: where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'active DESC, sort_order ASC, updated_at DESC',
    );
    return rows.map(WorkRate.fromMap).toList();
  }

  Future<WorkRate> save(WorkRate r) async {
    final t = nowMs();
    final id = r.id.isEmpty ? newId() : r.id;
    final map = r.toMap()
      ..['id'] = id
      ..['updated_at'] = t;
    final exists = await d.query(table, columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    await d.transaction((tx) async {
      if (exists.isEmpty) {
        map['created_at'] = t;
        await tx.insert(table, map);
        await enqueueOutbox(tx, entity: table, entityId: id, op: 'insert');
      } else {
        await tx.update(table, map, where: 'id = ?', whereArgs: [id]);
        await enqueueOutbox(tx, entity: table, entityId: id, op: 'update');
      }
    });
    return WorkRate.fromMap(map);
  }

  Future<void> setActive(String id, bool active) async {
    await d.transaction((tx) async {
      await tx.update(table, {'active': active ? 1 : 0, 'updated_at': nowMs()},
          where: 'id = ?', whereArgs: [id]);
      await enqueueOutbox(tx, entity: table, entityId: id, op: 'update');
    });
  }

  Future<int> count({bool activeOnly = true}) async {
    final r = await d.rawQuery('SELECT COUNT(*) c FROM work_rates '
        'WHERE deleted_at IS NULL${activeOnly ? ' AND active = 1' : ''}');
    return asInt(r.first['c']);
  }

  /// How much has actually been paid against each rate, per site:
  /// `rateId -> siteId -> paise`.
  ///
  /// Derived from the ledger on every read rather than cached on the rate row.
  /// A stored "paid so far" would be a second copy of a number the day entries
  /// already hold, and the two would eventually disagree — after an edit, a
  /// delete, or a day that got unlocked and corrected. One query for the whole
  /// screen keeps it honest and still costs a single index scan.
  Future<Map<String, Map<String, int>>> paidByRate() async {
    final rows = await d.rawQuery(
      'SELECT work_rate_id rid, site_id sid, COALESCE(SUM(amount_paise),0) amt '
      'FROM day_entries WHERE work_rate_id IS NOT NULL AND deleted_at IS NULL '
      'GROUP BY work_rate_id, site_id',
    );
    final out = <String, Map<String, int>>{};
    for (final r in rows) {
      (out[asStr(r['rid'])] ??= <String, int>{})[asStr(r['sid'])] = asInt(r['amt']);
    }
    return out;
  }

  /// Every payment made against one rate, newest first — what the pay sheet
  /// shows so nobody pays the same instalment twice.
  Future<List<DayEntry>> payments(String rateId, {String? siteId}) async {
    final args = <Object?>[rateId];
    var where = 'work_rate_id = ? AND deleted_at IS NULL';
    if (siteId != null) {
      where += ' AND site_id = ?';
      args.add(siteId);
    }
    final rows = await d.query('day_entries', where: where, whereArgs: args, orderBy: 'date DESC, created_at DESC');
    return rows.map(DayEntry.fromMap).toList();
  }
}

// ---------------------------------------------------------------------------

class CalcRepo {
  const CalcRepo();

  Database get _d => AppDb.instance.db;

  Future<List<CalcHistoryEntry>> history({String? calcId, int limit = 60}) async {
    final rows = await _d.query('calc_history',
        where: calcId == null ? null : 'calc_id = ?',
        whereArgs: calcId == null ? null : [calcId],
        orderBy: 'pinned DESC, created_at DESC',
        limit: limit);
    return rows.map(CalcHistoryEntry.fromMap).toList();
  }

  Future<void> log(CalcHistoryEntry e) async {
    await _d.insert('calc_history', e.toMap()
      ..['id'] = e.id.isEmpty ? newId() : e.id
      ..['created_at'] = e.createdAt == 0 ? nowMs() : e.createdAt);
    // keep the local history bounded — this table is a convenience, not a ledger
    await _d.rawDelete(
      'DELETE FROM calc_history WHERE pinned = 0 AND id NOT IN '
      '(SELECT id FROM calc_history WHERE pinned = 0 ORDER BY created_at DESC LIMIT 300)',
    );
  }

  Future<void> togglePin(String id, bool pinned) =>
      _d.update('calc_history', {'pinned': pinned ? 1 : 0}, where: 'id = ?', whereArgs: [id]);

  Future<void> deleteHistory(String id) => _d.delete('calc_history', where: 'id = ?', whereArgs: [id]);
  Future<void> clearHistory() => _d.delete('calc_history', where: 'pinned = 0');

  Future<Set<String>> favorites() async {
    final rows = await _d.query('calc_favorites');
    return rows.map((r) => asStr(r['calc_id'])).toSet();
  }

  Future<void> setFavorite(String calcId, bool fav) async {
    if (fav) {
      await _d.insert('calc_favorites', {'calc_id': calcId, 'created_at': nowMs()},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await _d.delete('calc_favorites', where: 'calc_id = ?', whereArgs: [calcId]);
    }
  }

  Future<List<CustomFormula>> formulas() async {
    final rows = await _d.query('custom_formulas', where: 'deleted_at IS NULL', orderBy: 'name ASC');
    return rows.map(CustomFormula.fromMap).toList();
  }

  Future<CustomFormula> saveFormula(CustomFormula f) async {
    final t = nowMs();
    final id = f.id.isEmpty ? newId() : f.id;
    final map = f.toMap()
      ..['id'] = id
      ..['updated_at'] = t;
    final exists = await _d.query('custom_formulas', columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (exists.isEmpty) {
      map['created_at'] = t;
      await _d.insert('custom_formulas', map);
    } else {
      await _d.update('custom_formulas', map, where: 'id = ?', whereArgs: [id]);
    }
    return CustomFormula.fromMap(map);
  }

  Future<void> deleteFormula(String id) =>
      _d.update('custom_formulas', {'deleted_at': nowMs()}, where: 'id = ?', whereArgs: [id]);
}
