import 'dart:typed_data';

import 'office_file.dart';

/// Item 128: a small Excel file (.xlsx) with one sheet, so dates and numbers arrive as dates and
/// numbers. The first row is bold and stays in view, with a filter button on every column.
///
/// A cell is a String, a num, a DateTime or null (empty). [widths] are in characters.
Uint8List buildXlsx({
  required String sheet,
  required List<String> header,
  required List<List<Object?>> rows,
  List<double> widths = const [],
}) {
  final cells = StringBuffer();
  void row(int n, List<Object?> values, {bool head = false}) {
    cells.write('<row r="$n">');
    for (final (i, v) in values.indexed) {
      if (v == null || v == '') continue;
      final at = '${_column(i)}$n';
      cells.write(switch (v) {
        num() => '<c r="$at"><v>$v</v></c>',
        DateTime() => '<c r="$at" s="2"><v>${_serial(v)}</v></c>',
        _ => '<c r="$at"${head ? ' s="1"' : ''} t="inlineStr"><is><t xml:space="preserve">${xmlEscape('$v')}</t></is></c>',
      });
    }
    cells.write('</row>');
  }

  row(1, header, head: true);
  for (final (i, r) in rows.indexed) {
    row(i + 2, r);
  }
  final cols = [
    for (final (i, w) in widths.indexed) '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>',
  ].join();
  final all = 'A1:${_column(header.length - 1)}${rows.length + 1}';
  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const packageRel = 'http://schemas.openxmlformats.org/package/2006/relationships';
  const type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  return officeFile({
    '[Content_Types].xml': '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$type.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$type.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$type.styles+xml"/></Types>',
    '_rels/.rels': '$head<Relationships xmlns="$packageRel">'
        '<Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '$head<workbook xmlns="$main" xmlns:r="$rel"><sheets>'
        '<sheet name="${xmlEscape(sheet)}" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '$head<Relationships xmlns="$packageRel">'
        '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="$rel/styles" Target="styles.xml"/></Relationships>',
    // Styles: 0 plain, 1 bold (the header), 2 a date with its time.
    'xl/styles.xml': '$head<styleSheet xmlns="$main">'
        '<numFmts count="1"><numFmt numFmtId="164" formatCode="d\\ mmm\\ yyyy\\ hh:mm"/></numFmts>'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
        '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
        '</styleSheet>',
    'xl/worksheets/sheet1.xml': '$head<worksheet xmlns="$main">'
        '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews>${cols.isEmpty ? '' : '<cols>$cols</cols>'}'
        '<sheetData>$cells</sheetData><autoFilter ref="$all"/></worksheet>',
  });
}

/// 0 is A, 25 is Z, 26 is AA.
String _column(int i) => (i >= 26 ? _column(i ~/ 26 - 1) : '') + String.fromCharCode(65 + i % 26);

/// Days since the start of Excel's calendar, in the time on the wall.
double _serial(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day, d.hour, d.minute).difference(DateTime.utc(1899, 12, 30)).inMinutes / 1440;
