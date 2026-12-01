import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Where on a paragraph a touch landed.
typedef DocTextHit = ({String id, int offset});

/// Finds, from a point of the screen, the paragraph and character under it.
///
/// While text is selected across paragraphs, each paragraph is drawn as plain
/// text with a key kept here; this asks the keyed render objects where the
/// point falls. Only paragraphs that are on screen can answer, and a point
/// between (or beyond) them lands on the nearest one.
class DocSelectionRegistry {
  final Map<String, GlobalKey> _keys = {};

  /// The key to put on the paragraph [id].
  GlobalKey keyFor(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  /// The caret of paragraph [id] at [offset], in screen coordinates (zero
  /// width, as tall as the line), or null when the paragraph is not on screen.
  Rect? caretRect(String id, int offset) {
    final object = _keys[id]?.currentContext?.findRenderObject();
    if (object is! RenderParagraph || !object.attached || !object.hasSize) return null;
    final position = TextPosition(offset: offset);
    final at = object.localToGlobal(object.getOffsetForCaret(position, Rect.zero));
    final height = object.getFullHeightForCaret(position);
    return Rect.fromLTWH(at.dx, at.dy, 0, height);
  }

  /// The paragraph and character at [global], or null when none is on screen.
  /// [length] gives the length of a paragraph's text, to keep offsets inside.
  DocTextHit? hit(Offset global, int Function(String id) length) {
    RenderParagraph? best;
    String? bestId;
    var bestGap = double.infinity;
    for (final entry in _keys.entries) {
      final object = entry.value.currentContext?.findRenderObject();
      if (object is! RenderParagraph || !object.attached || !object.hasSize) continue;
      final top = object.localToGlobal(Offset.zero).dy;
      final bottom = top + object.size.height;
      final gap = global.dy < top
          ? top - global.dy
          : global.dy > bottom
              ? global.dy - bottom
              : 0.0;
      if (gap < bestGap) {
        bestGap = gap;
        best = object;
        bestId = entry.key;
      }
    }
    if (best == null || bestId == null) return null;
    final position = best.getPositionForOffset(best.globalToLocal(global));
    return (id: bestId, offset: position.offset.clamp(0, length(bestId)));
  }
}

/// A paragraph drawn as plain text (not editable) with part of it
/// highlighted, used while text is selected across paragraphs.
class DocSelectableText extends StatelessWidget {
  /// Creates the text; [from] and [to] bound the highlight (equal: none).
  const DocSelectableText({
    required this.paragraphKey,
    required this.span,
    required this.textAlign,
    required this.from,
    required this.to,
    required this.highlight,
    required this.wholeEmpty,
    super.key,
  });

  /// Key of the paragraph render object (from [DocSelectionRegistry]).
  final GlobalKey paragraphKey;

  /// The styled text.
  final TextSpan span;

  /// Alignment of the paragraph.
  final TextAlign textAlign;

  /// Start of the highlighted characters.
  final int from;

  /// End of the highlighted characters.
  final int to;

  /// Colour of the highlight.
  final Color highlight;

  /// Whether this paragraph is empty and inside the selection (a small mark is
  /// drawn so the selected line shows).
  final bool wholeEmpty;

  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter: _HighlightPainter(paragraphKey, from, to, highlight, wholeEmpty),
        child: RichText(
          key: paragraphKey,
          text: span,
          textAlign: textAlign,
          textDirection: Directionality.of(context),
        ),
      );
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter(this.key, this.from, this.to, this.color, this.wholeEmpty);

  final GlobalKey key;
  final int from;
  final int to;
  final Color color;
  final bool wholeEmpty;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (wholeEmpty) {
      canvas.drawRect(Rect.fromLTWH(0, 0, 6, size.height), paint);
      return;
    }
    if (to <= from) return;
    final object = key.currentContext?.findRenderObject();
    if (object is! RenderParagraph) return;
    final boxes = object.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to));
    for (final box in boxes) {
      canvas.drawRect(box.toRect(), paint);
    }
  }

  @override
  bool shouldRepaint(_HighlightPainter old) =>
      old.from != from || old.to != to || old.color != color || old.wholeEmpty != wholeEmpty;
}

/// The two handles at the ends of a selection across paragraphs. Dragging one
/// moves that end; it reports where the finger is and the page works out the
/// character under it.
class DocSelectionHandles extends StatefulWidget {
  /// Creates the handles for a selection from [startOffset] of [startId] to
  /// [endOffset] of [endId] (in document order).
  const DocSelectionHandles({
    required this.registry,
    required this.scroll,
    required this.startId,
    required this.startOffset,
    required this.endId,
    required this.endOffset,
    required this.onDragStart,
    required this.onDragMove,
    required this.onDragEnd,
    super.key,
  });

  /// Where the paragraphs are on screen.
  final DocSelectionRegistry registry;

  /// Scroll of the page (the handles follow it).
  final Listenable scroll;

  /// Paragraph and offset of the start of the selection.
  final String startId;

  /// Offset of the start in its paragraph.
  final int startOffset;

  /// Paragraph of the end of the selection.
  final String endId;

  /// Offset of the end in its paragraph.
  final int endOffset;

  /// A handle was grabbed (true: the start one).
  final void Function({required bool isStart}) onDragStart;

  /// The grabbed handle moved to [global].
  final ValueChanged<Offset> onDragMove;

  /// The handle was let go.
  final VoidCallback onDragEnd;

  @override
  State<DocSelectionHandles> createState() => _DocSelectionHandlesState();
}

class _DocSelectionHandlesState extends State<DocSelectionHandles> {
  Rect? _start;
  Rect? _end;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.scroll,
      builder: (context, _) {
        final start = widget.registry.caretRect(widget.startId, widget.startOffset);
        final end = widget.registry.caretRect(widget.endId, widget.endOffset);
        _start = start;
        _end = end;
        // The paragraphs were laid out in the frame just built: look again
        // once it is done, and only redraw when something moved.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final s = widget.registry.caretRect(widget.startId, widget.startOffset);
          final e = widget.registry.caretRect(widget.endId, widget.endOffset);
          if (s != _start || e != _end) setState(() {});
        });
        final object = context.findRenderObject();
        final box = object is RenderBox && object.hasSize ? object : null;
        final color = Theme.of(context).colorScheme.primary;
        Widget handle(Rect? caret, {required bool isStart}) {
          if (caret == null || box == null) return const SizedBox.shrink();
          final p = box.globalToLocal(Offset(caret.left, caret.top));
          return Positioned(
            left: p.dx - 20,
            top: p.dy,
            width: 40,
            height: caret.height + 30,
            child: GestureDetector(
              key: Key(isStart ? 'doc-handle-start' : 'doc-handle-end'),
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => widget.onDragStart(isStart: isStart),
              onPanUpdate: (d) => widget.onDragMove(d.globalPosition),
              onPanEnd: (_) => widget.onDragEnd(),
              onPanCancel: widget.onDragEnd,
              child: CustomPaint(painter: _HandlePainter(color, caret.height)),
            ),
          );
        }

        return Stack(
          children: [
            handle(start, isStart: true),
            handle(end, isStart: false),
          ],
        );
      },
    );
  }
}

class _HandlePainter extends CustomPainter {
  _HandlePainter(this.color, this.lineHeight);

  final Color color;
  final double lineHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final x = size.width / 2;
    canvas
      ..drawRect(Rect.fromLTWH(x - 1, 0, 2, lineHeight), paint)
      ..drawCircle(Offset(x, lineHeight + 9), 9, paint);
  }

  @override
  bool shouldRepaint(_HandlePainter old) => old.color != color || old.lineHeight != lineHeight;
}

/// An invisible text field that takes the keyboard while text is selected, so
/// that typing or pasting replaces the selection and backspace deletes it.
class DocInputProxy extends StatefulWidget {
  /// Creates the proxy.
  const DocInputProxy({required this.onType, required this.onBackspace, super.key});

  /// Called with the characters typed (or pasted).
  final ValueChanged<String> onType;

  /// Called when backspace is pressed.
  final VoidCallback onBackspace;

  @override
  State<DocInputProxy> createState() => _DocInputProxyState();
}

class _DocInputProxyState extends State<DocInputProxy> {
  /// Invisible character the field always holds, so a backspace has something
  /// to delete and shows as a change.
  static const String _seed = '\u200b';

  final TextEditingController _controller = TextEditingController(text: _seed);
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller.selection = const TextSelection.collapsed(offset: 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String value) {
    final typed = value.replaceAll(_seed, '');
    _controller.value = const TextEditingValue(
      text: _seed,
      selection: TextSelection.collapsed(offset: 1),
    );
    if (typed.isEmpty) {
      widget.onBackspace();
    } else {
      widget.onType(typed);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 1,
        height: 1,
        child: Opacity(
          opacity: 0,
          child: TextField(
            key: const Key('doc-input-proxy'),
            controller: _controller,
            focusNode: _focus,
            maxLines: null,
            showCursor: false,
            enableInteractiveSelection: false,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration.collapsed(hintText: null),
            onTapOutside: (_) {},
            onChanged: _changed,
          ),
        ),
      );
}
