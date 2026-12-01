import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';

/// Unit-square outlines of the polygon shapes (flowchart symbols).
const Map<ElementKind, List<(double, double)>> _outlines = {
  // Decision.
  ElementKind.diamond: [(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)],
  // Input / output.
  ElementKind.parallelogram: [(0.2, 0), (1, 0), (0.8, 1), (0, 1)],
  ElementKind.triangle: [(0.5, 0), (1, 1), (0, 1)],
  // Preparation.
  ElementKind.hexagon: [(0.25, 0), (0.75, 0), (1, 0.5), (0.75, 1), (0.25, 1), (0, 0.5)],
};

/// Unit-square outline of a polygon [kind], or null for other kinds.
List<(double, double)>? unitOutlineOf(ElementKind kind) => _outlines[kind];

/// Outline of a polygon shape in world coordinates, or null for other kinds.
List<Point2>? shapeOutline(CanvasElement e) {
  final unit = _outlines[e.kind];
  if (unit == null) return null;
  final b = e.bounds;
  return [
    for (final (u, v) in unit) Point2(b.left + u * b.width, b.top + v * b.height),
  ];
}

/// Whether [p] is inside [polygon] (even-odd rule).
bool pointInPolygon(Point2 p, List<Point2> polygon) {
  var inside = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final a = polygon[i];
    final b = polygon[j];
    final crosses = (a.y > p.y) != (b.y > p.y) &&
        p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x;
    if (crosses) inside = !inside;
  }
  return inside;
}

/// Distance from [p] to the closest edge of [polygon].
double distanceToOutline(Point2 p, List<Point2> polygon) {
  var best = double.infinity;
  for (var i = 0; i < polygon.length; i++) {
    final d = distanceToSegment(p, polygon[i], polygon[(i + 1) % polygon.length]);
    if (d < best) best = d;
  }
  return best;
}

/// Area (world) where the label of a shape is drawn.
Rect2 labelArea(CanvasElement e) {
  final b = e.bounds;
  final w = b.width;
  final h = b.height;
  switch (e.kind) {
    case ElementKind.diamond:
      return Rect2(b.left + w * 0.25, b.top + h * 0.25, b.right - w * 0.25, b.bottom - h * 0.25);
    case ElementKind.triangle:
      return Rect2(b.left + w * 0.25, b.top + h * 0.45, b.right - w * 0.25, b.bottom - h * 0.05);
    case ElementKind.parallelogram:
      return Rect2(b.left + w * 0.2, b.top, b.right - w * 0.2, b.bottom);
    case ElementKind.hexagon:
      return Rect2(b.left + w * 0.2, b.top, b.right - w * 0.2, b.bottom);
    case ElementKind.ellipse:
      return Rect2(b.left + w * 0.15, b.top + h * 0.15, b.right - w * 0.15, b.bottom - h * 0.15);
    case ElementKind.rectangle:
    case ElementKind.roundedRect:
    case ElementKind.text:
    case ElementKind.line:
    case ElementKind.sticky:
    case ElementKind.image:
    case ElementKind.noteRef:
    case ElementKind.pen:
      return Rect2(b.left + 6, b.top + 6, b.right - 6, b.bottom - 6);
  }
}
