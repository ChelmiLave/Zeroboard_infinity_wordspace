import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/presentation/doc_view.dart' show docNaturalLine, docParagraphAfter;
import 'package:zeroboard/features/docs/export/doc_page_estimate.dart';
import 'package:zeroboard/features/docs/export/docx_writer.dart' show DocImage;

/// Tallest an image may be on a page, in points.
const double docPdfMaxImageHeight = 680;

/// [text] with the typographic characters the PDF's built-in font lacks
/// replaced by plain ones. The built-in fonts cover Latin-1 only, so other
/// scripts and symbols cannot be drawn (use DOCX for those).
String docPdfText(String text) {
  const map = {
    '‘': "'",
    '’': "'",
    '“': '"',
    '”': '"',
    '–': '-',
    '—': '-',
    '…': '...',
    '•': '-',
    '→': '->',
    '✓': 'v',
  };
  final out = StringBuffer();
  for (final r in text.runes) {
    final c = String.fromCharCode(r);
    out.write(map[c] ?? c);
  }
  return out.toString();
}

/// The list marker written for a PDF (plain characters; the bullet is drawn).
String docPdfMarker(CanvasListStyle style, int position) => switch (style) {
      CanvasListStyle.dash => '-',
      CanvasListStyle.arrow => '>',
      CanvasListStyle.check => '+',
      _ => listMarker(style, position),
    };

/// Builds a text PDF of [doc]: its paper size and margins, header, footer and
/// page numbers, selectable text with bold, italic, underline and
/// strike-through, alignment, line spacing, headings, quotes, lists, page
/// breaks, a table of contents, and the images in [images] by asset id (PNG or
/// JPEG only; others are left out). Text goes beside a picture that wraps, for
/// as many paragraphs as fit its height.
Future<Uint8List> buildDocPdf({
  required String title,
  required DocDocument doc,
  Map<String, DocImage> images = const {},
}) async {
  if (!doc.blocks.any((b) => b.kind == DocBlockKind.toc)) {
    return (await _render(title, doc, images, const {})).bytes;
  }
  // Page numbers for the table of contents: a first pass starts from an
  // estimate and records where each heading really landed; a second pass is
  // only made when they differ.
  final estimate = estimateBlockPages(doc);
  final first = await _render(title, doc, images, estimate);
  final differs = first.found.entries.any((e) => estimate[e.key] != e.value);
  if (!differs) return first.bytes;
  return (await _render(title, doc, images, {...estimate, ...first.found})).bytes;
}

/// Pages shown in the table of contents, and where headings were found.
final class _TocPages {
  _TocPages(this.shown);

  /// Page of each block index to write in the table of contents.
  final Map<int, int> shown;

  /// Page each heading was actually laid out on (filled while rendering).
  final Map<int, int> found = {};
}

Future<({Uint8List bytes, Map<int, int> found})> _render(
  String title,
  DocDocument doc,
  Map<String, DocImage> images,
  Map<int, int> shown,
) async {
  final settings = doc.settings;
  final positions = listPositions(doc.blocks);
  final contentWidth = settings.contentWidth;
  final toc = _TocPages(shown);
  final items = buildItems(
    doc.blocks,
    contentWidth,
    (b, position, width) => b.kind == DocBlockKind.toc
        ? (tocEntries(doc.blocks).length + 1) * 14.0 * settings.lineSpacing
        : estimateBlockHeight(b, width, settings),
  );
  final widgets = <pw.Widget>[];
  for (final item in items) {
    final b = doc.blocks[item.first];
    if (item.wrapped && images[b.assetId] != null && images[b.assetId]!.extension != 'gif' &&
        item.height < settings.contentHeight * 0.9) {
      widgets.add(_wrapRow(doc, item, images[b.assetId]!, positions, settings, toc));
      continue;
    }
    for (var i = item.first; i <= item.last; i++) {
      widgets.addAll(_block(doc, i, images, positions, contentWidth, settings, toc));
    }
  }
  final theme = pw.PageTheme(
    pageFormat: PdfPageFormat(settings.pageWidth, settings.pageHeight),
    margin: pw.EdgeInsets.all(settings.marginPt),
    buildForeground: settings.headerShows(2) || settings.footerShows(2) || settings.pageNumber != DocPageNumber.none
        ? (ctx) => _runningLines(settings, ctx)
        : null,
  );
  final pdf = pw.Document(title: title, creator: 'ZeroBoard')
    ..addPage(
      pw.MultiPage(
        pageTheme: theme,
        build: (_) => widgets,
      ),
    );
  return (bytes: await pdf.save(), found: toc.found);
}

pw.Widget _runningLines(DocSettings settings, pw.Context ctx) {
  final page = ctx.pageNumber;
  final total = ctx.pagesCount;
  pw.Alignment at(CanvasTextAlign a) => switch (a) {
        CanvasTextAlign.center => pw.Alignment.center,
        CanvasTextAlign.end => pw.Alignment.centerRight,
        _ => pw.Alignment.centerLeft,
      };
  pw.Widget line({required bool header}) {
    final show = header ? settings.headerShows(page) : settings.footerShows(page);
    if (!show) return pw.SizedBox();
    final text = header ? settings.header : settings.footer;
    final textAlign = header ? settings.headerAlign : settings.footerAlign;
    final numbered = settings.pageNumber == (header ? DocPageNumber.header : DocPageNumber.footer);
    final number = numbered ? docPageLabel(settings.numberStyle, page, total) : null;
    final style = const pw.TextStyle(fontSize: 9, color: PdfColors.grey700);
    final sameSide = number != null && text.isNotEmpty && textAlign == settings.numberAlign;
    return pw.SizedBox(
      height: 14,
      child: pw.Stack(
        children: [
          if (text.isNotEmpty || sameSide)
            pw.Align(
              alignment: at(textAlign),
              child: pw.Text(
                docPdfText(sameSide ? '$text    $number' : text),
                style: style,
                maxLines: 1,
              ),
            ),
          if (number != null && !sameSide)
            pw.Align(alignment: at(settings.numberAlign), child: pw.Text(number, style: style)),
        ],
      ),
    );
  }

  final m = settings.marginPt;
  return pw.FullPage(
    ignoreMargins: true,
    child: pw.Stack(
      children: [
        pw.Positioned(left: m, right: m, top: m * 0.45, child: line(header: true)),
        pw.Positioned(left: m, right: m, bottom: m * 0.45, child: line(header: false)),
      ],
    ),
  );
}

pw.Widget _wrapRow(
  DocDocument doc,
  DocItem item,
  DocImage image,
  List<int> positions,
  DocSettings settings,
  _TocPages toc,
) {
  final b = doc.blocks[item.first];
  final imageWidth = docImageWidth(b, settings.contentWidth);
  final imageHeight = imageWidth / b.aspect;
  final picture = pw.SizedBox(
    width: imageWidth,
    height: imageHeight,
    child: pw.Image(pw.MemoryImage(image.bytes), fit: pw.BoxFit.contain),
  );
  final textWidth = settings.contentWidth - imageWidth - docWrapGap;
  final text = pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      for (var i = item.first + 1; i <= item.last; i++)
        ..._block(doc, i, const {}, positions, textWidth, settings, toc),
    ],
  );
  const gap = docWrapGap;
  final imageFirst = b.align != CanvasTextAlign.end;
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 8),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: imageFirst
          ? [picture, pw.SizedBox(width: gap), pw.Expanded(child: text)]
          : [pw.Expanded(child: text), pw.SizedBox(width: gap), picture],
    ),
  );
}

/// The widgets of block [i].
List<pw.Widget> _block(
  DocDocument doc,
  int i,
  Map<String, DocImage> images,
  List<int> positions,
  double width,
  DocSettings settings,
  _TocPages toc,
) {
  final b = doc.blocks[i];
  switch (b.kind) {
    case DocBlockKind.image:
      final image = images[b.assetId];
      if (image == null || image.extension == 'gif') return const [];
      return [_image(b, image, width), pw.SizedBox(height: 8)];
    case DocBlockKind.pageBreak:
      return [pw.NewPage()];
    case DocBlockKind.toc:
      return [_toc(b, doc.blocks, settings, toc.shown)];
    default:
      final spacing = b.kind == DocBlockKind.paragraph ? docParagraphAfter : 8.0;
      final text = _text(b, positions[i], settings);
      return [
        if (b.kind != DocBlockKind.paragraph) pw.SizedBox(height: 6),
        headingLevel(b.kind) > 0 && b.text.trim().isNotEmpty
            ? pw.Builder(
                builder: (ctx) {
                  toc.found[i] = ctx.pageNumber;
                  return text;
                },
              )
            : text,
        pw.SizedBox(height: spacing),
      ];
  }
}

pw.Widget _toc(DocBlock block, List<DocBlock> blocks, DocSettings settings, Map<int, int> pages) {
  final entries = tocEntries(blocks);
  final indexes = tocHeadingIndexes(blocks);
  final lineHeight = docNaturalLine * settings.lineSpacing;
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      if (block.text.trim().isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 6),
          child: pw.Text(
            docPdfText(block.text.trim()),
            style: const pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
        ),
      for (var k = 0; k < entries.length; k++)
        pw.Padding(
          padding: pw.EdgeInsets.only(left: (entries[k].level - 1) * 14.0, bottom: 2),
          child: pw.Row(
            children: [
              pw.Text(
                docPdfText(entries[k].text),
                style: pw.TextStyle(
                  fontSize: 11,
                  height: lineHeight,
                  fontWeight: entries[k].level == 1 ? pw.FontWeight.bold : pw.FontWeight.normal,
                ),
              ),
              pw.Expanded(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 4),
                  child: pw.Text(
                    '. ' * 200,
                    maxLines: 1,
                    overflow: pw.TextOverflow.clip,
                    style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey600),
                  ),
                ),
              ),
              pw.Text(
                pages[indexes[k]]?.toString() ?? '',
                style: pw.TextStyle(fontSize: 11, height: lineHeight),
              ),
            ],
          ),
        ),
      pw.SizedBox(height: 8),
    ],
  );
}

pw.TextAlign _align(CanvasTextAlign a) => switch (a) {
      CanvasTextAlign.start => pw.TextAlign.left,
      CanvasTextAlign.center => pw.TextAlign.center,
      CanvasTextAlign.end => pw.TextAlign.right,
      CanvasTextAlign.justify => pw.TextAlign.justify,
    };

pw.Widget _text(DocBlock b, int position, DocSettings settings) {
  final size = docExportPoints(b.kind);
  final body = _rich(b, size, (b.lineSpacing ?? settings.lineSpacing) * docNaturalLine);
  final listed = b.list != CanvasListStyle.none;
  final pw.Widget content = listed
      ? pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(width: 22, child: _marker(b.list, position, size)),
            pw.Expanded(child: body),
          ],
        )
      : body;
  if (b.kind == DocBlockKind.quote) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(left: 12),
      decoration: const pw.BoxDecoration(
        border: pw.Border(left: pw.BorderSide(color: PdfColors.grey500, width: 2)),
      ),
      child: content,
    );
  }
  return content;
}

pw.Widget _marker(CanvasListStyle style, int position, double size) {
  if (style == CanvasListStyle.bullet) {
    return pw.Padding(
      padding: pw.EdgeInsets.only(top: size * 0.42, left: 4),
      child: pw.Container(
        width: 4,
        height: 4,
        decoration: const pw.BoxDecoration(color: PdfColors.black, shape: pw.BoxShape.circle),
      ),
    );
  }
  return pw.Text(docPdfMarker(style, position), style: pw.TextStyle(fontSize: size));
}

pw.Widget _rich(DocBlock b, double size, double lineHeight) {
  if (b.text.isEmpty) return pw.SizedBox(height: size * 1.2);
  final chars = expandRuns(b.runs, b.text.length);
  final spans = <pw.InlineSpan>[];
  var i = 0;
  while (i < b.text.length) {
    final style = chars[i];
    var j = i + 1;
    while (j < b.text.length && chars[j] == style) {
      j++;
    }
    final bold = style.bold ?? docKindBold(b.kind);
    final italic = style.italic ?? docKindItalic(b.kind);
    final lines = <pw.TextDecoration>[
      if (style.underline ?? false) pw.TextDecoration.underline,
      if (style.strike ?? false) pw.TextDecoration.lineThrough,
    ];
    spans.add(
      pw.TextSpan(
        text: docPdfText(b.text.substring(i, j)),
        style: pw.TextStyle(
          fontSize: style.size ?? size,
          height: lineHeight,
          color: style.color == null ? null : PdfColor.fromInt(style.color!),
          background: style.highlight == null
              ? null
              : pw.BoxDecoration(color: PdfColor.fromInt(style.highlight!)),
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
          decoration: lines.isEmpty ? null : pw.TextDecoration.combine(lines),
        ),
      ),
    );
    i = j;
  }
  return pw.RichText(
    text: pw.TextSpan(children: spans),
    textAlign: _align(b.align),
  );
}

pw.Widget _image(DocBlock b, DocImage image, double contentWidth) {
  var width = docImageWidth(b, contentWidth);
  var height = width / b.aspect;
  if (height > docPdfMaxImageHeight) {
    width = width * docPdfMaxImageHeight / height;
    height = docPdfMaxImageHeight;
  }
  final alignment = switch (b.align) {
    CanvasTextAlign.start || CanvasTextAlign.justify => pw.Alignment.centerLeft,
    CanvasTextAlign.center => pw.Alignment.center,
    CanvasTextAlign.end => pw.Alignment.centerRight,
  };
  return pw.Align(
    alignment: alignment,
    child: pw.Image(pw.MemoryImage(image.bytes), width: width, height: height),
  );
}
