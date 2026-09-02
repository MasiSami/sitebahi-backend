/// Soft delete has to be undone by exactly one thing, and a revived day has to
/// be honest about what is in it.
///
/// TWO BUGS, ONE ROOT
/// `site_days` carries cached rollups and `DayRepo.recompute` is their only
/// writer, so a soft delete that skips it leaves a row remembering money that
/// no longer has line items behind it. Nothing repaired that row either:
/// `recomputeAll` only visits days where `deleted_at IS NULL`.
///
///  1. REMOVE THE LAST DAY, PRESS "ADD NEW DAY". `addDay` picks the day after
///     the latest *live* date, which is the date just removed, finds the
///     soft-deleted row and revives it — with the totals it had when it was
///     removed, while every entry inside it stayed soft-deleted. The card said
///     ₹10,800 and opening it showed nothing. One tap apart, not an edge case.
///
///  2. RESTORING A SITE BROUGHT BACK EVERY DAY EVER REMOVED. `SiteRepo.delete`
///     stamps the site, its days and its entries with one timestamp, but
///     `restore` cleared `deleted_at` for the whole site regardless of value —
///     so days and entries the user had deleted by hand, weeks earlier, came
///     back with it, and the site total jumped.
///
/// The fix is one idea in both places: a stamp identifies which deletion a row
/// belongs to, and an undo only undoes its own.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/data/site_repo.dart';

import 'helpers.dart';

const _sites = SiteRepo();
const _days = DayRepo();

Future<Site> _site() => _sites.create(
      Site(id: '', name: 'Sharma Residency', projectValuePaise: 4500000, createdAt: 0, updatedAt: 0),
    );

Future<DayEntry> _entry(SiteDay day, int paise, {String category = 'Mistri'}) => _days.addEntry(DayEntry(
      id: '',
      siteDayId: day.id,
      siteId: day.siteId,
      date: day.date,
      kind: EntryKind.labour,
      category: category,
      amountPaise: paise,
      people: 2,
      createdAt: 0,
      updatedAt: 0,
    ));

/// The cached rollup as it sits on the row, deleted or not — `days()` filters
/// deleted rows out, and the point of these tests is what the row remembers.
Future<int> _cachedExpense(String dayId) async {
  final rows = await AppDb.instance.db
      .query('site_days', columns: ['expense_paise'], where: 'id = ?', whereArgs: [dayId]);
  return rows.first['expense_paise']! as int;
}

Future<int> _liveEntries(String dayId) async {
  final rows = await AppDb.instance.db.rawQuery(
      'SELECT COUNT(*) n FROM day_entries WHERE site_day_id = ? AND deleted_at IS NULL', [dayId]);
  return rows.first['n'] as int;
}

void main() {
  useInMemoryDb();

  group('deleteDay', () {
    test('zeroes the rollups it is about to hide', () async {
      final s = await _site();
      final day = await _days.addDay(s.id);
      await _entry(day, 1080000);
      expect(await _cachedExpense(day.id), 1080000, reason: 'the fixture needs money in the day');

      await _days.deleteDay(day.id);

      // THE BUG: this stayed at 1080000, on a row that `addDay` revives.
      expect(await _cachedExpense(day.id), 0);
      expect(await _liveEntries(day.id), 0);
    });

    test('leaves an entry deleted earlier with its own stamp', () async {
      final s = await _site();
      final day = await _days.addDay(s.id);
      final early = await _entry(day, 500000, category: 'Helper');
      await _entry(day, 1080000);
      await _days.deleteEntry(early.id);
      final earlyStamp = (await AppDb.instance.db
              .query('day_entries', columns: ['deleted_at'], where: 'id = ?', whereArgs: [early.id]))
          .first['deleted_at']! as int;

      await _days.deleteDay(day.id);

      final after = (await AppDb.instance.db
              .query('day_entries', columns: ['deleted_at'], where: 'id = ?', whereArgs: [early.id]))
          .first['deleted_at']! as int;
      // Overwriting it made an entry the user removed by hand look like part of
      // the day's deletion, which is what `restore` reads to decide what to
      // bring back.
      expect(after, earlyStamp);
    });
  });

  group('addDay reviving a removed day', () {
    test('brings the day back empty, not carrying its old total', () async {
      final s = await _site();
      final day = await _days.addDay(s.id);
      await _entry(day, 1080000);
      await _days.deleteDay(day.id);

      // Exactly the two taps a user makes: the day removed was the latest, so
      // `_nextFreeDate` lands on its date again and this revives that row.
      final revived = await _days.addDay(s.id);
      expect(revived.id, day.id, reason: 'the same row, which is what makes this reachable');

      expect(revived.expensePaise, 0, reason: 'THE BUG: the card showed 1080000 with an empty list');
      expect(await _liveEntries(revived.id), 0);
      expect((await _sites.totals(s.id)).investedPaise, 0,
          reason: 'and the site total counted it again');
    });

    test('a day added for a fresh date is unaffected', () async {
      final s = await _site();
      final first = await _days.addDay(s.id);
      await _entry(first, 250000);
      final second = await _days.addDay(s.id);

      expect(second.id, isNot(first.id));
      expect(second.dayNumber, 2);
      expect((await _sites.totals(s.id)).investedPaise, 250000);
    });
  });

  group('SiteRepo.restore', () {
    test('brings back what the site delete took', () async {
      final s = await _site();
      final day = await _days.addDay(s.id);
      await _entry(day, 1080000);

      await _sites.delete(s.id);
      await _sites.restore(s.id);

      expect((await _sites.list()).length, 1);
      expect((await _days.days(s.id)).length, 1);
      expect(await _liveEntries(day.id), 1);
      expect((await _sites.totals(s.id)).investedPaise, 1080000);
    });

    test('does not bring back a day the user removed by hand first', () async {
      final s = await _site();
      final gone = await _days.addDay(s.id);
      await _entry(gone, 900000);
      final kept = await _days.addDay(s.id);
      await _entry(kept, 250000);

      await _days.deleteDay(gone.id);
      // A second apart at most, so this also pins that the match is by value and
      // not by "anything stamped around then".
      await _sites.delete(s.id);
      await _sites.restore(s.id);

      final live = await _days.days(s.id);
      expect(live.length, 1, reason: 'THE BUG: the removed day came back with the site');
      expect(live.single.id, kept.id);
      expect(await _liveEntries(gone.id), 0, reason: 'and so did its entries');
      expect((await _sites.totals(s.id)).investedPaise, 250000,
          reason: 'which is what made the total jump');
    });

    test('does not bring back an entry the user removed by hand first', () async {
      final s = await _site();
      final day = await _days.addDay(s.id);
      final gone = await _entry(day, 900000, category: 'Helper');
      await _entry(day, 250000);
      await _days.deleteEntry(gone.id);

      await _sites.delete(s.id);
      await _sites.restore(s.id);

      expect(await _liveEntries(day.id), 1);
      expect((await _sites.totals(s.id)).investedPaise, 250000);
    });

    test('a site that is not deleted is left alone', () async {
      final s = await _site();
      final day = await _days.addDay(s.id);
      final gone = await _entry(day, 900000);
      await _days.deleteEntry(gone.id);

      // No stamp to match, so there is nothing to undo — and in particular this
      // must not become a way to resurrect deleted entries by pressing restore
      // on a live site.
      await _sites.restore(s.id);

      expect(await _liveEntries(day.id), 0);
      expect((await _sites.list()).length, 1);
    });
  });
}
