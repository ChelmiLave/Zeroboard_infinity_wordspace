import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';

import '../support/fakes.dart';

const _box = CanvasElement(
  id: 'e1', kind: ElementKind.rectangle, x: 100, y: 100, w: 400, h: 200, fill: 0xFF3B82F6);

SlideDocument _ok(String json) =>
    (SlideDocument.parse(json, SequentialIds().next) as Ok<SlideDocument>).value;

void main() {
  test('empty or {} content is one blank slide', () {
    for (final src in ['', '  ', '{}']) {
      final doc = _ok(src);
      expect(doc.slides, hasLength(1));
      expect(doc.slides.single.elements, isEmpty);
      expect(doc.slides.single.background, defaultSlideBackground);
    }
  });

  test('round trip keeps slides, backgrounds and elements in order', () {
    const doc = SlideDocument(slides: [
      Slide(id: 'a', background: 0xFF000000, elements: [_box]),
      Slide(id: 'b'),
    ]);
    final back = _ok(doc.toJsonString());
    expect(back.slides.map((s) => s.id), ['a', 'b']);
    expect(back.slides.first.background, 0xFF000000);
    expect(back.slides.first.elements, [_box]);
  });

  test('corrupt and newer-schema content are errors, never replaced', () {
    final corrupt = SlideDocument.parse('{nope', SequentialIds().next);
    expect((corrupt as Err).failure, isA<ContentFailure>());
    final newer = SlideDocument.parse(
      jsonEncode({'schema_version': slidesSchemaVersion + 1, 'slides': []}),
      SequentialIds().next,
    );
    expect((newer as Err).failure.code, 'content_unsupported');
  });

  test('duplicate ids and invalid slides are dropped; an empty list gets a slide', () {
    final doc = _ok(jsonEncode({
      'schema_version': 1,
      'slides': [
        {'id': 'a'},
        {'id': 'a'},
        {'nope': 1},
      ],
    }));
    expect(doc.slides.map((s) => s.id), ['a']);
    expect(_ok(jsonEncode({'schema_version': 1, 'slides': []})).slides, hasLength(1));
  });

  test('slides over the limit are truncated', () {
    final raw = jsonEncode({
      'schema_version': 1,
      'slides': [for (var i = 0; i < maxSlides + 5; i++) {'id': 's$i'}],
    });
    expect(_ok(raw).slides, hasLength(maxSlides));
  });

  test('slidesMoved reorders and clamps', () {
    const s = [Slide(id: 'a'), Slide(id: 'b'), Slide(id: 'c')];
    expect(slidesMoved(s, 0, 2).map((x) => x.id), ['b', 'c', 'a']);
    expect(slidesMoved(s, 2, -5).map((x) => x.id), ['c', 'a', 'b']);
    expect(slidesMoved(s, 1, 1), same(s));
    expect(slidesMoved(s, 9, 0), same(s));
  });

  test('slideDuplicated gives new ids to the slide and every element', () {
    final ids = SequentialIds();
    const original = Slide(id: 'a', background: 0xFF111111, elements: [_box]);
    final copy = slideDuplicated(original, ids.next);
    expect(copy.id, isNot('a'));
    expect(copy.background, 0xFF111111);
    expect(copy.elements.single.id, isNot('e1'));
    expect(copy.elements.single.w, 400);
  });

  test('hitTest returns the topmost element', () {
    const top = CanvasElement(
      id: 'top', kind: ElementKind.rectangle, x: 150, y: 150, w: 100, h: 100, fill: 0xFFFF0000);
    const slide = Slide(id: 'a', elements: [_box, top]);
    expect(slide.hitTest(200, 200), 'top');
    expect(slide.hitTest(120, 120), 'e1');
    expect(slide.hitTest(1800, 1000), isNull);
  });
}
