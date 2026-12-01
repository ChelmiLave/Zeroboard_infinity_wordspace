import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_history.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';

CanvasElement _rect(String id, double x, double y, double w, double h) =>
    CanvasElement(id: id, kind: ElementKind.rectangle, x: x, y: y, w: w, h: h);

void main() {
  _newKindsTests();
  group('CanvasViewport', () {
    test('toWorld and toScreen are inverses', () {
      const vp = CanvasViewport(scale: 2.5, dx: 40, dy: -15);
      const p = Point2(123.5, 77);
      final back = vp.toWorld(vp.toScreen(p));
      expect(back.x, closeTo(p.x, 1e-9));
      expect(back.y, closeTo(p.y, 1e-9));
    });

    test('zoomedAt keeps the focal world point fixed', () {
      const vp = CanvasViewport(scale: 1, dx: 10, dy: 20);
      const focal = Point2(200, 300);
      final before = vp.toWorld(focal);
      final zoomed = vp.zoomedAt(focal, 2);
      final after = zoomed.toWorld(focal);
      expect(zoomed.scale, 2);
      expect(after.x, closeTo(before.x, 1e-9));
      expect(after.y, closeTo(before.y, 1e-9));
    });

    test('zoom is clamped to the allowed range', () {
      const vp = CanvasViewport();
      expect(vp.zoomedAt(const Point2(0, 0), 1000).scale, CanvasViewport.maxScale);
      expect(vp.zoomedAt(const Point2(0, 0), 0.0001).scale, CanvasViewport.minScale);
    });

    test('visibleWorld reflects pan and zoom', () {
      const vp = CanvasViewport(scale: 2, dx: -100, dy: 0);
      final r = vp.visibleWorld(400, 200);
      expect(r.left, 50);
      expect(r.right, 250);
      expect(r.bottom, 100);
    });
  });

  group('hit testing', () {
    test('topmost element wins', () {
      final doc = CanvasDocument(elements: [
        _rect('under', 0, 0, 100, 100),
        _rect('over', 50, 50, 100, 100),
      ]);
      expect(doc.hitTest(const Point2(75, 75)), 'over');
      expect(doc.hitTest(const Point2(10, 10)), 'under');
      expect(doc.hitTest(const Point2(500, 500)), isNull);
    });

    test('lines hit within tolerance of the segment only', () {
      const line = CanvasElement(
        id: 'l', kind: ElementKind.line, x: 0, y: 0, w: 100, h: 0, strokeWidth: 2);
      expect(line.hitTest(const Point2(50, 5), 6), isTrue);
      expect(line.hitTest(const Point2(50, 20), 6), isFalse);
      expect(line.hitTest(const Point2(150, 0), 6), isFalse);
    });

    test('ellipse corners of the bounding box do not hit', () {
      const e = CanvasElement(id: 'e', kind: ElementKind.ellipse, x: 0, y: 0, w: 100, h: 100);
      expect(e.hitTest(const Point2(50, 50), 0), isTrue);
      expect(e.hitTest(const Point2(2, 2), 0), isFalse);
    });

    test('negative-size lines still have normalized bounds', () {
      const line = CanvasElement(id: 'l', kind: ElementKind.line, x: 100, y: 100, w: -40, h: -60);
      final b = line.bounds;
      expect([b.left, b.top, b.right, b.bottom], [60, 40, 100, 100]);
    });
  });

  group('resize and create', () {
    test('dragging se keeps the top-left corner fixed', () {
      final r = resized(_rect('r', 10, 10, 50, 50), ResizeHandle.se, const Point2(100, 80));
      expect([r.x, r.y, r.w, r.h], [10, 10, 90, 70]);
    });

    test('dragging nw past the opposite corner flips without negative size', () {
      final r = resized(_rect('r', 10, 10, 50, 50), ResizeHandle.nw, const Point2(100, 100));
      expect(r.w, greaterThan(0));
      expect(r.h, greaterThan(0));
      expect(r.x, 60); // anchored at the old bottom-right (60, 60)
    });

    test('boxes never shrink below the minimum size', () {
      final r = resized(_rect('r', 0, 0, 50, 50), ResizeHandle.se, const Point2(1, 1));
      expect(r.w, minElementSize);
      expect(r.h, minElementSize);
    });

    test('line endpoints move independently', () {
      const line = CanvasElement(id: 'l', kind: ElementKind.line, x: 0, y: 0, w: 100, h: 0);
      final a = resized(line, ResizeHandle.lineEnd, const Point2(50, 50));
      expect([a.x, a.y, a.w, a.h], [0, 0, 50, 50]);
      final b = resized(line, ResizeHandle.lineStart, const Point2(20, 20));
      expect([b.x, b.y, b.w, b.h], [20, 20, 80, -20]);
    });

    test('handleAt picks the nearest handle within the radius', () {
      final e = _rect('r', 0, 0, 100, 100);
      expect(handleAt(e, const Point2(98, 99), 10), ResizeHandle.se);
      expect(handleAt(e, const Point2(50, 50), 10), isNull);
    });

    test('elementFromDrag normalizes boxes and keeps line direction', () {
      final box = elementFromDrag(ElementKind.rectangle, 'a', const Point2(50, 50), const Point2(10, 20));
      expect([box.x, box.y, box.w, box.h], [10, 20, 40, 30]);
      final line = elementFromDrag(ElementKind.line, 'b', const Point2(50, 50), const Point2(10, 20));
      expect([line.x, line.y, line.w, line.h], [50, 50, -40, -30]);
      expect(isNegligible(elementFromDrag(ElementKind.rectangle, 'c', const Point2(0, 0), const Point2(2, 2))), isTrue);
    });
  });

  group('CanvasDocument JSON', () {
    test('round-trips elements and viewport', () {
      final doc = CanvasDocument(
        elements: [
          _rect('a', 1, 2, 3, 4).copyWith(fill: 0xFFE5484D),
          const CanvasElement(id: 't', kind: ElementKind.text, x: 0, y: 0, w: 200, h: 50, text: 'Hola ñ 🌱'),
        ],
        viewport: const CanvasViewport(scale: 1.5, dx: 10, dy: -20),
      );
      final back = (CanvasDocument.parse(doc.toJsonString()) as Ok<CanvasDocument>).value;
      expect(back.elements, doc.elements);
      expect(back.viewport, doc.viewport);
    });

    test('empty and {} content is an empty canvas', () {
      expect((CanvasDocument.parse('{}') as Ok<CanvasDocument>).value.elements, isEmpty);
      expect((CanvasDocument.parse('') as Ok<CanvasDocument>).value.elements, isEmpty);
    });

    test('corrupt JSON and newer schemas are errors, never silently emptied', () {
      expect((CanvasDocument.parse('{nope') as Err<CanvasDocument>).failure.code, 'content_corrupt');
      expect((CanvasDocument.parse('[1,2]') as Err<CanvasDocument>).failure.code, 'content_corrupt');
      expect(
        (CanvasDocument.parse('{"schema_version": 99, "elements": []}') as Err<CanvasDocument>).failure.code,
        'content_unsupported',
      );
    });

    test('unusable elements are skipped, duplicates dropped, values sanitized', () {
      const raw = '{"schema_version":1,"viewport":{"scale":9999,"dx":"x"},"elements":['
          '{"id":"a","kind":"rectangle","x":1,"y":2,"w":3,"h":4},'
          '{"id":"a","kind":"rectangle"},'
          '{"id":"b","kind":"dodecahedron"},'
          '{"kind":"rectangle"},'
          '42]}';
      final doc = (CanvasDocument.parse(raw) as Ok<CanvasDocument>).value;
      expect(doc.elements.map((e) => e.id), ['a']);
      expect(doc.viewport.scale, CanvasViewport.maxScale);
      expect(doc.viewport.dx, 0);
    });
  });

  group('CanvasHistory', () {
    final a = [_rect('a', 0, 0, 1, 1)];
    final b = [...a, _rect('b', 0, 0, 1, 1)];

    test('undo then redo restores states', () {
      final h = const CanvasHistory().push(a);
      final undone = h.undo(b)!;
      expect(undone.elements, a);
      expect(undone.history.canRedo, isTrue);
      final redone = undone.history.redo(a)!;
      expect(redone.elements, b);
    });

    test('a new commit clears redo', () {
      final h = const CanvasHistory().push(a);
      final undone = h.undo(b)!.history;
      expect(undone.canRedo, isTrue);
      expect(undone.push(a).canRedo, isFalse);
    });

    test('depth is capped', () {
      var h = const CanvasHistory();
      for (var i = 0; i < CanvasHistory.maxDepth + 25; i++) {
        h = h.push([_rect('$i', 0, 0, 1, 1)]);
      }
      expect(h.past, hasLength(CanvasHistory.maxDepth));
      expect(h.past.last.single.id, '${CanvasHistory.maxDepth + 24}');
    });

    test('undo/redo on empty stacks return null', () {
      expect(const CanvasHistory().undo(a), isNull);
      expect(const CanvasHistory().redo(a), isNull);
    });
  });
}

void _newKindsTests() {
  group('2.4 element kinds', () {
    test('sticky, image and noteRef round-trip through JSON', () {
      const doc = CanvasDocument(elements: [
        CanvasElement(id: 's', kind: ElementKind.sticky, x: 1, y: 2, w: 160, h: 160, fill: 0xFFFFF1B8, text: 'Idea'),
        CanvasElement(id: 'i', kind: ElementKind.image, x: 0, y: 0, w: 240, h: 180, assetId: 'asset-1'),
        CanvasElement(id: 'n', kind: ElementKind.noteRef, x: 0, y: 0, w: 220, h: 140, noteId: 'note-1'),
      ]);
      final back = (CanvasDocument.parse(doc.toJsonString()) as Ok<CanvasDocument>).value;
      expect(back.elements, doc.elements);
      expect(back.elements[1].assetId, 'asset-1');
      expect(back.elements[2].noteId, 'note-1');
    });

    test('noteIds lists each referenced note once', () {
      const e = CanvasElement(id: 'n', kind: ElementKind.noteRef, x: 0, y: 0, w: 1, h: 1, noteId: 'a');
      final doc = CanvasDocument(elements: [e, e.copyWith(id: 'm'), e.copyWith(id: 'o', noteId: 'b')]);
      expect(doc.noteIds.toSet(), {'a', 'b'});
      expect(doc.noteIds, hasLength(2));
    });

    test('default sizes', () {
      final sticky = defaultElement(ElementKind.sticky, 's', const Point2(0, 0));
      expect([sticky.w, sticky.h], [stickySize, stickySize]);
      expect(sticky.fill, defaultStickyColor);
      final note = defaultElement(ElementKind.noteRef, 'n', const Point2(0, 0));
      expect([note.w, note.h], [noteCardWidth, noteCardHeight]);
    });

    test('images keep their aspect ratio when resized', () {
      const img = CanvasElement(id: 'i', kind: ElementKind.image, x: 0, y: 0, w: 200, h: 100, assetId: 'a');
      final r = resized(img, ResizeHandle.se, const Point2(400, 400));
      expect(r.w / r.h, closeTo(2, 0.01));
    });

    test('hit testing treats the new box kinds like boxes', () {
      const note = CanvasElement(id: 'n', kind: ElementKind.noteRef, x: 0, y: 0, w: 100, h: 100, noteId: 'a');
      expect(note.hitTest(const Point2(50, 50), 4), isTrue);
      expect(note.hitTest(const Point2(300, 300), 4), isFalse);
    });
  });
}
