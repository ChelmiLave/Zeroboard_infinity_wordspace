import 'package:zeroboard/core/utilities/clock.dart';

/// Seconds of use to add to a day.
typedef UsageSlice = ({String day, int secondsOnline, int secondsOffline, int sessions});

/// Counts foreground time split by connection, one segment at a time. Pure
/// accounting: the caller feeds it lifecycle and connectivity changes and
/// stores the slices it returns.
class UsageTracker {
  /// Creates a tracker; [online] is the connection state at start-up.
  UsageTracker(this._clock, {bool online = false}) : _online = online;

  final Clock _clock;
  bool _online;
  DateTime? _since;
  bool _newSession = false;

  /// Whether the app is in the foreground.
  bool get isActive => _since != null;

  /// Day key (local calendar day) of [t], `yyyy-mm-dd`.
  static String dayOf(DateTime t) {
    final l = t.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)}';
  }

  /// The app came to the foreground.
  void resume() {
    if (_since != null) return;
    _since = _clock.now();
    _newSession = true;
  }

  /// The app left the foreground; returns what was used since the last cut.
  UsageSlice? pause() {
    final slice = _cut();
    _since = null;
    return slice;
  }

  /// The connection changed; returns what was used with the previous state.
  UsageSlice? setOnline(bool online) {
    if (online == _online) return null;
    final slice = _cut();
    _online = online;
    return slice;
  }

  /// Returns what was used so far and keeps counting (for periodic saves).
  UsageSlice? flush() => _cut();

  UsageSlice? _cut() {
    final since = _since;
    if (since == null) return null;
    final now = _clock.now();
    final seconds = now.difference(since).inSeconds;
    _since = now;
    final sessions = _newSession ? 1 : 0;
    _newSession = false;
    if (seconds <= 0 && sessions == 0) return null;
    // A segment is booked to the day it ends; a few minutes across midnight
    // do not matter for this analysis.
    return (
      day: dayOf(now),
      secondsOnline: _online ? seconds : 0,
      secondsOffline: _online ? 0 : seconds,
      sessions: sessions,
    );
  }
}
