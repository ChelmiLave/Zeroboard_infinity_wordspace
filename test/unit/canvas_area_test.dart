import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_area.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';

void main() {
  const r = Rect2(100, 100, 300, 200);

  test('handles: corners, edges, inside and outside', () {
    expect(areaHandleAt(r, const Point2(101, 99), 10), AreaHandle.topLeft);
    expect(areaHandleAt(r, const Point2(299, 201), 10), AreaHandle.bottomRight);
    expect(areaHandleAt(r, const Point2(200, 102), 10), AreaHandle.top);
    expect(areaHandleAt(r, const Point2(298, 150), 10), AreaHandle.right);
    expect(areaHandleAt(r, const Point2(200, 150), 10), AreaHandle.move);
    expect(areaHandleAt(r, const Point2(500, 500), 10), isNull);
  });

  test('dragging a corner resizes, an edge changes one side, inside moves', () {
    expect(areaDragged(r, AreaHandle.bottomRight, 50, 20).asRect(), const Rect2(100, 100, 350, 220).asRect());
    expect(areaDragged(r, AreaHandle.left, -30, 99).asRect(), const Rect2(70, 100, 300, 200).asRect());
    expect(areaDragged(r, AreaHandle.move, 10, -10).asRect(), const Rect2(110, 90, 310, 190).asRect());
  });

  test('an area never collapses and can be kept inside bounds', () {
    final tiny = areaDragged(r, AreaHandle.right, -1000, 0);
    expect(tiny.width, minExportArea);
    const bounds = Rect2(0, 0, 320, 250);
    final moved = areaDragged(r, AreaHandle.move, 500, 500, bounds: bounds);
    expect(moved.right, 320);
    expect(moved.bottom, 250);
    expect(moved.width, 200);
  });

  test('dragging out a new area works in any direction and has a minimum size', () {
    final a = areaFromCorners(const Point2(200, 200), const Point2(100, 120));
    expect((a.left, a.top, a.right, a.bottom), (100, 120, 200, 200));
    expect(areaFromCorners(const Point2(5, 5), const Point2(6, 6)).width, minExportArea);
  });

  test('the export region of a chosen area is that area, untouched', () {
    final region = exportRegion(
      scope: CanvasExportScope.custom,
      elements: const [],
      viewport: const CanvasViewport(),
      viewWidth: 400,
      viewHeight: 800,
      custom: r,
    );
    expect(region, same(r));
    expect(
      exportRegion(
        scope: CanvasExportScope.custom,
        elements: const [],
        viewport: const CanvasViewport(),
        viewWidth: 400,
        viewHeight: 800,
      ),
      isNull,
    );
  });
}

extension on Rect2 {
  /// Comparable form of a rectangle (Rect2 has no value equality).
  (double, double, double, double) asRect() => (left, top, right, bottom);
}
