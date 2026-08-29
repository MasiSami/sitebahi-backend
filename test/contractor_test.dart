/// Tests for contractor money — the change that turned an agreed work rate from
/// a note into a figure inside the site's total.
///
/// These are plain `test()`s against a real in-memory SQLite database, because
/// the thing worth proving is the arithmetic the SQL does: a payment written as a
/// day entry has to travel entry -> day rollup -> site total without anyone
/// adding it up a second time. A mocked database would test the mock.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/db.dart';
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/data/master_repo.dart';
import 'package:sitebahi/data/site_repo.dart';

import 'helpers.dart';

const sites = SiteRepo();
const days = DayRepo();
const rates = WorkRateRepo();

/// Rupees as paise, so the numbers below read the way a builder says them.
int rs(num rupees) => (rupees * 100).round();

Future<Site> makeSite({String name = 'Sharma Residency', int contract = 0}) => sites.create(
      Site(id: '', name: name, projectValuePaise: contract, createdAt: 0, updatedAt: 0),
    );

Future<DayEntry> entry(
  SiteDay day, {
  required String kind,
  required int amount,
  String? rateId,
  String category = 'Running payment',
  int people = 0,
}) =>
    days.addEntry(DayEntry(
      id: '',
      siteDayId: day.id,
      siteId: day.siteId,
      date: day.date,
      kind: kind,
      category: category,
      title: 'test',
      qty: 1,
      unit: 'lump',
      ratePaise: amount,
      amountPaise: amount,
      paidPaise: amount,
      people: people,
      workRateId: rateId,
      createdAt: 0,
      updatedAt: 0,
    ));

void main() {
  useInMemoryDb();

  group('the contractor bucket', () {
    test('is one of the expense heads, so it reaches every total by itself', () {
      // The whole design rests on this: anything in `expenses` is summed into
      // `expense_paise`, which is what the site total, the dashboard and the
      // reports all read. If contractor money were outside this list it would
      // need its own adding-up somewhere, and that copy would drift.
      expect(EntryKind.expenses, contains(EntryKind.contractor));
      expect(EntryKind.all, contains(EntryKind.contractor));
      expect(EntryKind.expenses, isNot(contains(EntryKind.received)));
      expect(EntryKind.label(EntryKind.contractor), 'Contractor / Thekedaar');
      expect(EntryKind.categories(EntryKind.contractor), contains('Advance'));
    });

    test('a payment lands in the day rollup and in the day total', () async {
      final site = await makeSite();
      final day = await days.addDay(site.id);
      await entry(day, kind: EntryKind.contractor, amount: rs(200000));
      await entry(day, kind: EntryKind.material, amount: rs(50000));

      final saved = (await days.day(day.id))!;
      expect(saved.contractorPaise, rs(200000));
      expect(saved.materialPaise, rs(50000));
      expect(saved.expensePaise, rs(250000), reason: 'contractor money is part of the day spend');
      expect(saved.kind(EntryKind.contractor), rs(200000));
    });

    test('reaches the site total as invested money, and stays readable on its own', () async {
      final site = await makeSite();
      final day = await days.addDay(site.id);
      await entry(day, kind: EntryKind.contractor, amount: rs(200000));
      await entry(day, kind: EntryKind.labour, amount: rs(30000), people: 12);

      final t = await sites.totals(site.id);
      expect(t.investedPaise, rs(230000));
      expect(t.kind(EntryKind.contractor), rs(200000));
      expect(t.kind(EntryKind.labour), rs(30000));
    });

    test('the four figures a builder wants on one screen', () async {
      // The case that prompted the change: money to the thekedaar, money into the
      // work itself, and money in from the client — each readable, and the two
      // spends adding up to the total invested rather than sitting apart from it.
      final site = await makeSite(contract: rs(70000000));
      final d1 = await days.addDay(site.id);
      await entry(d1, kind: EntryKind.contractor, amount: rs(20000000)); // ₹2 Cr
      await entry(d1, kind: EntryKind.material, amount: rs(7000000)); // ₹70 L
      await entry(d1, kind: EntryKind.labour, amount: rs(3000000), people: 40); // ₹30 L
      await entry(d1, kind: EntryKind.received, amount: rs(70000000)); // ₹7 Cr

      final t = await sites.totals(site.id);
      expect(t.kind(EntryKind.contractor), rs(20000000));
      expect(t.investedPaise - t.kind(EntryKind.contractor), rs(10000000),
          reason: 'site work and material, i.e. everything that is not the contractor');
      expect(t.investedPaise, rs(30000000)); // ₹3 Cr out
      expect(t.receivedPaise, rs(70000000)); // ₹7 Cr in
      expect(t.profitPaise, rs(40000000));
    });

    test('an edit and a delete move the total both ways', () async {
      final site = await makeSite();
      final day = await days.addDay(site.id);
      final e = await entry(day, kind: EntryKind.contractor, amount: rs(100000));

      await days.updateEntry(e.copyWith(amountPaise: rs(60000)));
      expect((await days.day(day.id))!.contractorPaise, rs(60000));
      expect((await sites.totals(site.id)).investedPaise, rs(60000));

      await days.deleteEntry(e.id);
      expect((await days.day(day.id))!.contractorPaise, 0);
      expect((await sites.totals(site.id)).investedPaise, 0);
    });
  });

  group('paid against a rate', () {
    Future<WorkRate> mkRate(String siteId, {String party = 'Rafiq bhai', int perUnit = 2200, double qty = 5000}) =>
        rates.save(WorkRate(
          id: '',
          siteId: siteId,
          partyName: party,
          work: 'Plaster',
          ratePaise: rs(perUnit),
          unit: 'sqft',
          qty: qty,
          createdAt: 0,
          updatedAt: 0,
        ));

    test('the contract value is the rate times the quantity', () async {
      final site = await makeSite();
      final r = await mkRate(site.id, perUnit: 22, qty: 5000);
      expect(r.contractPaise, rs(110000));
    });

    test('is read back out of the ledger, per rate and per site', () async {
      final a = await makeSite(name: 'A');
      final b = await makeSite(name: 'B');
      final r1 = await mkRate(a.id, party: 'Rafiq bhai');
      final r2 = await mkRate(a.id, party: 'Imran');

      final dayA = await days.addDay(a.id);
      final dayB = await days.addDay(b.id);
      await entry(dayA, kind: EntryKind.contractor, amount: rs(40000), rateId: r1.id);
      await entry(dayA, kind: EntryKind.contractor, amount: rs(25000), rateId: r1.id);
      await entry(dayA, kind: EntryKind.contractor, amount: rs(10000), rateId: r2.id);
      await entry(dayB, kind: EntryKind.contractor, amount: rs(5000), rateId: r1.id);
      // Untagged contractor money still counts in the totals; it just does not
      // belong to any agreed rate.
      await entry(dayA, kind: EntryKind.contractor, amount: rs(1000));

      final paid = await rates.paidByRate();
      expect(paid[r1.id]?[a.id], rs(65000));
      expect(paid[r1.id]?[b.id], rs(5000));
      expect(paid[r2.id]?[a.id], rs(10000));
      expect(paid[r2.id]?[b.id], isNull);
      expect(paid.length, 2, reason: 'the untagged payment is not a rate');

      expect((await sites.totals(a.id)).kind(EntryKind.contractor), rs(76000));
    });

    test('a deleted payment stops counting against the rate', () async {
      final site = await makeSite();
      final r = await mkRate(site.id);
      final day = await days.addDay(site.id);
      final e = await entry(day, kind: EntryKind.contractor, amount: rs(40000), rateId: r.id);
      expect((await rates.paidByRate())[r.id]?[site.id], rs(40000));

      await days.deleteEntry(e.id);
      expect((await rates.paidByRate())[r.id], isNull);
    });

    test('the payment list is newest first and scoped to one site', () async {
      final a = await makeSite(name: 'A');
      final b = await makeSite(name: 'B');
      final r = await mkRate(a.id);
      final older = await days.addDay(a.id, dateKey: dayKeyFor(2026, 8, 20));
      final newer = await days.addDay(a.id, dateKey: dayKeyFor(2026, 8, 24));
      final elsewhere = await days.addDay(b.id, dateKey: dayKeyFor(2026, 8, 22));
      await entry(older, kind: EntryKind.contractor, amount: rs(10000), rateId: r.id, category: 'Advance');
      await entry(newer, kind: EntryKind.contractor, amount: rs(20000), rateId: r.id);
      await entry(elsewhere, kind: EntryKind.contractor, amount: rs(30000), rateId: r.id);

      final list = await rates.payments(r.id, siteId: a.id);
      expect(list.map((e) => e.amountPaise).toList(), [rs(20000), rs(10000)]);
      expect(list.last.category, 'Advance');

      final all = await rates.payments(r.id);
      expect(all.length, 3);
    });

    test('paying on a date with no record opens that day', () async {
      // Why the site screen has to reload its day list after a payment: the
      // payment does not only change figures, it can add a row to the list. This
      // was found by paying through the real app and watching the Daily record
      // still say 37 days while the total said 38.
      final site = await makeSite();
      final r = await mkRate(site.id);
      final before = await days.days(site.id);

      final fresh = await days.addDay(site.id, dateKey: dayKeyFor(2026, 8, 24));
      await entry(fresh, kind: EntryKind.contractor, amount: rs(40000), rateId: r.id);

      final after = await days.days(site.id);
      expect(after.length, before.length + 1);
      expect(after.map((d) => d.id), contains(fresh.id));

      // A second payment on the same date reuses the day rather than opening a
      // duplicate — `site_days` is unique per (site, date).
      final same = await days.addDay(site.id, dateKey: dayKeyFor(2026, 8, 24));
      expect(same.id, fresh.id);
      expect((await days.days(site.id)).length, after.length);
    });
  });

  group('the v3 schema', () {
    test('carries the columns the rollup needs', () async {
      final cols = await AppDb.instance.db.rawQuery('PRAGMA table_info(site_days)');
      expect(cols.map((c) => c['name']), contains('contractor_paise'));

      final entryCols = await AppDb.instance.db.rawQuery('PRAGMA table_info(day_entries)');
      expect(entryCols.map((c) => c['name']), contains('work_rate_id'));

      final version = await AppDb.instance.db.rawQuery('PRAGMA user_version');
      expect(version.first.values.first, kDbVersion);
      expect(kDbVersion, greaterThanOrEqualTo(3));
    });

    test('an entry keeps its link to the rate through a round trip', () async {
      final site = await makeSite();
      final day = await days.addDay(site.id);
      final e = await entry(day, kind: EntryKind.contractor, amount: rs(1000), rateId: 'rate-xyz');
      expect(e.workRateId, 'rate-xyz', reason: 'the repo must not drop the link when it rebuilds the row');

      final back = (await days.entries(day.id)).single;
      expect(back.workRateId, 'rate-xyz');
    });
  });
}

/// A day key for a fixed calendar date, so the ordering test does not depend on
/// when it is run.
int dayKeyFor(int y, int m, int d) => DateTime(y, m, d).millisecondsSinceEpoch;
