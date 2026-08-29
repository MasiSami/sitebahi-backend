/// A hand-written XLSX writer.
///
/// Why hand-rolled rather than a package: the app already depends on `archive`
/// for zipping, an .xlsx *is* a zip of XML parts, and the reports here need only
/// a slice of the format — numbers, dates, currency, a bold header row and a
/// totals row. Pulling a heavy spreadsheet library in for that is weight the
/// user does not need on a phone. Everything below is plain OOXML.
///
/// Two decisions worth knowing:
///  * **Money is written as a real number** (rupees, two decimals) with a
///    currency number-format, never as the string "₹1,20,000". The recipient
///    can select a column and get a sum — which is the whole point of sending a
///    spreadsheet instead of a PDF.
///  * **Strings are inline** (`t="inlineStr"`) rather than pooled in
///    sharedStrings.xml. Slightly larger files, dramatically simpler writer, and
///    Excel, LibreOffice and Google Sheets all read them.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'report_doc.dart';

class XlsxWriter {
  const XlsxWriter._();

  /// Builds a workbook with one sheet per table plus a summary sheet, and
  /// returns the .xlsx bytes.
  static Uint8List build(ReportDoc doc) {
    final sheets = <_Sheet>[];

    // Summary sheet first — the figures and the letterhead.
    sheets.add(_summarySheet(doc));
    for (final t in doc.tables) {
      sheets.add(_tableSheet(t));
    }

    final archive = Archive();
    void add(String name, String content) =>
        archive.add(ArchiveFile.bytes(name, utf8.encode(content)));

    add('[Content_Types].xml', _contentTypes(sheets.length));
    add('_rels/.rels', _rootRels);
    add('xl/workbook.xml', _workbook(sheets));
    add('xl/_rels/workbook.xml.rels', _workbookRels(sheets.length));
    add('xl/styles.xml', _styles);
    for (var i = 0; i < sheets.length; i++) {
      add('xl/worksheets/sheet${i + 1}.xml', sheets[i].xml());
    }

    return ZipEncoder().encodeBytes(archive);
  }

  // -------------------------------------------------------------------------
  // sheet builders
  // -------------------------------------------------------------------------

  static _Sheet _summarySheet(ReportDoc doc) {
    final s = _Sheet('Summary', [40, 26]);
    s.row([_c(doc.title, style: _sTitle)]);
    if (doc.subtitle.isNotEmpty) s.row([_c(doc.subtitle, style: _sMuted)]);
    s.blank();

    for (final line in doc.letterhead.where((l) => l.trim().isNotEmpty)) {
      s.row([_c(line)]);
    }
    if (doc.letterhead.isNotEmpty) s.blank();

    for (final (k, v) in doc.meta) {
      s.row([_c(k, style: _sLabel), _c(v)]);
    }
    if (doc.meta.isNotEmpty) s.blank();

    for (final f in doc.figures) {
      s.row([
        _c(f.label, style: _sLabel),
        _cell(f.value, f.type, style: f.emphasis ? _sBoldMoney : null),
      ]);
    }

    if (doc.footnote != null) {
      s.blank();
      s.row([_c(doc.footnote!, style: _sMuted)]);
    }
    return s;
  }

  static _Sheet _tableSheet(ReportTable t) {
    final widths = t.columns.map((c) => (c.width * 16).clamp(9, 60).toDouble()).toList();
    final s = _Sheet(_safeSheetName(t.title), widths);

    s.row([_c(t.title, style: _sTitle)]);
    if (t.note != null) s.row([_c(t.note!, style: _sMuted)]);
    s.blank();

    // Header row.
    s.row([for (final c in t.columns) _c(c.label, style: _sHeader)]);

    // Body.
    for (final r in t.rows) {
      s.row([
        for (var c = 0; c < t.columns.length; c++)
          _cell(c < r.length ? r[c] : null, t.columns[c].type),
      ]);
    }

    // Totals.
    if (t.total && t.rows.isNotEmpty) {
      final totals = t.totals();
      s.row([
        for (var c = 0; c < t.columns.length; c++)
          c == 0 && totals[c] == null
              ? _c('Total', style: _sBold)
              : _cell(totals[c], t.columns[c].type, style: _sBoldNum(t.columns[c].type)),
      ]);
    }
    return s;
  }

  // -------------------------------------------------------------------------
  // cell helpers
  // -------------------------------------------------------------------------

  static _Cell _cell(Object? value, Cell type, {int? style}) {
    if (value == null) return _c('');
    switch (type) {
      case Cell.money:
        final paise = value is num ? value.round() : 0;
        return _Cell.number(paise / 100.0, style ?? _sMoney);
      case Cell.qty:
        return _Cell.number(value is num ? value.toDouble() : 0, style ?? _sQty);
      case Cell.count:
        return _Cell.number(value is num ? value.toDouble() : 0, style ?? _sInt);
      case Cell.percent:
        final v = value is num ? value.toDouble() : 0.0;
        return _Cell.number(v / 100.0, style ?? _sPct);
      case Cell.date:
        final ms = value is num ? value.toInt() : 0;
        return _Cell.number(_excelSerial(ms), style ?? _sDate);
      case Cell.text:
        return _c('$value', style: style);
    }
  }

  static _Cell _c(String text, {int? style}) => _Cell.text(text, style);

  /// Excel's date epoch is 1899-12-30 (the famous 1900 leap-year bug baked in).
  static double _excelSerial(int epochMs) {
    if (epochMs == 0) return 0;
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final days = d.difference(DateTime(1899, 12, 30)).inMilliseconds / 86400000.0;
    return days;
  }

  static String _safeSheetName(String raw) {
    var n = raw.replaceAll(RegExp(r'[\[\]\*/\\?:]'), ' ').trim();
    if (n.isEmpty) n = 'Sheet';
    return n.length > 31 ? n.substring(0, 31) : n;
  }

  // -------------------------------------------------------------------------
  // style indices (must match the order in _styles below)
  // -------------------------------------------------------------------------

  static const _sNormal = 0;
  static const _sTitle = 1;
  static const _sMuted = 2;
  static const _sLabel = 3;
  static const _sHeader = 4;
  static const _sBold = 5;
  static const _sMoney = 6;
  static const _sBoldMoney = 7;
  static const _sQty = 8;
  static const _sInt = 9;
  static const _sBoldInt = 10;
  static const _sBoldQty = 11;
  static const _sPct = 12;
  static const _sDate = 13;

  static int _sBoldNum(Cell t) => switch (t) {
        Cell.money => _sBoldMoney,
        Cell.qty => _sBoldQty,
        Cell.count => _sBoldInt,
        _ => _sBold,
      };

  // -------------------------------------------------------------------------
  // static XML parts
  // -------------------------------------------------------------------------

  static String _contentTypes(int sheetCount) {
    final overrides = StringBuffer();
    for (var i = 1; i <= sheetCount; i++) {
      overrides.write(
          '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '$overrides'
        '</Types>';
  }

  static const _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  static String _workbook(List<_Sheet> sheets) {
    final b = StringBuffer();
    for (var i = 0; i < sheets.length; i++) {
      b.write('<sheet name="${_xml(sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets>$b</sheets></workbook>';
  }

  static String _workbookRels(int sheetCount) {
    final b = StringBuffer();
    for (var i = 1; i <= sheetCount; i++) {
      b.write(
          '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>');
    }
    b.write(
        '<Relationship Id="rId${sheetCount + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">$b</Relationships>';
  }

  /// numFmts, fonts, fills, borders, cellXfs. The cellXfs order is the source of
  /// truth for the `_s*` indices above — do not reorder without updating them.
  static const _styles =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<numFmts count="4">'
      '<numFmt numFmtId="164" formatCode="&quot;₹&quot;#,##0.00"/>'
      '<numFmt numFmtId="165" formatCode="#,##0.####"/>'
      '<numFmt numFmtId="166" formatCode="0.0%"/>'
      '<numFmt numFmtId="167" formatCode="dd-mmm-yyyy"/>'
      '</numFmts>'
      '<fonts count="4">'
      '<font><sz val="11"/><name val="Calibri"/></font>' // 0 normal
      '<font><b/><sz val="11"/><name val="Calibri"/></font>' // 1 bold
      '<font><b/><sz val="15"/><name val="Calibri"/></font>' // 2 title
      '<font><sz val="10"/><color rgb="FF64748B"/><name val="Calibri"/></font>' // 3 muted
      '</fonts>'
      '<fills count="3">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFF1F5F9"/><bgColor indexed="64"/></patternFill></fill>' // 2 header
      '</fills>'
      '<borders count="2">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border><left/><right/><top style="thin"><color rgb="FFCBD5E1"/></top><bottom/><diagonal/></border>' // 1 top rule
      '</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="14">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' // 0 normal
      '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>' // 1 title
      '<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>' // 2 muted
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>' // 3 label (bold)
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>' // 4 header
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1"/>' // 5 bold + rule
      '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 6 money
      '<xf numFmtId="164" fontId="1" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1"/>' // 7 bold money
      '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 8 qty
      '<xf numFmtId="1" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 9 int
      '<xf numFmtId="1" fontId="1" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1"/>' // 10 bold int
      '<xf numFmtId="165" fontId="1" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1"/>' // 11 bold qty
      '<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 12 percent
      '<xf numFmtId="167" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 13 date
      '</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  /// Makes [s] safe to drop into element text or a double-quoted attribute.
  ///
  /// The five entity replacements are the obvious half. The control-character
  /// strip is the half that gets found late: XML 1.0 does not merely discourage
  /// most C0 characters, it forbids them outright, and Excel's response to one is
  /// not a warning about that cell — it is "We found a problem with some content
  /// in this workbook", with the whole file refused. Nothing in the app types a
  /// control character, but a note pasted from another program can carry one, and
  /// then a site owner's export is broken for a reason no message on screen would
  /// ever explain. Tab, newline and carriage return are legal and kept.
  ///
  /// `'` is deliberately not escaped: every attribute written here is delimited
  /// with `"`, so an apostrophe in a site name is text, not a quote — and
  /// `&apos;` in a client-facing spreadsheet cell would be the actual bug.
  static String _xml(String s) => s
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}

// ---------------------------------------------------------------------------
// tiny in-memory sheet model
// ---------------------------------------------------------------------------

class _Cell {
  final String? text;
  final double? number;
  final int style;
  const _Cell.text(this.text, [int? style])
      : number = null,
        style = style ?? XlsxWriter._sNormal;
  const _Cell.number(this.number, this.style) : text = null;
}

class _Sheet {
  final String name;
  final List<double> widths;
  final List<List<_Cell>> _rows = [];

  _Sheet(this.name, this.widths);

  void row(List<_Cell> cells) => _rows.add(cells);
  void blank() => _rows.add(const []);

  String xml() {
    final b = StringBuffer();
    b.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    b.write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');

    if (widths.isNotEmpty) {
      b.write('<cols>');
      for (var i = 0; i < widths.length; i++) {
        b.write('<col min="${i + 1}" max="${i + 1}" width="${widths[i].toStringAsFixed(1)}" customWidth="1"/>');
      }
      b.write('</cols>');
    }

    b.write('<sheetData>');
    for (var r = 0; r < _rows.length; r++) {
      final cells = _rows[r];
      b.write('<row r="${r + 1}">');
      for (var c = 0; c < cells.length; c++) {
        final cell = cells[c];
        final ref = '${_col(c)}${r + 1}';
        if (cell.number != null) {
          b.write('<c r="$ref" s="${cell.style}"><v>${_num(cell.number!)}</v></c>');
        } else {
          final text = cell.text ?? '';
          if (text.isEmpty) {
            b.write('<c r="$ref" s="${cell.style}"/>');
          } else {
            b.write('<c r="$ref" s="${cell.style}" t="inlineStr"><is><t xml:space="preserve">'
                '${XlsxWriter._xml(text)}</t></is></c>');
          }
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData></worksheet>');
    return b.toString();
  }

  static String _num(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
  }

  /// 0 -> A, 25 -> Z, 26 -> AA …
  static String _col(int index) {
    var i = index;
    final b = StringBuffer();
    do {
      b.write(String.fromCharCode(65 + (i % 26)));
      i = (i ~/ 26) - 1;
    } while (i >= 0);
    return String.fromCharCodes(b.toString().codeUnits.reversed);
  }
}
