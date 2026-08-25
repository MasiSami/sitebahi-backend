/// Unit tests for the parts where a bug is silent and expensive: money
/// formatting and parsing, the expression parser behind the calculators, and the
/// report model's totals row.
///
/// These run without a database or a Flutter binding, which is why they are
/// worth having — `flutter test` catches a regression here in a second.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/calc/expr.dart';
import 'package:sitebahi/core/config.dart';
import 'package:sitebahi/core/format.dart';
import 'package:sitebahi/services/payments.dart';
import 'package:sitebahi/services/report_doc.dart';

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
  });
}
