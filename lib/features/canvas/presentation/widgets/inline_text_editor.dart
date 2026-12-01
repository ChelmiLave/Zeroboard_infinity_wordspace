import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:zeroboard/core/theme/canvas_colors.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_shapes.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_text_layout.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/text_edit_session.dart';

/// Text field laid over an element so its text is typed right on the canvas.
/// It reports the text through [onDone] when it loses focus (tapping anywhere
/// else on the screen ends the edit).
class InlineTextEditor extends StatefulWidget {
  /// Creates the editor for [element], positioned with [viewport].
  const InlineTextEditor({
    required this.element,
    required this.viewport,
    required this.onDone,
    this.background = CanvasColors.paper,
    super.key,
  });

  /// Element being edited.
  final CanvasElement element;

  /// Current pan/zoom, to place the field over the element.
  final CanvasViewport viewport;

  /// Color behind free text while typing (the page color).
  final Color background;

  /// Called once with the typed text.
  final void Function(String text, List<StyleRun> runs, List<CanvasListStyle> lines) onDone;

  @override
  State<InlineTextEditor> createState() => _InlineTextEditorState();
}

class _InlineTextEditorState extends State<InlineTextEditor> {
  late final RichTextController _controller;
  late final TextEditSession _session;
  final FocusNode _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = RichTextController(widget.element);
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    _session = TextEditSession(_controller);
    _focus.addListener(_onFocusChange);
    // Published after the frame: listeners rebuild, which cannot happen while
    // this widget is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) TextEditSessionHub.current.value = _session;
    });
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) _finish();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone(_controller.text, _controller.runs, _controller.lines);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (TextEditSessionHub.current.value == _session) {
        TextEditSessionHub.current.value = null;
      }
    });
    _focus
      ..removeListener(_onFocusChange)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  /// World area where the text of [e] sits.
  Rect2 _area(CanvasElement e) {
    final b = e.bounds;
    return switch (e.kind) {
      ElementKind.text => b,
      ElementKind.sticky => Rect2(b.left + 10, b.top + 10, b.right - 10, b.bottom - 10),
      _ => labelArea(e),
    };
  }

  Widget _content(
    BuildContext context,
    TextStyle style,
    TextAlign align,
    double width,
    double height, {
    required bool centered,
  }) {
    final direction = Directionality.of(context);
    final paragraphs = textParagraphs(_controller.text);
    final markers = lineMarkers(_controller.lines, paragraphs);
    final markerStyle = style.copyWith(decoration: TextDecoration.none);
    var indent = 0.0;
    final painters = <TextPainter?>[];
    for (final m in markers) {
      if (m.isEmpty) {
        painters.add(null);
        continue;
      }
      final mp = TextPainter(text: TextSpan(text: m, style: markerStyle), textDirection: direction)
        ..layout();
      indent = math.max(indent, mp.width);
      painters.add(mp);
    }
    if (indent > 0) indent += (style.fontSize ?? 14) * 0.45;
    const pad = 4.0;
    final marks = <Widget>[];
    if (indent > 0) {
      final body = TextPainter(
        text: _controller.buildTextSpan(context: context, style: style, withComposing: false),
        textAlign: align,
        textDirection: direction,
      )..layout(maxWidth: math.max(1.0, width - 3 - 2 * pad - indent));
      final shift = centered ? math.max(0.0, (height - 3 - (body.height + 2 * pad)) / 2) : 0.0;
      var offset = 0;
      for (var k = 0; k < paragraphs.length; k++) {
        final mp = painters[k];
        if (mp != null) {
          final y = body.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy;
          marks.add(PositionedDirectional(
            start: pad,
            top: shift + pad + y,
            child: IgnorePointer(child: Text(markers[k], style: markerStyle)),
          ));
        }
        offset += paragraphs[k].length + 1;
      }
      body.dispose();
    }
    for (final p in painters) {
      p?.dispose();
    }
    return Stack(
      children: [
        Align(
          alignment: centered ? Alignment.center : AlignmentDirectional.topStart,
          child: TextField(
            key: const Key('canvas-inline-editor'),
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            minLines: 1,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            textAlign: align,
            onTapOutside: (_) => _focus.unfocus(),
            style: style,
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              contentPadding: EdgeInsetsDirectional.fromSTEB(pad + indent, pad, pad, pad),
            ),
          ),
        ),
        ...marks,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.element;
    _controller.element = e;
    final vp = widget.viewport;
    final area = _area(e);
    final tl = vp.toScreen(Point2(area.left, area.top));
    final width = (area.width * vp.scale).clamp(80.0, double.infinity);
    final height = (area.height * vp.scale).clamp(32.0, double.infinity);
    final centered = e.isShape;
    final align = flutterTextAlign(e.textAlign);
    final accent = Theme.of(context).colorScheme.primary;
    final style = elementTextStyle(e, scale: vp.scale);
    return Positioned(
      left: tl.x,
      top: tl.y,
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: e.kind == ElementKind.text ? widget.background : null,
          border: Border.all(color: accent, width: 1.5),
        ),
        // The list markers are drawn beside the text as it is typed: the
        // field leaves room for them and they follow each line's position.
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => _content(context, style, align, width, height, centered: centered),
        ),
      ),
    );
  }
}
