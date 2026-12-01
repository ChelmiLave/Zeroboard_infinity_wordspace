import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/settings/presentation/settings_notifier.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';

/// What the sync section of Settings shows.
final class SyncState {
  /// Creates a state.
  const SyncState({
    this.account,
    this.busy = false,
    this.report,
    this.failure,
    this.lastSyncAt,
  });

  /// Signed-in account, or null.
  final SyncAccount? account;

  /// Whether a sign-in or sync is running.
  final bool busy;

  /// Result of the last successful run.
  final SyncReport? report;

  /// Failure of the last attempt, if it failed.
  final Failure? failure;

  /// When the last run finished (UTC).
  final DateTime? lastSyncAt;

  /// Whether a Google account is linked.
  bool get signedIn => account != null;

  /// Returns a modified copy.
  SyncState copyWith({
    SyncAccount? account,
    bool clearAccount = false,
    bool? busy,
    SyncReport? report,
    Failure? failure,
    bool clearFailure = false,
    DateTime? lastSyncAt,
  }) =>
      SyncState(
        account: clearAccount ? null : (account ?? this.account),
        busy: busy ?? this.busy,
        report: report ?? this.report,
        failure: clearFailure ? null : (failure ?? this.failure),
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      );
}

/// Owns the cloud account and manual sync runs.
class SyncNotifier extends Notifier<SyncState> {
  /// Wording appended to the title of a conflict copy; the app sets it from
  /// the current language.
  String copySuffix = '(copia de la nube)';

  /// Quiet time after a local change before syncing, so a burst of edits is
  /// sent once.
  static const Duration changeDelay = Duration(seconds: 15);

  /// Delay after the app comes back to the foreground.
  static const Duration resumeDelay = Duration(seconds: 2);

  /// After a failed run, automatic attempts wait this long (a manual sync
  /// always goes through).
  static const Duration failureCooldown = Duration(minutes: 2);

  Timer? _timer;
  DateTime? _failedAt;

  @override
  SyncState build() {
    final sub = ref.read(projectRepositoryProvider).watchProjects().listen(_onProjects);
    final lifecycle = AppLifecycleListener(onResume: () => _auto(resumeDelay));
    ref.onDispose(() {
      _timer?.cancel();
      unawaited(sub.cancel());
      lifecycle.dispose();
    });
    // Pick up a previous sign-in without showing any UI.
    Future<void>(_restore);
    return const SyncState();
  }

  Future<void> _restore() async {
    final result = await ref.read(cloudAuthProvider).restore();
    if (!ref.mounted) return;
    if (result case Ok(:final value) when value != null) {
      state = state.copyWith(account: value);
      _auto(resumeDelay);
    }
  }

  void _onProjects(List<Project> projects) {
    // Only never-synced or edited projects start a run; a project left in
    // `error` waits for the next manual, resume or edit-triggered run, so a
    // failure cannot loop.
    final changed = projects.any(
      (p) => p.syncStatus == SyncStatus.local || p.syncStatus == SyncStatus.pending,
    );
    if (changed) _auto(changeDelay);
  }

  /// Schedules a background sync after [delay], unless automatic sync is off,
  /// nobody is signed in or a run failed a moment ago.
  void _auto(Duration delay) {
    if (!ref.mounted || !state.signedIn) return;
    if (!ref.read(settingsProvider).autoSync) return;
    final failed = _failedAt;
    if (failed != null && ref.read(clockProvider).now().difference(failed) < failureCooldown) {
      return;
    }
    _timer?.cancel();
    _timer = Timer(delay, () {
      if (!ref.mounted) return;
      if (state.busy) {
        _auto(changeDelay);
        return;
      }
      unawaited(_runAuto());
    });
  }

  Future<void> _runAuto() async {
    if (!state.signedIn) return;
    state = state.copyWith(busy: true, clearFailure: true);
    await _sync(copySuffix);
  }

  /// Signs in with Google and runs a first sync.
  Future<void> signIn({required String copySuffix}) async {
    if (state.busy) return;
    state = state.copyWith(busy: true, clearFailure: true);
    final result = await ref.read(cloudAuthProvider).signIn();
    if (!ref.mounted) return;
    switch (result) {
      case Ok(:final value):
        state = state.copyWith(account: value);
        await _sync(copySuffix);
      case Err(:final failure):
        // Closing the account chooser is not an error worth showing.
        state = state.copyWith(
          busy: false,
          failure: failure.code == 'sync_cancelled' ? null : failure,
        );
    }
  }

  /// Syncs now.
  Future<void> syncNow({required String copySuffix}) async {
    if (state.busy || !state.signedIn) return;
    _failedAt = null;
    state = state.copyWith(busy: true, clearFailure: true);
    await _sync(copySuffix);
  }

  Future<void> _sync(String copySuffix) async {
    final result = await ref.read(syncServiceProvider).run(copySuffix: copySuffix);
    if (!ref.mounted) return;
    switch (result) {
      case Ok(:final value):
        _failedAt = null;
        state = state.copyWith(
          busy: false,
          report: value,
          lastSyncAt: ref.read(clockProvider).now(),
        );
      case Err(:final failure):
        _failedAt = ref.read(clockProvider).now();
        state = state.copyWith(busy: false, failure: failure);
    }
  }

  /// Unlinks the account from this device. Projects stay on the device.
  Future<void> signOut() async {
    if (state.busy) return;
    await ref.read(cloudAuthProvider).signOut();
    if (!ref.mounted) return;
    _timer?.cancel();
    _failedAt = null;
    state = const SyncState();
  }
}

/// Sync state provider.
final syncProvider = NotifierProvider<SyncNotifier, SyncState>(SyncNotifier.new);
