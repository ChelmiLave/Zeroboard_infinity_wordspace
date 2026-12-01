import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/presentation/doc_view.dart'
    show docHeadingBefore, docNaturalLine, docParagraphAfter;

/// Rough height, in points, of a text block of [b] in a column [width] points
/// wide. Used where text cannot be measured (the exporters): characters per
/// line are estimated from the font size.
double estimateBlockHeight(DocBlock b, double width, DocSettings settings) {
  final size = docExportPoints(b.kind);
  final lineHeight = size * (b.lineSpacing ?? settings.lineSpacing) * docNaturalLine;
  final inner = width - (b.list == CanvasListStyle.none ? 0 : 22);
  final perLine = (inner / (size * 0.5)).floor().clamp(1, 100000);
  final lines = b.text.isEmpty ? 1 : (b.text.length / perLine).ceil();
  return lines * lineHeight + docParagraphAfter + (headingLevel(b.kind) > 0 ? docHeadingBefore : 0);
}

/// Estimated page (1-based) of every block of [doc], from the estimated
/// height of its blocks. Close to what a word processor gives, not exact.
Map<int, int> estimateBlockPages(DocDocument doc) {
  final settings = doc.settings;
  final toc = tocEntries(doc.blocks).length;
  final items = buildItems(
    doc.blocks,
    settings.contentWidth,
    (b, position, width) => b.kind == DocBlockKind.toc
        ? (toc + 1) * 14.0 * settings.lineSpacing
        : estimateBlockHeight(b, width, settings),
  );
  return blockPages(paginate(items, doc.blocks, settings.contentHeight));
}
