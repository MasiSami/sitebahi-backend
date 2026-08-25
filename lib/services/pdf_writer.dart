/// PDF writer for reports.
///
/// Uses the `pdf` package's widget layer, which paginates a long table across
/// pages on its own — the thing that actually matters when a site has 400 days
/// of entries. Every page carries the business letterhead and a
/// "page N of M" footer so a printed bundle cannot be shuffled into nonsense.
///
/// Money is formatted here, not in the report builders: [Fmt.money] produces the
/// Indian lakh–crore grouping (₹1,20,00,000) that a client actually reads.
library;

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/config.dart';
import '../core/format.dart';
import 'report_doc.dart';

class PdfWriter {
  const PdfWriter._();

  static const _ink = PdfColor.fromInt(0xFF0F172A);
  static const _body = PdfColor.fromInt(0xFF334155);
  static const _muted = PdfColor.fromInt(0xFF64748B);
  static const _rule = PdfColor.fromInt(0xFFE2E8F0);
  static const _head = PdfColor.fromInt(0xFFF1F5F9);
  static const _brand = PdfColor.fromInt(0xFFEA580C);

  // The `pdf` package's built-in Helvetica is WinAnsi and has no ₹ (U+20B9)
  // glyph, so a rupee amount would silently print blank. Poppins, already
  // bundled for the UI, carries it — embed it as the document font. Parsed once
  // and cached; a report export must not re-read four TTFs each time.
  static pw.ThemeData? _theme;

  static Future<pw.ThemeData> _pdfTheme() async {
    if (_theme != null) return _theme!;
    Future<pw.Font> load(String path) async =>
        pw.Font.ttf(await rootBundle.load(path));
    final base = await load('assets/fonts/Poppins-Regular.ttf');
    final bold = await load('assets/fonts/Poppins-SemiBold.ttf');
    return _theme = pw.ThemeData.withFont(base: base, bold: bold);
  }

  static Future<Uint8List> build(ReportDoc doc) async {
    final pdf = pw.Document(
      title: doc.title,
      author: AppConfig.appName,
      theme: await _pdfTheme(),
    );

    // A landscape page for wide tables, portrait for narrow ones. Deciding once
    // per document keeps the bundle consistent.
    final widest = doc.tables.fold<int>(0, (m, t) => t.columns.length > m ? t.columns.length : m);
    final landscape = widest > 6;

    pdf.addPage(
      pw.MultiPage(
        // The default cap is 20 pages, and a busy site runs to hundreds of days.
        // Raise it so a long ledger paginates instead of throwing.
        maxPages: 10000,
        pageFormat: (landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4)
            .copyWith(marginLeft: 28, marginRight: 28, marginTop: 26, marginBottom: 30),
        header: (ctx) => ctx.pageNumber == 1 ? _title(doc) : _runningHead(doc),
        footer: (ctx) => _footer(ctx, doc),
        build: (ctx) => [
          if (doc.figures.isNotEmpty) _figures(doc.figures),
          for (final t in doc.tables) ..._table(t),
          if (!doc.hasRows) _nothing(),
        ],
      ),
    );

    return pdf.save();
  }

  // -------------------------------------------------------------------------
  // header / footer
  // -------------------------------------------------------------------------

  static pw.Widget _title(ReportDoc doc) {
    final head = doc.letterhead.where((l) => l.trim().isNotEmpty).toList();
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 14),
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _brand, width: 1.4)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (head.isNotEmpty)
                  pw.Text(head.first,
                      style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: _ink)),
                for (final l in head.skip(1))
                  pw.Text(l, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
                pw.SizedBox(height: 6),
                pw.Text(doc.title,
                    style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: _ink)),
                if (doc.subtitle.isNotEmpty)
                  pw.Text(doc.subtitle, style: const pw.TextStyle(fontSize: 9.5, color: _body)),
              ],
            ),
          ),
          pw.SizedBox(width: 14),
          if (doc.meta.isNotEmpty)
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                for (final (k, v) in doc.meta)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 1.5),
                    child: pw.RichText(
                      textAlign: pw.TextAlign.right,
                      text: pw.TextSpan(children: [
                        pw.TextSpan(text: '$k  ', style: const pw.TextStyle(fontSize: 8, color: _muted)),
                        pw.TextSpan(
                            text: v,
                            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _ink)),
                      ]),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  static pw.Widget _runningHead(ReportDoc doc) => pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 10),
        padding: const pw.EdgeInsets.only(bottom: 5),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _rule, width: .8)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(doc.title, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _ink)),
            pw.Text(doc.subtitle, style: const pw.TextStyle(fontSize: 8, color: _muted)),
          ],
        ),
      );

  static pw.Widget _footer(pw.Context ctx, ReportDoc doc) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Expanded(
              child: pw.Text(
                doc.footnote ?? 'Generated by ${AppConfig.appName} on ${Fmt.dateTime(DateTime.now().millisecondsSinceEpoch)}',
                style: const pw.TextStyle(fontSize: 7, color: _muted),
              ),
            ),
            pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
          ],
        ),
      );

  // -------------------------------------------------------------------------
  // body
  // -------------------------------------------------------------------------

  static pw.Widget _figures(List<ReportFigure> figures) => pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 14),
        child: pw.Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            for (final f in figures)
              pw.Container(
                width: 128,
                padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: pw.BoxDecoration(
                  color: _head,
                  borderRadius: pw.BorderRadius.circular(5),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(f.label.toUpperCase(),
                        style: const pw.TextStyle(fontSize: 6.5, color: _muted, letterSpacing: .4)),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      _fmt(f.value, f.type),
                      style: pw.TextStyle(
                        fontSize: f.emphasis ? 12.5 : 11,
                        fontWeight: pw.FontWeight.bold,
                        color: f.emphasis ? _brand : _ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );

  static List<pw.Widget> _table(ReportTable t) {
    if (t.isEmpty) {
      return [
        pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 12),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _tableTitle(t),
              pw.Text('Nothing recorded for this period.',
                  style: const pw.TextStyle(fontSize: 9, color: _muted)),
            ],
          ),
        ),
      ];
    }

    final totals = t.total ? t.totals() : null;
    final data = <List<String>>[
      for (final r in t.rows)
        [
          for (var c = 0; c < t.columns.length; c++)
            _fmt(c < r.length ? r[c] : null, t.columns[c].type),
        ],
      if (totals != null)
        [
          for (var c = 0; c < t.columns.length; c++)
            c == 0 && totals[c] == null ? 'TOTAL' : _fmt(totals[c], t.columns[c].type),
        ],
    ];
    // TableHelper numbers the header row 0, so the totals line — the last entry
    // in `data` — is row `data.length`. That is the row to embolden.
    final totalsRowNum = totals == null ? -1 : data.length;

    return [
      _tableTitle(t),
      pw.TableHelper.fromTextArray(
        headers: [for (final c in t.columns) c.label],
        data: data,
        border: const pw.TableBorder(
          horizontalInside: pw.BorderSide(color: _rule, width: .5),
          bottom: pw.BorderSide(color: _rule, width: .5),
        ),
        headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _ink),
        headerDecoration: const pw.BoxDecoration(color: _head),
        headerHeight: 18,
        cellStyle: const pw.TextStyle(fontSize: 8, color: _body),
        cellHeight: 15,
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        textStyleBuilder: (_, __, rowNum) => rowNum == totalsRowNum
            ? pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _ink)
            : null,
        columnWidths: {
          for (var i = 0; i < t.columns.length; i++) i: pw.FlexColumnWidth(t.columns[i].width),
        },
        cellAlignments: {
          for (var i = 0; i < t.columns.length; i++)
            i: t.columns[i].numeric ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
        },
      ),
      pw.SizedBox(height: 14),
    ];
  }

  static pw.Widget _tableTitle(ReportTable t) => pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 5),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(t.title, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink)),
            if (t.note != null) pw.Text(t.note!, style: const pw.TextStyle(fontSize: 8, color: _muted)),
          ],
        ),
      );

  static pw.Widget _nothing() => pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 30),
        child: pw.Center(
          child: pw.Text('No data was recorded in this period.',
              style: const pw.TextStyle(fontSize: 10, color: _muted)),
        ),
      );

  // -------------------------------------------------------------------------

  static String _fmt(Object? v, Cell type) {
    if (v == null) return '';
    return switch (type) {
      Cell.money => Fmt.money(v is num ? v.round() : 0),
      Cell.qty => Fmt.qty(v is num ? v.toDouble() : 0),
      Cell.count => v is num ? '${v.round()}' : '$v',
      Cell.percent => Fmt.pct(v is num ? v.toDouble() : 0),
      Cell.date => v is num ? Fmt.dateNum(v.toInt()) : '$v',
      Cell.text => '$v',
    };
  }
}
