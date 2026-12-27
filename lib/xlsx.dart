import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
        _ => '<c r="$at"${head ? ' s="1"' : ''} t="inlineStr"><is><t xml:space="preserve">${_escape('$v')}</t></is></c>',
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
  return _zip({
    '[Content_Types].xml': '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$type.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$type.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$type.styles+xml"/></Types>',
    '_rels/.rels': '$head<Relationships xmlns="$packageRel">'
        '<Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '$head<workbook xmlns="$main" xmlns:r="$rel"><sheets>'
        '<sheet name="${_escape(sheet)}" sheetId="1" r:id="rId1"/></sheets></workbook>',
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

String _escape(String s) => s
    // Characters an XML file can't hold.
    .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A zip file with [files] (name to text).
Uint8List _zip(Map<String, String> files) {
  final out = BytesBuilder(), index = BytesBuilder();
  final deflate = ZLibEncoder(raw: true);
  for (final MapEntry(key: name, value: text) in files.entries) {
    final plain = utf8.encode(text), packed = deflate.convert(plain), nameBytes = utf8.encode(name);
    // What the entry and the index both say: version 2.0, UTF-8 names, deflated, 1 January 1980.
    final facts = _le([(20, 2), (0x800, 2), (8, 2), (0, 2), (0x21, 2), (_crc32(plain), 4), (packed.length, 4), (plain.length, 4), (nameBytes.length, 2), (0, 2)]);
    final at = out.length;
    out
      ..add(_le([(0x04034b50, 4)]))
      ..add(facts)
      ..add(nameBytes)
      ..add(packed);
    index
      ..add(_le([(0x02014b50, 4), (20, 2)]))
      ..add(facts)
      ..add(_le([(0, 2), (0, 2), (0, 2), (0, 4), (at, 4)]))
      ..add(nameBytes);
  }
  final start = out.length, length = index.length;
  out
    ..add(index.takeBytes())
    ..add(_le([(0x06054b50, 4), (0, 2), (0, 2), (files.length, 2), (files.length, 2), (length, 4), (start, 4), (0, 2)]));
  return out.takeBytes();
}

/// Each number in so many bytes, lowest first.
List<int> _le(List<(int, int)> parts) => [
      for (final (value, size) in parts)
        for (var i = 0; i < size; i++) (value >> (8 * i)) & 0xff,
    ];

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final b in bytes) {
    crc ^= b;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) == 0 ? crc >> 1 : (crc >> 1) ^ 0xedb88320;
    }
  }
  return crc ^ 0xffffffff;
}
