import 'dart:convert';
import 'dart:typed_data';

import 'office_file.dart';
import 'work_summary.dart';

/// Item 133: the work summary as plain text, as formatted text for the clipboard and as a Word file.

/// The heads of the table, and a cell for each; without Planned when nothing was planned.
List<String> timeHeads(WorkSummary s) => ['Task', if (s.planned != null) 'Planned', 'Spent'];

List<List<String>> timeCells(WorkSummary s) => [
      for (final r in s.time)
        [r.title, if (s.planned != null) r.planned == null ? '' : summaryLength(r.planned!), summaryLength(r.spent)],
    ];

List<String> timeTotal(WorkSummary s) =>
    ['Total', if (s.planned case final p?) summaryLength(p), summaryLength(s.spent)];

/// For an email or a chat. [newLine] is what ends a line.
String summaryPlain(WorkSummary s, {String newLine = '\n'}) {
  final out = <String>[];
  for (final t in s.texts) {
    if (t.kind == SummaryKind.heading) out.add('');
    out.addAll(switch (t.kind) {
      SummaryKind.bullet => _lines(t.text, '- ', '  '),
      SummaryKind.note => _lines(t.text, '  ', '  '),
      _ => _lines(t.text, '', ''),
    });
  }
  if (s.time.isNotEmpty) {
    if (s.texts.lastOrNull?.section != SummarySection.time) out.add('');
    for (final r in s.time) {
      out.add('- ${r.title}: ${summaryLength(r.spent)}'
          '${r.planned == null ? '' : ' (planned ${summaryLength(r.planned!)})'}');
    }
    out.add('Total: ${summaryLength(s.spent)}${s.planned == null ? '' : ' (planned ${summaryLength(s.planned!)})'}');
  }
  return out.join(newLine).trim();
}

/// A line worded by hand can have more than one line.
List<String> _lines(String text, String first, String others) =>
    [for (final (i, l) in text.trim().split('\n').indexed) '${i == 0 ? first : others}${l.trimRight()}'];

/// The pieces of text with the bullets of a section together, as they go into a list.
Iterable<List<SummaryText>> _groups(WorkSummary s) sync* {
  var list = <SummaryText>[];
  for (final t in s.texts) {
    if (t.kind == SummaryKind.bullet || t.kind == SummaryKind.note) {
      list.add(t);
      continue;
    }
    if (list.isNotEmpty) yield list;
    list = [];
    yield [t];
  }
  if (list.isNotEmpty) yield list;
}

String _html(String text) => const HtmlEscape(HtmlEscapeMode.element).convert(text.trim()).replaceAll('\n', '<br>');

/// To paste into an email, Word or Teams: headings, lists and a table, as a piece of HTML.
String summaryHtml(WorkSummary s) {
  const font = "font-family:Calibri,'Segoe UI',sans-serif;font-size:11pt";
  final out = StringBuffer('<div style="$font">');
  for (final g in _groups(s)) {
    final t = g.first;
    switch (t.kind) {
      case SummaryKind.title:
        out.write('<p style="$font;font-size:16pt;margin:0"><b>${_html(t.text)}</b></p>');
      case SummaryKind.heading:
        out.write('<p style="$font;font-size:12pt;margin:12pt 0 3pt 0"><b>${_html(t.text)}</b></p>');
      case SummaryKind.counts || SummaryKind.paragraph:
        out.write('<p style="$font;margin:0">${_html(t.text)}</p>');
      case SummaryKind.bullet || SummaryKind.note:
        out.write('<ul style="margin-top:0;margin-bottom:0">');
        for (final (i, x) in g.indexed) {
          if (x.kind == SummaryKind.note) {
            out.write('<br><span style="color:#595959">${_html(x.text)}</span>');
          } else {
            out.write('${i == 0 ? '' : '</li>'}<li style="$font">${_html(x.text)}');
          }
        }
        out.write('</li></ul>');
    }
  }
  if (s.time.isNotEmpty) {
    String row(List<String> cells, {bool bold = false}) => '<tr>${[
          for (final c in cells)
            '<td style="$font;border:1px solid #BFBFBF;padding:3pt 7pt">${bold ? '<b>${_html(c)}</b>' : _html(c)}</td>',
        ].join()}</tr>';
    out.write('<table cellspacing="0" style="border-collapse:collapse">${row(timeHeads(s), bold: true)}'
        '${[for (final c in timeCells(s)) row(c)].join()}${row(timeTotal(s), bold: true)}</table>');
  }
  out.write('</div>');
  return '$out';
}

/// [html] in the form the Windows clipboard wants ("HTML Format"): UTF-8 with, at the top, the
/// places in bytes where the page and the piece to paste start and end.
Uint8List clipboardHtml(String html) {
  const before = '<!DOCTYPE html>\r\n<html><head><meta charset="utf-8"></head><body>\r\n<!--StartFragment-->';
  const after = '<!--EndFragment-->\r\n</body></html>';
  String head(int page, int piece, int pieceEnd, int end) {
    String n(int i) => i.toString().padLeft(10, '0');
    return 'Version:0.9\r\nStartHTML:${n(page)}\r\nEndHTML:${n(end)}\r\n'
        'StartFragment:${n(piece)}\r\nEndFragment:${n(pieceEnd)}\r\n';
  }

  final bytes = utf8.encode(html);
  final page = head(0, 0, 0, 0).length, piece = page + before.length, pieceEnd = piece + bytes.length;
  return Uint8List.fromList([
    ...ascii.encode(head(page, piece, pieceEnd, pieceEnd + after.length)),
    ...ascii.encode(before),
    ...bytes,
    ...ascii.encode(after),
  ]);
}

/// The most an address may hold before Windows or the mail app cuts it off.
const _longestAddress = 1900;

/// A new email with the summary in it. When it is too long for that, [full] is false and only the
/// subject is filled in.
({Uri uri, bool full}) summaryEmail(WorkSummary s) {
  final subject = 'mailto:?subject=${Uri.encodeComponent('Work summary: ${s.title.replaceAll('\n', ' ')}')}';
  final all = '$subject&body=${Uri.encodeComponent(summaryPlain(s, newLine: '\r\n'))}';
  return all.length <= _longestAddress ? (uri: Uri.parse(all), full: true) : (uri: Uri.parse(subject), full: false);
}

/// "work_summary_2027-01-11.docx".
String summaryFileName(WorkSummary s) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'work_summary_${s.from.year}-${two(s.from.month)}-${two(s.from.day)}.docx';
}

/// A Word file, with Word's own heading and list styles so it can be changed there.
Uint8List summaryDocx(WorkSummary s) {
  const main = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
  const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const packageRel = 'http://schemas.openxmlformats.org/package/2006/relationships';
  const type = 'application/vnd.openxmlformats-officedocument.wordprocessingml';
  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

  String run(String text, {bool bold = false}) => [
        for (final (i, l) in text.trim().split('\n').indexed)
          '<w:r>${bold ? '<w:rPr><w:b/></w:rPr>' : ''}${i == 0 ? '' : '<w:br/>'}<w:t xml:space="preserve">${xmlEscape(l)}</w:t></w:r>',
      ].join();
  String para(String? style, String text, {bool bold = false}) =>
      '<w:p>${style == null ? '' : '<w:pPr><w:pStyle w:val="$style"/></w:pPr>'}${run(text, bold: bold)}</w:p>';

  final body = StringBuffer();
  for (final t in s.texts) {
    body.write(para(
      switch (t.kind) {
        SummaryKind.title => 'Title',
        SummaryKind.counts => 'Subtitle',
        SummaryKind.heading => 'Heading1',
        SummaryKind.bullet => 'ListBullet',
        SummaryKind.note => 'ListContinue',
        SummaryKind.paragraph => null,
      },
      t.text,
    ));
  }
  if (s.time.isNotEmpty) {
    final heads = timeHeads(s);
    // Across an A4 page with margins of 2.54 cm, in twentieths of a point.
    const wide = 9026, number = 1700;
    final widths = [wide - number * (heads.length - 1), for (var i = 1; i < heads.length; i++) number];
    String row(List<String> cells, {bool bold = false, bool top = false}) =>
        '<w:tr>${top ? '<w:trPr><w:tblHeader/></w:trPr>' : ''}${[
          for (final (i, c) in cells.indexed)
            '<w:tc><w:tcPr><w:tcW w:w="${widths[i]}" w:type="dxa"/></w:tcPr>${para('TableText', c, bold: bold)}</w:tc>',
        ].join()}</w:tr>';
    const line = 'w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"';
    body.write('<w:tbl><w:tblPr><w:tblW w:w="$wide" w:type="dxa"/><w:tblBorders>'
        '<w:top $line/><w:bottom $line/><w:insideH $line/></w:tblBorders><w:tblLayout w:type="fixed"/></w:tblPr>'
        '<w:tblGrid>${[for (final w in widths) '<w:gridCol w:w="$w"/>'].join()}</w:tblGrid>'
        '${row(heads, bold: true, top: true)}${[for (final c in timeCells(s)) row(c)].join()}'
        '${row(timeTotal(s), bold: true)}</w:tbl><w:p/>');
  }

  String style(String id, String name, {String para = '', String run = '', String? next}) =>
      '<w:style w:type="paragraph" w:styleId="$id"><w:name w:val="$name"/><w:basedOn w:val="Normal"/>'
      '${next == null ? '' : '<w:next w:val="$next"/>'}<w:qFormat/><w:pPr>$para</w:pPr><w:rPr>$run</w:rPr></w:style>';

  return officeFile({
    '[Content_Types].xml': '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="$type.document.main+xml"/>'
        '<Override PartName="/word/styles.xml" ContentType="$type.styles+xml"/>'
        '<Override PartName="/word/numbering.xml" ContentType="$type.numbering+xml"/></Types>',
    '_rels/.rels': '$head<Relationships xmlns="$packageRel">'
        '<Relationship Id="rId1" Type="$rel/officeDocument" Target="word/document.xml"/></Relationships>',
    'word/_rels/document.xml.rels': '$head<Relationships xmlns="$packageRel">'
        '<Relationship Id="rId1" Type="$rel/styles" Target="styles.xml"/>'
        '<Relationship Id="rId2" Type="$rel/numbering" Target="numbering.xml"/></Relationships>',
    'word/document.xml': '$head<w:document xmlns:w="$main"><w:body>$body'
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="708" w:footer="708" w:gutter="0"/>'
        '</w:sectPr></w:body></w:document>',
    'word/styles.xml': '$head<w:styles xmlns:w="$main"><w:docDefaults><w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Calibri"/><w:sz w:val="22"/>'
        '</w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="80" w:line="264" w:lineRule="auto"/></w:pPr>'
        '</w:pPrDefault></w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
        '${style('Title', 'Title', next: 'Normal', para: '<w:spacing w:after="0"/>', run: '<w:b/><w:sz w:val="36"/>')}'
        '${style('Subtitle', 'Subtitle', next: 'Normal', run: '<w:color w:val="595959"/>')}'
        '${style('Heading1', 'heading 1', next: 'Normal', para: '<w:keepNext/><w:spacing w:before="240" w:after="60"/><w:outlineLvl w:val="0"/>', run: '<w:b/><w:sz w:val="26"/>')}'
        '${style('ListBullet', 'List Bullet', para: '<w:numPr><w:numId w:val="1"/></w:numPr><w:spacing w:after="40"/>')}'
        '${style('ListContinue', 'List Continue', para: '<w:spacing w:after="80"/><w:ind w:left="360"/>', run: '<w:color w:val="595959"/>')}'
        '${style('TableText', 'Table Text', para: '<w:spacing w:before="40" w:after="40"/>')}</w:styles>',
    'word/numbering.xml': '$head<w:numbering xmlns:w="$main"><w:abstractNum w:abstractNumId="0">'
        '<w:multiLevelType w:val="hybridMultilevel"/><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/>'
        '<w:pStyle w:val="ListBullet"/><w:lvlText w:val="•"/><w:lvlJc w:val="left"/>'
        '<w:pPr><w:ind w:left="360" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum>'
        '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num></w:numbering>',
  });
}
