/// "Erase forever" has to erase everything, and only this site's everything.
///
/// THE BUG
/// [SiteRepo.purge] was one statement — `DELETE FROM sites WHERE id = ?` — under
/// a comment that read "Cascades through every child table via FK". Half of that
/// was true. `site_days`, `day_entries`, `work_items`, `measurements`,
/// `ra_bills`, `site_payments`, `issues` and `work_rates` do cascade. `labour`,
/// `materials`, `machinery`, `documents`, `alerts` and `calc_history` carry a
/// *nullable* `site_id` with no foreign key at all, because in those tables NULL
/// means "company wide" — so every worker, material, machine, document row and
/// alert belonging to the site stayed in the database, pointing at an id that no
/// longer existed. The photos kept their bytes on the phone. The alerts kept
/// counting towards the unread badge while refusing to open.
///
/// WHAT IS PINNED HERE
///  * the six non-cascading tables lose this site's rows;
///  * `site_id IS NULL` — company-wide — rows survive, which is the whole reason
///    those columns are nullable and the reason a blanket wipe is wrong here;
///  * another site's rows survive, so "erase this one" never means "erase two";
///  * the attachment files leave the disk, not just the rows.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/data/site_repo.dart';

import 'helpers.dart';

const _sites = SiteRepo();
const _days = DayRepo();

Future<int> _count(String table, {String? where, List<Object?>? args}) async {
  final rows = await AppDb.instance.db.rawQuery(
    'SELECT COUNT(*) AS n FROM $table${where == null ? '' : ' WHERE $where'}',
    args,
  );
  return rows.first['n'] as int;
}

/// One row in each of the six tables that do not cascade, tied to [siteId], plus
/// a real file on disk behind the `documents` row.
Future<String> _fillOrphanTables(String siteId, {String suffix = ''}) async {
  final d = AppDb.instance.db;
  final t = nowMs();

  final root = await AppDb.instance.filesDir('docs');
  final dir = Directory(p.join(root.path, siteId));
  dir.createSync(recursive: true);
  final file = File(p.join(dir.path, 'slab-photo$suffix.jpg'));
  file.writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);

  await d.insert('labour', {
    'id': newId(), 'site_id': siteId, 'name': 'Ramzan$suffix', 'category': 'Mistri',
    'daily_rate_paise': 90000, 'created_at': t, 'updated_at': t,
  });
  await d.insert('materials', {
    'id': newId(), 'site_id': siteId, 'name': 'Cement$suffix',
    'created_at': t, 'updated_at': t,
  });
  await d.insert('machinery', {
    'id': newId(), 'site_id': siteId, 'name': 'JCB$suffix', 'type': 'JCB',
    'created_at': t, 'updated_at': t,
  });
  await d.insert('documents', {
    'id': newId(), 'site_id': siteId, 'title': 'Slab photo$suffix', 'type': 'photo',
    'file_path': file.path, 'size_bytes': 4, 'created_at': t,
  });
  await d.insert('alerts', {
    'id': newId(), 'type': 'delayed_site', 'site_id': siteId, 'title': 'Site is late$suffix',
    'dedupe_key': 'delayed_site:$siteId$suffix', 'created_at': t,
  });
  await d.insert('calc_history', {
    'id': newId(), 'calc_id': 'concrete', 'site_id': siteId,
    'result_text': '3.2 cum$suffix', 'created_at': t,
  });

  return file.path;
}

/// Company-wide rows: the ones a purge must never touch. Four of the six tables
/// can hold them — an alert and a calc entry with no site are equally valid.
Future<void> _fillCompanyWide() async {
  final d = AppDb.instance.db;
  final t = nowMs();
  await d.insert('labour', {
    'id': newId(), 'name': 'Firm supervisor', 'category': 'Supervisor',
    'created_at': t, 'updated_at': t,
  });
  await d.insert('materials', {
    'id': newId(), 'name': 'Shuttering plates', 'created_at': t, 'updated_at': t,
  });
  await d.insert('machinery', {
    'id': newId(), 'name': 'Firm mixer', 'created_at': t, 'updated_at': t,
  });
  await d.insert('calc_history', {
    'id': newId(), 'calc_id': 'steel', 'result_text': '410 kg', 'created_at': t,
  });
}

Future<Site> _siteWithADay(String name) async {
  final s = await _sites.create(
    Site(id: '', name: name, projectValuePaise: 4500000, createdAt: 0, updatedAt: 0),
  );
  final day = await _days.addDay(s.id);
  await _days.addEntry(DayEntry(
    id: '',
    siteDayId: day.id,
    siteId: s.id,
    date: day.date,
    kind: EntryKind.labour,
    category: 'Mistri',
    amountPaise: 90000,
    createdAt: 0,
    updatedAt: 0,
  ));
  return s;
}

void main() {
  useInMemoryDb();
  // `purge` deletes the site's attachment files, and the paths come from
  // path_provider.
  useTempFilesDir();

  group('SiteRepo.purge', () {
    test('takes the rows no foreign key would have taken', () async {
      final s = await _siteWithADay('Sharma Residency');
      await _fillOrphanTables(s.id);

      for (final t in ['labour', 'materials', 'machinery', 'documents', 'alerts', 'calc_history']) {
        expect(await _count(t, where: 'site_id = ?', args: [s.id]), 1,
            reason: 'the fixture must have something in $t to lose');
      }

      await _sites.purge(s.id);

      for (final t in ['labour', 'materials', 'machinery', 'documents', 'alerts', 'calc_history']) {
        expect(await _count(t, where: 'site_id = ?', args: [s.id]), 0,
            reason: 'THE BUG: $t kept its row pointing at a site that is gone');
      }
    });

    test('still takes the tables that do cascade', () async {
      final s = await _siteWithADay('Sharma Residency');
      expect(await _count('site_days'), 1);
      expect(await _count('day_entries'), 1);

      await _sites.purge(s.id);

      expect(await _count('sites'), 0);
      expect(await _count('site_days'), 0);
      expect(await _count('day_entries'), 0);
    });

    test('leaves company-wide rows alone', () async {
      final s = await _siteWithADay('Sharma Residency');
      await _fillOrphanTables(s.id);
      await _fillCompanyWide();

      await _sites.purge(s.id);

      // `site_id IS NULL` means "belongs to the firm, not to a site". Sweeping
      // these away would cost somebody their whole master list the first time
      // they emptied the recycle bin.
      expect(await _count('labour', where: 'site_id IS NULL'), 1);
      expect(await _count('materials', where: 'site_id IS NULL'), 1);
      expect(await _count('machinery', where: 'site_id IS NULL'), 1);
      expect(await _count('calc_history', where: 'site_id IS NULL'), 1);
    });

    test('leaves another site completely alone', () async {
      final keep = await _siteWithADay('Verma Bungalow');
      await _fillOrphanTables(keep.id, suffix: '-keep');
      final keepFile = File((await AppDb.instance.db
              .query('documents', columns: ['file_path'], where: 'site_id = ?', whereArgs: [keep.id]))
          .first['file_path']! as String);

      final gone = await _siteWithADay('Sharma Residency');
      await _fillOrphanTables(gone.id);

      await _sites.purge(gone.id);

      expect(await _count('sites'), 1);
      expect(await _count('site_days', where: 'site_id = ?', args: [keep.id]), 1);
      expect(await _count('day_entries', where: 'site_id = ?', args: [keep.id]), 1);
      for (final t in ['labour', 'materials', 'machinery', 'documents', 'alerts', 'calc_history']) {
        expect(await _count(t, where: 'site_id = ?', args: [keep.id]), 1,
            reason: '$t lost the other site\'s row');
      }
      expect(keepFile.existsSync(), isTrue, reason: 'the other site\'s photo was deleted');
    });

    test('deletes the attachment files, not just the rows', () async {
      final s = await _siteWithADay('Sharma Residency');
      final path = await _fillOrphanTables(s.id);
      expect(File(path).existsSync(), isTrue);

      await _sites.purge(s.id);

      // The row going and the bytes staying is the worst of both: the photo is
      // unreachable from the app and still filling the phone.
      expect(File(path).existsSync(), isFalse, reason: 'THE BUG: the photo stayed on disk');
      expect(Directory(p.dirname(path)).existsSync(), isFalse,
          reason: 'the site\'s docs folder should go with it');
    });

    test('a material\'s stock movements go with the material', () async {
      final s = await _siteWithADay('Sharma Residency');
      await _fillOrphanTables(s.id);
      final mat = (await AppDb.instance.db
          .query('materials', where: 'site_id = ?', whereArgs: [s.id])).first['id']! as String;
      await AppDb.instance.db.insert('inventory_txns', {
        'id': newId(), 'material_id': mat, 'site_id': s.id, 'type': 'in',
        'qty': 50, 'date': nowMs(), 'created_at': nowMs(),
      });
      expect(await _count('inventory_txns'), 1);

      await _sites.purge(s.id);

      // Not swept by site_id — carried by the FK on `material_id`. Worth pinning
      // because it is the one place the cascade does the work for us here.
      expect(await _count('inventory_txns'), 0);
    });
  });
}
