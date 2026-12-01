import 'package:flutter/material.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/presentation/doc_view.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// A page break: a labelled dashed line. Tapping it selects it so the format
/// bar can delete it.
class DocBreakBlock extends StatelessWidget {
  /// Creates the block.
  const DocBreakBlock({required this.block, required this.selected, required this.onTap, super.key});

  /// The page-break block.
  final DocBlock block;

  /// Whether it is the selected block.
  final bool selected;

  /// Called when it is tapped.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ink = docInk.withValues(alpha: 0.5);
    return Semantics(
      selected: selected,
      label: l10n.docsPageBreak,
      child: GestureDetector(
        key: Key('doc-break-${block.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: docBreakHeight,
          decoration: BoxDecoration(
            border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2),
          ),
          child: Row(
            children: [
              Expanded(child: Divider(color: ink, thickness: 1)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(l10n.docsPageBreak, style: TextStyle(color: ink, fontSize: 12)),
              ),
              Expanded(child: Divider(color: ink, thickness: 1)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A table of contents: the document's headings, indented by level.
class DocTocBlock extends StatelessWidget {
  /// Creates the block.
  const DocTocBlock({
    required this.block,
    required this.blocks,
    required this.metrics,
    required this.settings,
    required this.pages,
    required this.selected,
    required this.onTap,
    super.key,
  });

  /// Page (1-based) of every block index, to number the entries.
  final Map<int, int> pages;

  /// The table-of-contents block (its text is its title).
  final DocBlock block;

  /// All blocks of the document (the headings are read from them).
  final List<DocBlock> blocks;

  /// Scales of the sheet.
  final DocMetrics metrics;

  /// Document settings (line spacing).
  final DocSettings settings;

  /// Whether it is the selected block.
  final bool selected;

  /// Called when it is tapped.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final entries = tocEntries(blocks);
    final indexes = tocHeadingIndexes(blocks);
    final lineHeight = docTocLineHeight(metrics, settings);
    final bodyStyle = docTextStyle(DocBlockKind.paragraph, metrics.textScale, 1).copyWith(height: 1);
    final titleHeight = docTocTitleHeight(metrics, block);
    return Semantics(
      selected: selected,
      label: l10n.docsToc,
      child: GestureDetector(
        key: Key('doc-toc-${block.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: metrics.paragraphAfter),
          decoration: BoxDecoration(
            border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (titleHeight > 0)
                SizedBox(
                  height: titleHeight,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      block.text.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: docTextStyle(DocBlockKind.heading2, metrics.textScale, 1).copyWith(height: 1),
                    ),
                  ),
                ),
              if (entries.isEmpty)
                SizedBox(
                  height: lineHeight,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      l10n.docsTocEmpty,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle.copyWith(color: docInk.withValues(alpha: 0.5)),
                    ),
                  ),
                )
              else
                for (var k = 0; k < entries.length; k++)
                  SizedBox(
                    key: Key('doc-toc-entry-${indexes[k]}'),
                    height: lineHeight,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: (entries[k].level - 1) * 16 * metrics.textScale,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              entries[k].text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: bodyStyle.copyWith(
                                fontWeight: entries[k].level == 1 ? FontWeight.w600 : FontWeight.normal,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4 * metrics.textScale),
                              child: Text(
                                '. ' * 200,
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                softWrap: false,
                                style: bodyStyle.copyWith(color: docInk.withValues(alpha: 0.4)),
                              ),
                            ),
                          ),
                          Text(
                            '${pages[indexes[k]] ?? 1}',
                            key: Key('doc-toc-page-${indexes[k]}'),
                            style: bodyStyle,
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Header or footer line of a page: [text] on one side and the page number
/// on another (or after the text when both sit on the same side).
class DocRunningLine extends StatelessWidget {
  /// Creates the line.
  const DocRunningLine({
    required this.text,
    required this.textAlign,
    required this.number,
    required this.numberAlign,
    required this.metrics,
    super.key,
  });

  /// Header or footer text (may be empty).
  final String text;

  /// Where [text] sits.
  final TextAlign textAlign;

  /// The page number text, or null for none.
  final String? number;

  /// Where [number] sits.
  final TextAlign numberAlign;

  /// Scales of the sheet.
  final DocMetrics metrics;

  AlignmentGeometry _at(TextAlign a) => switch (a) {
        TextAlign.center => Alignment.center,
        TextAlign.end => AlignmentDirectional.centerEnd,
        _ => AlignmentDirectional.centerStart,
      };

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: docInk.withValues(alpha: 0.65), fontSize: 9 * metrics.textScale);
    final n = number;
    if (n != null && text.isNotEmpty && textAlign == numberAlign) {
      return Align(
        alignment: _at(textAlign),
        child: Text('$text    $n', maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      );
    }
    return Stack(
      children: [
        if (text.isNotEmpty)
          Align(
            alignment: _at(textAlign),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
        if (n != null) Align(alignment: _at(numberAlign), child: Text(n, style: style)),
      ],
    );
  }
}
