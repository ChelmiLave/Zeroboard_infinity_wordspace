import 'package:flutter/material.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_text_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';

/// How the pages are shown on screen.
enum DocViewMode {
  /// The sheet fits the screen's width and the text keeps a comfortable
  /// size; page breaks are close to the exported ones, not identical.
  fit,

  /// The sheet is drawn at true proportions (text, margins and page in the
  /// same scale as the exported file), so page breaks match; zoom in to write.
  page,
}

/// Zoom steps of [DocViewMode.page], as multiples of "page fits the width".
const List<double> docZooms = [1, 1.25, 1.5, 2, 2.5, 3];

/// Body text size, in logical pixels, in [DocViewMode.fit].
const double docFitBodyPx = 16;

/// How the document is shown (a per-device choice, not part of the document).
@immutable
final class DocView {
  /// Creates a view.
  const DocView({this.mode = DocViewMode.fit, this.zoomIndex = 0});

  /// Fit-to-width or true-proportions.
  final DocViewMode mode;

  /// Index into [docZooms] (page mode only).
  final int zoomIndex;

  /// Zoom factor of page mode.
  double get zoom => docZooms[zoomIndex.clamp(0, docZooms.length - 1)];

  /// Copy with replaced fields.
  DocView copyWith({DocViewMode? mode, int? zoomIndex}) =>
      DocView(mode: mode ?? this.mode, zoomIndex: zoomIndex ?? this.zoomIndex);

  @override
  bool operator ==(Object other) =>
      other is DocView && other.mode == mode && other.zoomIndex == zoomIndex;

  @override
  int get hashCode => Object.hash(mode, zoomIndex);
}

/// Sizes of the sheet and its contents on screen.
///
/// Two scales apply: [geomScale] turns page points (page size, margins) into
/// pixels, and [textScale] turns font points into pixels. They are equal in
/// [DocViewMode.page] (the true look) and differ in [DocViewMode.fit], where
/// the text stays readable.
@immutable
final class DocMetrics {
  /// Metrics for a screen [viewportWidth] wide.
  factory DocMetrics.forView(DocSettings settings, DocView view, double viewportWidth) {
    final avail = (viewportWidth - 2 * sheetSideGap).clamp(120, 100000).toDouble();
    if (view.mode == DocViewMode.page) {
      final scale = avail / settings.pageWidth * view.zoom;
      return DocMetrics._(settings.pageWidth * scale, scale, scale);
    }
    final sheet = avail < docFitMaxSheet ? avail : docFitMaxSheet;
    return DocMetrics._(
      sheet,
      docFitBodyPx / docExportPoints(DocBlockKind.paragraph),
      sheet / settings.pageWidth,
    );
  }

  const DocMetrics._(this.sheetWidth, this.textScale, this.geomScale);

  /// Width of the sheet in pixels.
  final double sheetWidth;

  /// Pixels per point of font size.
  final double textScale;

  /// Pixels per point of page geometry.
  final double geomScale;

  /// Margin in pixels.
  double marginPx(DocSettings s) => s.marginPt * geomScale;

  /// Width of the text column in pixels.
  double contentWidth(DocSettings s) => sheetWidth - 2 * marginPx(s);

  /// Height of a page in pixels.
  double pageHeight(DocSettings s) => s.pageHeight * geomScale;

  /// Height of the text area of a page in pixels.
  double contentHeight(DocSettings s) => pageHeight(s) - 2 * marginPx(s);

  /// Space after a paragraph in pixels.
  double get paragraphAfter => docParagraphAfter * textScale;

  /// Space before a heading in pixels.
  double get headingBefore => docHeadingBefore * textScale;
}

/// Space on both sides of the sheet.
const double sheetSideGap = 8;

/// Widest the sheet gets in fit mode.
const double docFitMaxSheet = 760;

/// Space after a paragraph, in points (as in the exported files).
const double docParagraphAfter = 6;

/// Space before a heading, in points.
const double docHeadingBefore = 12;

/// Natural line height of the font, as a multiple of its size.
const double docNaturalLine = 1.17;

/// Ink of the document: always dark, whatever the app theme, because the
/// sheet is always white.
const Color docInk = Color(0xFF1B1B1B);

/// The text style of a block of [kind]: size in pixels from [textScale], line
/// height from [spacing] (a multiple of the font's line).
TextStyle docTextStyle(DocBlockKind kind, double textScale, double spacing) => TextStyle(
      fontSize: docExportPoints(kind) * textScale,
      height: spacing * docNaturalLine,
      color: docInk,
      fontWeight: docKindBold(kind) ? FontWeight.bold : FontWeight.normal,
      fontStyle: docKindItalic(kind) ? FontStyle.italic : FontStyle.normal,
    );

/// Width the marker column of a list item takes, in pixels.
double docListIndent(double textScale) => 22 * textScale;

/// Measures how tall blocks are when laid out, with the same style the
/// editor uses, caching the answers.
class DocMeasurer {
  /// Creates a measurer for [metrics] and the document's [settings].
  DocMeasurer(this.metrics, this.settings, this.direction);

  /// Scales in use.
  final DocMetrics metrics;

  /// Page layout (default line spacing).
  final DocSettings settings;

  /// Text direction of the app.
  final TextDirection direction;

  final Map<int, double> _cache = {};

  /// Height of [block] (a text block or a table of contents) in a column
  /// [width] pixels wide, including the space around it.
  double height(DocBlock block, int position, double width, List<DocBlock> all) {
    final key = Object.hash(
      block.kind,
      block.text,
      block.lineSpacing,
      block.list,
      Object.hashAll(block.runs),
      width.round(),
      block.kind == DocBlockKind.toc ? Object.hashAll(tocEntries(all).map((e) => (e.text, e.level))) : 0,
    );
    return _cache[key] ??= _measure(block, width, all);
  }

  double _measure(DocBlock block, double width, List<DocBlock> all) {
    final scale = metrics.textScale;
    if (block.kind == DocBlockKind.toc) return _toc(block, width, all);
    final spacing = block.lineSpacing ?? settings.lineSpacing;
    final style = docTextStyle(block.kind, scale, spacing);
    final listed = block.list != CanvasListStyle.none;
    final inner = (width - (listed ? docListIndent(scale) : 0) - (block.kind == DocBlockKind.quote ? 15 : 0))
        .clamp(20, 100000)
        .toDouble();
    final painter = TextPainter(
      text: block.text.isEmpty
          ? TextSpan(text: ' ', style: style)
          : styledSpan(
              docBaseElement(block.kind),
              block.text,
              0,
              block.text.length,
              expandRuns(block.runs, block.text.length),
              style,
            ),
      textDirection: direction,
    )..layout(maxWidth: inner);
    final lines = painter.height;
    painter.dispose();
    final before = headingLevel(block.kind) > 0 ? metrics.headingBefore : 0.0;
    return before + lines + metrics.paragraphAfter;
  }

  double _toc(DocBlock block, double width, List<DocBlock> all) {
    final entries = tocEntries(all).length;
    final lines = entries == 0 ? 1 : entries;
    return docTocTitleHeight(metrics, block) +
        lines * docTocLineHeight(metrics, settings) +
        2 * metrics.paragraphAfter;
  }
}

/// Height of the title line of a table of contents ([block]'s text), or 0
/// when it has none.
double docTocTitleHeight(DocMetrics metrics, DocBlock block) => block.text.trim().isEmpty
    ? 0
    : docExportPoints(DocBlockKind.heading2) * metrics.textScale * docNaturalLine * 1.4;

/// Height of one entry line of a table of contents.
double docTocLineHeight(DocMetrics metrics, DocSettings settings) =>
    docExportPoints(DocBlockKind.paragraph) * metrics.textScale * settings.lineSpacing * docNaturalLine;

/// The [TextAlign] for a document alignment (text starts at the reading edge).
TextAlign docTextAlign(CanvasTextAlign a) => switch (a) {
      CanvasTextAlign.start => TextAlign.start,
      CanvasTextAlign.center => TextAlign.center,
      CanvasTextAlign.end => TextAlign.end,
      CanvasTextAlign.justify => TextAlign.justify,
    };
