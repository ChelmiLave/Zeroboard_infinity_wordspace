import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/export/export_file_store.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/export/canvas_exporter.dart';

CanvasElement _rect(String id, double x, double y, double w, double h, {double stroke = 2}) =>
    CanvasElement(
      id: id,
      kind: ElementKind.rectangle,
      x: x,
      y: y,
      w: w,
      h: h,
      strokeWidth: stroke,
      text: 'Hola',
    );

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

CanvasExportJob _job(
  CanvasExportFormat format, {
  List<CanvasElement>? elements,
  Rect2? region,
  bool trim = false,
}) {
  final els = elements ?? [_rect('a', 0, 0, 200, 100)];
  return CanvasExportJob(
    title: 'Mapa',
    elements: els,
    region: region ?? contentBounds(els)!.inflate(exportMargin),
    format: format,
    quality: CanvasExportQuality.low,
    trim: trim,
    images: CanvasImageCache((_) async => null),
    notes: const {},
    textDirection: TextDirection.ltr,
    noteUnavailableLabel: 'Note unavailable',
    imageUnavailableLabel: 'Image unavailable',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('export geometry', () {
    test('contentBounds covers strokes and arrow heads; empty is null', () {
      expect(contentBounds(const []), isNull);
      final b = contentBounds([_rect('a', 10, 20, 100, 50, stroke: 10)])!;
      expect(b.left, 5);
      expect(b.top, 15);
      expect(b.right, 115);
      const arrow = CanvasElement(
        id: 'l',
        kind: ElementKind.line,
        x: 0,
        y: 0,
        w: 100,
        h: 0,
        arrowHead: true,
      );
      expect(contentBounds([arrow])!.right, greaterThan(100));
    });

    test('whole-canvas region adds the margin; nothing to export is null', () {
      const vp = CanvasViewport();
      final r = exportRegion(
        scope: CanvasExportScope.all,
        elements: [_rect('a', 0, 0, 100, 100, stroke: 0)],
        viewport: vp,
        viewWidth: 400,
        viewHeight: 800,
      )!;
      expect(r.width, 100 + 2 * exportMargin);
      expect(
        exportRegion(
          scope: CanvasExportScope.all,
          elements: const [],
          viewport: vp,
          viewWidth: 400,
          viewHeight: 800,
        ),
        isNull,
      );
    });

    test('visible region is what the viewport shows', () {
      final r = exportRegion(
        scope: CanvasExportScope.visible,
        elements: const [],
        viewport: const CanvasViewport(scale: 2),
        viewWidth: 400,
        viewHeight: 800,
      )!;
      expect(r.width, 200);
      expect(r.height, 400);
    });

    test('the longest side follows the quality, capped by scale and memory', () {
      const wide = Rect2(0, 0, 400, 200);
      final low = exportSize(wide, CanvasExportQuality.low);
      expect((low.width, low.height, low.reduced), (1280, 640, false));
      final high = exportSize(wide, CanvasExportQuality.high);
      expect(high.width, 3200); // 8x at most: not blown up beyond reason
      expect(high.reduced, isFalse);

      final tiny = exportSize(const Rect2(0, 0, 50, 50), CanvasExportQuality.high);
      expect(tiny.scale, maxExportScale);

      const huge = Rect2(0, 0, 20000, 10000);
      final h = exportSize(huge, CanvasExportQuality.high);
      expect(h.width, lessThanOrEqualTo(maxExportSide));
      expect(h.width * h.height, lessThanOrEqualTo(maxExportPixels * 1.01));
      expect(h.width / h.height, closeTo(2, 0.01)); // proportions kept

      expect(exportSize(const Rect2(0, 0, 0, 0), CanvasExportQuality.low).width, greaterThanOrEqualTo(1));
    });

    test('nonPaperBounds finds the inked box; a blank image is null', () {
      const w = 10;
      const h = 8;
      final rgba = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
      expect(nonPaperBounds(rgba, w, h), isNull);
      void ink(int x, int y) {
        final i = (y * w + x) * 4;
        rgba[i] = 0;
      }

      ink(2, 3);
      ink(6, 5);
      final b = nonPaperBounds(rgba, w, h)!;
      expect((b.left, b.top, b.right, b.bottom), (2, 3, 7, 6));
    });

    test('trimmedRegion wraps the ink with an even margin', () {
      const region = Rect2(0, 0, 1000, 1000);
      final r = trimmedRegion(region, 1, (left: 100, top: 200, right: 300, bottom: 260));
      final m = exportTrimMargin(200);
      expect(r.left, 100 - m);
      expect(r.right, 300 + m);
      expect(r.top, 200 - m);
      expect(r.bottom, 260 + m);
      expect(exportTrimMargin(10), 12);
      expect(exportTrimMargin(100000), 48);
    });

    test('PDF page is sized in points and capped', () {
      final p = pdfPageSize(const Rect2(0, 0, 800, 400));
      expect(p.width, 600);
      expect(p.height, 300);
      final big = pdfPageSize(const Rect2(0, 0, 100000, 50000));
      expect(big.width, lessThanOrEqualTo(maxPdfPageSide));
    });

    test('file names are safe', () {
      expect(exportFileName('Mapa/ideas: 1?', CanvasExportFormat.png), 'Mapa_ideas_ 1_.png');
      expect(exportFileName('   ', CanvasExportFormat.pdf), 'canvas.pdf');
      expect(exportFileName('..oculto', CanvasExportFormat.jpg), 'oculto.jpg');
      expect(exportFileName('a' * 200, CanvasExportFormat.png).length, lessThanOrEqualTo(64));
    });
  });

  group('exporter (real rendering)', () {
    test('PNG has the PNG signature and the expected size', () async {
      final store = _MemoryStore();
      final progress = <double>[];
      final r = await CanvasExporter(store).export(
        _job(CanvasExportFormat.png),
        onProgress: progress.add,
      );
      final file = (r as Ok<ExportedFile>).value;
      final bytes = store.files['Mapa.png']!;
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(file.width, 1280);
      expect(file.height, 768);
      expect(progress.last, 1);
      expect(progress, orderedEquals([...progress]..sort()));
    });

    test('JPG has the JPEG signature', () async {
      final store = _MemoryStore();
      final r = await CanvasExporter(store).export(_job(CanvasExportFormat.jpg));
      expect(r, isA<Ok<ExportedFile>>());
      final bytes = store.files['Mapa.jpg']!;
      expect(bytes.sublist(0, 2), [0xFF, 0xD8]);
    });

    test('PDF starts with %PDF', () async {
      final store = _MemoryStore();
      final r = await CanvasExporter(store).export(_job(CanvasExportFormat.pdf));
      expect(r, isA<Ok<ExportedFile>>());
      final bytes = store.files['Mapa.pdf']!;
      expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
    });

    test('trim crops the empty space and keeps the content centered', () async {
      final els = [_rect('a', 0, 0, 200, 100)];
      final store = _MemoryStore();
      final huge = contentBounds(els)!.inflate(2000); // a lot of blank paper
      final r = await CanvasExporter(store).export(
        _job(CanvasExportFormat.png, elements: els, region: huge, trim: true),
      );
      final file = (r as Ok<ExportedFile>).value;
      expect(file.width, 1280); // the content now fills the requested size
      // Aspect of the content plus an even margin, not of the huge region.
      expect(file.width / file.height, closeTo(1.8, 0.2));
    });

    test('a storage failure is passed on unchanged', () async {
      final store = _MemoryStore()..failWith = const ExportFailure('export_no_space');
      final r = await CanvasExporter(store).export(_job(CanvasExportFormat.png));
      expect((r as Err<ExportedFile>).failure.code, 'export_no_space');
    });

    test('a note reference to a missing note exports without crashing', () async {
      const note = CanvasElement(
        id: 'n',
        kind: ElementKind.noteRef,
        x: 0,
        y: 0,
        w: 200,
        h: 120,
        noteId: 'gone',
      );
      final r = await CanvasExporter(_MemoryStore())
          .export(_job(CanvasExportFormat.png, elements: [note]));
      expect(r, isA<Ok<ExportedFile>>());
    });
  });

  group('TempExportFileStore', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('zb_export_'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows may keep the folder locked for a moment.
      }
    });

    test('writes the file completely and leaves no partial file', () async {
      final store = TempExportFileStore(baseDirectory: () async => dir);
      final r = await store.write('a.png', Uint8List.fromList([1, 2, 3]));
      final path = (r as Ok<String>).value;
      expect(File(path).readAsBytesSync(), [1, 2, 3]);
      expect(File('$path.part').existsSync(), isFalse);
    });

    test('an unwritable location fails with a typed failure', () async {
      final blocker = File('${dir.path}/blocker')..writeAsStringSync('x');
      final store = TempExportFileStore(
        baseDirectory: () async => Directory('${blocker.path}/inside'),
      );
      final r = await store.write('a.png', Uint8List(1));
      expect(r, isA<Err<String>>());
      expect((r as Err<String>).failure, isA<ExportFailure>());
    });
  });
}
