import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/app/app.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/presentation/slides_editor_notifier.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_surface.dart';
import 'package:zeroboard/features/slides/presentation/slides_providers.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';

import '../support/fakes.dart';

Future<FakeSlidesRepository> _openDeck(
  WidgetTester t, {
  FakeSlidesRepository? repo,
  Size size = const Size(400, 800),
  FakeSlidesExportService? exporter,
  FakeExportShareGateway? share,
  FakeImagePickerGateway? picker,
  FakeAssetRepository? assets,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final clock = FakeClock();
  final ids = SequentialIds();
  final projects = FakeProjectRepository(clock, ids);
  await projects.create(title: 'Clase de historia', type: ProjectType.slides);
  final slides = repo ?? FakeSlidesRepository();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          const AppSettings(language: LanguagePreference.en),
        ),
        projectRepositoryProvider.overrideWithValue(projects),
        slidesRepositoryProvider.overrideWithValue(slides),
        if (exporter != null) slidesExportServiceProvider.overrideWithValue(exporter),
        if (share != null) exportShareGatewayProvider.overrideWithValue(share),
        if (picker != null) imagePickerGatewayProvider.overrideWithValue(picker),
        if (assets != null) assetRepositoryProvider.overrideWithValue(assets),
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
      ],
      child: const ZeroBoardApp(),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text('Clase de historia'));
  await t.pumpAndSettle();
  return slides;
}

SlidesEditorState _state(WidgetTester t) {
  final c = ProviderScope.containerOf(t.element(find.byKey(const Key('slide-surface'))));
  return c.read(slidesEditorProvider('id-1')).requireValue;
}

/// Screen position of the slide's top-left corner (the fitted slide is
/// centered in the surface) and the scale from slide units to pixels.
Offset _pageOrigin(WidgetTester t) {
  final f = find.byKey(const Key('slide-surface'));
  final size = t.getSize(f);
  return t.getTopLeft(f) + SlideZoom.fit.clamped(size, SlideZoom.fitScale(size)).pan;
}

double _pageScale(WidgetTester t) =>
    SlideZoom.fitScale(t.getSize(find.byKey(const Key('slide-surface'))));


void main() {
  testWidgets('a slides project opens the editor, not the placeholder', (t) async {
    await _openDeck(t);
    expect(find.byKey(const Key('slide-surface')), findsOneWidget);
    expect(find.byTooltip('Present'), findsOneWidget);
    expect(find.byKey(const Key('slide-counter')), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.textContaining('coming'), findsNothing);
  });

  testWidgets('add, switch and delete slides', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-slide')));
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byKey(const Key('thumb-2')), findsOneWidget);

    await t.tap(find.byKey(const Key('thumb-1')));
    await t.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);

    await t.tap(find.byKey(const Key('delete-slide')));
    await t.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);
    // The last slide cannot be deleted: the action is disabled.
    final button = t.widget<IconButton>(find.byKey(const Key('delete-slide')));
    expect(button.onPressed, isNull);
  });

  testWidgets('adding a text types right on the slide, no dialog; autosaves', (t) async {
    final repo = await _openDeck(t);
    await t.tap(find.byKey(const Key('add-text')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('canvas-inline-editor')), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);

    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Revolución');
    // Tapping outside ends the edit.
    await t.tapAt(const Offset(200, 700));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('canvas-inline-editor')), findsNothing);
    expect(_state(t).selected!.text, 'Revolución');
    expect(find.byKey(const Key('add-text')), findsOneWidget); // tools are back

    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(repo.docs['id-1']!.slides.single.elements.single.text, 'Revolución');
  });

  testWidgets('an empty text box is removed when typing ends', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-text')));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(200, 700));
    await t.pumpAndSettle();
    expect(_state(t).slide.elements, isEmpty);
  });

  testWidgets('tapping the selected shape again types its label on the slide', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('canvas-inline-editor')), findsNothing);
    final e = _state(t).selected!;
    final origin = _pageOrigin(t);
    final scale = _pageScale(t);
    await t.tapAt(origin + Offset((e.x + e.w / 2) * scale, (e.y + e.h / 2) * scale));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('canvas-inline-editor')), findsOneWidget);
    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Idea');
    await t.tapAt(const Offset(200, 700));
    await t.pumpAndSettle();
    expect(_state(t).slide.elements.single.text, 'Idea');
  });

  testWidgets('landscape: strip on the left, tools on the right, no overflow', (t) async {
    await _openDeck(t, size: const Size(900, 420));
    final strip = t.getTopLeft(find.byKey(const Key('slide-strip')));
    final surface = t.getTopLeft(find.byKey(const Key('slide-surface')));
    final tools = t.getTopLeft(find.byKey(const Key('add-text')));
    expect(strip.dx, lessThan(surface.dx));
    expect(tools.dx, greaterThan(surface.dx));
    // The page uses most of the height.
    expect(t.getSize(find.byKey(const Key('slide-surface'))).height, greaterThan(300));
    await t.tap(find.byKey(const Key('add-slide')));
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('only a selected element moves; empty space does nothing', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    final before = _state(t).selected!;
    final origin = _pageOrigin(t);
    final scale = _pageScale(t);
    final center = origin + Offset((before.x + before.w / 2) * scale, (before.y + before.h / 2) * scale);

    await t.dragFrom(center, const Offset(40, 20));
    await t.pumpAndSettle();
    final moved = _state(t).selected!;
    expect(moved.x, closeTo(before.x + 40 / scale, 8));
    expect(moved.y, closeTo(before.y + 20 / scale, 8));

    // Deselect by tapping empty space, then drag there: nothing moves.
    await t.tapAt(origin + const Offset(5, 5));
    await t.pumpAndSettle();
    expect(_state(t).selectedId, isNull);
    final centerNow = origin + Offset((moved.x + moved.w / 2) * scale, (moved.y + moved.h / 2) * scale);
    await t.dragFrom(centerNow, const Offset(30, 30));
    await t.pumpAndSettle();
    expect(_state(t).slide.elements.single.x, moved.x);
  });

  testWidgets('dragging a corner reshapes freely (width and height independent)',
      (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    final before = _state(t).selected!;
    final origin = _pageOrigin(t);
    final scale = _pageScale(t);
    final corner = origin + Offset((before.x + before.w) * scale, (before.y + before.h) * scale);

    // Only horizontally: the width grows, the height stays.
    await t.dragFrom(corner, const Offset(40, 0));
    await t.pumpAndSettle();
    final wider = _state(t).selected!;
    expect(wider.w, greaterThan(before.w));
    expect(wider.h, closeTo(before.h, 1));
    expect(wider.x, before.x);

    // Then only vertically.
    final corner2 = origin + Offset((wider.x + wider.w) * scale, (wider.y + wider.h) * scale);
    await t.dragFrom(corner2, const Offset(0, -40));
    await t.pumpAndSettle();
    final shorter = _state(t).selected!;
    expect(shorter.h, lessThan(wider.h));
    expect(shorter.w, closeTo(wider.w, 1));
  });

  testWidgets('undo reverts the last edit', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-ellipse')));
    await t.pumpAndSettle();
    expect(_state(t).slide.elements, hasLength(1));
    await t.tap(find.byTooltip('Undo'));
    await t.pumpAndSettle();
    expect(_state(t).slide.elements, isEmpty);
  });

  testWidgets('presentation mode steps through the slides', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-slide')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Present'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('presentation-pages')), findsOneWidget);
    expect(find.byKey(const Key('presentation-counter')), findsOneWidget);
    // Starts at the current slide (2 of 2): go back, then forward.
    await t.tap(find.byKey(const Key('presentation-prev')));
    await t.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await t.tap(find.byKey(const Key('presentation-next')));
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await t.tap(find.byTooltip('Back').last);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('slide-surface')), findsOneWidget);
  });

  testWidgets('corrupt content shows an error and offers retry', (t) async {
    final repo = FakeSlidesRepository()..failLoad = const ContentFailure('content_corrupt');
    await _openDeck(t, repo: repo);
    expect(find.byKey(const Key('slide-surface')), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('export: PDF takes every slide, PNG only the current one, then share',
      (t) async {
    final exporter = FakeSlidesExportService();
    final share = FakeExportShareGateway();
    await _openDeck(t, exporter: exporter, share: share);
    await t.tap(find.byKey(const Key('add-slide')));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Export'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('export-sheet')), findsOneWidget);
    await t.tap(find.byKey(const Key('export-run')));
    await t.pumpAndSettle();
    expect(exporter.jobs.single.format, CanvasExportFormat.pdf);
    expect(exporter.jobs.single.slides, hasLength(2));
    expect(find.byKey(const Key('export-result')), findsOneWidget);

    await t.tap(find.text('Share or save'));
    await t.pumpAndSettle();
    expect(share.shared.single, endsWith('.pdf'));

    // Changing the format goes back to the options.
    await t.tap(find.text('PNG'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('export-run')));
    await t.pumpAndSettle();
    expect(exporter.jobs.last.format, CanvasExportFormat.png);
    expect(exporter.jobs.last.slides, hasLength(1));
  });

  testWidgets('export failure shows the reason and can be retried', (t) async {
    final exporter = FakeSlidesExportService()..failWith = const ExportFailure('export_no_space');
    await _openDeck(t, exporter: exporter);
    await t.tap(find.byTooltip('Export'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('export-run')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('export-error')), findsOneWidget);
    exporter.failWith = null;
    await t.tap(find.byKey(const Key('export-run')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('export-result')), findsOneWidget);
  });

  Future<void> tapFmt(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }

  testWidgets('text format: bold, italic, underline, strike, alignment, size', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('format-bar')), findsOneWidget);
    final size = _state(t).selected!.fontSize;
    for (final key in ['fmt-bold', 'fmt-italic', 'fmt-underline', 'fmt-strike', 'fmt-align', 'fmt-align-justify', 'fmt-bigger']) {
      await tapFmt(t, key);
    }
    final e = _state(t).selected!;
    expect([e.bold, e.italic, e.underline, e.strike], everyElement(isTrue));
    expect(e.textAlign, CanvasTextAlign.justify);
    expect(e.fontSize, greaterThan(size));
    await tapFmt(t, 'fmt-bold'); // toggles back
    expect(_state(t).selected!.bold, isFalse);
  });

  testWidgets('lists: bullets and numbers toggle, more styles inline', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    // One compact button unfolds the styles and folds back after a choice.
    expect(find.byKey(const Key('fmt-list-bullet')), findsNothing);
    await tapFmt(t, 'fmt-list');
    await tapFmt(t, 'fmt-list-bullet');
    expect(_state(t).selected!.listStyle, CanvasListStyle.bullet);
    expect(find.byKey(const Key('fmt-list-bullet')), findsNothing);
    await tapFmt(t, 'fmt-list');
    await tapFmt(t, 'fmt-list-bullet');
    expect(_state(t).selected!.listStyle, CanvasListStyle.none);
    await tapFmt(t, 'fmt-list');
    await tapFmt(t, 'fmt-list-numbered');
    expect(_state(t).selected!.listStyle, CanvasListStyle.numbered);

    await tapFmt(t, 'fmt-list');
    await tapFmt(t, 'fmt-list-dash');
    expect(_state(t).selected!.listStyle, CanvasListStyle.dash);
    await t.tap(find.byTooltip('Undo'));
    await t.pumpAndSettle();
    // Undo drops the selection: read the element from the slide.
    expect(_state(t).slide.elements.single.listStyle, CanvasListStyle.numbered);
  });

  testWidgets('formatting while typing keeps the edit', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-text')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('format-bar')), findsOneWidget);
    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Tema');
    await tapFmt(t, 'fmt-bold');
    await tapFmt(t, 'fmt-list');
    await tapFmt(t, 'fmt-list-bullet');
    expect(find.byKey(const Key('canvas-inline-editor')), findsOneWidget);
    await t.tapAt(const Offset(200, 700));
    await t.pumpAndSettle();
    final e = _state(t).selected!;
    expect(e.text, 'Tema');
    expect(e.bold, isTrue);
    expect(e.listStyle, CanvasListStyle.bullet);
  });

  testWidgets('bold on a selection styles only that part; no selection styles all', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-text')));
    await t.pumpAndSettle();
    final field = find.byKey(const Key('canvas-inline-editor'));
    await t.enterText(field, 'Hola mundo');
    final controller = t.widget<TextField>(field).controller!;
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
    await t.pump();
    await tapFmt(t, 'fmt-bold');
    await t.tapAt(const Offset(200, 700));
    await t.pumpAndSettle();
    var e = _state(t).selected!;
    expect(e.bold, isFalse);
    expect(e.runs.length, 1);
    expect([e.runs.first.start, e.runs.first.end], [0, 4]);
    expect(e.runs.first.style.bold, isTrue);

    // Object selected, not editing: the whole text changes and runs reset.
    await tapFmt(t, 'fmt-italic');
    e = _state(t).selected!;
    expect(e.italic, isTrue);
  });

  testWidgets('add image imports the picked file and places it on the slide', (t) async {
    final assets = FakeAssetRepository();
    await _openDeck(t, picker: FakeImagePickerGateway('/tmp/foto.png'), assets: assets);
    await t.ensureVisible(find.byKey(const Key('add-image')));
    await t.tap(find.byKey(const Key('add-image')));
    await t.pumpAndSettle();
    expect(assets.imported, ['/tmp/foto.png']);
    final e = _state(t).selected!;
    expect(e.kind, ElementKind.image);
    expect(e.assetId, 'asset-1');
  });

  testWidgets('cancelling the image picker places nothing', (t) async {
    final assets = FakeAssetRepository();
    await _openDeck(t, picker: FakeImagePickerGateway(), assets: assets);
    await t.ensureVisible(find.byKey(const Key('add-image')));
    await t.tap(find.byKey(const Key('add-image')));
    await t.pumpAndSettle();
    expect(assets.imported, isEmpty);
    expect(_state(t).slide.elements, isEmpty);
  });

  testWidgets('layouts sheet adds a ready-made slide; themes restyle the deck', (t) async {
    await _openDeck(t);
    await t.ensureVisible(find.byKey(const Key('slides-templates')));
    await t.tap(find.byKey(const Key('slides-templates')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('templates-sheet')), findsOneWidget);
    await t.tap(find.byKey(const Key('layout-titleContent')));
    await t.pumpAndSettle();
    expect(_state(t).doc.slides, hasLength(2));
    expect(_state(t).slide.elements.first.text, 'Title');

    await t.ensureVisible(find.byKey(const Key('slides-templates')));
    await t.tap(find.byKey(const Key('slides-templates')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('theme-dark')));
    await t.pumpAndSettle();
    for (final s in _state(t).doc.slides) {
      expect(s.background, 0xFF1F2A44);
    }
  });

  testWidgets('export offers PPTX and it covers every slide', (t) async {
    final exporter = FakeSlidesExportService();
    await _openDeck(t, exporter: exporter, share: FakeExportShareGateway());
    await t.tap(find.byKey(const Key('add-slide')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Export'));
    await t.pumpAndSettle();
    await t.tap(find.text('PPTX'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('export-quality')), findsNothing);
    await t.tap(find.byKey(const Key('export-run')));
    await t.pumpAndSettle();
    expect(exporter.jobs.single.format, CanvasExportFormat.pptx);
    expect(exporter.jobs.single.slides, hasLength(2));
  });

  testWidgets('a list can be put on some lines only', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-text')));
    await t.pumpAndSettle();
    final field = find.byKey(const Key('canvas-inline-editor'));
    await t.enterText(field, 'uno\ndos\ntres');
    final controller = t.widget<TextField>(field).controller!;
    controller.selection = const TextSelection.collapsed(offset: 5); // inside "dos"
    await t.pump();
    await tapFmt(t, 'fmt-list');
    await tapFmt(t, 'fmt-list-bullet');
    await t.tapAt(const Offset(200, 700));
    await t.pumpAndSettle();
    final e = _state(t).selected!;
    expect(e.listStyle, CanvasListStyle.none);
    expect(e.lineLists, [CanvasListStyle.none, CanvasListStyle.bullet]);
  });

  testWidgets('zoom buttons zoom in, out and back to fit; the percentage is momentary',
      (t) async {
    await _openDeck(t);
    expect(find.textContaining('%'), findsNothing);
    await t.tap(find.byKey(const Key('zoom-in')));
    await t.pump();
    expect(find.text('150%'), findsOneWidget);
    await t.tap(find.byKey(const Key('zoom-in')));
    await t.pump();
    expect(find.text('225%'), findsOneWidget);
    await t.tap(find.byKey(const Key('zoom-out')));
    await t.pump();
    expect(find.text('150%'), findsOneWidget);
    await t.tap(find.byKey(const Key('zoom-fit')));
    await t.pump();
    expect(find.text('100%'), findsOneWidget);
    // It goes away on its own once the zoom stops changing.
    await t.pump(const Duration(seconds: 2));
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('the slide can also be pulled back below the fitted size', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('zoom-out')));
    await t.pump();
    expect(find.text('67%'), findsOneWidget);
    await t.tap(find.byKey(const Key('zoom-out')));
    await t.pump();
    expect(find.text('50%'), findsOneWidget);
    expect(t.widget<IconButton>(find.byKey(const Key('zoom-out'))).onPressed, isNull);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('zooming gives the slide the whole work area, not a small rectangle', (t) async {
    await _openDeck(t);
    final box = t.getSize(find.byKey(const Key('slide-surface')));
    // The surface is all the free room, not a 16:9 rectangle.
    expect((box.width / box.height - slideWidth / slideHeight).abs(), greaterThan(0.02));
  });

  testWidgets('pinching the slide zooms it', (t) async {
    await _openDeck(t);
    final c = t.getCenter(find.byKey(const Key('slide-surface')));
    final a = await t.startGesture(c - const Offset(20, 0));
    final b = await t.startGesture(c + const Offset(20, 0));
    for (var i = 0; i < 6; i++) {
      await a.moveBy(const Offset(-10, 0));
      await b.moveBy(const Offset(10, 0));
    }
    await a.up();
    await b.up();
    await t.pump();
    expect(find.textContaining('%'), findsOneWidget);
    expect(find.text('100%'), findsNothing);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('every slide action is visible, none hides in a menu', (t) async {
    await _openDeck(t);
    for (final key in [
      'add-slide',
      'duplicate-slide',
      'slides-templates',
      'move-slide-earlier',
      'move-slide-later',
      'slide-background',
      'delete-slide',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    await t.tap(find.byKey(const Key('add-slide')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('move-slide-earlier')));
    await t.pumpAndSettle();
    expect(_state(t).index, 0);
  });

  testWidgets('an element can go to the back as well as to the front', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    final first = _state(t).selectedId;
    await t.tap(find.byKey(const Key('add-ellipse')));
    await t.pumpAndSettle();
    final second = _state(t).selectedId;
    expect(_state(t).slide.elements.map((e) => e.id), [first, second]);
    await t.tap(find.byKey(const Key('send-back')));
    await t.pumpAndSettle();
    expect(_state(t).slide.elements.map((e) => e.id), [second, first]);
    await t.tap(find.byKey(const Key('bring-front')));
    await t.pumpAndSettle();
    expect(_state(t).slide.elements.map((e) => e.id), [first, second]);
  });

  testWidgets('a zoomed slide still selects and edits the element tapped', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    final before = _state(t).selected!;
    await t.tap(find.byKey(const Key('zoom-in')));
    await t.pumpAndSettle();
    // Deselect by tapping where the shape is no longer (corner of the view).
    await t.tapAt(t.getTopLeft(find.byKey(const Key('slide-surface'))) + const Offset(4, 4));
    await t.pumpAndSettle();
    expect(_state(t).selectedId, isNull);
    // The shape stays where it was in slide coordinates.
    expect(_state(t).slide.elements.single.x, before.x);
  });

  testWidgets('the first tap on a fresh slide selects, with no zoom needed', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    final e = _state(t).selected!;
    final origin = _pageOrigin(t);
    final scale = _pageScale(t);
    Offset at(double x, double y) => origin + Offset(x * scale, y * scale);
    await t.tapAt(at(5, 5)); // empty corner of the slide
    await t.pumpAndSettle();
    expect(_state(t).selectedId, isNull);
    await t.tapAt(at(e.x + e.w / 2, e.y + e.h / 2));
    await t.pumpAndSettle();
    expect(_state(t).selectedId, e.id);
  });

  testWidgets('selecting something does not move the slide', (t) async {
    await _openDeck(t);
    final before = _pageOrigin(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    expect(_state(t).selectedId, isNotNull);
    expect(_pageOrigin(t), before);
  });

  testWidgets('a shape gets an outline and can be turned', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('outline')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('outline-dialog')), findsOneWidget);
    await t.tap(find.byKey(const Key('outline-width-8')));
    await t.pumpAndSettle();
    expect(_state(t).selected!.strokeWidth, 8);
    await t.tap(find.byKey(const Key('outline-width-0')));
    await t.pumpAndSettle();
    expect(_state(t).selected!.strokeWidth, 0);
    await t.tap(find.byKey(const Key('outline-color-4294967295')));
    await t.pumpAndSettle();
    expect(_state(t).selected!.stroke, 0xFFFFFFFF);
    expect(_state(t).selected!.strokeWidth, 2); // a color brings a missing outline back
    await t.tap(find.byKey(const Key('outline-close')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('outline-dialog')), findsNothing);

    await t.tap(find.byKey(const Key('rotate-90')));
    await t.pumpAndSettle();
    expect(_state(t).selected!.rotation, 90);
    await t.tap(find.byKey(const Key('rotate-90')));
    await t.tap(find.byKey(const Key('rotate-90')));
    await t.tap(find.byKey(const Key('rotate-90')));
    await t.pumpAndSettle();
    expect(_state(t).selected!.rotation, 0);
  });

  testWidgets('dragging the rotate handle turns the shape', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-rectangle')));
    await t.pumpAndSettle();
    final e = _state(t).selected!;
    final origin = _pageOrigin(t);
    final scale = _pageScale(t);
    Offset at(double x, double y) => origin + Offset(x * scale, y * scale);
    final c = e.center;
    // The handle is 40 px above the top edge.
    final handle = at(c.x, e.y) - const Offset(0, slideRotateOffsetPx);
    final g = await t.startGesture(handle);
    await g.moveBy(const Offset(10, 0));
    await g.moveTo(at(c.x + 200, c.y)); // pointer to the right of the center
    await g.up();
    await t.pumpAndSettle();
    expect(_state(t).selected!.rotation, 90);
  });

  testWidgets('closing the keyboard ends the edit and the options return', (t) async {
    await _openDeck(t);
    await t.tap(find.byKey(const Key('add-text')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Tema');
    expect(find.byKey(const Key('add-slide')), findsNothing); // strip hidden while typing

    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(t.view.resetViewInsets);
    await t.pump();
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pump();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('canvas-inline-editor')), findsNothing);
    expect(find.byKey(const Key('add-slide')), findsOneWidget);
    expect(find.byKey(const Key('add-text')), findsOneWidget);
    expect(_state(t).selected!.text, 'Tema');
  });
}
