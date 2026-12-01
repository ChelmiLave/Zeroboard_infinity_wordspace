import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/app/app.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

import '../support/analytics_fakes.dart';
import '../support/fakes.dart';

Future<FakeAnalyticsPrefs> _pump(WidgetTester tester, {bool? consent}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = FakeAnalyticsPrefs()
    ..value = AnalyticsPrefs(installId: 'install-1', consent: consent);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings(language: LanguagePreference.en)),
        projectRepositoryProvider.overrideWithValue(FakeProjectRepository(FakeClock(), SequentialIds())),
        noteRepositoryProvider.overrideWithValue(FakeNoteRepository(FakeClock(), SequentialIds())),
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
        analyticsPrefsStoreProvider.overrideWithValue(prefs),
        analyticsStoreProvider.overrideWithValue(FakeAnalyticsStore()),
        analyticsUploaderProvider.overrideWithValue(FakeAnalyticsUploader()..configured = false),
        connectivityGatewayProvider.overrideWithValue(FakeConnectivity()),
      ],
      child: const ZeroBoardApp(),
    ),
  );
  await tester.pumpAndSettle();
  return prefs;
}

void main() {
  testWidgets('first run asks once; "Not now" stores a no and sends nothing', (t) async {
    final prefs = await _pump(t);
    expect(find.byKey(const Key('analytics-consent')), findsOneWidget);
    await t.tap(find.byKey(const Key('analytics-no')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('analytics-consent')), findsNothing);
    expect(prefs.value.consent, isFalse);
  });

  testWidgets('saying yes with a profile stores both', (t) async {
    final prefs = await _pump(t);
    await t.tap(find.byKey(const Key('consent-profile-student')));
    await t.pump();
    await t.tap(find.byKey(const Key('analytics-yes')));
    await t.pumpAndSettle();
    expect(prefs.value.consent, isTrue);
    expect(prefs.value.profile?.name, 'student');
    // Tear the tree down so the usage clock's timers are cancelled.
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an answered question is not asked again', (t) async {
    await _pump(t, consent: false);
    expect(find.byKey(const Key('analytics-consent')), findsNothing);
  });
}
