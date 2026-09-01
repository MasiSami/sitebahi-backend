/// Unit tests for the parts where a bug is silent and expensive: money
/// formatting and parsing, the expression parser behind the calculators, and the
/// report model's totals row.
///
/// These run without a database or a Flutter binding, which is why they are
/// worth having — `flutter test` catches a regression here in a second.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/calc/expr.dart';
import 'package:sitebahi/core/config.dart';
import 'package:sitebahi/core/errors.dart';
import 'package:sitebahi/core/format.dart';
import 'package:sitebahi/services/payments.dart';
import 'package:sitebahi/services/report_doc.dart';
import 'package:sitebahi/ui/widgets.dart';

void main() {
  group('money', () {
    test('groups the Indian way', () {
      expect(Fmt.money(0), '₹0');
      expect(Fmt.money(100000), '₹1,000');
      expect(Fmt.money(12543000), '₹1,25,430');
      expect(Fmt.money(1200000000), '₹1,20,00,000');
    });

    test('rupees convert to paise without float drift', () {
      expect(Money.fromRupees(1), 100);
      expect(Money.fromRupees(1234.56), 123456);
      expect(Money.toRupees(123456), 1234.56);
    });

    test('parses what a user actually types', () {
      expect(Money.parse('1,25,000'), 12500000);
      expect(Money.parse('₹1200'), 120000);
      expect(Money.parse('50k'), 5000000);
      expect(Money.parse('1.25 L'), 12500000);
      expect(Money.parse('2cr'), 2000000000); // ₹2,00,00,000 = 2e9 paise
      expect(Money.parse('rubbish'), isNull);
    });

    test('short form is readable at a glance', () {
      expect(Fmt.moneyShort(2000000000), '₹2 Cr'); // ₹2,00,00,000
      expect(Fmt.moneyShort(500000000), '₹50 L'); // ₹50,00,000
      expect(Fmt.moneyShort(200000000), '₹20 L');
      expect(Fmt.moneyShort(5000000), '₹50,000'); // below a lakh: plain grouping
      expect(Fmt.moneyShort(45000), '₹450');
    });
  });

  group('day keys', () {
    test('a day key is midnight local, so two times on one day match', () {
      final morning = DateTime(2026, 8, 25, 6, 30);
      final night = DateTime(2026, 8, 25, 23, 15);
      expect(dayKey(morning), dayKey(night));
    });

    test('different days do not collide', () {
      expect(dayKey(DateTime(2026, 8, 25)) == dayKey(DateTime(2026, 8, 26)), isFalse);
    });
  });

  group('expression parser', () {
    test('honours precedence', () {
      expect(evalExpr('2 + 3 * 4'), 14);
      expect(evalExpr('(2 + 3) * 4'), 20);
      expect(evalExpr('2 ^ 3 ^ 2'), 512); // right-associative
    });

    test('does maths a site engineer needs', () {
      expect(evalExpr('sqrt(144)'), 12);
      expect(evalExpr('100 * 1.54 / 7'), closeTo(22, 0.001));
      expect(evalExpr('round(3.6)'), 4);
      expect(evalExpr('max(3, 9, 4)'), 9);
      expect(evalExpr('2(3 + 4)'), 14); // implicit multiplication
    });

    test('multi-argument functions keep their arguments apart', () {
      // Regression: commas used to be stripped before lexing as if they were
      // always digit grouping, so max(3,9) evaluated to the number 39.
      expect(evalExpr('max(3,9)'), 9);
      expect(evalExpr('max(3, 9, 4)'), 9);
      expect(evalExpr('min(2,5)'), 2);
      expect(evalExpr('pow(2,10)'), 1024);
      expect(evalExpr('hypot(3,4)'), 5);
      expect(evalExpr('mod(10,3)'), 1);
      expect(evalExpr('sum(1,2,3)'), 6);
      expect(evalExpr('avg(2,4,6)'), 4);
    });

    test('grouped digits still work where no call is possible', () {
      expect(evalExpr('1,25,000 / 2'), 62500);
    });

    test('tryEvalExpr returns null instead of throwing', () {
      expect(tryEvalExpr('2 +'), isNull);
      expect(tryEvalExpr('(1 + 2'), isNull);
      expect(tryEvalExpr('1 / 0'), isNull, reason: 'infinity is not a usable answer');
      expect(tryEvalExpr('nonsense(2)'), isNull);
      expect(tryEvalExpr(''), isNull);
      expect(tryEvalExpr('6 * 7'), 42);
    });

    test('substitutes variables', () {
      expect(evalExpr('l * w', vars: {'l': 4, 'w': 2.5}), 10);
    });

    test('exposes the variables a formula needs', () {
      expect(exprVariables('length * width * 0.5'), {'length', 'width'});
      expect(exprVariables('sqrt(area)'), {'area'},
          reason: 'a function name is not a variable');
    });

    test('validateExpr explains what is wrong', () {
      expect(validateExpr('a + b', ['a', 'b']), isNull);
      expect(validateExpr('a + ', ['a']), isNotNull);
      expect(validateExpr('', const []), isNotNull);
    });
  });

  group('report totals', () {
    final table = ReportTable(
      title: 'Day-wise',
      columns: const [
        ReportColumn('Date', type: Cell.date),
        ReportColumn('Detail'),
        ReportColumn('Men', type: Cell.count),
        ReportColumn('Qty', type: Cell.qty),
        ReportColumn('Amount', type: Cell.money),
      ],
      rows: const [
        [1000, 'Footing', 12, 2.5, 150000],
        [2000, 'Column', 8, 1.25, 90000],
      ],
    );

    test('sums money, counts and quantities only', () {
      final t = table.totals();
      expect(t[0], isNull, reason: 'a date column has no meaningful sum');
      expect(t[1], isNull, reason: 'a text column has no meaningful sum');
      expect(t[2], 20);
      expect(t[3], 3.75);
      expect(t[4], 240000);
    });

    test('a short row does not break the total', () {
      final ragged = ReportTable(
        title: 'x',
        columns: table.columns,
        rows: const [
          [1000, 'Only three cells', 5],
        ],
      );
      expect(ragged.totals()[4], 0);
    });

    test('file stem is safe to put on a filesystem', () {
      const doc = ReportDoc(title: 'Profit & Loss', subtitle: 'Site A / B  •  All dates');
      final stem = doc.fileStem(DateTime(2026, 8, 25));
      expect(stem, endsWith('-20260825'));
      expect(RegExp(r'^[a-z0-9-]+$').hasMatch(stem), isTrue, reason: stem);
    });

    test('hasRows is false when every table is empty', () {
      const empty = ReportDoc(
        title: 'Empty',
        tables: [ReportTable(title: 't', columns: [ReportColumn('a')], rows: [])],
      );
      expect(empty.hasRows, isFalse);
    });
  });

  // A typo in the shipped UPI id is the one bug that silently costs money: the
  // app would look fine and every payment would fail or go nowhere. These are
  // cheap and they run on every build.
  group('payment defaults', () {
    test('the shipped UPI id is well formed', () {
      expect(AppConfig.defaultUpiVpa, isNotEmpty,
          reason: 'checkout has nowhere to send money without it');
      expect(PaySetup.validVpa(AppConfig.defaultUpiVpa), isTrue,
          reason: AppConfig.defaultUpiVpa);
    });

    test('a payee name is shipped, so the payer sees who they are paying', () {
      expect(AppConfig.defaultUpiPayeeName.trim(), isNotEmpty);
    });

    test('validVpa rejects the shapes a typo produces', () {
      expect(PaySetup.validVpa('samimasi5088'), isFalse);
      expect(PaySetup.validVpa('@okaxis'), isFalse);
      expect(PaySetup.validVpa('sami masi@okaxis'), isFalse);
      expect(PaySetup.validVpa('samimasi5088@ok axis'), isFalse);
      expect(PaySetup.validVpa('samimasi5088@okaxis '), isTrue, reason: 'trimmed');
    });

    // The payer sees the payee name their own bank holds for the account, and
    // separately the `pn` the link carries. Only the business handle may appear
    // in either — never the account holder's personal name. This test is here to
    // fail loudly if someone ever wires a user field into the payment link.
    test('the UPI link names only the business handle', () {
      final setup = PaySetup.publisher();
      final link = Payments(setup).upi.uri(
            amountPaise: 399900,
            reference: 'pay_test_1',
            note: 'SITEBAHI Pro — 1 month',
          );
      final q = link.queryParameters;
      expect(q['pa'], 'samimasi5088@okaxis');
      expect(q['pn'], 'Saami Masi');
      expect(q['am'], '3999.00', reason: 'the amount is prefilled, not typed');
      expect(q['cu'], 'INR');
      expect(q['tr'], 'pay_test_1', reason: 'matches a bank statement to a row');
    });

    // Runs on the Dart VM, where canLaunchUpiApp is false — i.e. exactly the
    // Windows case. A PC must be offered the copy-the-id route and nothing that
    // cannot work. There is no QR route to offer any more: the scan block was
    // removed when the gateway became the way to pay.
    test('a desktop is offered the UPI id only, and told why', () {
      final p = Payments(PaySetup.publisher());
      expect(p.availableMethods(), [PayMethod.upiManual]);
      expect(p.availableMethods(), isNot(contains(PayMethod.upiQr)),
          reason: 'the QR system is gone, not merely hidden');
      expect(p.blockedReason(PayMethod.upiIntent), contains('no UPI app'));
      expect(p.blockedReason(PayMethod.upiManual), isNull);
      expect(p.blockedReason(PayMethod.card), PayPageGateway.unavailableMessage,
          reason: 'no gateway key and no hosted page in this build');
    });

    // The constant stays behind so a row written by an older build still has a
    // label instead of showing its raw database value to the owner.
    test('a payment row from the QR era can still be read', () {
      expect(PayMethod.label(PayMethod.upiQr), 'Scan QR');
      expect(PayMethod.label(PayMethod.upiManual), 'UPI id');
    });

    test('a UTR is exactly twelve digits', () {
      expect(UpiDirectGateway.validUtr('123456789012'), isTrue);
      expect(UpiDirectGateway.validUtr(' 123456789012 '), isTrue);
      expect(UpiDirectGateway.validUtr('12345678901'), isFalse);
      expect(UpiDirectGateway.validUtr('1234567890123'), isFalse);
      expect(UpiDirectGateway.validUtr('12345678901a'), isFalse);
      expect(UpiDirectGateway.validUtr(''), isFalse);
    });
  });

  // The formatter is a hand-rolled scan now, so the cases the old regex handled
  // have to be pinned down — including the half-typed ones, which are the easy
  // thing to break: a field that refuses "0." cannot be typed into at all.
  group('number field', () {
    TextEditingValue v(String s) => TextEditingValue(text: s, selection: TextSelection.collapsed(offset: s.length));
    String? apply(DecimalFormatter f, String before, String after) =>
        f.formatEditUpdate(v(before), v(after)).text;

    test('accepts what a person types on the way to a number', () {
      const f = DecimalFormatter(decimals: 2);
      for (final s in ['', '0', '12', '12.', '12.5', '12.50', '.5', '.', '000123']) {
        expect(apply(f, '', s), s, reason: '"$s" should be typeable');
      }
    });

    test('rejects the edit rather than dropping characters', () {
      const f = DecimalFormatter(decimals: 2);
      // Old text is returned unchanged, so the field keeps what was already there
      // instead of showing something the user did not type.
      expect(apply(f, '12', '12a'), '12');
      expect(apply(f, '12', '12 '), '12');
      expect(apply(f, '12.5', '12.5.'), '12.5', reason: 'one decimal point only');
      expect(apply(f, '12.50', '12.501'), '12.50', reason: 'decimals: 2');
      expect(apply(f, '12', '१२'), '12', reason: 'Devanagari digits are not ASCII digits');
      expect(apply(f, '12', '1,200'), '12');
    });

    test('a minus sign needs asking for', () {
      expect(apply(const DecimalFormatter(), '', '-5'), '');
      expect(apply(const DecimalFormatter(allowNegative: true), '', '-5'), '-5');
      expect(apply(const DecimalFormatter(allowNegative: true), '', '-'), '-');
      expect(apply(const DecimalFormatter(allowNegative: true), '5', '5-'), '5');
      expect(apply(const DecimalFormatter(allowNegative: true), '', '--5'), '');
    });

    test('integer fields take no decimal point', () {
      const f = DecimalFormatter(decimals: 0);
      expect(apply(f, '12', '12.'), '12.', reason: 'the point alone is still mid-typing');
      expect(apply(f, '12.', '12.5'), '12.', reason: 'but no digit may follow it');
    });

    // A paste, not a keystroke. The regex this replaced went quadratic here; the
    // cap is what stops a megabyte reaching the text layout instead.
    test('an absurd paste is refused outright', () {
      const f = DecimalFormatter(decimals: 2);
      expect(apply(f, '100', '9' * 25), '100');
      expect(apply(f, '100', '${'9' * 40000}x'), '100');
      expect(apply(f, '100', '9' * 24), '9' * 24, reason: 'the cap is a backstop, not a limit on money');
    });
  });

  // What is on trial here is not the wording — it is that the wording is all
  // there is. Every one of these used to reach a snackbar as `$e`, which for
  // sqflite means the INSERT statement and its bound values.
  group('error messages', () {
    // The real thing, copied out of a failed write: statement, schema and the
    // row's own values, all of which used to be shown on screen.
    const raw = "DatabaseException(UNIQUE constraint failed: day_entries.site_id, "
        "day_entries.labour_id) sql 'INSERT INTO day_entries (id, site_id, title, "
        "amount_paise) VALUES (?, ?, ?, ?)' args [dbf3a1, site_9f2, Ramesh, 240000]";

    test('nothing of the exception survives into the message', () {
      final msg = friendlyError(Exception(raw), 'Could not save that entry');
      expect(msg, startsWith('Could not save that entry.'));
      for (final leak in ['INSERT', 'day_entries', 'site_id', 'Ramesh', '240000', 'sql', 'args', '?']) {
        expect(msg.contains(leak), isFalse, reason: '"$leak" leaked into a user-facing message');
      }
      expect(msg, contains('already recorded'), reason: 'it still says what went wrong');
    });

    test('a full disk and a corrupt file are told apart', () {
      // Both are file-level failures and both can mention a constraint, so the
      // order of the checks in errorCause is load-bearing.
      expect(errorCause(Exception('database or disk is full')), contains('disk is full'));
      expect(errorCause(Exception('SqliteException(11): database disk image is malformed')),
          contains('Restore your most recent backup'));
      expect(errorCause(Exception('database is locked (code 5)')), contains('another window'));
      expect(errorCause(Exception('attempt to write a readonly database')), contains('read-only'));
    });

    test('every branch ends in a sentence', () {
      const cases = [
        'UNIQUE constraint failed: sites.name',
        'FOREIGN KEY constraint failed',
        'NOT NULL constraint failed: day_entries.amount_paise',
        'CHECK constraint failed: qty_positive',
        'no such column: work_rates.name',
        'PathAccessException: Cannot open file, access is denied',
        'FileSystemException: Cannot open file, no such file or directory',
        'SocketException: Failed host lookup',
        'TimeoutException after 0:00:30.000000',
        'MissingPluginException(No implementation found)',
        'FormatException: Invalid double',
        'something nobody has seen before',
      ];
      for (final c in cases) {
        final out = errorCause(Exception(c));
        expect(out, endsWith('.'), reason: 'joins onto "<action>. " so it must be a sentence: $c');
        expect(out.length, greaterThan(20), reason: 'not a bare code: $c');
        // A message that quotes the failure back is the bug being guarded here.
        expect(out.contains('Exception'), isFalse, reason: 'raw text leaked for: $c');
      }
    });
  });
}
