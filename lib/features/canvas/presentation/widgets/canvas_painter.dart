import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:zeroboard/core/theme/canvas_colors.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/domain/canvas_shapes.dart';
import 'package:zeroboard/features/canvas/domain/canvas_stroke.dart';
import 'package:zeroboard/features/canvas/domain/note_preview.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_text_layout.dart';

/// Immutable snapshot the painter draws.
@immutable
class CanvasScene {
  /// Creates a scene.
  const CanvasScene({
    required this.elements,
    required this.viewport,
    required this.selectedIds,
    required this.marquee,
    required this.editingId,
    required this.textDirection,
    required this.accent,
    required this.notes,
    required this.noteUnavailableLabel,
    required this.imageUnavailableLabel,
    this.rotateHandle = false,
  });

  /// Elements, back to front.
  final List<CanvasElement> elements;

  /// Pan/zoom.
  final CanvasViewport viewport;

  /// Selected element ids (replaced, never mutated, when the selection changes).
  final Set<String> selectedIds;

  /// Selection rectangle being dragged (world), if any.
  final Rect2? marquee;

  /// Element being typed in (its text is hidden: the editor draws it).
  final String? editingId;

  /// Direction used to lay out text.
  final TextDirection textDirection;

  /// Selection color.
  final Color accent;

  /// Live notes by id, for note references.
  final Map<String, NotePreview> notes;

  /// Shown when a referenced note is deleted or missing.
  final String noteUnavailableLabel;

  /// Shown when an image file cannot be loaded.
  final String imageUnavailableLabel;

  /// Whether a selected element shows the round handle that rotates it.
  final bool rotateHandle;

  @override
  bool operator ==(Object other) =>
      other is CanvasScene &&
      identical(other.elements, elements) &&
      identical(other.notes, notes) &&
      other.viewport == viewport &&
      identical(other.selectedIds, selectedIds) &&
      other.marquee == marquee &&
      other.editingId == editingId &&
      other.textDirection == textDirection &&
      other.accent == accent &&
      other.noteUnavailableLabel == noteUnavailableLabel &&
      other.imageUnavailableLabel == imageUnavailableLabel &&
      other.rotateHandle == rotateHandle;

  @override
  int get hashCode => Object.hash(
        identityHashCode(elements),
        identityHashCode(notes),
        viewport,
        identityHashCode(selectedIds),
        marquee?.left,
        marquee?.top,
        marquee?.right,
        marquee?.bottom,
        editingId,
        textDirection,
        accent,
        noteUnavailableLabel,
        imageUnavailableLabel,
        rotateHandle,
      );
}

/// Draws the canvas: paper, grid, visible elements (culled by viewport) and the
/// selection overlay. Dumb: it only reads [scene] and [images].
class CanvasPainter extends CustomPainter {
  /// Creates the painter; repaints when [images] loads something.
  CanvasPainter(
    this.scene,
    this.images, {
    this.showGrid = true,
    this.paper = CanvasColors.paper,
  }) : super(repaint: images);

  /// Background color (slides use their own).
  final Color paper;

  /// Whether the dot grid is drawn (off when exporting).
  final bool showGrid;

  /// What to draw.
  final CanvasScene scene;

  /// Decoded images.
  final CanvasImageCache images;

  static const double _gridStep = 40;
  static const Color _ink = Color(0xFF172033);
  static const Color _muted = Color(0xFF687386);

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    canvas.drawRect(screen, Paint()..color = paper);
    final vp = scene.viewport;
    final visible = vp.visibleWorld(size.width, size.height);

    canvas
      ..save()
      ..clipRect(screen)
      ..translate(vp.dx, vp.dy)
      ..scale(vp.scale);
    if (showGrid) _drawGrid(canvas, visible);
    for (final e in scene.elements) {
      final reach = e.strokeWidth * 5 + 16 + (e.rotation == 0 ? 0 : math.max(e.bounds.width, e.bounds.height));
      if (!e.bounds.inflate(reach).overlaps(visible)) continue; // culling
      _drawElement(canvas, e);
    }
    canvas.restore();

    // The selection overlay must never paint over the toolbars around us.
    canvas
      ..save()
      ..clipRect(screen);
    _drawSelection(canvas);
    canvas.restore();
  }

  void _drawGrid(Canvas canvas, Rect2 visible) {
    if (scene.viewport.scale < 0.4) return;
    final paint = Paint()..color = CanvasColors.grid;
    final r = 1.2 / scene.viewport.scale;
    final startX = (visible.left / _gridStep).floor() * _gridStep;
    final startY = (visible.top / _gridStep).floor() * _gridStep;
    for (var x = startX; x <= visible.right; x += _gridStep) {
      for (var y = startY; y <= visible.bottom; y += _gridStep) {
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    }
  }

  void _drawElement(Canvas canvas, CanvasElement e) {
    if (e.rotation == 0 || !e.canRotate) {
      _drawFlat(canvas, e);
      return;
    }
    final c = e.center;
    canvas
      ..save()
      ..translate(c.x, c.y)
      ..rotate(e.rotation * math.pi / 180)
      ..translate(-c.x, -c.y);
    _drawFlat(canvas, e);
    canvas.restore();
  }

  void _drawFlat(Canvas canvas, CanvasElement e) {
    final b = e.bounds;
    final rect = Rect.fromLTRB(b.left, b.top, b.right, b.bottom);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = e.strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = Color(e.stroke);
    switch (e.kind) {
      case ElementKind.rectangle:
        if (e.fill != null) canvas.drawRect(rect, Paint()..color = Color(e.fill!));
        if (e.strokeWidth > 0) canvas.drawRect(rect, stroke);
        _drawLabel(canvas, e);
      case ElementKind.roundedRect:
        final r = RRect.fromRectAndRadius(
          rect,
          Radius.circular(math.min(rect.width, rect.height) * 0.3),
        );
        if (e.fill != null) canvas.drawRRect(r, Paint()..color = Color(e.fill!));
        if (e.strokeWidth > 0) canvas.drawRRect(r, stroke);
        _drawLabel(canvas, e);
      case ElementKind.ellipse:
        if (e.fill != null) canvas.drawOval(rect, Paint()..color = Color(e.fill!));
        if (e.strokeWidth > 0) canvas.drawOval(rect, stroke);
        _drawLabel(canvas, e);
      case ElementKind.diamond:
      case ElementKind.parallelogram:
      case ElementKind.triangle:
      case ElementKind.hexagon:
        final outline = shapeOutline(e)!;
        final path = Path()..moveTo(outline.first.x, outline.first.y);
        for (final p in outline.skip(1)) {
          path.lineTo(p.x, p.y);
        }
        path.close();
        if (e.fill != null) canvas.drawPath(path, Paint()..color = Color(e.fill!));
        if (e.strokeWidth > 0) {
          canvas.drawPath(path, stroke..strokeJoin = StrokeJoin.round);
        }
        _drawLabel(canvas, e);
      case ElementKind.line:
        canvas.drawLine(Offset(e.x, e.y), Offset(e.x + e.w, e.y + e.h), stroke);
        _drawArrowHead(canvas, e, stroke);
      case ElementKind.pen:
        _drawPen(canvas, e, stroke);
      case ElementKind.text:
        paintFormattedText(canvas, e, e.id == scene.editingId ? '' : e.text, rect,
            direction: scene.textDirection);
      case ElementKind.sticky:
        _drawSticky(canvas, e, rect);
      case ElementKind.image:
        _drawImage(canvas, e, rect);
      case ElementKind.noteRef:
        _drawNoteRef(canvas, e, rect);
    }
  }

  void _drawPen(Canvas canvas, CanvasElement e, Paint stroke) {
    final pts = e.worldPoints;
    if (pts.isEmpty) return;
    stroke.strokeJoin = StrokeJoin.round;
    if (pts.length == 1) {
      canvas.drawCircle(
        Offset(pts.first.x, pts.first.y),
        e.strokeWidth / 2,
        Paint()..color = Color(e.stroke),
      );
      return;
    }
    // Smooth curve through the midpoints of consecutive segments.
    final path = Path()..moveTo(pts.first.x, pts.first.y);
    for (var i = 1; i < pts.length - 1; i++) {
      final mx = (pts[i].x + pts[i + 1].x) / 2;
      final my = (pts[i].y + pts[i + 1].y) / 2;
      path.quadraticBezierTo(pts[i].x, pts[i].y, mx, my);
    }
    path.lineTo(pts.last.x, pts.last.y);
    canvas.drawPath(path, stroke);
    _drawArrowHead(canvas, e, stroke);
  }

  void _drawArrowHead(Canvas canvas, CanvasElement e, Paint stroke) {
    final head = arrowHeadOf(e);
    if (head == null) return;
    stroke.strokeJoin = StrokeJoin.round;
    final wings = Path()
      ..moveTo(head.left.x, head.left.y)
      ..lineTo(head.tip.x, head.tip.y)
      ..lineTo(head.right.x, head.right.y);
    canvas.drawPath(wings, stroke);
  }

  /// Centered label of a shape (flowchart symbol).
  void _drawLabel(Canvas canvas, CanvasElement e) {
    if (e.text.isEmpty || e.id == scene.editingId) return;
    final a = labelArea(e);
    paintFormattedText(
      canvas,
      e,
      e.text,
      Rect.fromLTRB(a.left, a.top, a.right, a.bottom),
      direction: scene.textDirection,
      middle: true,
    );
  }

  void _drawSticky(Canvas canvas, CanvasElement e, Rect rect) {
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(8));
    canvas
      ..drawRRect(rrect.shift(const Offset(0, 2)), Paint()..color = const Color(0x22000000))
      ..drawRRect(rrect, Paint()..color = Color(e.fill ?? defaultStickyColor));
    paintFormattedText(canvas, e, e.id == scene.editingId ? '' : e.text, rect.deflate(10),
        direction: scene.textDirection);
  }

  void _drawImage(Canvas canvas, CanvasElement e, Rect rect) {
    final image = images.imageFor(e.assetId);
    if (image != null) {
      final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
      canvas.drawImageRect(image, src, rect, Paint()..filterQuality = FilterQuality.medium);
      return;
    }
    _drawPlaceholder(
      canvas,
      rect,
      images.hasFailed(e.assetId) ? scene.imageUnavailableLabel : '',
    );
  }

  void _drawNoteRef(Canvas canvas, CanvasElement e, Rect rect) {
    final note = scene.notes[e.noteId];
    if (note == null) {
      // Controlled state for deleted / missing notes (PRD 5.4).
      _drawPlaceholder(canvas, rect, scene.noteUnavailableLabel);
      return;
    }
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    canvas
      ..drawRRect(rrect, Paint()..color = Color(note.colorArgb ?? 0xFFFFFFFF))
      ..drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xFFB8C0CF),
      );
    final inner = rect.deflate(12);
    final titleHeight = _drawText(
      canvas,
      note.title.trim().isEmpty ? '·' : note.title,
      inner,
      fontSize: 17,
      color: _ink,
      bold: true,
      maxLines: 2,
    );
    if (inner.height - titleHeight > 12) {
      _drawText(
        canvas,
        note.content,
        Rect.fromLTRB(inner.left, inner.top + titleHeight + 6, inner.right, inner.bottom),
        fontSize: 14,
        color: _ink,
      );
    }
  }

  void _drawPlaceholder(Canvas canvas, Rect rect, String label) {
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(8));
    canvas
      ..drawRRect(rrect, Paint()..color = const Color(0xFFF1F3F8))
      ..drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xFFB8C0CF),
      );
    if (label.isNotEmpty) {
      _drawText(canvas, label, rect.deflate(10), fontSize: 14, color: _muted, align: CanvasTextAlign.center);
    }
  }

  /// Draws clipped text and returns the laid-out height.
  double _drawText(
    Canvas canvas,
    String text,
    Rect rect, {
    required double fontSize,
    required Color color,
    CanvasTextAlign align = CanvasTextAlign.start,
    bool bold = false,
    bool middle = false,
    int? maxLines,
  }) {
    if (text.isEmpty || rect.width <= 0 || rect.height <= 0) return 0;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textAlign: flutterTextAlign(align),
      textDirection: scene.textDirection,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
    )..layout(maxWidth: rect.width);
    final height = painter.height;
    canvas
      ..save()
      ..clipRect(rect);
    final dy = middle ? math.max(0.0, (rect.height - height) / 2) : 0.0;
    painter.paint(canvas, rect.topLeft + Offset(0, dy));
    canvas.restore();
    painter.dispose();
    return height;
  }

  void _drawSelection(Canvas canvas) {
    final vp = scene.viewport;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = scene.accent;
    Rect screenRect(Rect2 b) {
      final tl = vp.toScreen(Point2(b.left, b.top));
      final br = vp.toScreen(Point2(b.right, b.bottom));
      return Rect.fromLTRB(tl.x, tl.y, br.x, br.y);
    }

    final area = scene.marquee;
    if (area != null) {
      canvas
        ..drawRect(screenRect(area), Paint()..color = scene.accent.withValues(alpha: 0.12))
        ..drawRect(screenRect(area), line);
    }
    final selected = [
      for (final e in scene.elements)
        if (scene.selectedIds.contains(e.id)) e,
    ];
    if (selected.isEmpty) return;
    if (selected.length > 1) {
      // Several elements: a thin outline each and one box around them all.
      final thin = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = scene.accent.withValues(alpha: 0.6);
      for (final e in selected) {
        canvas.drawRect(screenRect(e.bounds), thin);
      }
      final all = selectionBounds(scene.elements, scene.selectedIds);
      if (all != null) {
        final box = all.inflate(4 / vp.scale);
        canvas.drawRect(screenRect(box), line);
        final fill = Paint()..color = CanvasColors.paper;
        for (final h in selectionHandles(box)) {
          final q = vp.toScreen(h.at);
          final r = Rect.fromCenter(center: Offset(q.x, q.y), width: 12, height: 12);
          canvas
            ..drawRect(r, fill)
            ..drawRect(r, line);
        }
      }
      return;
    }
    final only = selected.single;
    // Handles keep a constant size on screen, so the rotate handle's distance
    // is converted from pixels.
    final rotateOffset = scene.rotateHandle && only.canRotate ? 40 / vp.scale : 0.0;
    final handles = handlePositions(only, rotateOffset: rotateOffset);
    if (!only.isLine) {
      final b = only.bounds;
      final corners = [
        only.toWorld(Point2(b.left, b.top)),
        only.toWorld(Point2(b.right, b.top)),
        only.toWorld(Point2(b.right, b.bottom)),
        only.toWorld(Point2(b.left, b.bottom)),
      ];
      final path = Path();
      for (var i = 0; i < corners.length; i++) {
        final q = vp.toScreen(corners[i]);
        if (i == 0) {
          path.moveTo(q.x, q.y);
        } else {
          path.lineTo(q.x, q.y);
        }
      }
      canvas.drawPath(path..close(), line);
    }
    final fill = Paint()..color = CanvasColors.paper;
    for (final h in handles) {
      final p = vp.toScreen(h.at);
      final c = Offset(p.x, p.y);
      if (h.handle == ResizeHandle.rotate) {
        final top = handles.firstWhere((x) => x.handle == ResizeHandle.nw);
        final topRight = handles.firstWhere((x) => x.handle == ResizeHandle.ne);
        final mid = vp.toScreen(Point2((top.at.x + topRight.at.x) / 2, (top.at.y + topRight.at.y) / 2));
        canvas
          ..drawLine(Offset(mid.x, mid.y), c, line)
          ..drawCircle(c, 9, fill)
          ..drawCircle(c, 9, line);
        continue;
      }
      if (only.isLine) {
        canvas
          ..drawCircle(c, 7, fill)
          ..drawCircle(c, 7, line);
      } else {
        final r = Rect.fromCenter(center: c, width: 12, height: 12);
        canvas
          ..drawRect(r, fill)
          ..drawRect(r, line);
      }
    }
  }

  @override
  bool shouldRepaint(CanvasPainter oldDelegate) =>
      oldDelegate.scene != scene || oldDelegate.images != images;
}
