import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_format.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';

const _bold = RunStyle(bold: true);

CanvasElement _el(String text, {List<StyleRun> runs = const [], bool bold = false}) =>
    CanvasElement(
      id: 't',
      kind: ElementKind.text,
      x: 0,
      y: 0,
      w: 100,
      h: 50,
      text: text,
      bold: bold,
      runs: runs,
    );

void main() {
  test('expand and compress round-trip', () {
    const runs = [StyleRun(1, 3, _bold)];
    final chars = expandRuns(runs, 5);
    expect(chars[0], RunStyle.none);
    expect(chars[1], _bold);
    expect(compressRuns(chars), runs);
  });

  test('typing inside a styled stretch keeps the style', () {
    final out = remapRuns(const [StyleRun(0, 3, _bold)], 'abc', 'abXc');
    expect(out, const [StyleRun(0, 4, _bold)]);
  });

  test('deleting text shifts the runs', () {
    final out = remapRuns(const [StyleRun(2, 4, _bold)], 'abcdef', 'cdef');
    expect(out, const [StyleRun(0, 2, _bold)]);
  });

  test('withAttrOnRange drops overrides equal to the element', () {
    final chars = withAttrOnRange(
      expandRuns(const [], 4),
      0,
      2,
      TextAttr.bold,
      true,
      elementValue: false,
    );
    expect(compressRuns(chars), const [StyleRun(0, 2, _bold)]);
    final back = withAttrOnRange(chars, 0, 2, TextAttr.bold, false, elementValue: false);
    expect(compressRuns(back), isEmpty);
  });

  test('attrOnRange requires every character', () {
    final chars = expandRuns(const [StyleRun(0, 2, _bold)], 4);
    expect(attrOnRange(chars, 0, 2, TextAttr.bold, elementValue: false), isTrue);
    expect(attrOnRange(chars, 0, 3, TextAttr.bold, elementValue: false), isFalse);
    expect(attrOnRange(chars, 2, 2, TextAttr.bold, elementValue: false), isFalse);
  });

  test('JSON keeps runs and discards invalid ones', () {
    final e = _el('hello', runs: const [StyleRun(0, 2, _bold)]);
    final back = CanvasElement.fromJson(e.toJson());
    expect(back?.runs, const [StyleRun(0, 2, _bold)]);
    expect(StyleRun.fromJson({'s': 3, 'e': 1, 'b': true}), isNull);
    expect(StyleRun.fromJson({'s': 0, 'e': 1}), isNull);
  });

  test('copyWith(text) remaps runs', () {
    final e = _el('abc', runs: const [StyleRun(0, 1, _bold)]);
    expect(e.copyWith(text: 'abcd').runs, const [StyleRun(0, 1, _bold)]);
  });

  test('withWholeAttr clears overrides and sets the element flag', () {
    final e = _el('abc', runs: const [StyleRun(0, 1, _bold)]);
    final out = withWholeAttr(e, TextAttr.bold, true);
    expect(out.bold, isTrue);
    expect(out.runs, isEmpty);
  });
}
