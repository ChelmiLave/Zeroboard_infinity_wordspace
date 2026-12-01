import 'dart:math' as math;

import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';

/// Part of the export-area rectangle a finger can grab.
enum AreaHandle {
  /// Top-left corner.
  topLeft,

  /// Top edge.
  top,

  /// Top-right corner.
  topRight,

  /// Right edge.
  right,

  /// Bottom-right corner.
  bottomRight,

  /// Bottom edge.
  bottom,

  /// Bottom-left corner.
  bottomLeft,

  /// Left edge.
  left,

  /// The inside: moves the whole rectangle.
  move,
}

/// Smallest side of an export area, in world units.
const double minExportArea = 24;

/// The handle of [r] under [p], grabbing within [tolerance] of a corner or
/// edge, or [AreaHandle.move] inside; null when [p] is elsewhere.
AreaHandle? areaHandleAt(Rect2 r, Point2 p, double tolerance) {
  bool near(double a, double b) => (a - b).abs() <= tolerance;
  final withinX = p.x >= r.left - tolerance && p.x <= r.right + tolerance;
  final withinY = p.y >= r.top - tolerance && p.y <= r.bottom + tolerance;
  if (!withinX || !withinY) return null;
  final l = near(p.x, r.left);
  final rt = near(p.x, r.right);
  final t = near(p.y, r.top);
  final b = near(p.y, r.bottom);
  if (l && t) return AreaHandle.topLeft;
  if (rt && t) return AreaHandle.topRight;
  if (rt && b) return AreaHandle.bottomRight;
  if (l && b) return AreaHandle.bottomLeft;
  if (t) return AreaHandle.top;
  if (b) return AreaHandle.bottom;
  if (l) return AreaHandle.left;
  if (rt) return AreaHandle.right;
  return r.contains(p) ? AreaHandle.move : null;
}

/// [start] after dragging [handle] by ([dx], [dy]) world units, never smaller
/// than [minExportArea] on a side and always inside [bounds] when given.
Rect2 areaDragged(
  Rect2 start,
  AreaHandle handle,
  double dx,
  double dy, {
  Rect2? bounds,
}) {
  if (handle == AreaHandle.move) {
    var mx = dx;
    var my = dy;
    if (bounds != null) {
      mx = mx.clamp(bounds.left - start.left, bounds.right - start.right).toDouble();
      my = my.clamp(bounds.top - start.top, bounds.bottom - start.bottom).toDouble();
    }
    return Rect2(start.left + mx, start.top + my, start.right + mx, start.bottom + my);
  }
  var l = start.left, t = start.top, r = start.right, b = start.bottom;
  final moveLeft = handle == AreaHandle.left || handle == AreaHandle.topLeft || handle == AreaHandle.bottomLeft;
  final moveRight = handle == AreaHandle.right || handle == AreaHandle.topRight || handle == AreaHandle.bottomRight;
  final moveTop = handle == AreaHandle.top || handle == AreaHandle.topLeft || handle == AreaHandle.topRight;
  final moveBottom = handle == AreaHandle.bottom || handle == AreaHandle.bottomLeft || handle == AreaHandle.bottomRight;
  if (moveLeft) l = math.min(l + dx, r - minExportArea);
  if (moveRight) r = math.max(r + dx, l + minExportArea);
  if (moveTop) t = math.min(t + dy, b - minExportArea);
  if (moveBottom) b = math.max(b + dy, t + minExportArea);
  if (bounds != null) {
    l = math.max(l, bounds.left);
    t = math.max(t, bounds.top);
    r = math.min(r, bounds.right);
    b = math.min(b, bounds.bottom);
  }
  return Rect2(l, t, r, b);
}

/// Rectangle spanned by two corner points, at least [minExportArea] on each
/// side (used when the user drags out a new area).
Rect2 areaFromCorners(Point2 a, Point2 b) {
  var l = math.min(a.x, b.x), r = math.max(a.x, b.x);
  var t = math.min(a.y, b.y), bt = math.max(a.y, b.y);
  if (r - l < minExportArea) r = l + minExportArea;
  if (bt - t < minExportArea) bt = t + minExportArea;
  return Rect2(l, t, r, bt);
}
