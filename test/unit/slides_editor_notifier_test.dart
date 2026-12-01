import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/domain/slide_templates.dart';
import 'package:zeroboard/features/slides/presentation/slides_editor_notifier.dart';

import '../support/fakes.dart';

void main() {
  late ProviderContainer container;
  late FakeSlidesRepository repo;
  late SlidesEditorNotifier notifier;

  SlidesEditorState state() => container.read(slidesEditorProvider('p')).requireValue;

  Future<void> open() async {
    container = ProviderContainer(overrides: [
      slidesRepositoryProvider.overrideWithValue(repo),
      idGeneratorProvider.overrideWithValue(SequentialIds()),
    ]);
    addTearDown(container.dispose);
    container.listen(slidesEditorProvider('p'), (_, _) {});
    await container.read(slidesEditorProvider('p').future);
    notifier = container.read(slidesEditorProvider('p').notifier);
  }

  setUp(() async {
    repo = FakeSlidesRepository();
    await open();
  });

  test('a new deck opens on one blank slide', () {
    expect(state().doc.slides, hasLength(1));
    expect(state().index, 0);
    expect(state().status, SaveStatus.saved);
  });

  test('addSlide inserts after the current one and shows it', () {
    notifier
      ..addSlide()
      ..goTo(0)
      ..addSlide();
    expect(state().doc.slides, hasLength(3));
    expect(state().index, 1);
    notifier.undo();
    expect(state().doc.slides, hasLength(2));
  });

  test('duplicateSlide copies elements with new ids', () {
    notifier.addElement(ElementKind.rectangle);
    final original = state().slide.elements.single.id;
    notifier.duplicateSlide();
    expect(state().index, 1);
    expect(state().slide.elements, hasLength(1));
    expect(state().slide.elements.single.id, isNot(original));
  });

  test('the last slide cannot be deleted', () {
    expect(notifier.deleteSlide(), isFalse);
    notifier.addSlide();
    expect(notifier.deleteSlide(), isTrue);
    expect(state().doc.slides, hasLength(1));
    expect(state().index, 0);
  });

  test('moveSlide reorders and follows the slide', () {
    notifier
      ..addSlide()
      ..addSlide();
    final ids = state().doc.slides.map((s) => s.id).toList();
    notifier
      ..goTo(0)
      ..moveSlide(2);
    expect(state().doc.slides.map((s) => s.id), [ids[1], ids[2], ids[0]]);
    expect(state().index, 2);
    notifier.moveSlide(5); // already last: no change, no history
    expect(state().index, 2);
  });

  test('slide count is capped', () {
    for (var i = 0; i < maxSlides + 3; i++) {
      notifier.addSlide();
    }
    expect(state().doc.slides, hasLength(maxSlides));
    expect(notifier.addSlide(), isFalse);
  });

  test('element count per slide is capped', () {
    for (var i = 0; i < maxSlideElements; i++) {
      expect(notifier.addElement(ElementKind.ellipse), isNotNull);
    }
    expect(notifier.addElement(ElementKind.ellipse), isNull);
  });

  test('add, edit, resize font, delete an element; undo/redo', () {
    final id = notifier.addElement(ElementKind.text)!;
    expect(state().selectedId, id);
    notifier
      ..setText(id, 'Hola')
      ..changeFontSize(8);
    expect(state().selected!.text, 'Hola');
    expect(state().selected!.fontSize, 104);
    notifier.deleteSelected();
    expect(state().slide.elements, isEmpty);
    expect(state().selectedId, isNull);
    notifier.undo();
    expect(state().slide.elements.single.text, 'Hola');
    notifier.redo();
    expect(state().slide.elements, isEmpty);
  });

  test('adding free text starts inline editing; finishing stores the text', () {
    final id = notifier.addElement(ElementKind.text)!;
    expect(state().editingId, id);
    notifier.finishEditing('Hola');
    expect(state().editingId, isNull);
    expect(state().selected!.text, 'Hola');
    notifier.undo();
    expect(state().slide.elements.single.text, '');
  });

  test('finishing an empty free text removes it; shapes keep an empty label', () {
    notifier.addElement(ElementKind.text);
    notifier.finishEditing('  ');
    expect(state().slide.elements, isEmpty);
    expect(state().editingId, isNull);

    final id = notifier.addElement(ElementKind.rectangle)!;
    notifier.startEditing(id);
    expect(state().editingId, id);
    notifier.finishEditing('');
    expect(state().slide.elements, hasLength(1));
    expect(state().editingId, isNull);
  });

  test('changing slide ends the text edit', () {
    notifier.addElement(ElementKind.text);
    notifier.addSlide();
    expect(state().editingId, isNull);
  });

  test('updateSelected formats the selected element as one undo step', () {
    notifier.addElement(ElementKind.rectangle);
    notifier.updateSelected((e) => e.copyWith(bold: true, listStyle: CanvasListStyle.check));
    expect(state().selected!.bold, isTrue);
    expect(state().selected!.listStyle, CanvasListStyle.check);
    notifier.undo();
    expect(state().slide.elements, hasLength(1));
    expect(state().slide.elements.single.bold, isFalse);
    expect(state().slide.elements.single.listStyle, CanvasListStyle.none);
  });

  test('font size stays within 6..400', () {
    notifier.addElement(ElementKind.text);
    notifier.changeFontSize(-1000);
    expect(state().selected!.fontSize, 6);
    notifier.changeFontSize(5000);
    expect(state().selected!.fontSize, 400);
  });

  test('a gesture is one undo step and cancel restores the deck', () {
    final id = notifier.addElement(ElementKind.rectangle)!;
    final before = state().slide.elements.single;
    notifier.beginGesture();
    for (var i = 1; i <= 5; i++) {
      notifier.previewElements([before.copyWith(x: before.x + i * 10)]);
    }
    notifier.commitGesture();
    expect(state().slide.elements.single.x, before.x + 50);
    notifier.undo();
    expect(state().slide.elements.single.x, before.x);
    expect(state().slide.elements.single.id, id);

    notifier.beginGesture();
    notifier.previewElements([before.copyWith(x: 0)]);
    notifier.cancelGesture();
    expect(state().slide.elements.single.x, before.x);
  });

  test('undo after a new edit drops the redo branch', () {
    notifier.addSlide();
    notifier.undo();
    expect(state().canRedo, isTrue);
    notifier.setBackground(0xFF000000);
    expect(state().canRedo, isFalse);
  });

  test('goTo clamps and clears the selection', () {
    notifier.addElement(ElementKind.rectangle);
    notifier.goTo(99);
    expect(state().index, 0);
    expect(state().selectedId, isNull);
  });

  test('edits autosave after the debounce and mark the deck saved', () async {
    notifier.addSlide();
    expect(state().status, SaveStatus.dirty);
    await Future<void>.delayed(SlidesEditorNotifier.debounce + const Duration(milliseconds: 200));
    expect(repo.saveCount, 1);
    expect(repo.docs['p']!.slides, hasLength(2));
    expect(state().status, SaveStatus.saved);
  });

  test('a failed save keeps the edits and can be retried', () async {
    repo.failSave = true;
    notifier.addSlide();
    await notifier.flush();
    expect(state().status, SaveStatus.error);
    expect(state().doc.slides, hasLength(2));
    repo.failSave = false;
    await notifier.flush();
    expect(state().status, SaveStatus.saved);
    expect(repo.docs['p']!.slides, hasLength(2));
  });

  test('unreadable content is a load error and is never overwritten', () async {
    final bad = FakeSlidesRepository()..failLoad = const ContentFailure('content_corrupt');
    final c = ProviderContainer(overrides: [
      slidesRepositoryProvider.overrideWithValue(bad),
      idGeneratorProvider.overrideWithValue(SequentialIds()),
    ]);
    c.listen(slidesEditorProvider('x'), (_, _) {});
    await expectLater(c.read(slidesEditorProvider('x').future), throwsA(isA<SlidesLoadError>()));
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(bad.saveCount, 0);
  });

  test('disposing with pending edits saves them', () async {
    final own = FakeSlidesRepository();
    final c = ProviderContainer(overrides: [
      slidesRepositoryProvider.overrideWithValue(own),
      idGeneratorProvider.overrideWithValue(SequentialIds()),
    ]);
    c.listen(slidesEditorProvider('q'), (_, _) {});
    await c.read(slidesEditorProvider('q').future);
    c.read(slidesEditorProvider('q').notifier).addSlide();
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(own.docs['q']!.slides, hasLength(2));
  });

  const texts = SlideTexts(
    title: 'T',
    subtitle: 'S',
    content: 'C',
    column: 'H',
    section: 'N',
    caption: 'P',
    image: 'I',
  );

  test('addImage fits the slide, keeps the aspect and selects it', () {
    final id = notifier.addImage('asset-1', 4000, 2000);
    final e = state().slide.elements.single;
    expect(e.id, id);
    expect(e.kind, ElementKind.image);
    expect(e.assetId, 'asset-1');
    expect(e.w / e.h, closeTo(2, 0.001));
    expect(e.w, lessThanOrEqualTo(1100));
    expect(state().selectedId, id);
    notifier.undo();
    expect(state().slide.elements, isEmpty);
  });

  test('addImage with unknown size still places a usable box', () {
    notifier.addImage('a', 0, 0);
    final e = state().slide.elements.single;
    expect(e.w, greaterThan(0));
    expect(e.h, greaterThan(0));
  });

  test('a layout adds a filled slide after the current one; undo removes it', () {
    expect(notifier.addSlideWithLayout(SlideLayout.titleContent, texts), isTrue);
    expect(state().doc.slides, hasLength(2));
    expect(state().index, 1);
    expect(state().slide.elements, hasLength(2));
    expect(state().slide.elements.first.text, 'T');
    notifier.undo();
    expect(state().doc.slides, hasLength(1));
  });

  test('a theme restyles every slide and only free text, in one undo step', () {
    notifier
      ..addElement(ElementKind.rectangle)
      ..addSlide();
    notifier.goTo(0);
    final before = state().doc;
    notifier.applyTheme(slideThemes.firstWhere((t) => t.id == 'dark'));
    for (final s in state().doc.slides) {
      expect(s.background, 0xFF1F2A44);
    }
    final rect = state().doc.slides.first.elements.single;
    expect(rect.textColor, before.slides.first.elements.single.textColor);
    notifier.undo();
    expect(state().doc.slides.first.background, before.slides.first.background);
  });
}
