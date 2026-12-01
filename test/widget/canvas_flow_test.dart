import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/app/app.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_notifier.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/notes/domain/note.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

import '../support/fakes.dart';

Future<({FakeCanvasRepository canvas, FakeNoteRepository notes, String projectId})>
    _openCanvas(
  WidgetTester t, {
  Size size = const Size(400, 800),
  FakeImagePickerGateway? picker,
  FakeAssetRepository? assets,
  void Function(FakeNoteRepository notes)? seedNotes,
  CanvasDocument? initialDoc,
  FakeCanvasExportService? exporter,
  FakeExportShareGateway? share,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final clock = FakeClock();
  final ids = SequentialIds();
  final projects = FakeProjectRepository(clock, ids);
  await projects.create(title: 'Mapa de ideas', type: ProjectType.canvas);
  final canvas = FakeCanvasRepository();
  if (initialDoc != null) canvas.docs['id-1'] = initialDoc;
  final notes = FakeNoteRepository(clock, ids);
  seedNotes?.call(notes);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          const AppSettings(language: LanguagePreference.en),
        ),
        projectRepositoryProvider.overrideWithValue(projects),
        noteRepositoryProvider.overrideWithValue(notes),
        if (picker != null) imagePickerGatewayProvider.overrideWithValue(picker),
        if (assets != null) assetRepositoryProvider.overrideWithValue(assets),
        canvasRepositoryProvider.overrideWithValue(canvas),
        if (exporter != null) canvasExportServiceProvider.overrideWithValue(exporter),
        if (share != null) exportShareGatewayProvider.overrideWithValue(share),
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
      ],
      child: const ZeroBoardApp(),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text('Mapa de ideas'));
  await t.pumpAndSettle();
  return (canvas: canvas, notes: notes, projectId: 'id-1');
}

/// Taps a toolbar tool; the tool row scrolls on narrow screens.
Future<void> _tapTool(WidgetTester t, String tooltip) async {
  await t.ensureVisible(find.byTooltip(tooltip));
  await t.pumpAndSettle();
  await t.tap(find.byTooltip(tooltip));
  await t.pumpAndSettle();
}

/// Opens the Shapes menu and picks [label].
Future<void> _pickShape(WidgetTester t, String label) async {
  await t.ensureVisible(find.byTooltip('Shapes'));
  await t.pumpAndSettle();
  await t.tap(find.byTooltip('Shapes'));
  await t.pumpAndSettle();
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('opens the canvas editor with its hint and tools', (t) async {
    await _openCanvas(t);
    expect(find.byKey(const Key('canvas-surface')), findsOneWidget);
    expect(find.text('Pick a tool, then tap or drag on the canvas.'), findsOneWidget);
    expect(find.byTooltip('Shapes'), findsOneWidget);
    expect(find.byTooltip('Undo'), findsOneWidget);
  });

  testWidgets('drag with the rectangle tool draws and autosaves; undo reverts',
      (t) async {
    final env = await _openCanvas(t);
    await _pickShape(t, 'Rectangle');

    await t.dragFrom(const Offset(100, 250), const Offset(150, 100));
    await t.pump(const Duration(seconds: 2)); // debounce -> autosave
    await t.pumpAndSettle();

    final saved = env.canvas.docs[env.projectId]!;
    expect(saved.elements, hasLength(1));
    expect(saved.elements.single.kind, ElementKind.rectangle);
    expect(saved.elements.single.w, greaterThan(100));

    await t.tap(find.byTooltip('Undo'));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(env.canvas.docs[env.projectId]!.elements, isEmpty);

    await t.tap(find.byTooltip('Redo'));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(env.canvas.docs[env.projectId]!.elements, hasLength(1));
  });

  testWidgets('tapping with a shape tool places a default shape', (t) async {
    final env = await _openCanvas(t);
    await _pickShape(t, 'Ellipse');
    await t.tapAt(const Offset(200, 300));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.kind, ElementKind.ellipse);
    expect(e.w, 120);
  });

  testWidgets('leaving the editor right after an edit still saves it',
      (t) async {
    final env = await _openCanvas(t);
    await _pickShape(t, 'Rectangle');
    await t.tapAt(const Offset(200, 300));
    await t.pump(); // before the debounce fires
    await t.pageBack();
    await t.pumpAndSettle();
    expect(env.canvas.docs[env.projectId]!.elements, hasLength(1));
  });

  testWidgets('tablet shows the style panel docked beside the canvas',
      (t) async {
    await _openCanvas(t, size: const Size(1100, 800));
    // Nothing selected: the panel does not take room from the canvas.
    expect(find.byKey(const Key('style-panel')), findsNothing);
    await _pickShape(t, 'Rectangle');
    await t.tapAt(const Offset(300, 300));
    await t.pumpAndSettle();
    expect(find.text('Style'), findsOneWidget);
    expect(find.text('Fill'), findsOneWidget);
  });

  testWidgets('landscape: tools on a right rail, no overflow, panel only on selection',
      (t) async {
    await _openCanvas(t, size: const Size(900, 400));
    expect(find.byKey(const Key('side-rail')), findsOneWidget);
    expect(find.byKey(const Key('style-panel')), findsNothing);
    expect(find.byKey(const Key('quick-actions')), findsNothing);
    expect(t.takeException(), isNull);
    await _pickShape(t, 'Rectangle');
    await t.tapAt(const Offset(300, 200));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('quick-actions')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Insert > Sticky note places a sticky with the typed text', (t) async {
    final env = await _openCanvas(t);
    await t.tap(find.byTooltip('Insert'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sticky note'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Repasar tema 3');
    await t.tapAt(const Offset(30, 120)); // outside: commits
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();

    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.kind, ElementKind.sticky);
    expect(e.text, 'Repasar tema 3');
  });

  testWidgets('Insert > Note from Notes references the chosen note', (t) async {
    final env = await _openCanvas(
      t,
      seedNotes: (n) => unawaited(n.create(const NoteDraft(title: 'Biología', content: 'Células'))),
    );
    await t.tap(find.byTooltip('Insert'));
    await t.pumpAndSettle();
    await t.tap(find.text('Note from Notes'));
    await t.pumpAndSettle();
    expect(find.text('Choose a note'), findsOneWidget);
    await t.tap(find.text('Biología'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();

    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.kind, ElementKind.noteRef);
    expect(e.noteId, env.notes.all.single.id);
  });

  testWidgets('a reference to a missing note renders without crashing', (t) async {
    await _openCanvas(
      t,
      initialDoc: const CanvasDocument(elements: [
        CanvasElement(
          id: 'n', kind: ElementKind.noteRef, x: -100, y: -60, w: 220, h: 140, noteId: 'gone',
        ),
      ]),
    );
    expect(find.byKey(const Key('canvas-surface')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Insert > Image imports the picked file and places an image', (t) async {
    final assets = FakeAssetRepository();
    final env = await _openCanvas(
      t,
      picker: FakeImagePickerGateway('/tmp/foto.png'),
      assets: assets,
    );
    await t.tap(find.byTooltip('Insert'));
    await t.pumpAndSettle();
    await t.tap(find.text('Image'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();

    expect(assets.imported, ['/tmp/foto.png']);
    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.kind, ElementKind.image);
    expect(e.assetId, 'asset-1');
  });

  testWidgets('cancelling the image picker places nothing', (t) async {
    final assets = FakeAssetRepository();
    final env = await _openCanvas(t, picker: FakeImagePickerGateway(), assets: assets);
    await t.tap(find.byTooltip('Insert'));
    await t.pumpAndSettle();
    await t.tap(find.text('Image'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
    expect(assets.imported, isEmpty);
    expect(env.canvas.docs[env.projectId]?.elements ?? const [], isEmpty);
  });

  Future<void> drawStroke(WidgetTester t, Offset from) async {
    final g = await t.startGesture(from);
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(10, 6));
    }
    await g.up();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
  }

  testWidgets('pencil draws a freehand stroke; undo removes it', (t) async {
    final env = await _openCanvas(t);
    await _tapTool(t, 'Pencil');
    await drawStroke(t, const Offset(100, 200));

    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.kind, ElementKind.pen);
    expect(e.arrowHead, isFalse);
    expect(e.points.length, greaterThanOrEqualTo(4));

    await t.tap(find.byTooltip('Undo'));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(env.canvas.docs[env.projectId]!.elements, isEmpty);
  });

  testWidgets('free arrow draws a stroke that ends in an arrow head', (t) async {
    final env = await _openCanvas(t);
    await _pickShape(t, 'Free arrow');
    await drawStroke(t, const Offset(100, 200));
    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.kind, ElementKind.pen);
    expect(e.arrowHead, isTrue);
  });

  testWidgets('select several, group, then one tap selects the whole group', (t) async {
    final env = await _openCanvas(t);
    for (final x in [100.0, 300.0]) {
      await _pickShape(t, 'Rectangle');
      await t.tapAt(Offset(x, 200));
      await t.pumpAndSettle();
    }
    await _tapTool(t, 'Select several');
    await t.tapAt(const Offset(100, 200)); // adds the first one to the selection
    await t.pumpAndSettle();

    expect(find.byKey(const Key('quick-actions')), findsOneWidget);
    await t.tap(find.byTooltip('Group'));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();

    final els = env.canvas.docs[env.projectId]!.elements;
    expect(els, hasLength(2));
    expect(els[0].groupId, isNotNull);
    expect(els[0].groupId, els[1].groupId);

    // Deselect by tapping empty canvas (the sheet closes), then tap one member.
    await _tapTool(t, 'Select');
    await t.tapAt(const Offset(200, 120));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('style-sheet')), findsNothing);
    await t.tapAt(const Offset(300, 200));
    await t.pumpAndSettle();
    expect(find.byTooltip('Ungroup'), findsOneWidget);
  });

  testWidgets('the style sheet keeps the size the user set and scrolls inside', (t) async {
    await _openCanvas(t);
    await _pickShape(t, 'Rectangle');
    await t.tapAt(const Offset(200, 200));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Style'));
    await t.pumpAndSettle();

    final sheet = find.byKey(const Key('style-sheet'));
    final handle = find.byKey(const Key('style-sheet-handle'));
    final initial = t.getSize(sheet).height;

    await t.drag(handle, const Offset(0, 160));
    await t.pumpAndSettle();
    final smaller = t.getSize(sheet).height;
    expect(smaller, lessThan(initial));

    // Scrolling the content must not change the sheet height.
    await t.drag(find.byKey(const Key('style-panel')), const Offset(0, -200));
    await t.pumpAndSettle();
    expect(t.getSize(sheet).height, smaller);

    await t.drag(handle, const Offset(0, -500));
    await t.pumpAndSettle();
    expect(t.getSize(sheet).height, greaterThan(smaller));
  });

  testWidgets('dragging the style sheet very low closes it', (t) async {
    await _openCanvas(t);
    await _pickShape(t, 'Rectangle');
    await t.tapAt(const Offset(200, 200));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Style'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('style-sheet')), findsOneWidget);

    await t.drag(find.byKey(const Key('style-sheet-handle')), const Offset(0, 600));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('style-sheet')), findsNothing);
  });

  testWidgets('text tool: tap, type on the canvas, tap outside to commit', (t) async {
    final env = await _openCanvas(t);
    await _tapTool(t, 'Text');
    await t.tapAt(const Offset(150, 300));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Hola');
    await t.tapAt(const Offset(300, 450));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.kind, ElementKind.text);
    expect(e.text, 'Hola');
  });

  testWidgets('a blank text placement stores nothing', (t) async {
    final env = await _openCanvas(t);
    await _tapTool(t, 'Text');
    await t.tapAt(const Offset(150, 300));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(300, 450));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
    expect(env.canvas.docs[env.projectId]?.elements ?? const [], isEmpty);
  });

  testWidgets('double tap on a shape edits its label in place', (t) async {
    final env = await _openCanvas(t);
    await _pickShape(t, 'Diamond (decision)');
    await t.tapAt(const Offset(200, 300));
    await t.pumpAndSettle();
    await _tapTool(t, 'Select');
    await t.tapAt(const Offset(200, 300));
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(const Offset(200, 300));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('canvas-inline-editor')), findsOneWidget);
    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Sí o no');
    await t.tapAt(const Offset(60, 650));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.kind, ElementKind.diamond);
    expect(e.text, 'Sí o no');
  });

  testWidgets('quick actions duplicate, copy/paste and delete the selection', (t) async {
    final env = await _openCanvas(t);
    await _pickShape(t, 'Rectangle');
    await t.tapAt(const Offset(200, 300));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('quick-actions')), findsOneWidget);

    await t.tap(find.byTooltip('Duplicate'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Copy'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Paste'));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(env.canvas.docs[env.projectId]!.elements, hasLength(3));

    await t.tap(find.byTooltip('Delete selection'));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(env.canvas.docs[env.projectId]!.elements, hasLength(2));
  });

  group('stylus (S Pen)', () {
    Future<void> strokeWith(
      WidgetTester t,
      Offset from, {
      PointerDeviceKind kind = PointerDeviceKind.touch,
      int buttons = kPrimaryButton,
    }) async {
      final g = await t.startGesture(from, kind: kind, buttons: buttons);
      for (var i = 0; i < 12; i++) {
        await g.moveBy(Offset(12, i.isEven ? 6 : -6));
        await t.pump(const Duration(milliseconds: 8));
      }
      await g.up();
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
    }

    Future<void> letPalmWindowPass(WidgetTester t) =>
        t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1100)));

    testWidgets('the stylus draws; afterwards a finger pans instead of drawing', (t) async {
      final env = await _openCanvas(t);
      await _tapTool(t, 'Pencil');
      await strokeWith(t, const Offset(60, 200), kind: PointerDeviceKind.stylus);
      expect(env.canvas.docs[env.projectId]!.elements, hasLength(1));

      await letPalmWindowPass(t);
      await strokeWith(t, const Offset(60, 400)); // finger
      expect(env.canvas.docs[env.projectId]!.elements, hasLength(1));
    });

    testWidgets('"Finger draws" lets a finger draw again', (t) async {
      final env = await _openCanvas(t);
      await _tapTool(t, 'Pencil');
      await strokeWith(t, const Offset(60, 200), kind: PointerDeviceKind.stylus);
      await letPalmWindowPass(t);
      await _tapTool(t, 'Finger draws');
      await strokeWith(t, const Offset(60, 400));
      expect(env.canvas.docs[env.projectId]!.elements, hasLength(2));
    });

    testWidgets('a palm resting while the stylus writes is ignored', (t) async {
      final env = await _openCanvas(t);
      await _tapTool(t, 'Pencil');
      await strokeWith(t, const Offset(60, 150), kind: PointerDeviceKind.stylus);

      final pen = await t.startGesture(const Offset(60, 300), kind: PointerDeviceKind.stylus);
      await pen.moveBy(const Offset(20, 5));
      final palm = await t.startGesture(const Offset(250, 600));
      await palm.moveBy(const Offset(40, 40));
      for (var i = 0; i < 10; i++) {
        await pen.moveBy(Offset(12, i.isEven ? 6 : -6));
        await t.pump(const Duration(milliseconds: 8));
      }
      await palm.up();
      await pen.up();
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();

      final els = env.canvas.docs[env.projectId]!.elements;
      expect(els, hasLength(2)); // the first stroke and this one, not cancelled
      expect(els.last.points.length, greaterThanOrEqualTo(4));
    });

    testWidgets('holding the pen button pans the canvas instead of drawing', (t) async {
      final env = await _openCanvas(t);
      await _tapTool(t, 'Pencil');
      await strokeWith(
        t,
        const Offset(60, 300),
        kind: PointerDeviceKind.stylus,
        buttons: kPrimaryButton | kPrimaryStylusButton,
      );
      expect(env.canvas.docs[env.projectId]?.elements ?? const [], isEmpty);
    });
  });

  group('selection and movement', () {
    ProviderContainer containerOf(WidgetTester t) =>
        ProviderScope.containerOf(t.element(find.byKey(const Key('canvas-surface'))));

    Offset screenOf(WidgetTester t, CanvasDocument doc, double wx, double wy) {
      final origin = t.getTopLeft(find.byKey(const Key('canvas-surface')));
      final q = doc.viewport.toScreen(Point2(wx, wy));
      return origin + Offset(q.x, q.y);
    }

    testWidgets('dragging a corner of a multi-selection scales all its elements', (t) async {
      final env = await _openCanvas(t);
      for (final y in [250.0, 450.0]) {
        await _pickShape(t, 'Rectangle');
        await t.tapAt(Offset(200, y));
        await t.pumpAndSettle();
      }
      final container = containerOf(t);
      final provider = canvasEditorProvider(env.projectId);
      container.read(provider.notifier)
        ..setTool(CanvasTool.select)
        ..selectAll();
      await t.pumpAndSettle();

      final before = container.read(provider).value!.doc;
      final ids = {for (final e in before.elements) e.id};
      final box = selectionBounds(before.elements, ids)!.inflate(4 / before.viewport.scale);
      final g = await t.startGesture(screenOf(t, before, box.right, box.bottom));
      await g.moveBy(const Offset(40, 40));
      await g.moveBy(const Offset(80, 80));
      await g.up();
      await t.pumpAndSettle();

      final after = container.read(provider).value!.doc.elements;
      expect(after, hasLength(2));
      expect(after[0].w, greaterThan(before.elements[0].w));
      expect(
        after[0].w / before.elements[0].w,
        closeTo(after[0].h / before.elements[0].h, 1e-6),
      );
      expect(after[1].y, greaterThan(before.elements[1].y));
    });

    testWidgets('an unselected element is not moved by a drag; a selected one is', (t) async {
      final env = await _openCanvas(t);
      await _pickShape(t, 'Rectangle');
      await t.tapAt(const Offset(200, 300));
      await t.pumpAndSettle();
      final container = containerOf(t);
      final provider = canvasEditorProvider(env.projectId);
      container.read(provider.notifier)
        ..setTool(CanvasTool.select)
        ..select(null);
      await t.pumpAndSettle();

      final doc = container.read(provider).value!.doc;
      final e = doc.elements.single;
      final center = screenOf(t, doc, e.x + e.w / 2, e.y + e.h / 2);

      await t.dragFrom(center, const Offset(60, 0)); // unselected: pans the canvas
      await t.pumpAndSettle();
      final afterPan = container.read(provider).value!.doc;
      expect(afterPan.elements.single.x, e.x);
      expect(afterPan.viewport.dx, isNot(doc.viewport.dx));

      final c2 = screenOf(t, afterPan, e.x + e.w / 2, e.y + e.h / 2);
      await t.tapAt(c2); // select it
      await t.pumpAndSettle();
      await t.dragFrom(c2, const Offset(60, 0)); // now it moves
      await t.pumpAndSettle();
      expect(container.read(provider).value!.doc.elements.single.x, greaterThan(e.x + 40));
    });

    testWidgets('a drag on the selected element moves it even if another is in front', (t) async {
      final env = await _openCanvas(t);
      for (final dx in [200.0, 230.0]) {
        await _pickShape(t, 'Rectangle');
        await t.tapAt(Offset(dx, 300));
        await t.pumpAndSettle();
      }
      final container = containerOf(t);
      final provider = canvasEditorProvider(env.projectId);
      final doc = container.read(provider).value!.doc;
      final back = doc.elements.first;
      container.read(provider.notifier)
        ..setTool(CanvasTool.select)
        ..select(back.id);
      await t.pumpAndSettle();
      // A point of the back element's area that the front one also covers.
      final p = screenOf(t, doc, back.x + back.w - 20, back.y + back.h / 2);
      await t.dragFrom(p, const Offset(0, 50));
      await t.pumpAndSettle();
      final after = container.read(provider).value!.doc;
      expect(after.byId(back.id)!.y, greaterThan(back.y + 30));
      expect(after.elements.last.y, doc.elements.last.y); // the front one stayed
    });
  });

  group('export', () {
    testWidgets('an empty canvas cannot be exported as "whole canvas"', (t) async {
      await _openCanvas(t, exporter: FakeCanvasExportService());
      await t.tap(find.byTooltip('Export'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('export-empty')), findsOneWidget);
      final run = t.widget<FilledButton>(find.byKey(const Key('export-run')));
      expect(run.onPressed, isNull);
    });

    testWidgets('exports with the chosen options, then shares the file', (t) async {
      final exporter = FakeCanvasExportService();
      final share = FakeExportShareGateway();
      await _openCanvas(t, exporter: exporter, share: share);
      await _pickShape(t, 'Rectangle');
      await t.tapAt(const Offset(200, 300));
      await t.pumpAndSettle();

      await t.tap(find.byTooltip('Export'));
      await t.pumpAndSettle();
      await t.tap(find.text('PDF'));
      await t.pumpAndSettle();
      await t.tap(find.text('Medium'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('export-run')));
      await t.pumpAndSettle();

      expect(exporter.jobs, hasLength(1));
      expect(exporter.jobs.single.format, CanvasExportFormat.pdf);
      expect(exporter.jobs.single.quality, CanvasExportQuality.medium);
      expect(exporter.jobs.single.trim, isTrue); // fit to content is the default
      expect(exporter.jobs.single.elements, hasLength(1));
      expect(find.byKey(const Key('export-result')), findsOneWidget);

      await t.tap(find.text('Share or save'));
      await t.pumpAndSettle();
      expect(share.shared.single, endsWith('.pdf'));
    });

    testWidgets('a failed export shows the reason and can be retried', (t) async {
      final exporter = FakeCanvasExportService()..failWith = const ExportFailure('export_no_space');
      await _openCanvas(t, exporter: exporter);
      await _pickShape(t, 'Rectangle');
      await t.tapAt(const Offset(200, 300));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Export'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('export-run')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('export-error')), findsOneWidget);
      expect(find.textContaining('Not enough storage'), findsOneWidget);

      exporter.failWith = null;
      await t.tap(find.byKey(const Key('export-run')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('export-result')), findsOneWidget);
      expect(exporter.jobs, hasLength(2));
    });
  });

  testWidgets('typing shows the text format; using it keeps the edit and is saved',
      (t) async {
    final env = await _openCanvas(t);
    await _tapTool(t, 'Text');
    await t.tapAt(const Offset(150, 300));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('format-bar')), findsOneWidget);
    expect(find.byKey(const Key('quick-actions')), findsNothing);

    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Hola');
    for (final key in [
      'fmt-bold',
      'fmt-italic',
      'fmt-align',
      'fmt-align-justify',
      'fmt-list',
      'fmt-list-bullet',
    ]) {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key(key)));
      await t.pumpAndSettle();
      // Still typing: the format bar never ends the edit.
      expect(find.byKey(const Key('canvas-inline-editor')), findsOneWidget);
    }
    await t.tapAt(const Offset(300, 450));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    final e = env.canvas.docs[env.projectId]!.elements.single;
    expect(e.text, 'Hola');
    expect(e.bold, isTrue);
    expect(e.italic, isTrue);
    expect(e.textAlign, CanvasTextAlign.justify);
    expect(e.listStyle, CanvasListStyle.bullet);
  });

  testWidgets('closing the keyboard ends the edit and the style options return',
      (t) async {
    final env = await _openCanvas(t);
    await _tapTool(t, 'Text');
    await t.tapAt(const Offset(150, 300));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('canvas-inline-editor')), 'Hola');

    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(t.view.resetViewInsets);
    await t.pump();
    expect(find.byKey(const Key('canvas-inline-editor')), findsOneWidget);

    t.view.viewInsets = FakeViewPadding.zero; // the keyboard goes away
    await t.pump();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('canvas-inline-editor')), findsNothing);
    expect(find.byKey(const Key('format-bar')), findsNothing);
    expect(find.byKey(const Key('quick-actions')), findsOneWidget);
    expect(find.byTooltip('Style'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(env.canvas.docs[env.projectId]!.elements.single.text, 'Hola');
  });
}
