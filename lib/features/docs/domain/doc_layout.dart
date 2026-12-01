import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';

/// Widest share of the text column a picture takes when text flows around it,
/// so the text beside it keeps a readable width.
const double maxWrapFraction = 0.6;

/// Space left between a picture and the text that flows around it.
const double docWrapGap = 12;

/// Vertical room around a picture, in the units of the layout.
const double docImagePadding = 12;

/// Height of the line that stands for a page break.
const double docBreakHeight = 28;

/// Height of a text block (or table of contents) of [block] when laid out
/// [width] wide. [position] is its place in its list (0: not a list item).
typedef DocBlockHeight = double Function(DocBlock block, int position, double width);

/// A piece of the document placed as a unit on a page: one block, or a
/// picture together with the text blocks that flow beside it.
@immutable
final class DocItem {
  /// Creates an item of [count] blocks starting at block index [first].
  const DocItem({required this.first, required this.count, required this.height, this.wrapped = false});

  /// Index of its first block.
  final int first;

  /// Number of blocks it holds (more than one only for a [wrapped] picture).
  final int count;

  /// Height it takes.
  final double height;

  /// Whether it is a picture with text flowing around it.
  final bool wrapped;

  /// Index of its last block.
  int get last => first + count - 1;

  @override
  bool operator ==(Object other) =>
      other is DocItem &&
      other.first == first &&
      other.count == count &&
      other.height == height &&
      other.wrapped == wrapped;

  @override
  int get hashCode => Object.hash(first, count, height, wrapped);
}

/// Width a picture of [block] takes in a column [contentWidth] wide.
double docImageWidth(DocBlock block, double contentWidth) =>
    contentWidth * (block.wraps ? math.min(block.fraction, maxWrapFraction) : block.fraction);

/// Height a picture of [block] takes in a column [contentWidth] wide.
double docImageHeight(DocBlock block, double contentWidth) =>
    docImageWidth(block, contentWidth) / block.aspect + docImagePadding;

/// Groups the blocks of a document into items and measures them.
///
/// A picture that wraps takes the text blocks after it, as many as it takes to
/// reach its own height (the one that crosses its bottom edge included), and
/// they are measured in the narrower column beside it.
List<DocItem> buildItems(List<DocBlock> blocks, double contentWidth, DocBlockHeight height) {
  final positions = listPositions(blocks);
  final items = <DocItem>[];
  var i = 0;
  while (i < blocks.length) {
    final b = blocks[i];
    if (b.isImage) {
      final imageHeight = docImageHeight(b, contentWidth);
      if (!b.wraps) {
        items.add(DocItem(first: i, count: 1, height: imageHeight));
        i++;
        continue;
      }
      final textWidth = contentWidth - docImageWidth(b, contentWidth) - docWrapGap;
      var j = i + 1;
      var used = 0.0;
      while (j < blocks.length && blocks[j].isText && used < imageHeight) {
        used += height(blocks[j], positions[j], textWidth);
        j++;
      }
      items.add(DocItem(
        first: i,
        count: j - i,
        height: math.max(imageHeight, used),
        wrapped: true,
      ));
      i = j;
      continue;
    }
    final h = b.kind == DocBlockKind.pageBreak ? docBreakHeight : height(b, positions[i], contentWidth);
    items.add(DocItem(first: i, count: 1, height: h));
    i++;
  }
  return items;
}

/// Spreads [items] over pages [pageHeight] tall. An item is never split: one
/// that does not fit in what is left of a page starts the next one (and one
/// taller than a whole page gets a page of its own). A page break ends its
/// page. Always returns at least one (possibly empty) page.
List<List<DocItem>> paginate(List<DocItem> items, List<DocBlock> blocks, double pageHeight) {
  final pages = <List<DocItem>>[[]];
  var used = 0.0;
  var forceNew = false;
  for (final item in items) {
    if (forceNew || (pages.last.isNotEmpty && used + item.height > pageHeight)) {
      pages.add([]);
      used = 0;
      forceNew = false;
    }
    pages.last.add(item);
    used += item.height;
    if (blocks[item.last].kind == DocBlockKind.pageBreak) forceNew = true;
  }
  return pages;
}

/// The page (1-based) each block index sits on, given the [pages] that
/// [paginate] returned.
Map<int, int> blockPages(List<List<DocItem>> pages) {
  final out = <int, int>{};
  for (var p = 0; p < pages.length; p++) {
    for (final item in pages[p]) {
      for (var i = item.first; i <= item.last; i++) {
        out[i] = p + 1;
      }
    }
  }
  return out;
}
