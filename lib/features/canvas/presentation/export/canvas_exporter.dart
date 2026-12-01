import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:zeroboard/core/export/export_file_store.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/note_preview.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_painter.dart';

/// Everything needed to export one canvas. A snapshot: the project itself is
/// never touched.
@immutable
class CanvasExportJob {
  /// Creates a job.
  const CanvasExportJob({
    required this.title,
    required this.elements,
    required this.region,
    required this.format,
    required this.quality,
    this.trim = false,
    required this.images,
    required this.notes,
    required this.textDirection,
    required this.noteUnavailableLabel,
    required this.imageUnavailableLabel,
  });

  /// Project title (used for the file name and PDF metadata).
  final String title;

  /// Elements, back to front.
  final List<CanvasElement> elements;

  /// World-space region to draw.
  final Rect2 region;

  /// Output format.
  final CanvasExportFormat format;

  /// Output quality (see [CanvasExportQuality]).
  final CanvasExportQuality quality;

  /// Whether to crop [region] to where the drawings actually are.
  final bool trim;

  /// Decoded images.
  final CanvasImageCache images;

  /// Live notes by id; a referenced note that is missing is drawn with the
  /// same "unavailable" card as in the editor.
  final Map<String, NotePreview> notes;

  /// Text direction for laying out text.
  final ui.TextDirection textDirection;

  /// Card text for a missing note.
  final String noteUnavailableLabel;

  /// Card text for an image that cannot be loaded.
  final String imageUnavailableLabel;
}

/// A finished export.
@immutable
class ExportedFile {
  /// Creates the result.
  const ExportedFile({
    required this.path,
    required this.format,
    required this.width,
    required this.height,
    required this.sizeBytes,
    required this.reduced,
  });

  /// Absolute path of the file.
  final String path;

  /// Format written.
  final CanvasExportFormat format;

  /// Pixel width of the image.
  final int width;

  /// Pixel height of the image.
  final int height;

  /// File size in bytes.
  final int sizeBytes;

  /// Whether the resolution was lowered to respect memory limits.
  final bool reduced;
}

/// Exports a canvas to a file. An interface so widget tests can fake it.
abstract interface class CanvasExportService {
  /// Renders [job] and writes the file; [onProgress] gets 0..1.
  Future<Result<ExportedFile>> export(CanvasExportJob job, {void Function(double)? onProgress});
}

/// Renders the scene off screen with the same painter as the editor, encodes
/// it (heavy encoders run in a background isolate) and stores the file.
class CanvasExporter implements CanvasExportService {
  /// Creates the exporter writing through [files].
  const CanvasExporter(this._files);

  final ExportFileStore _files;

  @override
  Future<Result<ExportedFile>> export(
    CanvasExportJob job, {
    void Function(double)? onProgress,
  }) async {
    try {
      onProgress?.call(0.05);

      final assetIds = {
        for (final e in job.elements)
          if (e.kind == ElementKind.image && e.assetId != null) e.assetId!,
      };
      var loaded = 0;
      for (final id in assetIds) {
        await job.images.ensure(id); // a failed image is drawn as a placeholder
        loaded++;
        onProgress?.call(0.05 + 0.25 * loaded / assetIds.length);
      }

      final region = job.trim ? await _trim(job) : job.region;
      final size = exportSize(region, job.quality);
      onProgress?.call(0.4);
      final image = await _render(job, region, size.width, size.height, size.scale);
      onProgress?.call(0.55);
      final Uint8List bytes;
      try {
        bytes = switch (job.format) {
          CanvasExportFormat.png => await _png(image),
          CanvasExportFormat.jpg => await _jpg(image),
          CanvasExportFormat.pdf => await _pdf(image, job, region),
          CanvasExportFormat.pptx => throw StateError('PPTX is for slides only'),
        };
      } finally {
        image.dispose();
      }
      onProgress?.call(0.85);

      final written = await _files.write(exportFileName(job.title, job.format), bytes);
      switch (written) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          onProgress?.call(1);
          return Ok(ExportedFile(
            path: value,
            format: job.format,
            width: size.width,
            height: size.height,
            sizeBytes: bytes.length,
            reduced: size.reduced,
          ));
      }
    } on Exception {
      return const Err(ExportFailure('export_failed'));
    } on Error {
      // Typically running out of memory on a very large canvas.
      return const Err(ExportFailure('export_failed'));
    }
  }

  /// Finds where the ink is with a quick low-resolution render and returns
  /// the region that wraps it, centered with an even margin. A blank canvas
  /// keeps the original region.
  Future<Rect2> _trim(CanvasExportJob job) async {
    final region = job.region;
    final longest = math.max(math.max(region.width, region.height), 1.0);
    final scale = math.min(trimProbeSide / longest, maxExportScale);
    final w = math.max(1, (region.width * scale).round());
    final h = math.max(1, (region.height * scale).round());
    final probe = await _render(job, region, w, h, scale);
    final ByteData? data;
    try {
      data = await probe.toByteData();
    } finally {
      probe.dispose();
    }
    if (data == null) return region;
    final box = nonPaperBounds(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      w,
      h,
    );
    return box == null ? region : trimmedRegion(region, scale, box);
  }

  Future<ui.Image> _render(
    CanvasExportJob job,
    Rect2 region,
    int width,
    int height,
    double scale,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final scene = CanvasScene(
      elements: job.elements,
      viewport: CanvasViewport(
        scale: scale,
        dx: -region.left * scale,
        dy: -region.top * scale,
      ),
      selectedIds: const {},
      marquee: null,
      editingId: null,
      textDirection: job.textDirection,
      accent: const ui.Color(0x00000000),
      notes: job.notes,
      noteUnavailableLabel: job.noteUnavailableLabel,
      imageUnavailableLabel: job.imageUnavailableLabel,
    );
    CanvasPainter(scene, job.images, showGrid: false)
        .paint(canvas, ui.Size(width.toDouble(), height.toDouble()));
    final picture = recorder.endRecording();
    final future = picture.toImage(width, height);
    picture.dispose();
    return future;
  }

  Future<Uint8List> _png(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('PNG encoding failed');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<Uint8List> _jpg(ui.Image image) async {
    final data = await image.toByteData();
    if (data == null) throw StateError('Raw pixels unavailable');
    return compute(
      _encodeJpg,
      _JpgJob(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        image.width,
        image.height,
      ),
    );
  }

  Future<Uint8List> _pdf(ui.Image image, CanvasExportJob job, Rect2 region) async {
    final png = await _png(image);
    final page = pdfPageSize(region);
    return compute(_buildPdf, _PdfJob(png, page.width, page.height, job.title));
  }
}

class _JpgJob {
  const _JpgJob(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width;
  final int height;
}

/// JPEG quality used for exports.
const int jpgQuality = 92;

Uint8List _encodeJpg(_JpgJob job) {
  final image = img.Image.fromBytes(
    width: job.width,
    height: job.height,
    bytes: job.rgba.buffer,
    bytesOffset: job.rgba.offsetInBytes,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodeJpg(image, quality: jpgQuality));
}

class _PdfJob {
  const _PdfJob(this.png, this.width, this.height, this.title);

  final Uint8List png;
  final double width;
  final double height;
  final String title;
}

Future<Uint8List> _buildPdf(_PdfJob job) async {
  final doc = pw.Document(title: job.title, creator: 'ZeroBoard');
  final picture = pw.MemoryImage(job.png);
  final format = PdfPageFormat(job.width, job.height);
  doc.addPage(
    pw.Page(
      pageFormat: format,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Image(picture, fit: pw.BoxFit.fill),
    ),
  );
  return doc.save();
}
