import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/analytics/domain/analytics_models.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';
import 'package:zeroboard/features/analytics/domain/usage_tracker.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

import '../support/analytics_fakes.dart';
import '../support/fakes.dart';

String _canvasWith(int n) => CanvasDocument(
      elements: [
        for (var i = 0; i < n; i++)
          CanvasElement(id: 'e$i', kind: ElementKind.rectangle, x: i * 10, y: 0, w: 5, h: 5),
      ],
    ).toJsonString();

ProjectSnapshot _project(String id, int elements, {SyncStatus sync = SyncStatus.synced}) =>
    ProjectSnapshot(
      id: id,
      type: ProjectType.canvas,
      syncStatus: sync,
      contentJson: _canvasWith(elements),
    );

void main() {
  group('brackets', () {
    test('density limits', () {
      expect(densityOf(0), Density.empty);
      expect(densityOf(1), Density.minimalist);
      expect(densityOf(5), Density.minimalist);
      expect(densityOf(6), Density.standard);
      expect(densityOf(10), Density.standard);
      expect(densityOf(11), Density.detailed);
      expect(densityOf(20), Density.detailed);
      expect(densityOf(21), Density.complex);
    });

    test('complexity limits', () {
      expect(complexityOf(10), Complexity.simple);
      expect(complexityOf(11), Complexity.average);
      expect(complexityOf(20), Complexity.average);
      expect(complexityOf(21), Complexity.complex);
    });

    test('unreadable content is skipped, not guessed', () {
      expect(measureProject(ProjectType.canvas, 'not json'), isNull);
    });

    test('canvas elements are counted', () {
      expect(measureProject(ProjectType.canvas, _canvasWith(12))!.elements, 12);
    });
  });

  group('UsageTracker', () {
    test('splits time by connection state and counts one session', () {
      final clock = FakeClock(DateTime.utc(2026, 11, 20, 15));
      final t = UsageTracker(clock, online: true)..resume();
      clock.advance(const Duration(seconds: 90));
      final a = t.setOnline(false)!;
      expect((a.secondsOnline, a.secondsOffline, a.sessions), (90, 0, 1));
      clock.advance(const Duration(seconds: 30));
      final b = t.pause()!;
      expect((b.secondsOnline, b.secondsOffline, b.sessions), (0, 30, 0));
      expect(t.isActive, isFalse);
    });

    test('nothing is counted while the app is in the background', () {
      final clock = FakeClock();
      final t = UsageTracker(clock)..resume();
      t.pause();
      clock.advance(const Duration(hours: 1));
      expect(t.flush(), isNull);
    });
  });

  group('AnalyticsService', () {
    late FakeAnalyticsPrefs prefs;
    late FakeAnalyticsStore store;
    late FakeAnalyticsUploader uploader;
    late FakeClock clock;
    late AnalyticsService service;

    setUp(() {
      prefs = FakeAnalyticsPrefs();
      store = FakeAnalyticsStore();
      uploader = FakeAnalyticsUploader();
      clock = FakeClock(DateTime.utc(2026, 11, 20, 18));
      service = AnalyticsService(
        prefs: prefs,
        store: store,
        uploader: uploader,
        clock: clock,
        appVersion: '0.1.0',
        platform: 'android',
      );
    });

    test('batch carries brackets and sync state but no project id or title', () async {
      store.items = [_project('secret-id', 12, sync: SyncStatus.local)];
      final batch = await service.buildBatch(prefs.value);
      final fact = (batch.json['facts']! as List).single as Map<String, Object?>;
      expect(fact['elementCount'], 12);
      expect(fact['density'], 'detailed');
      expect(fact['complexity'], 'average');
      expect(fact['syncState'], 'offline');
      expect(fact['category'], 'whiteboard');
      expect(fact['projectKey'], isNot('secret-id'));
      expect('${batch.json}'.contains('secret-id'), isFalse);
    });

    test('usage is sent as deltas and never twice', () async {
      await service.addUsage((day: '2026-11-20', secondsOnline: 60, secondsOffline: 120, sessions: 1));
      expect((await service.upload(force: true) as Ok<bool>).value, isTrue);
      final first = (uploader.batches.single['usage']! as List).single as Map<String, Object?>;
      expect((first['secondsOnline'], first['secondsOffline']), (60, 120));

      await service.addUsage((day: '2026-11-20', secondsOnline: 10, secondsOffline: 0, sessions: 0));
      await service.upload(force: true);
      final second = (uploader.batches.last['usage']! as List).single as Map<String, Object?>;
      expect((second['secondsOnline'], second['secondsOffline']), (10, 0));

      // Nothing new: no third request.
      expect((await service.upload(force: true) as Ok<bool>).value, isFalse);
      expect(uploader.batches, hasLength(2));
    });

    test('an unchanged project is not resent the same day, a changed one is', () async {
      store.items = [_project('p', 3)];
      await service.upload(force: true);
      expect(uploader.batches, hasLength(1));
      await service.upload(force: true);
      expect(uploader.batches, hasLength(1));
      store.items = [_project('p', 4)];
      await service.upload(force: true);
      expect(uploader.batches, hasLength(2));
    });

    test('a rejected batch keeps everything pending', () async {
      store.items = [_project('p', 3)];
      await service.addEvent(UsageEvent.export);
      uploader.answer = const Err(AnalyticsFailure('analytics_network'));
      final r = await service.upload(force: true);
      expect(r, isA<Err<bool>>());
      expect(store.sent, isEmpty);
      expect(store.days.values.single.hasPending, isTrue);
      uploader.answer = const Ok(null);
      expect((await service.upload(force: true) as Ok<bool>).value, isTrue);
      expect(store.days.values.single.hasPending, isFalse);
    });

    test('without consent or server nothing is built or sent', () async {
      prefs.value = prefs.value.copyWith(consent: false);
      expect(await service.upload(force: true), isA<Err<bool>>());
      prefs.value = prefs.value.copyWith(consent: true);
      uploader.configured = false;
      expect(await service.upload(force: true), isA<Err<bool>>());
      expect(uploader.batches, isEmpty);
    });

    test('minimum interval between automatic uploads', () async {
      await service.addEvent(UsageEvent.export);
      await service.upload();
      await service.addEvent(UsageEvent.export);
      expect((await service.upload() as Ok<bool>).value, isFalse);
      expect(uploader.batches, hasLength(1));
      clock.advance(const Duration(hours: 2));
      expect((await service.upload() as Ok<bool>).value, isTrue);
    });

    test('forgetAll clears counters and sent record', () async {
      await service.addEvent(UsageEvent.export);
      await service.forgetAll();
      expect(store.days, isEmpty);
    });

    test('summary groups projects by complexity', () async {
      store.items = [_project('a', 3), _project('b', 15), _project('c', 40), _project('d', 8)];
      final s = await service.summary();
      expect((s.projects, s.simple, s.average, s.complex), (4, 2, 1, 1));
    });

    test('the same content gets the same batch id, new content a new one', () async {
      store.items = [_project('a', 3)];
      final one = await service.buildBatch(prefs.value);
      clock.advance(const Duration(minutes: 5));
      final again = await service.buildBatch(prefs.value);
      expect(again.json['batchId'], one.json['batchId']);
      store.items = [_project('a', 9)];
      final changed = await service.buildBatch(prefs.value);
      expect(changed.json['batchId'], isNot(one.json['batchId']));
    });

    test('preview shows the batch without marking anything as sent', () async {
      store.items = [_project('a', 3)];
      final text = await service.previewJson();
      expect(text, contains('"schema"'));
      expect(store.sent, isEmpty);
    });
  });
}
