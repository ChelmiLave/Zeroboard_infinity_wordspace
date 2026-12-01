import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/export/zip_writer.dart';

/// Reads a ZIP written by [ZipWriter] (through its central directory),
/// inflating entries and checking sizes and CRCs.
Map<String, Uint8List> unzip(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  final end = zip.length - 22;
  expect(data.getUint32(end, Endian.little), 0x06054b50);
  final count = data.getUint16(end + 10, Endian.little);
  var p = data.getUint32(end + 16, Endian.little);
  final out = <String, Uint8List>{};
  for (var i = 0; i < count; i++) {
    expect(data.getUint32(p, Endian.little), 0x02014b50);
    final method = data.getUint16(p + 10, Endian.little);
    final crc = data.getUint32(p + 16, Endian.little);
    final csize = data.getUint32(p + 20, Endian.little);
    final usize = data.getUint32(p + 24, Endian.little);
    final nameLen = data.getUint16(p + 28, Endian.little);
    final offset = data.getUint32(p + 42, Endian.little);
    final name = utf8.decode(zip.sublist(p + 46, p + 46 + nameLen));
    expect(data.getUint32(offset, Endian.little), 0x04034b50);
    final start = offset + 30 + data.getUint16(offset + 26, Endian.little);
    final raw = zip.sublist(start, start + csize);
    final bytes = method == 8
        ? Uint8List.fromList(ZLibCodec(raw: true).decode(raw))
        : Uint8List.fromList(raw);
    expect(bytes.length, usize, reason: name);
    expect(crc32(bytes), crc, reason: name);
    out[name] = bytes;
    p += 46 + nameLen;
  }
  return out;
}

/// The entry [name] of [files] as text.
String zipText(Map<String, Uint8List> files, String name) => utf8.decode(files[name]!);
