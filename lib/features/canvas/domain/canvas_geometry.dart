import 'dart:math' as math;

/// A point (world or screen coordinates, depending on context).
final class Point2 {
  /// Creates a point.
  const Point2(this.x, this.y);

  /// Horizontal coordinate.
  final double x;

  /// Vertical coordinate.
  final double y;

  @override
  bool operator ==(Object other) =>
      other is Point2 && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

/// Distance between two points.
double distanceBetween(Point2 a, Point2 b) =>
    math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

/// Distance from [p] to the segment [a]-[b].
double distanceToSegment(Point2 p, Point2 a, Point2 b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  final lenSq = dx * dx + dy * dy;
  if (lenSq == 0) return distanceBetween(p, a);
  final t = math.max(0.0, math.min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq));
  return distanceBetween(p, Point2(a.x + t * dx, a.y + t * dy));
}

/// Axis-aligned rectangle with `left <= right` and `top <= bottom`.
final class Rect2 {
  /// Creates a rectangle from edges.
  const Rect2(this.left, this.top, this.right, this.bottom);

  /// Left edge.
  final double left;

  /// Top edge.
  final double top;

  /// Right edge.
  final double right;

  /// Bottom edge.
  final double bottom;

  /// Width.
  double get width => right - left;

  /// Height.
  double get height => bottom - top;

  /// Whether the interiors overlap.
  bool overlaps(Rect2 o) =>
      left < o.right && right > o.left && top < o.bottom && bottom > o.top;

  /// Whether [p] lies inside or on the edge.
  bool contains(Point2 p) =>
      p.x >= left && p.x <= right && p.y >= top && p.y <= bottom;

  /// Rectangle grown by [d] on every side.
  Rect2 inflate(double d) => Rect2(left - d, top - d, right + d, bottom + d);
}

/// Pan/zoom state. World coordinates never change when the viewport does:
/// `screen = world * scale + (dx, dy)`.
final class CanvasViewport {
  /// Creates a viewport.
  const CanvasViewport({this.scale = 1, this.dx = 0, this.dy = 0});

  /// Smallest allowed zoom.
  static const double minScale = 0.1;

  /// Largest allowed zoom.
  static const double maxScale = 8;

  /// Zoom factor.
  final double scale;

  /// Screen x of the world origin.
  final double dx;

  /// Screen y of the world origin.
  final double dy;

  /// Converts a screen point to world coordinates.
  Point2 toWorld(Point2 s) => Point2((s.x - dx) / scale, (s.y - dy) / scale);

  /// Converts a world point to screen coordinates.
  Point2 toScreen(Point2 w) => Point2(w.x * scale + dx, w.y * scale + dy);

  /// Viewport moved by a screen-space delta.
  CanvasViewport panned(double ddx, double ddy) =>
      CanvasViewport(scale: scale, dx: dx + ddx, dy: dy + ddy);

  /// Viewport zoomed by [factor] keeping the world point under [focal]
  /// (a screen point) fixed. The result is clamped to the allowed range.
  CanvasViewport zoomedAt(Point2 focal, double factor) {
    final next = math.min(maxScale, math.max(minScale, scale * factor));
    final world = toWorld(focal);
    return CanvasViewport(
      scale: next,
      dx: focal.x - world.x * next,
      dy: focal.y - world.y * next,
    );
  }

  /// World rectangle visible in a screen of the given size.
  Rect2 visibleWorld(double screenWidth, double screenHeight) {
    final a = toWorld(const Point2(0, 0));
    final b = toWorld(Point2(screenWidth, screenHeight));
    return Rect2(a.x, a.y, b.x, b.y);
  }

  @override
  bool operator ==(Object other) =>
      other is CanvasViewport &&
      other.scale == scale &&
      other.dx == dx &&
      other.dy == dy;

  @override
  int get hashCode => Object.hash(scale, dx, dy);
}
