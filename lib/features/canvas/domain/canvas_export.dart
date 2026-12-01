import 'dart:math' as math;
import 'dart:typed_data';

import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_stroke.dart';

/// File formats a canvas can be exported to.
enum CanvasExportFormat {
  /// Lossless raster image.
  png('png', 'image/png'),

  /// Compressed raster image (no transparency).
  jpg('jpg', 'image/jpeg'),

  /// One page, sized to the exported region, holding the drawing as an image.
  pdf('pdf', 'application/pdf'),

  /// Editable PowerPoint file (slides only).
  pptx(
    'pptx',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  );

  const CanvasExportFormat(this.extension, this.mimeType);

  /// File extension without the dot.
  final String extension;

  /// MIME type for sharing.
  final String mimeType;

  /// Whether a deck export of this format holds every slide (the others
  /// write the current slide only).
  bool get holdsAllSlides => this == pdf || this == pptx;

  /// Formats a canvas offers (PPTX only makes sense for slides).
  static const List<CanvasExportFormat> canvasFormats = [png, jpg, pdf];

  /// Formats a deck offers.
  static const List<CanvasExportFormat> slideFormats = [pdf, pptx, png, jpg];
}

/// Output quality: the length in pixels of the longest side of the image.
/// The drawing is rendered at that size, so small drawings stay sharp.
enum CanvasExportQuality {
  /// Light files, good for chats and quick previews.
  low(1280),

  /// Good for screens and documents.
  medium(2560),

  /// Sharp when zoomed or printed.
  high(4096);

  const CanvasExportQuality(this.longSide);

  /// Pixels of the longest side (before memory limits apply).
  final int longSide;
}

/// Which part of the canvas is exported.
enum CanvasExportScope {
  /// Fits the image to where the drawings are: detects the area that has ink
  /// and crops the empty space, leaving the content centered.
  all,

  /// What is currently on screen.
  visible,

  /// A rectangle the user drew over the drawing.
  custom,
}

/// Blank border around exported content, in world units.
const double exportMargin = 24;

/// Longest side of an exported image, in pixels.
const int maxExportSide = 8192;

/// Most pixels of an exported image (keeps low-end devices from running out
/// of memory: 12 M pixels are 48 MB of raw RGBA).
const int maxExportPixels = 12000000;

/// Largest zoom used to render an export, so a tiny drawing is not blown up
/// beyond reason.
const double maxExportScale = 8;

/// Longest side, in pixels, of the quick render used to find where the ink is.
const int trimProbeSide = 1024;

/// PDF points per world unit (96 dpi world units to 72 dpi points).
const double pdfPointsPerWorldUnit = 0.75;

/// Largest side of a PDF page in points (the PDF 1.x limit of 200 inches).
const double maxPdfPageSide = 14400;

/// Smallest rectangle containing every element, with room for stroke widths
/// and arrow heads, or null when the canvas is empty.
Rect2? contentBounds(List<CanvasElement> elements) {
  Rect2? r;
  for (final e in elements) {
    final grow = e.strokeWidth / 2 + (e.arrowHead ? arrowHeadLength(e.strokeWidth) : 0);
    final b = e.bounds.inflate(grow);
    r = r == null
        ? b
        : Rect2(
            math.min(r.left, b.left),
            math.min(r.top, b.top),
            math.max(r.right, b.right),
            math.max(r.bottom, b.bottom),
          );
  }
  return r;
}

/// World-space region to export, or null when [scope] is [CanvasExportScope.all]
/// and there is nothing to export.
Rect2? exportRegion({
  required CanvasExportScope scope,
  required List<CanvasElement> elements,
  required CanvasViewport viewport,
  required double viewWidth,
  required double viewHeight,
  Rect2? custom,
}) {
  switch (scope) {
    case CanvasExportScope.all:
      return contentBounds(elements)?.inflate(exportMargin);
    case CanvasExportScope.visible:
      if (viewWidth <= 0 || viewHeight <= 0) return null;
      return viewport.visibleWorld(viewWidth, viewHeight);
    case CanvasExportScope.custom:
      return custom;
  }
}

/// Pixel size of the export of [region] at [quality]: the longest side is
/// [CanvasExportQuality.longSide] (never more than [maxExportScale] times the
/// world size), reduced when needed to respect [maxExportSide] and
/// [maxExportPixels]. Never smaller than 1 px. [reduced] tells that memory
/// limits forced a lower size than the quality asked for.
({int width, int height, double scale, bool reduced}) exportSize(
  Rect2 region,
  CanvasExportQuality quality,
) {
  final w = math.max(region.width, 1.0);
  final h = math.max(region.height, 1.0);
  final wanted = math.min(quality.longSide / math.max(w, h), maxExportScale);
  var scale = wanted;
  scale = math.min(scale, maxExportSide / w);
  scale = math.min(scale, maxExportSide / h);
  scale = math.min(scale, math.sqrt(maxExportPixels / (w * h)));
  return (
    width: math.max(1, (w * scale).round()),
    height: math.max(1, (h * scale).round()),
    scale: scale,
    reduced: scale < wanted - 1e-9,
  );
}

/// Pixel box (right and bottom exclusive) of everything in [rgba] that is not
/// blank paper, or null when the image is blank. [rgba] is 4 bytes per pixel,
/// row by row. A channel below 252 counts as ink, so faint anti-aliased edges
/// are kept.
({int left, int top, int right, int bottom})? nonPaperBounds(
  Uint8List rgba,
  int width,
  int height,
) {
  var minX = width;
  var minY = height;
  var maxX = -1;
  var maxY = -1;
  for (var y = 0; y < height; y++) {
    var i = y * width * 4;
    for (var x = 0; x < width; x++, i += 4) {
      final inked = rgba[i] < 252 || rgba[i + 1] < 252 || rgba[i + 2] < 252;
      if (!inked) continue;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      maxY = y;
    }
  }
  if (maxX < 0) return null;
  return (left: minX, top: minY, right: maxX + 1, bottom: maxY + 1);
}

/// Blank border, in world units, to leave around content that is [longSide]
/// world units long: proportional, but never tiny or huge.
double exportTrimMargin(double longSide) => (longSide * 0.04).clamp(12.0, 48.0);

/// World region that tightly wraps the ink found in a probe render of
/// [region] at [scale] pixels per world unit, plus an even margin on every
/// side so the content ends up centered.
Rect2 trimmedRegion(
  Rect2 region,
  double scale,
  ({int left, int top, int right, int bottom}) box,
) {
  final left = region.left + box.left / scale;
  final top = region.top + box.top / scale;
  final right = region.left + box.right / scale;
  final bottom = region.top + box.bottom / scale;
  final margin = exportTrimMargin(math.max(right - left, bottom - top));
  return Rect2(left - margin, top - margin, right + margin, bottom + margin);
}

/// Page size in PDF points for [region], scaled down to fit [maxPdfPageSide].
({double width, double height}) pdfPageSize(Rect2 region) {
  final w = math.max(region.width, 1.0) * pdfPointsPerWorldUnit;
  final h = math.max(region.height, 1.0) * pdfPointsPerWorldUnit;
  final k = math.min(1.0, maxPdfPageSide / math.max(w, h));
  return (width: w * k, height: h * k);
}

/// File name for exporting a project called [title] as [format]: characters
/// that are invalid in file names become `_`, and an empty title becomes
/// "canvas".
String exportFileName(String title, CanvasExportFormat format) {
  var base = title.replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_').trim();
  if (base.length > 60) base = base.substring(0, 60).trim();
  base = base.replaceAll(RegExp(r'^\.+'), '');
  if (base.isEmpty) base = 'canvas';
  return '$base.${format.extension}';
}
