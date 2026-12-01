import 'dart:math' as math;

import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';

/// Smallest width/height a box may be resized to, in world units.
const double minElementSize = 8;

/// Default size of a shape placed with a tap.
const double defaultShapeWidth = 120;

/// Default height of a shape placed with a tap.
const double defaultShapeHeight = 80;

/// Default text box size.
const double defaultTextWidth = 220;

/// Default text box height.
const double defaultTextHeight = 48;

/// Side of a new sticky note.
const double stickySize = 160;

/// Default sticky note color (ARGB).
const int defaultStickyColor = 0xFFFFF1B8;

/// Default size of a note reference card.
const double noteCardWidth = 220;

/// Default height of a note reference card.
const double noteCardHeight = 140;

/// Draggable handles of a selected element. [rotate] is the round handle
/// above the top edge that turns it.
enum ResizeHandle { nw, ne, sw, se, lineStart, lineEnd, rotate }

/// Handle positions (world) for [e], turned with it when it is rotated. With a
/// [rotateOffset] above zero a [ResizeHandle.rotate] handle sits that far
/// (world units) above the middle of the top edge.
List<({ResizeHandle handle, Point2 at})> handlePositions(CanvasElement e, {double rotateOffset = 0}) {
  if (e.isLine) {
    return [
      (handle: ResizeHandle.lineStart, at: Point2(e.x, e.y)),
      (handle: ResizeHandle.lineEnd, at: Point2(e.x + e.w, e.y + e.h)),
    ];
  }
  final b = e.bounds;
  return [
    (handle: ResizeHandle.nw, at: e.toWorld(Point2(b.left, b.top))),
    (handle: ResizeHandle.ne, at: e.toWorld(Point2(b.right, b.top))),
    (handle: ResizeHandle.sw, at: e.toWorld(Point2(b.left, b.bottom))),
    (handle: ResizeHandle.se, at: e.toWorld(Point2(b.right, b.bottom))),
    if (rotateOffset > 0 && e.canRotate)
      (handle: ResizeHandle.rotate, at: e.toWorld(Point2((b.left + b.right) / 2, b.top - rotateOffset))),
  ];
}

/// Handle of [e] within [radius] world units of [p], or null.
ResizeHandle? handleAt(CanvasElement e, Point2 p, double radius, {double rotateOffset = 0}) {
  ResizeHandle? best;
  var bestDist = double.infinity;
  for (final h in handlePositions(e, rotateOffset: rotateOffset)) {
    final d = math.sqrt(math.pow(p.x - h.at.x, 2) + math.pow(p.y - h.at.y, 2));
    if (d <= radius && d < bestDist) {
      best = h.handle;
      bestDist = d;
    }
  }
  return best;
}

/// [e] turned so its rotate handle points at [p] (world), snapping to
/// multiples of 15 degrees when within 4 degrees of one.
CanvasElement rotatedTo(CanvasElement e, Point2 p) {
  final c = e.center;
  var degrees = math.atan2(p.y - c.y, p.x - c.x) * 180 / math.pi + 90;
  degrees %= 360;
  if (degrees < 0) degrees += 360;
  final nearest = (degrees / 15).round() * 15.0;
  if ((degrees - nearest).abs() <= 4) degrees = nearest % 360;
  return e.copyWith(rotation: degrees);
}

/// Element resized by dragging [handle] to [p]. The opposite corner (or the
/// other line end) stays fixed, also when the element is rotated; boxes keep
/// at least [minElementSize].
CanvasElement resized(CanvasElement e, ResizeHandle handle, Point2 p) {
  if (e.isLine || e.rotation == 0 || !e.canRotate) return _resizedFlat(e, handle, p);
  // Work in the element's own frame, then move the result so the fixed corner
  // stays where it was on screen.
  final flat = _resizedFlat(e, handle, e.toLocal(p));
  final after = flat.center;
  final worldAfter = e.toWorld(after);
  return flat.copyWith(x: flat.x + worldAfter.x - after.x, y: flat.y + worldAfter.y - after.y);
}

CanvasElement _resizedFlat(CanvasElement e, ResizeHandle handle, Point2 p) {
  if (e.isLine) {
    if (handle == ResizeHandle.lineStart) {
      return e.copyWith(x: p.x, y: p.y, w: e.x + e.w - p.x, h: e.y + e.h - p.y);
    }
    return e.copyWith(w: p.x - e.x, h: p.y - e.y);
  }
  final b = e.bounds;
  final anchorX = (handle == ResizeHandle.nw || handle == ResizeHandle.sw)
      ? b.right
      : b.left;
  final anchorY = (handle == ResizeHandle.nw || handle == ResizeHandle.ne)
      ? b.bottom
      : b.top;
  final dx = p.x - anchorX;
  final dy = p.y - anchorY;
  if (e.kind == ElementKind.image && b.width > 0) {
    // Images keep their aspect ratio.
    final ratio = b.height / b.width;
    final iw = math.max(dx.abs(), minElementSize);
    final ih = iw * ratio;
    final inx = dx >= 0 ? anchorX + iw : anchorX - iw;
    final iny = dy >= 0 ? anchorY + ih : anchorY - ih;
    return e.copyWith(
      x: math.min(anchorX, inx),
      y: math.min(anchorY, iny),
      w: iw,
      h: ih,
    );
  }
  final w = math.max(dx.abs(), minElementSize);
  final h = math.max(dy.abs(), minElementSize);
  final nx = dx >= 0 ? anchorX + w : anchorX - w;
  final ny = dy >= 0 ? anchorY + h : anchorY - h;
  return e.copyWith(
    x: math.min(anchorX, nx),
    y: math.min(anchorY, ny),
    w: w,
    h: h,
  );
}

/// New element of [kind] centered on [center] with default size.
CanvasElement defaultElement(ElementKind kind, String id, Point2 center) {
  switch (kind) {
    case ElementKind.text:
      return CanvasElement(
        id: id,
        kind: kind,
        x: center.x - defaultTextWidth / 2,
        y: center.y - defaultTextHeight / 2,
        w: defaultTextWidth,
        h: defaultTextHeight,
      );
    case ElementKind.line:
      return CanvasElement(
        id: id,
        kind: kind,
        x: center.x - defaultShapeWidth / 2,
        y: center.y,
        w: defaultShapeWidth,
        h: 0,
      );
    case ElementKind.rectangle:
    case ElementKind.roundedRect:
    case ElementKind.ellipse:
    case ElementKind.diamond:
    case ElementKind.parallelogram:
    case ElementKind.triangle:
    case ElementKind.hexagon:
      return CanvasElement(
        id: id,
        kind: kind,
        x: center.x - defaultShapeWidth / 2,
        y: center.y - defaultShapeHeight / 2,
        w: defaultShapeWidth,
        h: defaultShapeHeight,
        fontSize: 16,
        textAlign: CanvasTextAlign.center,
      );
    case ElementKind.sticky:
      return CanvasElement(
        id: id,
        kind: kind,
        x: center.x - stickySize / 2,
        y: center.y - stickySize / 2,
        w: stickySize,
        h: stickySize,
        fill: defaultStickyColor,
        fontSize: 18,
      );
    case ElementKind.image:
      return CanvasElement(
        id: id,
        kind: kind,
        x: center.x - 120,
        y: center.y - 90,
        w: 240,
        h: 180,
      );
    case ElementKind.noteRef:
      return CanvasElement(
        id: id,
        kind: kind,
        x: center.x - noteCardWidth / 2,
        y: center.y - noteCardHeight / 2,
        w: noteCardWidth,
        h: noteCardHeight,
      );
    case ElementKind.pen:
      // Strokes are drawn by dragging; this is only a straight placeholder.
      return CanvasElement(
        id: id,
        kind: kind,
        x: center.x - defaultShapeWidth / 2,
        y: center.y - minElementSize / 2,
        w: defaultShapeWidth,
        h: minElementSize,
        strokeWidth: 3,
        points: const [0, 0.5, 1, 0.5],
      );
  }
}

/// Element of [kind] drawn by dragging from [start] to [current].
CanvasElement elementFromDrag(
  ElementKind kind,
  String id,
  Point2 start,
  Point2 current,
) {
  if (kind == ElementKind.line) {
    return CanvasElement(
      id: id,
      kind: kind,
      x: start.x,
      y: start.y,
      w: current.x - start.x,
      h: current.y - start.y,
    );
  }
  return CanvasElement(
    id: id,
    kind: kind,
    x: math.min(start.x, current.x),
    y: math.min(start.y, current.y),
    w: (current.x - start.x).abs(),
    h: (current.y - start.y).abs(),
  );
}

/// Whether a dragged element is too small to keep (an accidental tap-drag).
bool isNegligible(CanvasElement e) {
  if (e.isLine) return math.sqrt(e.w * e.w + e.h * e.h) < 6;
  return e.w < 6 || e.h < 6;
}

/// Element moved by a world-space delta.
CanvasElement moved(CanvasElement e, double dx, double dy) =>
    e.copyWith(x: e.x + dx, y: e.y + dy);
