import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Items 128 and 133: what the Excel and Word files the app writes have in common. Both are zip
/// files with XML in them.

/// Text to put in an XML or HTML file.
String xmlEscape(String s) => s
    // Characters an XML file can't hold.
    .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A zip file with [files] (name to text).
Uint8List officeFile(Map<String, String> files) {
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
