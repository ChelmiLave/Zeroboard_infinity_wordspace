import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';
import 'package:zeroboard/features/sync/domain/sync_service.dart';
import 'package:zeroboard/features/sync/presentation/sync_notifier.dart';

import '../support/fakes.dart';
import 'sync_test.dart' show FakeLocal, FakeRemote;

void main() {
  late FakeRemote remote;
  late FakeProjectRepository projects;
  late ProviderContainer container;

  Future<void> setUpApp(WidgetTester tester, {bool signedIn = true, bool autoSync = true}) async {
    remote = FakeRemote();
    final clock = FakeClock(DateTime.utc(2026, 11, 30));
    projects = FakeProjectRepository(clock, UuidV4Generator());
    container = ProviderContainer(overrides: [
      projectRepositoryProvider.overrideWithValue(projects),
      clockProvider.overrideWithValue(clock),
      initialSettingsProvider.overrideWithValue(AppSettings(autoSync: autoSync)),
      cloudAuthProvider.overrideWithValue(
        FakeCloudAuth(account: signedIn ? const SyncAccount(email: 'a@b.c') : null),
      ),
      syncServiceProvider.overrideWithValue(SyncService(remote: remote, local: FakeLocal())),
    ]);
    addTearDown(container.dispose);
    container.read(syncProvider);
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets('a local change syncs by itself after a quiet moment', (t) async {
    await setUpApp(t);
    // Opening the app with an account linked syncs once.
    await t.pump(SyncNotifier.resumeDelay + const Duration(seconds: 1));
    final base = remote.listCalls;
    await projects.create(title: 'Nuevo', type: ProjectType.document);
    await t.pump(const Duration(seconds: 5));
    expect(remote.listCalls, base, reason: 'waits for the edits to settle');
    await t.pump(SyncNotifier.changeDelay);
    expect(remote.listCalls, greaterThan(base));
  });

  testWidgets('nothing runs without an account or with automatic sync off', (t) async {
    await setUpApp(t, signedIn: false);
    await projects.create(title: 'Nuevo', type: ProjectType.document);
    await t.pump(const Duration(minutes: 1));
    expect(remote.listCalls, 0);

    await setUpApp(t, autoSync: false);
    await projects.create(title: 'Otro', type: ProjectType.document);
    await t.pump(const Duration(minutes: 1));
    expect(remote.listCalls, 0);
  });
}
