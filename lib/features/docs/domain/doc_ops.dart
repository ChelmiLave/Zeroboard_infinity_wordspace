import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';

/// [runs] of a text of [length] characters, cut to `[start, end)` and moved
/// so the cut starts at 0.
List<StyleRun> sliceRuns(List<StyleRun> runs, int length, int start, int end) {
  if (runs.isEmpty) return runs;
  final from = start.clamp(0, length);
  final to = end.clamp(from, length);
  return compressRuns(expandRuns(runs, length).sublist(from, to));
}

/// Splits [block] at [offset]: the first part keeps the text before it and
/// the second, with id [newId], the text after it. The second part is a
/// plain paragraph after a heading and keeps the kind otherwise; alignment
/// and list style carry over. [skip] characters after [offset] (a line break
/// being consumed) are dropped.
(DocBlock, DocBlock) splitBlock(DocBlock block, int offset, String newId, {int skip = 0}) {
  final length = block.text.length;
  final at = offset.clamp(0, length);
  final restFrom = (at + skip).clamp(at, length);
  final first = block.copyWith(
    text: block.text.substring(0, at),
    runs: sliceRuns(block.runs, length, 0, at),
  );
  final keepsKind = block.kind == DocBlockKind.quote;
  final second = DocBlock(
    id: newId,
    kind: keepsKind ? DocBlockKind.quote : DocBlockKind.paragraph,
    text: block.text.substring(restFrom),
    runs: sliceRuns(block.runs, length, restFrom, length),
    align: block.align,
    list: block.list,
  );
  return (first, second);
}

/// Splits [block] at every line break of [text] (the block's new, edited
/// text, with its [runs]). Returns the blocks and, for a [cursor] offset in
/// [text], which of them holds it and where. [newId] makes ids for the
/// blocks after the first.
({List<DocBlock> blocks, int cursorBlock, int cursorOffset}) splitAtBreaks(
  DocBlock block,
  String text,
  List<StyleRun> runs,
  int cursor,
  String Function() newId,
) {
  final out = <DocBlock>[];
  var current = block.copyWith(text: text, runs: runs);
  var consumed = 0; // characters of [text] before `current`
  var cursorBlock = 0;
  var cursorOffset = 0;
  var located = false;
  while (true) {
    final i = current.text.indexOf('\n');
    if (i < 0) {
      out.add(current);
      if (!located) {
        cursorBlock = out.length - 1;
        cursorOffset = (cursor - consumed).clamp(0, current.text.length);
      }
      break;
    }
    final (first, rest) = splitBlock(current, i, newId(), skip: 1);
    out.add(first);
    // The cursor belongs to this block while it is before or on the break.
    if (!located && cursor <= consumed + i) {
      located = true;
      cursorBlock = out.length - 1;
      cursorOffset = (cursor - consumed).clamp(0, first.text.length);
    }
    consumed += i + 1;
    current = rest;
  }
  return (blocks: out, cursorBlock: cursorBlock, cursorOffset: cursorOffset);
}

/// [a] followed by the text of [b]: kind, alignment and list style are [a]'s.
DocBlock mergeBlocks(DocBlock a, DocBlock b) => a.copyWith(
      text: a.text + b.text,
      runs: compressRuns([
        ...expandRuns(a.runs, a.text.length),
        ...expandRuns(b.runs, b.text.length),
      ]),
    );

/// Position of every block inside its list (1-based), or 0 for blocks that
/// are not list items. Consecutive items with the same style count together;
/// any other block (or another style) restarts the count.
List<int> listPositions(List<DocBlock> blocks) {
  final out = List<int>.filled(blocks.length, 0);
  var count = 0;
  CanvasListStyle? previous;
  for (var i = 0; i < blocks.length; i++) {
    final b = blocks[i];
    if (!b.isText || b.list == CanvasListStyle.none) {
      previous = null;
      count = 0;
      continue;
    }
    if (b.list == previous) {
      count++;
    } else {
      count = 1;
      previous = b.list;
    }
    out[i] = count;
  }
  return out;
}

/// The text of the whole document, one paragraph per line (images, page
/// breaks and the table of contents skipped).
String plainText(DocDocument doc) =>
    [for (final b in doc.blocks) if (b.isText) b.text].join('\n');

/// A heading of the document, for the table of contents.
typedef TocEntry = ({String text, int level});

/// The headings of [blocks] in order, with their level (1 to 3); empty ones
/// are skipped.
List<TocEntry> tocEntries(List<DocBlock> blocks) => [
      for (final b in blocks)
        if (b.isText && b.text.trim().isNotEmpty && headingLevel(b.kind) > 0)
          (text: b.text.trim(), level: headingLevel(b.kind)),
    ];

/// Block index of each entry of [tocEntries], in the same order.
List<int> tocHeadingIndexes(List<DocBlock> blocks) => [
      for (var i = 0; i < blocks.length; i++)
        if (blocks[i].isText && blocks[i].text.trim().isNotEmpty && headingLevel(blocks[i].kind) > 0) i,
    ];

/// 1 to 3 for headings, 0 for everything else.
int headingLevel(DocBlockKind kind) => switch (kind) {
      DocBlockKind.heading1 => 1,
      DocBlockKind.heading2 => 2,
      DocBlockKind.heading3 => 3,
      _ => 0,
    };

/// Font sizes the size buttons step through, in points.
const List<double> docFontSizes = [8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 48, 72];

/// The size after [current] in [docFontSizes] (the one before when not
/// [bigger]); an off-list size moves to its nearest neighbour in that
/// direction, and the ends stay put.
double steppedDocSize(double current, {required bool bigger}) {
  if (bigger) {
    for (final s in docFontSizes) {
      if (s > current) return s;
    }
    return docFontSizes.last;
  }
  for (final s in docFontSizes.reversed) {
    if (s < current) return s;
  }
  return docFontSizes.first;
}
