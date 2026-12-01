import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

/// Builds a ZIP archive in memory (deflate, no encryption, no zip64), enough
/// for Office packages. Entry order is the order of [add].
class ZipWriter {
  final List<_Entry> _entries = [];

  /// Adds a file at [name] (forward slashes, no leading slash).
  void add(String name, List<int> data) {
    final bytes = Uint8List.fromList(data);
    final compressed = ZLibCodec(raw: true, level: 6).encode(bytes);
    final useDeflate = compressed.length < bytes.length;
    _entries.add(_Entry(
      utf8.encode(name),
      bytes.length,
      crc32(bytes),
      useDeflate ? Uint8List.fromList(compressed) : bytes,
      useDeflate ? 8 : 0,
    ));
  }

  /// Adds a text file encoded as UTF-8.
  void addText(String name, String text) => add(name, utf8.encode(text));

  /// The finished archive.
  Uint8List finish() {
    final out = BytesBuilder(copy: false);
    final offsets = <int>[];
    for (final e in _entries) {
      offsets.add(out.length);
      final h = ByteData(30)
        ..setUint32(0, 0x04034b50, Endian.little)
        ..setUint16(4, 20, Endian.little)
        ..setUint16(6, 0x0800, Endian.little) // UTF-8 names
        ..setUint16(8, e.method, Endian.little)
        ..setUint16(10, 0, Endian.little)
        ..setUint16(12, 0x21, Endian.little) // 1980-01-01
        ..setUint32(14, e.crc, Endian.little)
        ..setUint32(18, e.data.length, Endian.little)
        ..setUint32(22, e.size, Endian.little)
        ..setUint16(26, e.name.length, Endian.little)
        ..setUint16(28, 0, Endian.little);
      out
        ..add(h.buffer.asUint8List())
        ..add(e.name)
        ..add(e.data);
    }
    final centralStart = out.length;
    for (var i = 0; i < _entries.length; i++) {
      final e = _entries[i];
      final h = ByteData(46)
        ..setUint32(0, 0x02014b50, Endian.little)
        ..setUint16(4, 20, Endian.little)
        ..setUint16(6, 20, Endian.little)
        ..setUint16(8, 0x0800, Endian.little)
        ..setUint16(10, e.method, Endian.little)
        ..setUint16(12, 0, Endian.little)
        ..setUint16(14, 0x21, Endian.little)
        ..setUint32(16, e.crc, Endian.little)
        ..setUint32(20, e.data.length, Endian.little)
        ..setUint32(24, e.size, Endian.little)
        ..setUint16(28, e.name.length, Endian.little)
        ..setUint32(42, offsets[i], Endian.little);
      out
        ..add(h.buffer.asUint8List())
        ..add(e.name);
    }
    final centralSize = out.length - centralStart;
    final end = ByteData(22)
      ..setUint32(0, 0x06054b50, Endian.little)
      ..setUint16(8, _entries.length, Endian.little)
      ..setUint16(10, _entries.length, Endian.little)
      ..setUint32(12, centralSize, Endian.little)
      ..setUint32(16, centralStart, Endian.little);
    out.add(end.buffer.asUint8List());
    return out.takeBytes();
  }
}

class _Entry {
  const _Entry(this.name, this.size, this.crc, this.data, this.method);
  final List<int> name;
  final int size;
  final int crc;
  final Uint8List data;
  final int method;
}

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
  }
  return c;
});

/// CRC-32 (IEEE) of [data].
int crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
