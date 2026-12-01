import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/export/pptx_writer.dart';
import 'package:zeroboard/features/slides/export/zip_writer.dart';
import 'package:zeroboard/features/slides/presentation/export/slides_exporter.dart';

/// Reads a ZIP written by [ZipWriter] (central directory), inflating entries.
Map<String, Uint8List> _unzip(Uint8List zip) {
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

String _text(Map<String, Uint8List> files, String name) => utf8.decode(files[name]!);

CanvasElement _el(
  String id,
  ElementKind kind, {
  String text = '',
  int? fill,
  List<StyleRun> runs = const [],
  CanvasListStyle list = CanvasListStyle.none,
  String? assetId,
}) =>
    CanvasElement(
      id: id,
      kind: kind,
      x: 100,
      y: 200,
      w: 600,
      h: 300,
      fill: fill,
      text: text,
      fontSize: 40,
      runs: runs,
      listStyle: list,
      assetId: assetId,
    );

void main() {
  test('crc32 matches the standard check value', () {
    expect(crc32(utf8.encode('123456789')), 0xCBF43926);
  });

  test('zip writer round-trips stored and deflated entries', () {
    final zip = ZipWriter()
      ..addText('a.txt', 'hello ' * 100)
      ..add('b.bin', [1, 2, 3]);
    final files = _unzip(zip.finish());
    expect(utf8.decode(files['a.txt']!), 'hello ' * 100);
    expect(files['b.bin'], [1, 2, 3]);
  });

  test('a deck becomes a package with one slide part per slide', () {
    final bytes = buildPptx(
      title: 'Clase & <1>',
      slides: [
        Slide(id: 'a', elements: [_el('1', ElementKind.text, text: 'Hola')]),
        const Slide(id: 'b', background: 0xFF1F2A44),
      ],
    );
    final files = _unzip(bytes);
    expect(files.keys, containsAll([
      '[Content_Types].xml',
      '_rels/.rels',
      'ppt/presentation.xml',
      'ppt/slides/slide1.xml',
      'ppt/slides/slide2.xml',
      'ppt/slides/_rels/slide2.xml.rels',
      'ppt/theme/theme1.xml',
    ]));
    expect(_text(files, 'ppt/presentation.xml'), contains('cx="12192000" cy="6858000"'));
    expect(_text(files, '[Content_Types].xml'), contains('/ppt/slides/slide2.xml'));
    expect(_text(files, 'ppt/slides/slide2.xml'), contains('val="1F2A44"'));
    expect(_text(files, 'docProps/core.xml'), contains('Clase &amp; &lt;1&gt;'));
  });

  test('text stays text: escaped, positioned in EMU and styled per run', () {
    final xml = _text(
      _unzip(buildPptx(title: 't', slides: [
        Slide(id: 'a', elements: [
          _el('1', ElementKind.text,
              text: 'A<B & C',
              runs: const [StyleRun(0, 1, RunStyle(bold: true))]),
        ]),
      ])),
      'ppt/slides/slide1.xml',
    );
    expect(xml, contains('<a:off x="635000" y="1270000"/>'));
    expect(xml, contains('<a:ext cx="3810000" cy="1905000"/>'));
    expect(xml, contains('sz="2000"'));
    expect(xml, contains('<a:t>A</a:t>'));
    expect(xml, contains('<a:t>&lt;B &amp; C</a:t>'));
    expect(RegExp(r'b="1"').allMatches(xml), hasLength(1));
  });

  test('shapes keep geometry, fill and numbered lists count over blank lines', () {
    final xml = _text(
      _unzip(buildPptx(title: 't', slides: [
        Slide(id: 'a', elements: [
          _el('1', ElementKind.ellipse,
              fill: 0x80FF0000, text: 'uno\n\ndos', list: CanvasListStyle.numbered),
        ]),
      ])),
      'ppt/slides/slide1.xml',
    );
    expect(xml, contains('prst="ellipse"'));
    expect(xml, contains('<a:srgbClr val="FF0000"><a:alpha val="50196"/></a:srgbClr>'));
    expect(xml, contains('startAt="1"'));
    expect(xml, contains('startAt="2"'));
    expect(xml, isNot(contains('startAt="3"')));
  });

  test('list styles can differ per line', () {
    final e = _el('a\nb\nc', ElementKind.text).copyWith(
      text: 'a\nb\nc',
      lineLists: const [CanvasListStyle.none, CanvasListStyle.bullet, CanvasListStyle.numbered],
    );
    final xml = _text(
      _unzip(buildPptx(title: 't', slides: [
        Slide(id: 'a', elements: [e]),
      ])),
      'ppt/slides/slide1.xml',
    );
    expect(RegExp('<a:buChar char="•"/>').allMatches(xml), hasLength(1));
    expect(RegExp('<a:buAutoNum type="arabicPeriod" startAt="1"/>').allMatches(xml), hasLength(1));
    expect(RegExp('<a:buNone/>').allMatches(xml), hasLength(1));
  });

  test('images are embedded once; unknown ones and unsupported kinds are skipped', () {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0, 0]);
    final bytes = buildPptx(
      title: 't',
      slides: [
        Slide(id: 'a', elements: [
          _el('1', ElementKind.image, assetId: 'x'),
          _el('2', ElementKind.image, assetId: 'x'),
          _el('3', ElementKind.image, assetId: 'missing'),
          _el('4', ElementKind.line),
        ]),
      ],
      images: {'x': PptxImage('png', png)},
    );
    final files = _unzip(bytes);
    expect(files.keys.where((k) => k.startsWith('ppt/media/')), ['ppt/media/image1.png']);
    final xml = _text(files, 'ppt/slides/slide1.xml');
    expect(RegExp('<p:pic>').allMatches(xml), hasLength(2));
    expect(xml, isNot(contains('<p:sp>')));
    expect(_text(files, 'ppt/slides/_rels/slide1.xml.rels'), contains('../media/image1.png'));
  });

  test('sniffImageKind recognises PNG, JPEG and GIF', () {
    expect(sniffImageKind(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0, 0])), 'png');
    expect(sniffImageKind(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0])), 'jpeg');
    expect(sniffImageKind(Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0, 0])), 'gif');
    expect(sniffImageKind(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9])), isNull);
  });
}
