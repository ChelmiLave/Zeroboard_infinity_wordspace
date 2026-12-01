import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/app/app.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/features/notes/domain/note.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

import '../support/fakes.dart';

Future<FakeNoteRepository> _pumpNotes(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final clock = FakeClock();
  final notes = FakeNoteRepository(clock, SequentialIds());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          const AppSettings(language: LanguagePreference.en),
        ),
        projectRepositoryProvider
            .overrideWithValue(FakeProjectRepository(clock, SequentialIds())),
        noteRepositoryProvider.overrideWithValue(notes),
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
      ],
      child: const ZeroBoardApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Notes').last);
  await tester.pumpAndSettle();
  return notes;
}

void main() {
  testWidgets('empty notes state, then create and autosave a note', (t) async {
    final repo = await _pumpNotes(t);
    expect(find.text('No notes yet'), findsOneWidget);

    await t.tap(find.text('New note'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('note-title')), 'Fotosíntesis');
    await t.enterText(find.byKey(const Key('note-content')), 'Luz y clorofila');
    await t.pump(const Duration(seconds: 1)); // debounce elapsed -> autosaved
    await t.pumpAndSettle();

    expect(repo.all.single.draft.title, 'Fotosíntesis');
    expect(repo.all.single.draft.content, 'Luz y clorofila');

    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Fotosíntesis'), findsOneWidget);
  });

  testWidgets('leaving the editor with a pending edit still saves it',
      (t) async {
    final repo = await _pumpNotes(t);
    await t.tap(find.text('New note'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('note-title')), 'Rápida');
    await t.pageBack(); // before the debounce fires
    await t.pumpAndSettle();
    expect(repo.all.single.draft.title, 'Rápida');
  });

  testWidgets('a note left blank is discarded when the editor closes',
      (t) async {
    final repo = await _pumpNotes(t);
    await t.tap(find.text('New note'));
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    expect(repo.all.single.deletedAt, isNotNull);
    expect(find.text('No notes yet'), findsOneWidget);
  });

  testWidgets('search filters the list and shows the no-results state',
      (t) async {
    final repo = await _pumpNotes(t);
    await repo.create(const NoteDraft(title: 'Mates'));
    await repo.create(const NoteDraft(title: 'Historia'));
    await t.pumpAndSettle();
    expect(find.text('Mates'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'hist');
    await t.pumpAndSettle();
    expect(find.text('Mates'), findsNothing);
    expect(find.text('Historia'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No notes found'), findsOneWidget);
  });
}
