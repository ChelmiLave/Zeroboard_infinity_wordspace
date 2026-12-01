import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/domain/canvas_stroke.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_notifier.dart';

import '../support/fakes.dart';

void main() {
  late ProviderContainer container;
  late FakeCanvasRepository repo;
  late CanvasEditorNotifier notifier;

  CanvasEditorState state() => container.read(canvasEditorProvider('p')).requireValue;

  setUp(() async {
    repo = FakeCanvasRepository();
    container = ProviderContainer(overrides: [
      canvasRepositoryProvider.overrideWithValue(repo),
      idGeneratorProvider.overrideWithValue(SequentialIds()),
    ]);
    addTearDown(container.dispose);
    container.listen(canvasEditorProvider('p'), (_, _) {}); // keep alive
    await container.read(canvasEditorProvider('p').future);
    notifier = container.read(canvasEditorProvider('p').notifier);
  });

  List<String> placeRects(int n) => [
        for (var i = 0; i < n; i++)
          notifier.place(ElementKind.rectangle, Point2(i * 300.0, 0))!,
      ];

  test('selectAll then group: one shared group id, one undo step', () {
    placeRects(3);
    notifier
      ..selectAll()
      ..groupSelected();
    final ids = state().doc.elements.map((e) => e.groupId).toSet();
    expect(ids, hasLength(1));
    expect(ids.single, isNotNull);
    notifier.undo();
    expect(state().doc.elements.every((e) => e.groupId == null), isTrue);
  });

  test('selecting one member of a group selects the whole group', () {
    final ids = placeRects(3);
    notifier
      ..select(ids[0])
      ..toggleSelect(ids[1])
      ..groupSelected()
      ..select(null)
      ..select(ids[1]);
    expect(state().selectedIds, {ids[0], ids[1]});
    expect(state().selectedId, isNull, reason: 'two selected -> no single selection');
  });

  test('toggleSelect adds and removes; deleteSelected removes them all', () {
    final ids = placeRects(3);
    notifier
      ..select(ids[0])
      ..toggleSelect(ids[2]);
    expect(state().selectedIds, {ids[0], ids[2]});
    notifier.toggleSelect(ids[0]);
    expect(state().selectedIds, {ids[2]});
    notifier
      ..toggleSelect(ids[0])
      ..deleteSelected();
    expect(state().doc.elements.map((e) => e.id), [ids[1]]);
    expect(state().selectedIds, isEmpty);
  });

  test('moving a selection moves every member in one undo step', () {
    final ids = placeRects(2);
    notifier
      ..select(ids[0])
      ..toggleSelect(ids[1])
      ..beginGesture()
      ..moveSelectedBy(10, 5)
      ..moveSelectedBy(10, 5)
      ..commitGesture();
    final xs = state().doc.elements.map((e) => e.x).toList();
    expect(xs[0], -60 + 20);
    expect(state().doc.elements[1].y, -40 + 10);
    notifier.undo();
    expect(state().doc.elements[0].x, -60);
  });

  test('resize is ignored while several elements are selected', () {
    final ids = placeRects(2);
    notifier
      ..select(ids[0])
      ..toggleSelect(ids[1])
      ..beginGesture()
      ..resizeSelected(ResizeHandle.se, const Point2(500, 500))
      ..commitGesture();
    expect(state().doc.elements.every((e) => e.w == 120), isTrue);
  });

  test('duplicate copies the whole selection and selects the copies', () {
    final ids = placeRects(2);
    notifier
      ..select(ids[0])
      ..toggleSelect(ids[1]);
    expect(notifier.duplicateSelected(), isTrue);
    expect(state().doc.elements, hasLength(4));
    expect(state().selectedIds.intersection(ids.toSet()), isEmpty);
    expect(state().selectedIds, hasLength(2));
  });

  test('reorderSelected moves the selection through the stack', () {
    final ids = placeRects(3);
    notifier
      ..select(ids[0])
      ..reorderSelected(ReorderMode.forward);
    expect(state().doc.elements.map((e) => e.id), [ids[1], ids[0], ids[2]]);
    notifier.sendToBack();
    expect(state().doc.elements.first.id, ids[0]);
  });

  test('a freehand stroke is one undo step and is not left selected', () {
    notifier
      ..beginStroke(const Point2(0, 0), arrow: false)
      ..extendStroke(const Point2(20, 10))
      ..extendStroke(const Point2(40, 30))
      ..extendStroke(const Point2(80, 30))
      ..commitStroke();
    final e = state().doc.elements.single;
    expect(e.kind, ElementKind.pen);
    expect(e.arrowHead, isFalse);
    expect(state().selectedIds, isEmpty);
    expect(state().canUndo, isTrue);
    notifier.undo();
    expect(state().doc.elements, isEmpty);
  });

  test('a committed stroke keeps the shape that was drawn (no visible simplification)', () {
    final pts = [for (var i = 0; i <= 60; i++) Point2(i * 2.0, 30 * math.sin(i / 5))];
    notifier.beginStroke(pts.first, arrow: false);
    for (final p in pts.skip(1)) {
      notifier.extendStroke(p);
    }
    notifier.commitStroke();
    final stored = state().doc.elements.single.worldPoints;
    for (final p in pts) {
      var nearest = double.infinity;
      for (var i = 0; i + 1 < stored.length; i++) {
        nearest = math.min(nearest, distanceToSegment(p, stored[i], stored[i + 1]));
      }
      expect(nearest, lessThan(0.3), reason: 'point $p drifted from the stored stroke');
    }
  });

  test('a very long stroke is compacted instead of being cut off', () {
    notifier.beginStroke(const Point2(0, 0), arrow: false, stylus: true);
    for (var i = 1; i < maxStrokePoints * 2; i++) {
      notifier.extendStroke(Point2(i * 0.7, 3 * math.sin(i / 7)));
    }
    notifier.commitStroke();
    final e = state().doc.elements.single;
    expect(e.points.length ~/ 2, lessThanOrEqualTo(maxStrokePoints));
    expect(e.w, greaterThan(maxStrokePoints * 0.7)); // it reached (nearly) the end
  });

  test('a tap with the stylus leaves a dot; with a finger it is ignored', () {
    notifier
      ..beginStroke(const Point2(10, 10), arrow: false, stylus: true)
      ..commitStroke();
    expect(state().doc.elements, hasLength(1));
    notifier
      ..beginStroke(const Point2(50, 50), arrow: false)
      ..commitStroke();
    expect(state().doc.elements, hasLength(1));
  });

  test('the arrow tool stroke ends in an arrow head', () {
    notifier
      ..beginStroke(const Point2(0, 0), arrow: true)
      ..extendStroke(const Point2(50, 0))
      ..extendStroke(const Point2(120, 10))
      ..commitStroke();
    expect(state().doc.elements.single.arrowHead, isTrue);
  });

  test('an accidental touch leaves no stroke and no undo step', () {
    notifier
      ..beginStroke(const Point2(0, 0), arrow: false)
      ..extendStroke(const Point2(1, 1))
      ..commitStroke();
    expect(state().doc.elements, isEmpty);
    expect(state().canUndo, isFalse);
  });

  test('cancelling a stroke (second finger) removes the partial stroke', () {
    notifier
      ..beginStroke(const Point2(0, 0), arrow: false)
      ..extendStroke(const Point2(40, 40))
      ..cancelGesture();
    expect(state().doc.elements, isEmpty);
  });

  test('marquee selects what it touches, expands groups, adds to selection', () {
    final ids = placeRects(3); // centered at x = 0, 300, 600
    notifier
      ..select(ids[2])
      ..beginMarquee(const Point2(-200, -100), additive: true)
      ..updateMarquee(const Point2(320, 100));
    expect(state().marquee, isNotNull);
    expect(state().selectedIds, {ids[0], ids[1], ids[2]});
    notifier.endMarquee();
    expect(state().marquee, isNull);
    expect(state().selectedIds, hasLength(3));
  });

  test('undo drops selected ids that no longer exist', () {
    final ids = placeRects(1);
    expect(state().selectedIds, {ids[0]});
    notifier.undo();
    expect(state().selectedIds, isEmpty);
  });
}
