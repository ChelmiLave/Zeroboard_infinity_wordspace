import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/app/app.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_range.dart';
import 'package:zeroboard/features/docs/presentation/docs_editor_notifier.dart';
import 'package:zeroboard/features/docs/presentation/docs_providers.dart';
import 'package:zeroboard/features/docs/presentation/export/docs_exporter.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

import '../support/fakes.dart';

Future<FakeDocsRepository> _openDoc(
  WidgetTester t, {
  FakeDocsRepository? repo,
  FakeDocsExportService? exporter,
  FakeImagePickerGateway? picker,
  FakeAssetRepository? assets,
}) async {
  t.view.physicalSize = const Size(400, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final projects = FakeProjectRepository(FakeClock(), SequentialIds());
  await projects.create(title: 'Ensayo', type: ProjectType.document);
  final docs = repo ?? FakeDocsRepository();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          const AppSettings(language: LanguagePreference.en),
        ),
        projectRepositoryProvider.overrideWithValue(projects),
        docsRepositoryProvider.overrideWithValue(docs),
        if (exporter != null) docsExportServiceProvider.overrideWithValue(exporter),
        if (picker != null) imagePickerGatewayProvider.overrideWithValue(picker),
        if (assets != null) assetRepositoryProvider.overrideWithValue(assets),
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
      ],
      child: const ZeroBoardApp(),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text('Ensayo'));
  await t.pumpAndSettle();
  return docs;
}

DocsEditorState _state(WidgetTester t) {
  final c = ProviderScope.containerOf(t.element(find.byKey(const Key('doc-page'))));
  return c.read(docsEditorProvider('id-1')).requireValue;
}

Finder _firstField(WidgetTester t) =>
    find.byKey(Key('doc-field-${_state(t).doc.blocks.first.id}'));

Future<void> _tapBar(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a long press on the sheet starts a selection', (t) async {
    await _openDoc(t);
    await t.tap(_firstField(t));
    await t.pumpAndSettle();
    await t.enterText(_firstField(t), 'Hola mundo');
    await t.pumpAndSettle();
    final g = await t.startGesture(t.getCenter(_firstField(t)));
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    await g.up();
    await t.pumpAndSettle();
    expect(_state(t).range, isNotNull);
    expect(find.byKey(const Key('doc-select-layer')), findsOneWidget);
  });

  testWidgets('the settings sheet has a close button', (t) async {
    await _openDoc(t);
    await t.tap(_firstField(t));
    await t.pumpAndSettle();
    final header = find.byKey(const Key('doc-header-0'));
    await t.tap(header);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('doc-settings-sheet')), findsNothing, reason: 'one tap is not enough');
    await t.tap(header);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('doc-settings-sheet')), findsOneWidget);
    await t.tap(find.byKey(const Key('doc-settings-close')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('doc-settings-sheet')), findsNothing);
  });

  testWidgets('a document project opens the editor, not the placeholder', (t) async {
    await _openDoc(t);
    expect(find.byKey(const Key('doc-page')), findsOneWidget);
    expect(find.byKey(const Key('format-bar')), findsOneWidget);
    expect(find.text('Start writing…'), findsOneWidget);
    expect(find.textContaining('coming'), findsNothing);
  });

  testWidgets('typing is saved by itself', (t) async {
    final repo = await _openDoc(t);
    await t.enterText(_firstField(t), 'Hola mundo');
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(repo.docs['id-1']!.blocks.first.text, 'Hola mundo');
    expect(find.byKey(const Key('save-status')), findsOneWidget);
  });

  testWidgets('a pasted text with several lines becomes several paragraphs', (t) async {
    await _openDoc(t);
    await t.enterText(_firstField(t), 'uno\ndos\ntres');
    await t.pumpAndSettle();
    expect(_state(t).doc.blocks.map((b) => b.text), ['uno', 'dos', 'tres']);
  });

  testWidgets('the block type unfolds in the bar and applies to the block', (t) async {
    await _openDoc(t);
    await t.tap(_firstField(t));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('doc-kind-heading1')), findsNothing);
    await _tapBar(t, 'doc-kind');
    await _tapBar(t, 'doc-kind-heading1');
    expect(_state(t).doc.blocks.first.kind, DocBlockKind.heading1);
    // Folded again after the choice.
    expect(find.byKey(const Key('doc-kind-heading1')), findsNothing);
  });

  testWidgets('a list style applies to the block and shows its marker', (t) async {
    await _openDoc(t);
    await t.tap(_firstField(t));
    await t.pumpAndSettle();
    await _tapBar(t, 'fmt-list');
    await _tapBar(t, 'fmt-list-numbered');
    final b = _state(t).doc.blocks.first;
    expect(b.list, CanvasListStyle.numbered);
    expect(find.byKey(Key('doc-marker-${b.id}')), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
  });

  testWidgets('undo reverts the last edit', (t) async {
    await _openDoc(t);
    await t.tap(_firstField(t));
    await t.pumpAndSettle();
    await _tapBar(t, 'doc-kind');
    await _tapBar(t, 'doc-kind-quote');
    expect(_state(t).doc.blocks.first.kind, DocBlockKind.quote);
    await t.tap(find.byTooltip('Undo'));
    await t.pumpAndSettle();
    expect(_state(t).doc.blocks.first.kind, DocBlockKind.paragraph);
  });

  testWidgets('add image imports the picked file as an image block', (t) async {
    final assets = FakeAssetRepository();
    await _openDoc(t, picker: FakeImagePickerGateway('/tmp/foto.png'), assets: assets);
    await t.tap(_firstField(t));
    await t.pumpAndSettle();
    await _tapBar(t, 'doc-insert');
    await _tapBar(t, 'doc-insert-image');
    expect(assets.imported, ['/tmp/foto.png']);
    final blocks = _state(t).doc.blocks;
    // The picture goes after the block in focus, with a paragraph to keep typing in.
    expect(blocks.map((b) => b.isImage), [false, true, false]);
    expect(blocks[1].assetId, 'asset-1');
  });

  testWidgets('cancelling the image picker adds nothing', (t) async {
    final assets = FakeAssetRepository();
    await _openDoc(t, picker: FakeImagePickerGateway(), assets: assets);
    await t.tap(_firstField(t));
    await t.pumpAndSettle();
    await _tapBar(t, 'doc-insert');
    await _tapBar(t, 'doc-insert-image');
    expect(assets.imported, isEmpty);
    expect(_state(t).doc.blocks.where((b) => b.isImage), isEmpty);
  });

  testWidgets('selection across paragraphs: drag, format, copy and delete', (t) async {
    await _openDoc(t);
    await t.enterText(_firstField(t), 'Hola mundo\nAdios amigos');
    await t.pumpAndSettle();
    expect(_state(t).doc.blocks, hasLength(2));
    final firstId = _state(t).doc.blocks.first.id;
    final secondId = _state(t).doc.blocks.last.id;

    await _tapBar(t, 'doc-select');
    expect(find.byKey(const Key('doc-select-layer')), findsOneWidget);
    expect(find.byKey(const Key('doc-range-done')), findsOneWidget);
    expect(find.byKey(const Key('doc-select-hint')), findsOneWidget);
    // The paragraph that had the focus is selected.
    expect(rangeText(_state(t).doc.blocks, _state(t).range!), 'Hola mundo');

    // Press and hold on the first paragraph, drag down into the second.
    final first = t.getTopLeft(find.byKey(Key('doc-text-$firstId')));
    final second = t.getTopLeft(find.byKey(Key('doc-text-$secondId')));
    final gesture = await t.startGesture(first + const Offset(2, 4));
    await t.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(second + const Offset(400, 4));
    await t.pump();
    await gesture.up();
    await t.pumpAndSettle();
    expect(rangeText(_state(t).doc.blocks, _state(t).range!), 'Hola mundo\nAdios amigos');

    await _tapBar(t, 'fmt-bold');
    expect(rangeAttrOn(_state(t).doc.blocks, _state(t).range!, TextAttr.bold), isTrue);

    await _tapBar(t, 'doc-range-delete');
    expect(_state(t).range, isNull);
    expect(_state(t).doc.blocks, hasLength(1));
    expect(_state(t).doc.blocks.single.text, '');
  });

  testWidgets('selecting all and tapping a paragraph goes back to typing there', (t) async {
    await _openDoc(t);
    await t.enterText(_firstField(t), 'Uno\nDos');
    await t.pumpAndSettle();
    await _tapBar(t, 'doc-select');
    await _tapBar(t, 'doc-range-all');
    expect(rangeText(_state(t).doc.blocks, _state(t).range!), 'Uno\nDos');
    await _tapBar(t, 'doc-range-done');
    expect(_state(t).range, isNull);
    expect(find.byKey(const Key('doc-select-layer')), findsNothing);
    expect(_firstField(t), findsOneWidget);
  });

  testWidgets('the table of contents numbers its entries by page', (t) async {
    final repo = FakeDocsRepository()
      ..docs['id-1'] = const DocDocument(blocks: [
        DocBlock(id: 'h', kind: DocBlockKind.heading1, text: 'Intro'),
        DocBlock(id: 'k', kind: DocBlockKind.toc, text: 'Index'),
        DocBlock(id: 'b', kind: DocBlockKind.pageBreak),
        DocBlock(id: 'h2', kind: DocBlockKind.heading2, text: 'Second'),
        DocBlock(id: 'p'),
      ]);
    await _openDoc(t, repo: repo);
    expect(t.widget<Text>(find.byKey(const Key('doc-toc-page-0'))).data, '1');
    expect(t.widget<Text>(find.byKey(const Key('doc-toc-page-3'))).data, '2');
  });

  testWidgets('export: pick DOCX, run, get the file', (t) async {
    final exporter = FakeDocsExportService();
    await _openDoc(t, exporter: exporter);
    await t.enterText(_firstField(t), 'Texto');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Export'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('export-sheet')), findsOneWidget);
    expect(find.textContaining('A4 pages'), findsOneWidget); // PDF note first
    await t.tap(find.text('DOCX'));
    await t.pumpAndSettle();
    expect(find.textContaining('editable in Word'), findsOneWidget);
    await t.tap(find.byKey(const Key('export-run')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('export-result')), findsOneWidget);
    expect(exporter.jobs.single.format, DocExportFormat.docx);
    expect(exporter.jobs.single.title, 'Ensayo');
    expect(plainText(exporter.jobs.single.doc), 'Texto');
  });

  testWidgets('export failure shows the reason and can be retried', (t) async {
    final exporter = FakeDocsExportService()..failWith = const ExportFailure('export_no_space');
    await _openDoc(t, exporter: exporter);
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

  testWidgets('unreadable content shows an error and can be retried', (t) async {
    final repo = FakeDocsRepository()..failLoad = StorageFailure(Exception('x'));
    await _openDoc(t, repo: repo);
    expect(find.byKey(const Key('doc-page')), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    repo.failLoad = null;
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('doc-page')), findsOneWidget);
  });
}
