import 'package:flutter/foundation.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_format.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';

/// A stretch of text that may cross paragraphs: from [anchorOffset] in block
/// [anchorId] to [extentOffset] in block [extentId]. Either end may come first
/// in the document (the user may drag upwards).
@immutable
final class DocRange {
  /// Creates a range.
  const DocRange(this.anchorId, this.anchorOffset, this.extentId, this.extentOffset);

  /// Block where the selection started.
  final String anchorId;

  /// Offset in the anchor block's text.
  final int anchorOffset;

  /// Block where the selection ends now.
  final String extentId;

  /// Offset in the extent block's text.
  final int extentOffset;

  /// The same range with its extent moved.
  DocRange withExtent(String id, int offset) => DocRange(anchorId, anchorOffset, id, offset);

  @override
  bool operator ==(Object other) =>
      other is DocRange &&
      other.anchorId == anchorId &&
      other.anchorOffset == anchorOffset &&
      other.extentId == extentId &&
      other.extentOffset == extentOffset;

  @override
  int get hashCode => Object.hash(anchorId, anchorOffset, extentId, extentOffset);
}

/// A [DocRange] placed on the blocks, first end first.
@immutable
final class ResolvedRange {
  /// Creates a resolved range of block indexes [first] to [last].
  const ResolvedRange(this.first, this.firstOffset, this.last, this.lastOffset);

  /// Index of the block where it starts.
  final int first;

  /// Offset in that block.
  final int firstOffset;

  /// Index of the block where it ends.
  final int last;

  /// Offset in that block.
  final int lastOffset;
}

/// One block's share of a range: `text[from, to)` of block [index].
typedef RangePiece = ({int index, int from, int to});

/// Places [range] on [blocks]. Returns null when a block is gone or an end is
/// not in a text block. Offsets are clamped to their text; the two ends are
/// put in document order.
ResolvedRange? resolveRange(List<DocBlock> blocks, DocRange range) {
  final a = blocks.indexWhere((b) => b.id == range.anchorId);
  final e = blocks.indexWhere((b) => b.id == range.extentId);
  if (a < 0 || e < 0 || !blocks[a].isText || !blocks[e].isText) return null;
  final ao = range.anchorOffset.clamp(0, blocks[a].text.length);
  final eo = range.extentOffset.clamp(0, blocks[e].text.length);
  final forward = a < e || (a == e && ao <= eo);
  return forward ? ResolvedRange(a, ao, e, eo) : ResolvedRange(e, eo, a, ao);
}

/// The text blocks a range covers, with the part of each that is inside it.
/// Blocks that are not text (pictures, page breaks) are skipped.
List<RangePiece> rangePieces(List<DocBlock> blocks, DocRange range) {
  final r = resolveRange(blocks, range);
  if (r == null) return const [];
  final out = <RangePiece>[];
  for (var i = r.first; i <= r.last; i++) {
    final b = blocks[i];
    if (!b.isText) continue;
    final from = i == r.first ? r.firstOffset : 0;
    final to = i == r.last ? r.lastOffset : b.text.length;
    out.add((index: i, from: from, to: to));
  }
  return out;
}

/// Whether [range] holds no character (a caret).
bool rangeIsEmpty(List<DocBlock> blocks, DocRange range) {
  final r = resolveRange(blocks, range);
  return r == null || (r.first == r.last && r.firstOffset == r.lastOffset);
}

/// The text of [range], one paragraph per line.
String rangeText(List<DocBlock> blocks, DocRange range) => [
      for (final p in rangePieces(blocks, range)) blocks[p.index].text.substring(p.from, p.to),
    ].join('\n');

/// Whether [attr] is on for all the text of [range].
bool rangeAttrOn(List<DocBlock> blocks, DocRange range, TextAttr attr) {
  var any = false;
  for (final p in rangePieces(blocks, range)) {
    if (p.to <= p.from) continue;
    any = true;
    final b = blocks[p.index];
    final chars = expandRuns(b.runs, b.text.length);
    if (!attrOnRange(chars, p.from, p.to, attr, elementValue: elementAttr(docBaseElement(b.kind), attr))) {
      return false;
    }
  }
  return any;
}

/// [blocks] with [attr] set to [on] over [range].
List<DocBlock> rangeWithAttr(List<DocBlock> blocks, DocRange range, TextAttr attr, {required bool on}) {
  final out = [...blocks];
  for (final p in rangePieces(blocks, range)) {
    if (p.to <= p.from) continue;
    final b = blocks[p.index];
    final chars = withAttrOnRange(
      expandRuns(b.runs, b.text.length),
      p.from,
      p.to,
      attr,
      on,
      elementValue: elementAttr(docBaseElement(b.kind), attr),
    );
    out[p.index] = b.copyWith(runs: compressRuns(chars));
  }
  return out;
}

/// [blocks] with [change] applied to the character styles of all the text of
/// [range]. [change] gets the style and the block it is in.
List<DocBlock> rangeMapStyles(
  List<DocBlock> blocks,
  DocRange range,
  RunStyle Function(RunStyle style, DocBlock block) change,
) {
  final out = [...blocks];
  for (final p in rangePieces(blocks, range)) {
    if (p.to <= p.from) continue;
    final b = blocks[p.index];
    final chars = mapRunStyles(expandRuns(b.runs, b.text.length), p.from, p.to, (s) => change(s, b));
    out[p.index] = b.copyWith(runs: compressRuns(chars));
  }
  return out;
}

/// The one value [read] gives for all the text of [range], or null when it
/// differs (or there is no text).
T? rangeCommonValue<T>(List<DocBlock> blocks, DocRange range, T? Function(RunStyle style, DocBlock block) read) {
  T? value;
  var first = true;
  for (final p in rangePieces(blocks, range)) {
    if (p.to <= p.from) continue;
    final b = blocks[p.index];
    final chars = expandRuns(b.runs, b.text.length);
    for (var i = p.from; i < p.to; i++) {
      final v = read(chars[i], b);
      if (first) {
        value = v;
        first = false;
      } else if (v != value) {
        return null;
      }
    }
  }
  return value;
}

/// [blocks] with [change] applied to every text block [range] touches
/// (paragraph formats such as alignment, lists or line spacing).
List<DocBlock> rangeMapBlocks(List<DocBlock> blocks, DocRange range, DocBlock Function(DocBlock) change) {
  final out = [...blocks];
  for (final p in rangePieces(blocks, range)) {
    out[p.index] = change(blocks[p.index]);
  }
  return out;
}

/// What is left after cutting [range] out, and where the caret goes.
typedef RangeCut = ({List<DocBlock> blocks, String caretId, int caretOffset});

/// Cuts the text of [range] out. Everything between its two ends goes, whole
/// blocks and pictures included; the text before the start and after the end
/// join into one block (the first one's format). Returns null for a range
/// that is not valid.
RangeCut? cutRange(List<DocBlock> blocks, DocRange range) {
  final r = resolveRange(blocks, range);
  if (r == null) return null;
  final first = blocks[r.first];
  final last = blocks[r.last];
  final head = first.copyWith(
    text: first.text.substring(0, r.firstOffset),
    runs: sliceRuns(first.runs, first.text.length, 0, r.firstOffset),
  );
  final tail = last.copyWith(
    text: last.text.substring(r.lastOffset),
    runs: sliceRuns(last.runs, last.text.length, r.lastOffset, last.text.length),
  );
  final joined = mergeBlocks(head, tail);
  return (
    blocks: [...blocks.sublist(0, r.first), joined, ...blocks.sublist(r.last + 1)],
    caretId: first.id,
    caretOffset: r.firstOffset,
  );
}

/// The range that covers all the text of [blocks], or null when there is none.
DocRange? allText(List<DocBlock> blocks) {
  final texts = [for (final b in blocks) if (b.isText) b];
  if (texts.isEmpty) return null;
  return DocRange(texts.first.id, 0, texts.last.id, texts.last.text.length);
}
