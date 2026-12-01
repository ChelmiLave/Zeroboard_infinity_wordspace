import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';

/// Flutter alignment for [a] (direction-neutral: start/end follow the text
/// direction).
TextAlign flutterTextAlign(CanvasTextAlign a) => switch (a) {
      CanvasTextAlign.start => TextAlign.start,
      CanvasTextAlign.center => TextAlign.center,
      CanvasTextAlign.end => TextAlign.end,
      CanvasTextAlign.justify => TextAlign.justify,
    };

TextDecoration _decoration({required bool underline, required bool strike}) {
  final lines = <TextDecoration>[
    if (underline) TextDecoration.underline,
    if (strike) TextDecoration.lineThrough,
  ];
  return lines.isEmpty ? TextDecoration.none : TextDecoration.combine(lines);
}

/// Text style of [e] at [scale] (screen pixels per world unit).
TextStyle elementTextStyle(CanvasElement e, {double scale = 1}) => TextStyle(
      fontSize: e.fontSize * scale,
      color: Color(e.textColor),
      fontWeight: e.bold ? FontWeight.w700 : FontWeight.w400,
      fontStyle: e.italic ? FontStyle.italic : FontStyle.normal,
      decoration: _decoration(underline: e.underline, strike: e.strike),
    );

/// [base] with the overrides of [r] applied (the rest follows [e]).
TextStyle applyRunStyle(TextStyle base, CanvasElement e, RunStyle r) {
  if (r.isEmpty) return base;
  final baseSize = base.fontSize;
  return base.copyWith(
    // A size override is in the element's own units; the base style is that
    // size times the scale it is drawn at.
    fontSize: r.size != null && baseSize != null && e.fontSize > 0
        ? r.size! * baseSize / e.fontSize
        : null,
    color: r.color == null ? null : Color(r.color!),
    backgroundColor: r.highlight == null ? null : Color(r.highlight!),
    fontWeight: (r.bold ?? e.bold) ? FontWeight.w700 : FontWeight.w400,
    fontStyle: (r.italic ?? e.italic) ? FontStyle.italic : FontStyle.normal,
    decoration: _decoration(
      underline: r.underline ?? e.underline,
      strike: r.strike ?? e.strike,
    ),
  );
}

/// Span for `text[from, to)` of [e], split wherever [chars] changes style.
TextSpan styledSpan(
  CanvasElement e,
  String text,
  int from,
  int to,
  List<RunStyle> chars,
  TextStyle base,
) {
  final end = to > text.length ? text.length : to;
  final start = from > end ? end : from;
  RunStyle at(int i) => i < chars.length ? chars[i] : RunStyle.none;
  final children = <TextSpan>[];
  var i = start;
  while (i < end) {
    final style = at(i);
    var j = i + 1;
    while (j < end && at(j) == style) {
      j++;
    }
    children.add(TextSpan(text: text.substring(i, j), style: applyRunStyle(base, e, style)));
    i = j;
  }
  if (children.length == 1 && children.first.style == base) {
    return TextSpan(text: children.first.text, style: base);
  }
  return TextSpan(style: base, children: children);
}

/// Draws the [text] of [e] inside [rect] (clipped) with its formatting: bold,
/// italic, underline, strike-through, alignment and list markers. Lists hang
/// their markers at the start edge so wrapped lines stay aligned. With
/// [middle] the block is vertically centered. Returns the laid-out height.
double paintFormattedText(
  Canvas canvas,
  CanvasElement e,
  String text,
  Rect rect, {
  required TextDirection direction,
  bool middle = false,
}) {
  if (text.isEmpty || rect.width <= 0 || rect.height <= 0) return 0;
  final style = elementTextStyle(e);
  final align = flutterTextAlign(e.textAlign);
  final rtl = direction == TextDirection.rtl;

  final chars = expandRuns(e.runs, text.length);
  final paragraphs = textParagraphs(text);
  final offsets = <int>[];
  var at = 0;
  for (final p in paragraphs) {
    offsets.add(at);
    at += p.length + 1; // the line break
  }
  final markers = lineMarkers(lineListStyles(e, paragraphs.length), paragraphs);
  final markerStyle = style.copyWith(decoration: TextDecoration.none);
  var indent = 0.0;
  final markerPainters = <TextPainter?>[];
  for (final m in markers) {
    if (m.isEmpty) {
      markerPainters.add(null);
      continue;
    }
    final mp = TextPainter(
      text: TextSpan(text: m, style: markerStyle),
      textDirection: direction,
    )..layout();
    indent = math.max(indent, mp.width);
    markerPainters.add(mp);
  }
  if (indent > 0) indent += e.fontSize * 0.45;
  final bodyWidth = math.max(1.0, rect.width - indent);

  final bodies = <TextPainter>[];
  var height = 0.0;
  for (var k = 0; k < paragraphs.length; k++) {
    final p = paragraphs[k];
    final tp = TextPainter(
      text: styledSpan(e, text, offsets[k], offsets[k] + p.length, chars, style),
      textAlign: align,
      textDirection: direction,
    )..layout(minWidth: bodyWidth, maxWidth: bodyWidth);
    bodies.add(tp);
    height += tp.height;
  }

  canvas
    ..save()
    ..clipRect(rect);
  var y = rect.top + (middle ? math.max(0.0, (rect.height - height) / 2) : 0.0);
  for (var i = 0; i < bodies.length; i++) {
    final marker = markerPainters[i];
    if (marker != null) {
      final mx = rtl ? rect.right - marker.width : rect.left;
      marker.paint(canvas, Offset(mx, y));
    }
    final bx = rtl ? rect.left : rect.left + indent;
    bodies[i].paint(canvas, Offset(bx, y));
    y += bodies[i].height;
  }
  canvas.restore();
  for (final p in bodies) {
    p.dispose();
  }
  for (final p in markerPainters) {
    p?.dispose();
  }
  return height;
}
