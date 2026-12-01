import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';

CanvasElement _box({double rotation = 0}) => CanvasElement(
      id: 'a',
      kind: ElementKind.rectangle,
      x: 100,
      y: 100,
      w: 200,
      h: 100,
      rotation: rotation,
    );

void main() {
  test('a quarter turn swaps width and height on screen', () {
    final e = _box(rotation: 90);
    // Center (200, 150). A point 90 above the center is outside the turned
    // box (now 100 wide, 200 tall: it is inside) and 90 to the side is outside.
    expect(e.hitTest(const Point2(200, 60), 0), isTrue);
    expect(e.hitTest(const Point2(290, 150), 0), isFalse);
    // The unturned box is the other way round.
    final flat = _box();
    expect(flat.hitTest(const Point2(200, 60), 0), isFalse);
    expect(flat.hitTest(const Point2(290, 150), 0), isTrue);
  });

  test('turning keeps the center; to-local and back are inverses', () {
    final e = _box(rotation: 37);
    final p = e.toWorld(const Point2(120, 130));
    final back = e.toLocal(p);
    expect((back.x - 120).abs() < 1e-9 && (back.y - 130).abs() < 1e-9, isTrue);
    expect(e.center, const Point2(200, 150));
  });

  test('handles turn with the element and the rotate handle sits above', () {
    final e = _box(rotation: 90);
    final hs = handlePositions(e, rotateOffset: 40);
    final rotate = hs.firstWhere((h) => h.handle == ResizeHandle.rotate).at;
    // Top-middle was (200, 100); 40 above is (200, 60); turned a quarter turn
    // clockwise around (200, 150) it lands to the right: (290, 150).
    expect((rotate.x - 290).abs() < 1e-9 && (rotate.y - 150).abs() < 1e-9, isTrue);
    expect(handleAt(e, const Point2(290, 150), 10, rotateOffset: 40), ResizeHandle.rotate);
    expect(handleAt(e, const Point2(290, 150), 10), isNull);
  });

  test('dragging the rotate handle points the element at the pointer', () {
    final e = _box();
    // Pointer to the right of the center: the top now faces right = 90 degrees.
    expect(rotatedTo(e, const Point2(400, 150)).rotation, 90);
    // Below the center: 180.
    expect(rotatedTo(e, const Point2(200, 400)).rotation, 180);
    // Near a multiple of 15 degrees it snaps; far from it, it does not.
    final near = rotatedTo(e, Point2(200 + 100 * math.sin(31 * math.pi / 180), 150 - 100 * math.cos(31 * math.pi / 180)));
    expect(near.rotation, 30);
    final far = rotatedTo(e, Point2(200 + 100 * math.sin(38 * math.pi / 180), 150 - 100 * math.cos(38 * math.pi / 180)));
    expect((far.rotation - 38).abs() < 1e-6, isTrue);
  });

  test('resizing a turned element keeps the opposite corner where it was', () {
    final e = _box(rotation: 30);
    final fixed = e.toWorld(const Point2(100, 100)); // nw corner, opposite of se
    final se = e.toWorld(const Point2(300, 200));
    // Drag the se corner 50 further along the element's own x axis.
    final target = Point2(se.x + 50 * math.cos(30 * math.pi / 180), se.y + 50 * math.sin(30 * math.pi / 180));
    final out = resized(e, ResizeHandle.se, target);
    expect((out.w - 250).abs() < 1e-6 && (out.h - 100).abs() < 1e-6, isTrue);
    final nw = out.toWorld(Point2(out.x, out.y));
    expect((nw.x - fixed.x).abs() < 1e-6 && (nw.y - fixed.y).abs() < 1e-6, isTrue);
    expect(out.rotation, 30);
  });

  test('rotation is stored, normalized, and absent when zero', () {
    expect(_box().toJson().containsKey('rot'), isFalse);
    expect(_box(rotation: 45).toJson()['rot'], 45);
    final parsed = CanvasElement.fromJson({..._box().toJson(), 'rot': -90})!;
    expect(parsed.rotation, 270);
    expect(CanvasElement.fromJson({..._box().toJson(), 'rot': 'x'})!.rotation, 0);
    expect(_box(rotation: 10) == _box(rotation: 20), isFalse);
  });

  test('lines and strokes cannot be rotated', () {
    const line = CanvasElement(id: 'l', kind: ElementKind.line, x: 0, y: 0, w: 10, h: 10, rotation: 40);
    expect(line.canRotate, isFalse);
    expect(line.toLocal(const Point2(5, 5)), const Point2(5, 5));
  });
}
