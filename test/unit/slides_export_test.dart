import 'dart:typed_data';

import 'package:flutter/painting.dart' show TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/export/export_file_store.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/export/canvas_exporter.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/presentation/export/slides_exporter.dart';

class _MemoryStore implements ExportFileStore {
  final Map<String, Uint8List> files = {};
  Failure? failWith;

  @override
  Future<Result<String>> write(String fileName, Uint8List bytes) async {
    final failure = failWith;
    if (failure != null) return Err(failure);
    files[fileName] = bytes;
    return Ok('/mem/$fileName');
  }
}

const _title = CanvasElement(
  id: 't', kind: ElementKind.text, x: 200, y: 200, w: 1200, h: 200, text: 'Hola', fontSize: 96);

SlidesExportJob _job(
  CanvasExportFormat format, {
  List<Slide>? slides,
  CanvasExportQuality quality = CanvasExportQuality.low,
}) =>
    SlidesExportJob(
      title: 'Clase',
      slides: slides ??
          const [
            Slide(id: 'a', background: 0xFF102030, elements: [_title]),
          ],
      format: format,
      quality: quality,
      images: CanvasImageCache((_) async => null),
      textDirection: TextDirection.ltr,
      noteUnavailableLabel: 'n',
      imageUnavailableLabel: 'i',
    );

void main() {
  test('a deck PDF lowers "high" to "medium"; images keep it', () {
    expect(
      effectiveSlidesQuality(CanvasExportFormat.pdf, CanvasExportQuality.high),
      CanvasExportQuality.medium,
    );
    expect(
      effectiveSlidesQuality(CanvasExportFormat.png, CanvasExportQuality.high),
      CanvasExportQuality.high,
    );
  });

  test('PNG has the PNG signature and the 16:9 size of the quality', () async {
    final store = _MemoryStore();
    final r = await SlidesExporter(store).export(_job(CanvasExportFormat.png));
    final file = (r as Ok<ExportedFile>).value;
    expect(file.width, 1280);
    expect(file.height, 720);
    expect(store.files['Clase.png']!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
  });

  test('JPG has the JPEG signature', () async {
    final store = _MemoryStore();
    final r = await SlidesExporter(store).export(_job(CanvasExportFormat.jpg));
    expect(r, isA<Ok<ExportedFile>>());
    expect(store.files['Clase.jpg']!.sublist(0, 2), [0xFF, 0xD8]);
  });

  test('PDF holds every slide and starts with %PDF', () async {
    final one = _MemoryStore();
    final three = _MemoryStore();
    await SlidesExporter(one).export(_job(CanvasExportFormat.pdf));
    final r = await SlidesExporter(three).export(_job(
      CanvasExportFormat.pdf,
      slides: const [
        Slide(id: 'a', elements: [_title]),
        Slide(id: 'b', background: 0xFF3B82F6, elements: [_title]),
        Slide(id: 'c', background: 0xFF3DA35D),
      ],
    ));
    expect(r, isA<Ok<ExportedFile>>());
    final bytes = three.files['Clase.pdf']!;
    expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
    expect(bytes.length, greaterThan(one.files['Clase.pdf']!.length));
  });

  test('PDF high quality is reported as lowered', () async {
    final r = await SlidesExporter(_MemoryStore())
        .export(_job(CanvasExportFormat.pdf, quality: CanvasExportQuality.high));
    final file = (r as Ok<ExportedFile>).value;
    expect(file.reduced, isTrue);
    expect(file.width, 2560);
  });

  test('progress only goes forward and ends at 1', () async {
    final progress = <double>[];
    await SlidesExporter(_MemoryStore())
        .export(_job(CanvasExportFormat.png), onProgress: progress.add);
    expect(progress.last, 1);
    expect(progress, orderedEquals([...progress]..sort()));
  });

  test('a full device surfaces the typed error', () async {
    final store = _MemoryStore()..failWith = const ExportFailure('export_no_space');
    final r = await SlidesExporter(store).export(_job(CanvasExportFormat.png));
    expect((r as Err).failure.code, 'export_no_space');
  });

  test('no slides is export_empty', () async {
    final r = await SlidesExporter(_MemoryStore())
        .export(_job(CanvasExportFormat.png, slides: const []));
    expect((r as Err).failure.code, 'export_empty');
  });
}
