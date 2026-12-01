import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_text_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/presentation/doc_view.dart';
import 'package:zeroboard/features/docs/presentation/docs_editor_notifier.dart';
import 'package:zeroboard/features/docs/presentation/widgets/block_controller.dart';
import 'package:zeroboard/features/docs/presentation/widgets/doc_selection.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// One paragraph, heading or quote of the document, edited in place.
///
/// The text field belongs to this block only; what is typed goes to the
/// notifier, and what the document says (after undo, a split or a join) is
/// pushed back into the field. Line breaks, and backspace at the start, are
/// reported by [BlockController] so the notifier can split or join blocks.
class DocTextBlock extends ConsumerStatefulWidget {
  /// Creates the block.
  const DocTextBlock({
    required this.projectId,
    required this.block,
    required this.position,
    required this.request,
    required this.active,
    required this.showHint,
    required this.metrics,
    required this.lineSpacing,
    this.registry,
    this.selecting = false,
    this.selection,
    super.key,
  });

  /// Finds paragraphs by position while text is selected across paragraphs.
  final DocSelectionRegistry? registry;

  /// Whether text is being selected across paragraphs: the block is then drawn
  /// as plain text, with [selection] highlighted.
  final bool selecting;

  /// The characters of this block that are selected, if any.
  final ({int from, int to})? selection;

  /// Project being edited.
  final String projectId;

  /// What the document holds for this block.
  final DocBlock block;

  /// 1-based position inside its list (0 when not a list item).
  final int position;

  /// Pending focus request for this block, if any.
  final DocFocusRequest? request;

  /// Receives this block's controller when the block gets the focus.
  final ValueNotifier<BlockController?> active;

  /// Whether to show the "start writing" hint (an empty, only block).
  final bool showHint;

  /// Scales of the sheet this block is drawn on.
  final DocMetrics metrics;

  /// Line spacing of the block (its own, or the document's).
  final double lineSpacing;

  @override
  ConsumerState<DocTextBlock> createState() => _DocTextBlockState();
}

class _DocTextBlockState extends ConsumerState<DocTextBlock> {
  late final BlockController _controller = BlockController(widget.block);
  final FocusNode _focus = FocusNode();
  int _handledSeq = 0;
  DocBlockKind _kind = DocBlockKind.paragraph;

  DocsEditorNotifier get _notifier =>
      ref.read(docsEditorProvider(widget.projectId).notifier);

  @override
  void initState() {
    super.initState();
    _kind = widget.block.kind;
    _controller
      ..onBackspaceAtStart = _joinWithPrevious
      ..onLineBreaks = _splitAtBreaks
      ..addListener(_onChanged);
    _focus.addListener(_onFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyRequest());
  }

  @override
  void didUpdateWidget(DocTextBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFromDocument();
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyRequest());
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _controller.removeListener(_onChanged);
    final active = widget.active;
    final controller = _controller;
    if (active.value == controller) {
      // Not while the tree is being torn down: listeners would rebuild it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (active.value == controller) active.value = null;
        controller.dispose();
      });
    } else {
      controller.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  /// Pushes what the document holds into the field when it differs (undo,
  /// redo, a split or a join changed this block from outside).
  void _syncFromDocument() {
    final b = widget.block;
    if (b.text != _controller.plain || !listEquals(b.runs, _controller.runs)) {
      _controller.syncFrom(b);
      _kind = b.kind;
    } else if (b.kind != _kind) {
      _kind = b.kind;
      _controller.kind = b.kind;
    }
  }

  void _onChanged() {
    if (_controller.isSilent) return;
    final plain = _controller.plain;
    // A line break is turned into a new block by _splitAtBreaks; a block
    // never stores one.
    if (plain.contains('\n')) return;
    _notifier.updateText(widget.block.id, plain, _controller.runs);
  }

  void _onFocus() {
    if (!_focus.hasFocus) return;
    widget.active.value = _controller;
    _notifier.focus(widget.block.id);
  }

  void _joinWithPrevious() => _notifier.mergeWithPrevious(widget.block.id);

  void _splitAtBreaks() => _notifier.splitAtNewlines(
        widget.block.id,
        _controller.plain,
        _controller.runs,
        _controller.caret,
      );

  void _applyRequest() {
    if (!mounted) return;
    final r = widget.request;
    if (r == null || r.blockId != widget.block.id || r.seq == _handledSeq) return;
    _handledSeq = r.seq;
    _focus.requestFocus();
    _controller.placeCaret(r.offset);
    _notifier.clearFocusRequest(r.seq);
  }

  TextAlign _textAlign(CanvasTextAlign a) => switch (a) {
        CanvasTextAlign.start => TextAlign.start,
        CanvasTextAlign.center => TextAlign.center,
        CanvasTextAlign.end => TextAlign.end,
        CanvasTextAlign.justify => TextAlign.justify,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final b = widget.block;
    final m = widget.metrics;
    final style = docTextStyle(b.kind, m.textScale, widget.lineSpacing);
    final Widget field = widget.selecting && widget.registry != null
        ? _selectable(b, style)
        : _editable(l10n, b, style);
    return _frame(b, m, style, field);
  }

  Widget _selectable(DocBlock b, TextStyle fieldStyle) {
    final sel = widget.selection;
    // What a TextField does to its style, so both draw the same lines.
    final style = Theme.of(context).textTheme.bodyLarge?.merge(fieldStyle) ?? fieldStyle;
    final span = b.text.isEmpty
        ? TextSpan(text: '\u200b', style: style)
        : styledSpan(
            docBaseElement(b.kind),
            b.text,
            0,
            b.text.length,
            expandRuns(b.runs, b.text.length),
            style,
          );
    return DocSelectableText(
      key: Key('doc-text-${b.id}'),
      paragraphKey: widget.registry!.keyFor(b.id),
      span: span,
      textAlign: _textAlign(b.align),
      from: sel?.from ?? 0,
      to: sel?.to ?? 0,
      highlight: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
      wholeEmpty: sel != null && b.text.isEmpty,
    );
  }

  Widget _editable(AppLocalizations l10n, DocBlock b, TextStyle style) {
    return TextField(
      key: Key('doc-field-${b.id}'),
      controller: _controller,
      focusNode: _focus,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      textCapitalization: TextCapitalization.sentences,
      textAlign: _textAlign(b.align),
      style: style,
      cursorColor: docInk,
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: widget.showHint ? l10n.docsHint : null,
        hintStyle: style.copyWith(color: docInk.withValues(alpha: 0.4)),
      ),
    );
  }

  Widget _frame(DocBlock b, DocMetrics m, TextStyle style, Widget field) {
    Widget content = field;
    if (b.list != CanvasListStyle.none) {
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: docListIndent(m.textScale),
            child: Text(
              listMarker(b.list, widget.position),
              key: Key('doc-marker-${b.id}'),
              style: style,
            ),
          ),
          Expanded(child: field),
        ],
      );
    }
    if (b.kind == DocBlockKind.quote) {
      content = Container(
        padding: const EdgeInsetsDirectional.only(start: 12),
        decoration: const BoxDecoration(
          border: BorderDirectional(start: BorderSide(color: Color(0xFF9E9E9E), width: 3)),
        ),
        child: content,
      );
    }
    final heading = headingLevel(b.kind) > 0;
    return Padding(
      padding: EdgeInsets.only(
        top: heading ? m.headingBefore : 0,
        bottom: m.paragraphAfter,
      ),
      child: content,
    );
  }
}
