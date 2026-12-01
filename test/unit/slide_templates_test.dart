import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/domain/slide_templates.dart';

const _texts = SlideTexts(
  title: 'T',
  subtitle: 'S',
  content: 'C',
  column: 'H',
  section: 'N',
  caption: 'P',
  image: 'I',
);

void main() {
  test('every layout builds elements inside the slide with unique ids', () {
    for (final layout in SlideLayout.values) {
      var n = 0;
      final els = buildLayout(layout, _texts, 0xFFFFFFFF, () => 'e${n++}');
      expect(els.map((e) => e.id).toSet(), hasLength(els.length), reason: '$layout');
      for (final e in els) {
        expect(e.x, greaterThanOrEqualTo(0));
        expect(e.y, greaterThanOrEqualTo(0));
        expect(e.x + e.w, lessThanOrEqualTo(slideWidth), reason: '$layout');
        expect(e.y + e.h, lessThanOrEqualTo(slideHeight), reason: '$layout');
      }
    }
    expect(buildLayout(SlideLayout.blank, _texts, 0xFFFFFFFF, () => 'x'), isEmpty);
  });

  test('text color contrasts with the background', () {
    expect(contrastingText(0xFFFFFFFF), defaultInkColor);
    expect(contrastingText(0xFF1F2A44), 0xFFFFFFFF);
    final dark = buildLayout(SlideLayout.title, _texts, 0xFF000000, () => 'i');
    expect(dark.first.textColor, 0xFFFFFFFF);
  });

  test('themedDeck changes backgrounds and free text only', () {
    const shape = CanvasElement(
      id: 's',
      kind: ElementKind.rectangle,
      x: 0,
      y: 0,
      w: 10,
      h: 10,
      textColor: 0xFF123456,
    );
    const text = CanvasElement(id: 't', kind: ElementKind.text, x: 0, y: 0, w: 10, h: 10);
    const doc = SlideDocument(slides: [Slide(id: 'a', elements: [shape, text])]);
    final out = themedDeck(doc, slideThemes.firstWhere((t) => t.id == 'forest'));
    final s = out.slides.single;
    expect(s.background, 0xFF1B3A2B);
    expect(s.elements[0].textColor, 0xFF123456);
    expect(s.elements[1].textColor, 0xFFF1F8E9);
  });
}
