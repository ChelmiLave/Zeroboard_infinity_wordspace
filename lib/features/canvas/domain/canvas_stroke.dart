import 'dart:math' as math;

import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';

/// Default thickness of a freehand stroke, in world units.
const double defaultPenWidth = 3;

/// Raw points closer than this to the previous one are skipped.
const double minStrokeStep = 1.5;

/// Distance a point may deviate when a finished stroke is simplified.
const double strokeSimplifyTolerance = 0.8;

/// Smallest step between raw points, in screen pixels, for a finger and for a
/// stylus (S Pen and similar report precise positions, so more of the
/// handwriting detail is kept).
const double fingerStrokeStepPx = 1.5;

/// See [fingerStrokeStepPx].
const double stylusStrokeStepPx = 0.6;

/// Simplification tolerance in screen pixels for a finger / a stylus. Tiny on
/// purpose: only redundant (collinear) points go, so the stroke keeps the
/// shape the user drew.
const double fingerSimplifyPx = 0.2;

/// See [fingerSimplifyPx].
const double stylusSimplifyPx = 0.12;

/// World-unit distance below which a new raw point is skipped, so the same
/// number of screen pixels is kept at any zoom level.
double strokeStepFor({required bool stylus, required double scale}) =>
    (stylus ? stylusStrokeStepPx : fingerStrokeStepPx) / math.max(scale, 0.01);

/// World-unit tolerance used to simplify a finished stroke at [scale].
double strokeToleranceFor({required bool stylus, required double scale}) =>
    (stylus ? stylusSimplifyPx : fingerSimplifyPx) / math.max(scale, 0.01);

/// Most raw points kept while drawing.
const int maxStrokePoints = maxStrokeValues ~/ 2;

/// Opening angle (radians, each side) of an arrow head.
const double _arrowAngle = 0.5;

/// Length of the arrow head wings for a stroke of [strokeWidth].
double arrowHeadLength(double strokeWidth) => math.max(14, strokeWidth * 4.5);

/// Douglas-Peucker simplification (iterative, so long strokes cannot overflow
/// the stack). Keeps the first and last point.
List<Point2> simplifyStroke(List<Point2> points, double epsilon) {
  if (points.length < 3) return List.of(points);
  final last = points.length - 1;
  final keep = List<bool>.filled(points.length, false);
  keep[0] = true;
  keep[last] = true;
  final spans = <(int, int)>[(0, last)];
  while (spans.isNotEmpty) {
    final (a, b) = spans.removeLast();
    var farthest = 0.0;
    var index = -1;
    for (var i = a + 1; i < b; i++) {
      final d = distanceToSegment(points[i], points[a], points[b]);
      if (d > farthest) {
        farthest = d;
        index = i;
      }
    }
    if (index != -1 && farthest > epsilon) {
      keep[index] = true;
      spans
        ..add((a, index))
        ..add((index, b));
    }
  }
  return [
    for (var i = 0; i < points.length; i++)
      if (keep[i]) points[i],
  ];
}

/// Whether a stroke is too small to keep (an accidental touch).
bool isStrokeNegligible(List<Point2> points) {
  if (points.length < 2) return true;
  var minX = points.first.x;
  var maxX = minX;
  var minY = points.first.y;
  var maxY = minY;
  for (final p in points) {
    minX = math.min(minX, p.x);
    maxX = math.max(maxX, p.x);
    minY = math.min(minY, p.y);
    maxY = math.max(maxY, p.y);
  }
  return math.sqrt((maxX - minX) * (maxX - minX) + (maxY - minY) * (maxY - minY)) < 4;
}

/// Builds a pen element from world [points]: the box is their bounding box
/// (at least [minElementSize] on each side) and the points are normalized to
/// it, so the standard move/resize machinery works on strokes.
CanvasElement strokeElement({
  required String id,
  required List<Point2> points,
  int stroke = defaultInkColor,
  double strokeWidth = defaultPenWidth,
  bool arrowHead = false,
}) {
  var x = 0.0;
  var y = 0.0;
  var w = minElementSize;
  var h = minElementSize;
  final normalized = <double>[];
  if (points.isNotEmpty) {
    var minX = points.first.x;
    var maxX = minX;
    var minY = points.first.y;
    var maxY = minY;
    for (final p in points) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    w = maxX - minX;
    h = maxY - minY;
    x = minX;
    y = minY;
    if (w < minElementSize) {
      x -= (minElementSize - w) / 2;
      w = minElementSize;
    }
    if (h < minElementSize) {
      y -= (minElementSize - h) / 2;
      h = minElementSize;
    }
    for (final p in points) {
      normalized
        ..add((p.x - x) / w)
        ..add((p.y - y) / h);
    }
  }
  return CanvasElement(
    id: id,
    kind: ElementKind.pen,
    x: x,
    y: y,
    w: w,
    h: h,
    stroke: stroke,
    strokeWidth: strokeWidth,
    points: normalized,
    arrowHead: arrowHead,
  );
}

/// The three points of an arrow head: its [tip] (the stroke's last point, or
/// the end of a line) and the two wing ends. Null when [e] has no arrow or is
/// too short.
({Point2 tip, Point2 left, Point2 right})? arrowHeadOf(CanvasElement e) {
  if (!e.arrowHead) return null;
  final length = arrowHeadLength(e.strokeWidth);
  final Point2 tip;
  var from = const Point2(0, 0);
  if (e.kind == ElementKind.line) {
    tip = Point2(e.x + e.w, e.y + e.h);
    from = Point2(e.x, e.y);
  } else if (e.kind == ElementKind.pen) {
    final pts = e.worldPoints;
    if (pts.length < 2) return null;
    tip = pts.last;
    // Aim along the last stretch of the stroke, not its final jittery segment.
    from = pts[pts.length - 2];
    for (var i = pts.length - 2; i >= 0; i--) {
      from = pts[i];
      if (distanceBetween(tip, from) >= length) break;
    }
  } else {
    return null;
  }
  final d = distanceBetween(tip, from);
  if (d == 0) return null;
  final bx = (from.x - tip.x) / d; // unit vector pointing back along the stroke
  final by = (from.y - tip.y) / d;
  Point2 wing(double a) => Point2(
        tip.x + length * (bx * math.cos(a) - by * math.sin(a)),
        tip.y + length * (bx * math.sin(a) + by * math.cos(a)),
      );
  return (tip: tip, left: wing(_arrowAngle), right: wing(-_arrowAngle));
}
