import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/analytics/domain/analytics_models.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';
import 'package:zeroboard/features/analytics/domain/usage_tracker.dart';

/// What the statistics section and the first-run question show.
final class AnalyticsState {
  /// Creates a state.
  const AnalyticsState({
    this.ready = false,
    this.consent,
    this.profile,
    this.online = false,
    this.busy = false,
    this.lastUploadAt,
    this.failure,
    this.uploadedAt,
  });

  /// Whether preferences were read (false when storage is unavailable, in
  /// which case nothing is counted and nothing is asked).
  final bool ready;

  /// Null until the user answers.
  final bool? consent;

  /// Chosen profile.
  final UsageProfile? profile;

  /// Whether the device reached the internet at the last probe.
  final bool online;

  /// Whether an upload is running.
  final bool busy;

  /// Last successful upload that sent something or found nothing new (UTC).
  final DateTime? lastUploadAt;

  /// Failure of the last attempt.
  final Failure? failure;

  /// Bumped after each accepted upload so the UI can show "sent".
  final int? uploadedAt;

  /// Whether the first-run question is due.
  bool get needsPrompt => ready && consent == null;

  /// Returns a modified copy.
  AnalyticsState copyWith({
    bool? ready,
    bool? consent,
    UsageProfile? profile,
    bool clearProfile = false,
    bool? online,
    bool? busy,
    DateTime? lastUploadAt,
    Failure? failure,
    bool clearFailure = false,
    int? uploadedAt,
  }) =>
      AnalyticsState(
        ready: ready ?? this.ready,
        consent: consent ?? this.consent,
        profile: clearProfile ? null : (profile ?? this.profile),
        online: online ?? this.online,
        busy: busy ?? this.busy,
        lastUploadAt: lastUploadAt ?? this.lastUploadAt,
        failure: clearFailure ? null : (failure ?? this.failure),
        uploadedAt: uploadedAt ?? this.uploadedAt,
      );
}

/// Owns consent, the usage clock and the upload schedule. Counts and sends
/// nothing until the user says yes.
class AnalyticsNotifier extends Notifier<AnalyticsState> {
  /// How often time of use is written to disk while the app stays open.
  static const Duration flushEvery = Duration(minutes: 1);

  /// Wait before the first upload after start-up or coming back online.
  static const Duration uploadDelay = Duration(seconds: 20);

  late UsageTracker _tracker;
  AnalyticsPrefs? _prefs;
  Timer? _flushTimer;
  Timer? _uploadTimer;
  StreamSubscription<bool>? _connection;

  @override
  AnalyticsState build() {
    _tracker = UsageTracker(ref.read(clockProvider));
    final lifecycle = AppLifecycleListener(onResume: _onResume, onPause: _onPause);
    ref.onDispose(() {
      _flushTimer?.cancel();
      _uploadTimer?.cancel();
      unawaited(_connection?.cancel());
      lifecycle.dispose();
    });
    Future<void>(_init);
    return const AnalyticsState();
  }

  Future<void> _init() async {
    try {
      final prefs = await ref.read(analyticsPrefsStoreProvider).load();
      if (!ref.mounted) return;
      _prefs = prefs;
      state = AnalyticsState(
        ready: true,
        consent: prefs.consent,
        profile: prefs.profile,
        lastUploadAt: prefs.lastUploadAt,
      );
      if (prefs.consent == true) await _startTracking();
    } on Object {
      // Storage unavailable: statistics simply stay off.
    }
  }

  Future<void> _startTracking() async {
    final gateway = ref.read(connectivityGatewayProvider);
    final online = await gateway.check();
    if (!ref.mounted) return;
    _tracker.setOnline(online);
    state = state.copyWith(online: online);
    _tracker.resume();
    _flushTimer?.cancel();
    _flushTimer = Timer.periodic(flushEvery, (_) => _flush());
    await _connection?.cancel();
    _connection = gateway.changes.listen(_onConnection);
    _scheduleUpload(uploadDelay);
  }

  void _stopTracking() {
    _flushTimer?.cancel();
    _uploadTimer?.cancel();
    unawaited(_connection?.cancel());
    _connection = null;
    _tracker.pause();
  }

  void _onConnection(bool online) {
    if (state.consent != true) return;
    _save(_tracker.setOnline(online));
    state = state.copyWith(online: online);
    if (online) _scheduleUpload(uploadDelay);
  }

  void _onResume() {
    if (state.consent != true) return;
    _tracker.resume();
    unawaited(_refreshConnection());
    _scheduleUpload(uploadDelay);
  }

  void _onPause() {
    if (state.consent != true) return;
    _save(_tracker.pause());
    // Leaving the app is a good moment to send, if there is a connection.
    if (state.online) unawaited(_upload());
  }

  Future<void> _refreshConnection() async {
    final online = await ref.read(connectivityGatewayProvider).check();
    if (!ref.mounted || state.consent != true) return;
    _save(_tracker.setOnline(online));
    state = state.copyWith(online: online);
  }

  void _flush() => _save(_tracker.flush());

  void _save(UsageSlice? slice) {
    if (slice == null) return;
    unawaited(ref.read(analyticsServiceProvider).addUsage(slice));
  }

  void _scheduleUpload(Duration delay) {
    _uploadTimer?.cancel();
    _uploadTimer = Timer(delay, () => unawaited(_upload()));
  }

  /// Counts one [event] today (ignored without consent).
  void record(UsageEvent event) {
    if (state.consent != true) return;
    unawaited(ref.read(analyticsServiceProvider).addEvent(event));
  }

  /// Saves the answer of the first-run question or of the switch in Settings.
  /// Saying no forgets everything counted so far.
  Future<void> setConsent({required bool share, UsageProfile? profile}) async {
    final current = _prefs ?? await ref.read(analyticsPrefsStoreProvider).load();
    final next = current.copyWith(consent: share, profile: share ? profile : null, clearProfile: !share);
    await ref.read(analyticsPrefsStoreProvider).save(next);
    if (!ref.mounted) return;
    _prefs = next;
    state = state.copyWith(
      ready: true,
      consent: share,
      profile: share ? (profile ?? state.profile) : null,
      clearProfile: !share,
      clearFailure: true,
    );
    if (share) {
      await _startTracking();
    } else {
      _stopTracking();
      await ref.read(analyticsServiceProvider).forgetAll();
    }
  }

  /// Changes (or clears) the profile.
  Future<void> setProfile(UsageProfile? profile) async {
    final current = _prefs;
    if (current == null || state.consent != true) return;
    final next = current.copyWith(profile: profile, clearProfile: profile == null);
    await ref.read(analyticsPrefsStoreProvider).save(next);
    if (!ref.mounted) return;
    _prefs = next;
    state = state.copyWith(profile: profile, clearProfile: profile == null);
  }

  /// Sends what is new right now.
  Future<void> uploadNow() => _upload(force: true);

  Future<void> _upload({bool force = false}) async {
    if (state.consent != true || state.busy) return;
    state = state.copyWith(busy: true, clearFailure: true);
    // Time already counted must be on disk before it is read for the batch.
    _flush();
    final result = await ref.read(analyticsServiceProvider).upload(force: force);
    if (!ref.mounted) return;
    final prefs = await ref.read(analyticsPrefsStoreProvider).load();
    if (!ref.mounted) return;
    _prefs = prefs;
    switch (result) {
      case Ok(:final value):
        state = state.copyWith(
          busy: false,
          lastUploadAt: prefs.lastUploadAt,
          uploadedAt: value ? DateTime.now().millisecondsSinceEpoch : null,
        );
      case Err(:final failure):
        // "Disabled" (no server configured) is not an error worth showing.
        state = state.copyWith(
          busy: false,
          failure: failure.code == 'analytics_disabled' ? null : failure,
          clearFailure: failure.code == 'analytics_disabled',
        );
    }
  }
}

/// Statistics state.
final analyticsProvider =
    NotifierProvider<AnalyticsNotifier, AnalyticsState>(AnalyticsNotifier.new);

/// What the person sees about their own use, recomputed when they open the
/// section or after an upload.
final analyticsSummaryProvider = FutureProvider.autoDispose<AnalyticsSummary>((ref) {
  ref.watch(analyticsProvider.select((s) => (s.consent, s.uploadedAt, s.lastUploadAt)));
  return ref.read(analyticsServiceProvider).summary();
});

/// The exact JSON that would be sent now.
final analyticsPreviewProvider = FutureProvider.autoDispose<String>(
  (ref) => ref.read(analyticsServiceProvider).previewJson(),
);
