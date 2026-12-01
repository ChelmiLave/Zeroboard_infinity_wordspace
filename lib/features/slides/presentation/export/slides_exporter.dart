import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:zeroboard/core/export/export_file_store.dart';
import 'package:zeroboard/core/utilities/image_kind.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/export/canvas_exporter.dart'
    show ExportedFile;
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_painter.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/export/pptx_writer.dart';

export 'package:zeroboard/core/utilities/image_kind.dart' show sniffImageKind;

/// PDF page size of one slide, in points (16:9).
const double slidePdfPageWidth = 960;

/// PDF page height of one slide, in points.
const double slidePdfPageHeight = 540;

/// JPEG quality used for exports.
const int slideJpgQuality = 92;

/// Everything needed to export slides. A snapshot: the project is never
/// touched. PNG and JPG write the first slide of [slides]; PDF writes them all
/// (one page each).
@immutable
class SlidesExportJob {
  /// Creates a job.
  const SlidesExportJob({
    required this.title,
    required this.slides,
    required this.format,
    required this.quality,
    required this.images,
    required this.textDirection,
    required this.noteUnavailableLabel,
    required this.imageUnavailableLabel,
  });

  /// Project title (file name and PDF metadata).
  final String title;

  /// Slides to export, in order; never empty.
  final List<Slide> slides;

  /// Output format.
  final CanvasExportFormat format;

  /// Output quality.
  final CanvasExportQuality quality;

  /// Decoded images.
  final CanvasImageCache images;

  /// Text direction for laying out text.
  final ui.TextDirection textDirection;

  /// Card text for a missing note (unused by slides today, kept for the painter).
  final String noteUnavailableLabel;

  /// Card text for an image that cannot be loaded.
  final String imageUnavailableLabel;
}

/// Exports slides to a file. An interface so widget tests can fake it.
abstract interface class SlidesExportService {
  /// Renders [job] and writes the file; [onProgress] gets 0..1.
  Future<Result<ExportedFile>> export(SlidesExportJob job, {void Function(double)? onProgress});
}

/// The slide area every export draws.
const Rect2 slideRegion = Rect2(0, 0, slideWidth, slideHeight);

/// Quality used for [format]: a deck PDF keeps every page in memory, so
/// "high" is lowered to "medium" there.
CanvasExportQuality effectiveSlidesQuality(CanvasExportFormat format, CanvasExportQuality q) =>
    format == CanvasExportFormat.pdf && q == CanvasExportQuality.high
        ? CanvasExportQuality.medium
        : q;

/// Renders slides off screen with the same painter as the editor.
class SlidesExporter implements SlidesExportService {
  /// Creates the exporter writing through [files]; [assetPath] resolves image
  /// asset ids to files (needed to embed images in PPTX).
  const SlidesExporter(this._files, {Future<String?> Function(String assetId)? assetPath})
      : _assetPath = assetPath;

  final ExportFileStore _files;
  final Future<String?> Function(String assetId)? _assetPath;

  @override
  Future<Result<ExportedFile>> export(
    SlidesExportJob job, {
    void Function(double)? onProgress,
  }) async {
    if (job.slides.isEmpty) return const Err(ExportFailure('export_empty'));
    try {
      onProgress?.call(0.05);
      final assetIds = {
        for (final slide in job.slides)
          for (final e in slide.elements)
            if (e.kind == ElementKind.image && e.assetId != null) e.assetId!,
      };
      for (final id in assetIds) {
        await job.images.ensure(id); // a failed image is drawn as a placeholder
      }
      if (job.format == CanvasExportFormat.pptx) return await _exportPptx(job, assetIds, onProgress);
      final quality = effectiveSlidesQuality(job.format, job.quality);
      final size = exportSize(slideRegion, quality);
      final Uint8List bytes;
      if (job.format == CanvasExportFormat.pdf) {
        final pages = <Uint8List>[];
        for (var i = 0; i < job.slides.length; i++) {
          final image = await _render(job, job.slides[i], size.width, size.height, size.scale);
          try {
            pages.add(await _png(image));
          } finally {
            image.dispose();
          }
          onProgress?.call(0.05 + 0.75 * (i + 1) / job.slides.length);
        }
        bytes = await compute(_buildDeckPdf, _DeckPdfJob(pages, job.title));
      } else {
        final image = await _render(job, job.slides.first, size.width, size.height, size.scale);
        try {
          bytes = job.format == CanvasExportFormat.png ? await _png(image) : await _jpg(image);
        } finally {
          image.dispose();
        }
      }
      onProgress?.call(0.9);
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
            reduced: size.reduced || quality != job.quality,
          ));
      }
    } on Exception {
      return const Err(ExportFailure('export_failed'));
    } on Error {
      return const Err(ExportFailure('export_failed'));
    }
  }

  Future<Result<ExportedFile>> _exportPptx(
    SlidesExportJob job,
    Set<String> assetIds,
    void Function(double)? onProgress,
  ) async {
    final images = <String, PptxImage>{};
    for (final id in assetIds) {
      final image = await _pptxImage(id);
      if (image != null) images[id] = image;
    }
    onProgress?.call(0.6);
    final bytes = buildPptx(title: job.title, slides: job.slides, images: images);
    onProgress?.call(0.9);
    final written = await _files.write(exportFileName(job.title, job.format), bytes);
    switch (written) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        onProgress?.call(1);
        return Ok(ExportedFile(
          path: value,
          format: job.format,
          width: slideWidth.round(),
          height: slideHeight.round(),
          sizeBytes: bytes.length,
          reduced: false,
        ));
    }
  }

  /// The image of [assetId] in a format PPTX embeds (PNG, JPEG, GIF as they
  /// are; anything else converted to PNG), or null when it cannot be read.
  Future<PptxImage?> _pptxImage(String assetId) async {
    final resolve = _assetPath;
    if (resolve == null) return null;
    final path = await resolve(assetId);
    if (path == null) return null;
    try {
      final bytes = await File(path).readAsBytes();
      final kind = sniffImageKind(bytes);
      if (kind != null) return PptxImage(kind, bytes);
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      return PptxImage('png', Uint8List.fromList(img.encodePng(decoded)));
    } on Exception {
      return null;
    }
  }

  Future<ui.Image> _render(
    SlidesExportJob job,
    Slide slide,
    int width,
    int height,
    double scale,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final scene = CanvasScene(
      elements: slide.elements,
      viewport: CanvasViewport(scale: scale),
      selectedIds: const {},
      marquee: null,
      editingId: null,
      textDirection: job.textDirection,
      accent: const ui.Color(0x00000000),
      notes: const {},
      noteUnavailableLabel: job.noteUnavailableLabel,
      imageUnavailableLabel: job.imageUnavailableLabel,
    );
    CanvasPainter(
      scene,
      job.images,
      showGrid: false,
      paper: ui.Color(slide.background),
    ).paint(canvas, ui.Size(width.toDouble(), height.toDouble()));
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
      _encodeSlideJpg,
      _SlideJpgJob(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        image.width,
        image.height,
      ),
    );
  }
}

class _SlideJpgJob {
  const _SlideJpgJob(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width;
  final int height;
}

Uint8List _encodeSlideJpg(_SlideJpgJob job) {
  final image = img.Image.fromBytes(
    width: job.width,
    height: job.height,
    bytes: job.rgba.buffer,
    bytesOffset: job.rgba.offsetInBytes,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodeJpg(image, quality: slideJpgQuality));
}

class _DeckPdfJob {
  const _DeckPdfJob(this.pages, this.title);

  final List<Uint8List> pages;
  final String title;
}

Future<Uint8List> _buildDeckPdf(_DeckPdfJob job) async {
  final doc = pw.Document(title: job.title, creator: 'ZeroBoard');
  const format = PdfPageFormat(slidePdfPageWidth, slidePdfPageHeight);
  for (final png in job.pages) {
    final picture = pw.MemoryImage(png);
    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(picture, fit: pw.BoxFit.fill),
      ),
    );
  }
  return doc.save();
}
