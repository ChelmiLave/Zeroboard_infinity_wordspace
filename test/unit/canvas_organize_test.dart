import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/domain/canvas_stroke.dart';

CanvasElement _box(String id, double x, double y, {String? group}) => CanvasElement(
      id: id,
      kind: ElementKind.rectangle,
      x: x,
      y: y,
      w: 50,
      h: 50,
      groupId: group,
    );

List<String> _ids(List<CanvasElement> l) => [for (final e in l) e.id];

void main() {
  groupScalingTests();
  group('freehand strokes', () {
    test('simplify drops collinear points and keeps corners and ends', () {
      const line = [Point2(0, 0), Point2(10, 0), Point2(20, 0), Point2(30, 0)];
      expect(simplifyStroke(line, 0.8), [const Point2(0, 0), const Point2(30, 0)]);
      const corner = [Point2(0, 0), Point2(20, 0), Point2(20, 20)];
      expect(simplifyStroke(corner, 0.8), corner);
    });

    test('simplify survives a very long stroke (no recursion)', () {
      final pts = [for (var i = 0; i < 5000; i++) Point2(i.toDouble(), (i % 2) * 5.0)];
      expect(simplifyStroke(pts, 0.8).first, pts.first);
    });

    test('negligible strokes are detected', () {
      expect(isStrokeNegligible(const [Point2(0, 0)]), isTrue);
      expect(isStrokeNegligible(const [Point2(0, 0), Point2(1, 1)]), isTrue);
      expect(isStrokeNegligible(const [Point2(0, 0), Point2(30, 0)]), isFalse);
    });

    test('strokeElement normalizes points to its box and round-trips', () {
      final e = strokeElement(
        id: 's',
        points: const [Point2(10, 20), Point2(60, 70), Point2(110, 20)],
      );
      expect([e.x, e.y, e.w, e.h], [10, 20, 100, 50]);
      expect(e.points.every((v) => v >= 0 && v <= 1), isTrue);
      final back = e.worldPoints;
      expect(back[1].x, closeTo(60, 1e-9));
      expect(back[1].y, closeTo(70, 1e-9));
    });

    test('a perfectly flat stroke still gets a usable box', () {
      final e = strokeElement(id: 's', points: const [Point2(0, 50), Point2(100, 50)]);
      expect(e.h, minElementSize);
      expect(e.worldPoints.first.y, closeTo(50, 1e-9));
    });

    test('moving and resizing the box moves and scales the stroke', () {
      final e = strokeElement(id: 's', points: const [Point2(0, 0), Point2(100, 50)]);
      final m = moved(e, 10, 20);
      expect(m.worldPoints.last.x, closeTo(110, 1e-9));
      expect(m.worldPoints.last.y, closeTo(70, 1e-9));
      final r = resized(e, ResizeHandle.se, const Point2(200, 100));
      expect(r.worldPoints.last.x, closeTo(200, 1e-9));
      expect(r.worldPoints.last.y, closeTo(100, 1e-9));
    });

    test('hit testing follows the stroke, not its bounding box', () {
      final e = strokeElement(id: 's', points: const [Point2(0, 0), Point2(100, 100)]);
      expect(e.hitTest(const Point2(50, 52), 4), isTrue);
      expect(e.hitTest(const Point2(95, 5), 4), isFalse); // inside the box, off the line
    });

    test('arrow head sits at the last point with symmetric wings', () {
      final e = strokeElement(
        id: 'a',
        points: const [Point2(0, 50), Point2(100, 50)],
        arrowHead: true,
      );
      final head = arrowHeadOf(e)!;
      expect(head.tip.x, closeTo(100, 1e-9));
      expect(head.left.x, lessThan(100));
      expect(head.right.x, lessThan(100));
      expect(head.left.y - 50, closeTo(-(head.right.y - 50), 1e-9));
      expect(arrowHeadOf(e.copyWith(arrowHead: false)), isNull);
    });

    test('pen elements keep points, arrow and group through JSON', () {
      final e = strokeElement(
        id: 'a',
        points: const [Point2(0, 0), Point2(40, 30), Point2(80, 0)],
        arrowHead: true,
      ).copyWith(groupId: 'g1');
      final doc = CanvasDocument(elements: [e]);
      final back = (CanvasDocument.parse(doc.toJsonString()) as Ok<CanvasDocument>).value;
      expect(back.elements.single, e);
      expect(back.elements.single.arrowHead, isTrue);
      expect(back.elements.single.groupId, 'g1');
    });

    test('malformed stroke points are dropped instead of crashing', () {
      final e = CanvasElement.fromJson({
        'id': 'p', 'kind': 'pen', 'x': 0, 'y': 0, 'w': 10, 'h': 10,
        'points': [0, 0, 'x', 1],
      });
      expect(e, isNotNull);
      expect(e!.points, isEmpty);
      final odd = CanvasElement.fromJson({
        'id': 'p', 'kind': 'pen', 'x': 0, 'y': 0, 'w': 10, 'h': 10,
        'points': [0, 0, 1],
      });
      expect(odd!.points, [0, 0]);
    });
  });

  group('layers', () {
    final all = [_box('a', 0, 0), _box('b', 0, 0), _box('c', 0, 0), _box('d', 0, 0)];

    test('to front / to back keep the relative order of the selection', () {
      expect(_ids(reordered(all, {'a', 'c'}, ReorderMode.toFront)), ['b', 'd', 'a', 'c']);
      expect(_ids(reordered(all, {'b', 'd'}, ReorderMode.toBack)), ['b', 'd', 'a', 'c']);
    });

    test('forward / backward move one step', () {
      expect(_ids(reordered(all, {'b'}, ReorderMode.forward)), ['a', 'c', 'b', 'd']);
      expect(_ids(reordered(all, {'c'}, ReorderMode.backward)), ['a', 'c', 'b', 'd']);
      expect(_ids(reordered(all, {'a', 'b'}, ReorderMode.forward)), ['c', 'a', 'b', 'd']);
    });

    test('nothing to do returns the same list', () {
      expect(identical(reordered(all, {'d'}, ReorderMode.toFront), all), isTrue);
      expect(identical(reordered(all, {'d'}, ReorderMode.forward), all), isTrue);
      expect(identical(reordered(all, {'a'}, ReorderMode.backward), all), isTrue);
    });
  });

  group('groups and selection', () {
    test('expandToGroups adds the rest of the group and drops unknown ids', () {
      final all = [_box('a', 0, 0, group: 'g'), _box('b', 0, 0, group: 'g'), _box('c', 0, 0)];
      expect(expandToGroups(all, {'a'}), {'a', 'b'});
      expect(expandToGroups(all, {'c', 'zzz'}), {'c'});
    });

    test('grouped assigns one id; ungrouped clears it', () {
      final all = [_box('a', 0, 0), _box('b', 0, 0), _box('c', 0, 0)];
      final g = grouped(all, {'a', 'b'}, 'g1');
      expect([g[0].groupId, g[1].groupId, g[2].groupId], ['g1', 'g1', null]);
      final u = ungrouped(g, {'a'});
      expect(u.every((e) => e.groupId == null), isTrue);
      expect(identical(ungrouped(all, {'a'}), all), isTrue);
    });

    test('grouping needs two elements and dissolves orphaned groups', () {
      final all = [_box('a', 0, 0, group: 'old'), _box('b', 0, 0, group: 'old'), _box('c', 0, 0)];
      expect(identical(grouped(all, {'c'}, 'g'), all), isTrue);
      final g = grouped(all, {'a', 'c'}, 'new');
      expect(g[0].groupId, 'new');
      expect(g[1].groupId, isNull, reason: 'b was left alone in the old group');
    });

    test('idsInRect selects what the rectangle touches', () {
      final all = [_box('a', 0, 0), _box('b', 500, 500)];
      expect(idsInRect(all, const Rect2(-10, -10, 20, 20)), {'a'});
      expect(idsInRect(all, const Rect2(-10, -10, 600, 600)), {'a', 'b'});
      const flat = CanvasElement(id: 'l', kind: ElementKind.line, x: 0, y: 100, w: 100, h: 0);
      expect(idsInRect([flat], const Rect2(10, 90, 40, 110)), {'l'});
    });

    test('selectionBounds is the union of the selected boxes', () {
      final all = [_box('a', 0, 0), _box('b', 100, 200), _box('c', 900, 900)];
      final r = selectionBounds(all, {'a', 'b'})!;
      expect([r.left, r.top, r.right, r.bottom], [0, 0, 150, 250]);
      expect(selectionBounds(all, {}), isNull);
    });

    test('duplicated offsets copies, keeps order and renews group ids', () {
      var n = 0;
      String next() => 'n${++n}';
      final all = [_box('a', 0, 0, group: 'g'), _box('b', 0, 0, group: 'g'), _box('c', 0, 0)];
      final r = duplicated(all, {'a', 'b'}, next);
      expect(r.all, hasLength(5));
      expect(r.newIds, hasLength(2));
      final copies = r.all.skip(3).toList();
      expect(copies.first.x, 24);
      expect(copies[0].groupId, isNotNull);
      expect(copies[0].groupId, copies[1].groupId);
      expect(copies[0].groupId, isNot('g'));
    });
  });
}

void groupScalingTests() {
  group('group scaling', () {
    CanvasElement box(String id, double x, double y, double w, double h) => CanvasElement(
          id: id,
          kind: ElementKind.rectangle,
          x: x,
          y: y,
          w: w,
          h: h,
        );

    test('dragging se by 2x scales positions, sizes and fonts about the nw corner', () {
      final a = box('a', 0, 0, 100, 50);
      final b = box('b', 100, 50, 100, 50);
      final all = selectionBounds([a, b], {'a', 'b'})!; // 0,0 → 200,100
      final out = scaledSelection([a, b], {'a', 'b'}, all, ResizeHandle.se, const Point2(400, 200));
      expect(out[0].w, 200);
      expect(out[1].x, 200);
      expect(out[1].y, 100);
      expect(out[1].h, 100);
      expect(out[0].fontSize, a.fontSize * 2);
    });

    test('the opposite corner stays fixed when dragging nw', () {
      final a = box('a', 100, 100, 100, 100);
      final b = box('b', 200, 200, 100, 100);
      final all = selectionBounds([a, b], {'a', 'b'})!; // 100..300
      final out = scaledSelection([a, b], {'a', 'b'}, all, ResizeHandle.nw, const Point2(-100, -100));
      final r = selectionBounds(out, {'a', 'b'})!;
      expect(r.right, closeTo(300, 1e-9));
      expect(r.bottom, closeTo(300, 1e-9));
      expect(r.width, closeTo(400, 1e-9));
    });

    test('dragging past the anchor clamps to a small positive size, never flips', () {
      final a = box('a', 0, 0, 100, 100);
      final b = box('b', 100, 100, 100, 100);
      final all = selectionBounds([a, b], {'a', 'b'})!;
      final k = selectionScaleFor(all, ResizeHandle.se, const Point2(-500, -500));
      expect(k, greaterThan(0));
      expect(k * 200, greaterThanOrEqualTo(24 - 1e-9));
    });

    test('elements outside the selection are untouched', () {
      final a = box('a', 0, 0, 100, 100);
      final b = box('b', 100, 100, 100, 100);
      final c = box('c', 500, 500, 10, 10);
      final out = scaledSelection(
        [a, b, c],
        {'a', 'b'},
        selectionBounds([a, b, c], {'a', 'b'})!,
        ResizeHandle.se,
        const Point2(400, 400),
      );
      expect(out[2], c);
    });

    test('handle hit test picks the corner within the radius', () {
      const r = Rect2(0, 0, 100, 100);
      expect(selectionHandleAt(r, const Point2(98, 97), 10), ResizeHandle.se);
      expect(selectionHandleAt(r, const Point2(50, 50), 10), isNull);
    });
  });
}
