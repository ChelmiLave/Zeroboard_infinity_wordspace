import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/domain/canvas_stroke.dart';

CanvasElement _el(ElementKind kind, {String id = 'a', bool arrow = false}) => CanvasElement(
      id: id,
      kind: kind,
      x: 0,
      y: 0,
      w: 100,
      h: 100,
      arrowHead: arrow,
    );

void main() {
  test('diamond hit test: center hits, empty corner misses', () {
    final d = _el(ElementKind.diamond);
    expect(d.hitTest(const Point2(50, 50), 0), isTrue);
    expect(d.hitTest(const Point2(3, 3), 0), isFalse);
  });

  test('triangle hit test: apex area hits, top corner misses', () {
    final t = _el(ElementKind.triangle);
    expect(t.hitTest(const Point2(50, 80), 0), isTrue);
    expect(t.hitTest(const Point2(3, 3), 0), isFalse);
  });

  test('every shape kind has text; lines and pens do not', () {
    for (final k in [
      ElementKind.rectangle,
      ElementKind.roundedRect,
      ElementKind.ellipse,
      ElementKind.diamond,
      ElementKind.parallelogram,
      ElementKind.triangle,
      ElementKind.hexagon,
    ]) {
      expect(_el(k).hasText, isTrue, reason: '$k');
      expect(_el(k).isShape, isTrue);
    }
    expect(_el(ElementKind.line).hasText, isFalse);
    expect(_el(ElementKind.pen).hasText, isFalse);
  });

  test('line arrowHead survives a JSON round trip and yields an arrow head', () {
    final line = _el(ElementKind.line, arrow: true);
    final back = CanvasElement.fromJson(line.toJson());
    expect(back?.arrowHead, isTrue);
    expect(arrowHeadOf(back!), isNotNull);
    expect(arrowHeadOf(_el(ElementKind.line)), isNull);
  });

  test('pastedCopies gives fresh ids, keeps groups together, offsets position', () {
    final a = _el(ElementKind.rectangle).copyWith(groupId: 'g');
    final b = _el(ElementKind.ellipse, id: 'b').copyWith(groupId: 'g');
    var n = 0;
    final copies = pastedCopies([a, b], () => 'n${n++}', dx: 24, dy: 24);
    expect(copies[0].id, isNot(copies[1].id));
    expect({'a', 'b'}.contains(copies[0].id), isFalse);
    expect(copies[0].groupId, isNotNull);
    expect(copies[0].groupId, copies[1].groupId);
    expect(copies[0].groupId, isNot('g'));
    expect(copies[0].x, 24);
  });
}
