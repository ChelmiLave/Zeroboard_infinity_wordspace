import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/app/app.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

import '../support/fakes.dart';

Future<void> _pumpApp(
  WidgetTester tester, {
  required Size size,
  AppSettings settings = const AppSettings(language: LanguagePreference.en),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = FakeProjectRepository(FakeClock(), SequentialIds());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        projectRepositoryProvider.overrideWithValue(repo),
        noteRepositoryProvider.overrideWithValue(
          FakeNoteRepository(FakeClock(), SequentialIds()),
        ),
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
      ],
      child: const ZeroBoardApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('phone: bottom bar, empty state, create a project', (t) async {
    await _pumpApp(t, size: const Size(400, 800));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('No projects yet'), findsOneWidget);

    await t.tap(find.text('New project'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, 'Mapa de ecosistemas');
    await t.tap(find.text('Create'));
    await t.pumpAndSettle();

    expect(find.text('Mapa de ecosistemas'), findsOneWidget);
    expect(find.text('No projects yet'), findsNothing);
  });

  testWidgets('empty title shows a validation message and creates nothing',
      (t) async {
    await _pumpApp(t, size: const Size(400, 800));
    await t.tap(find.text('New project'));
    await t.pumpAndSettle();
    await t.tap(find.text('Create'));
    await t.pumpAndSettle();
    expect(find.text('Enter a title.'), findsOneWidget);
    expect(find.text('No projects yet'), findsOneWidget);
  });

  testWidgets('tablet: navigation rail replaces the bottom bar', (t) async {
    await _pumpApp(t, size: const Size(1024, 768));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('settings: switching to dark applies immediately', (t) async {
    await _pumpApp(t, size: const Size(400, 800));
    await t.tap(find.text('Settings').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    final app = t.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
  });

  testWidgets('settings: Spanish switches the UI language', (t) async {
    await _pumpApp(t, size: const Size(400, 800));
    await t.tap(find.text('Settings').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Español'));
    await t.pumpAndSettle();
    expect(find.text('Apariencia'), findsOneWidget);
  });
}
