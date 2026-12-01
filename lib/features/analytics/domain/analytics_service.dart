import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:zeroboard/core/config/analytics_config.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/analytics/domain/analytics_models.dart';
import 'package:zeroboard/features/analytics/domain/usage_tracker.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

/// Things worth counting besides time of use.
enum UsageEvent {
  /// A project was exported to PDF, PPTX, DOCX, PNG or JPG.
  export,

  /// A project was shared or saved as a `.zboard`.
  zboardShare,

  /// A `.zboard` was opened as a new project.
  zboardImport,
}

/// Counters of one day. `sent*` is what the server already has.
final class DayUsage {
  /// Creates the counters.
  const DayUsage({
    this.secondsOnline = 0,
    this.secondsOffline = 0,
    this.sessions = 0,
    this.exports = 0,
    this.shares = 0,
    this.imports = 0,
    this.sent = const [0, 0, 0, 0, 0, 0],
  });

  /// Foreground seconds with a connection.
  final int secondsOnline;

  /// Foreground seconds without one.
  final int secondsOffline;

  /// Times the app was opened.
  final int sessions;

  /// Exports made.
  final int exports;

  /// `.zboard` shared or saved.
  final int shares;

  /// `.zboard` imported.
  final int imports;

  /// The six counters above as the server last saw them.
  final List<int> sent;

  /// The six counters as a list, in the order of [sent].
  List<int> get values => [secondsOnline, secondsOffline, sessions, exports, shares, imports];

  /// Counters not sent yet.
  List<int> get pending => [for (var i = 0; i < 6; i++) values[i] - sent[i]];

  /// Whether anything is waiting to be sent.
  bool get hasPending => pending.any((v) => v != 0);

  /// Returns a copy with [add] summed in.
  DayUsage plus({
    int secondsOnline = 0,
    int secondsOffline = 0,
    int sessions = 0,
    int exports = 0,
    int shares = 0,
    int imports = 0,
  }) =>
      DayUsage(
        secondsOnline: this.secondsOnline + secondsOnline,
        secondsOffline: this.secondsOffline + secondsOffline,
        sessions: this.sessions + sessions,
        exports: this.exports + exports,
        shares: this.shares + shares,
        imports: this.imports + imports,
        sent: sent,
      );

  /// Returns a copy that counts everything as sent.
  DayUsage markedSent() => DayUsage(
        secondsOnline: secondsOnline,
        secondsOffline: secondsOffline,
        sessions: sessions,
        exports: exports,
        shares: shares,
        imports: imports,
        sent: values,
      );
}

/// A project as the analytics reads it: never kept, only measured.
final class ProjectSnapshot {
  /// Creates a snapshot.
  const ProjectSnapshot({
    required this.id,
    required this.type,
    required this.syncStatus,
    required this.contentJson,
  });

  /// Project id (hashed before it leaves the device).
  final String id;

  /// Project type.
  final ProjectType type;

  /// Sync state.
  final SyncStatus syncStatus;

  /// Stored content, read only to count things.
  final String contentJson;
}

/// Consent and profile of the user.
final class AnalyticsPrefs {
  /// Creates the preferences.
  const AnalyticsPrefs({
    required this.installId,
    this.consent,
    this.profile,
    this.lastUploadAt,
  });

  /// Random id of this installation; not linked to the person or the account.
  final String installId;

  /// Null until the user answers; true shares statistics, false never does.
  final bool? consent;

  /// Chosen profile, if any.
  final UsageProfile? profile;

  /// Last successful upload (UTC).
  final DateTime? lastUploadAt;

  /// Returns a modified copy.
  AnalyticsPrefs copyWith({
    bool? consent,
    UsageProfile? profile,
    bool clearProfile = false,
    DateTime? lastUploadAt,
  }) =>
      AnalyticsPrefs(
        installId: installId,
        consent: consent ?? this.consent,
        profile: clearProfile ? null : (profile ?? this.profile),
        lastUploadAt: lastUploadAt ?? this.lastUploadAt,
      );
}

/// Where preferences are kept.
abstract interface class AnalyticsPrefsStore {
  /// Loads (and on first run creates) the preferences.
  Future<AnalyticsPrefs> load();

  /// Saves [prefs].
  Future<void> save(AnalyticsPrefs prefs);
}

/// Where counters and what was already sent are kept.
abstract interface class AnalyticsStore {
  /// Per-day counters, newest last.
  Future<Map<String, DayUsage>> usage();

  /// Replaces the counters of the given days.
  Future<void> saveUsage(Map<String, DayUsage> days);

  /// Live projects with their content.
  Future<List<ProjectSnapshot>> projects();

  /// `day|projectKey` → signature of the fact the server already has.
  Future<Map<String, String>> sentFacts();

  /// Replaces the sent-facts record.
  Future<void> saveSentFacts(Map<String, String> sent);

  /// Forgets all counters and records (consent withdrawn).
  Future<void> clear();
}

/// Delivers a batch to the server.
abstract interface class AnalyticsUploader {
  /// Whether a server address is configured.
  bool get isConfigured;

  /// Sends [batch]; success means the server accepted it (2xx).
  Future<Result<void>> send(Map<String, Object?> batch);
}

/// A batch ready to send, with what to mark as sent afterwards.
final class AnalyticsBatch {
  /// Creates a batch.
  const AnalyticsBatch({
    required this.json,
    required this.newSentFacts,
    required this.sentDays,
    required this.isEmpty,
  });

  /// Body to POST.
  final Map<String, Object?> json;

  /// Facts to record as sent once accepted.
  final Map<String, String> newSentFacts;

  /// Days whose counters become "sent" once accepted.
  final List<String> sentDays;

  /// Whether there is nothing new to send.
  final bool isEmpty;
}

/// Summary shown to the user on the device.
final class AnalyticsSummary {
  /// Creates a summary.
  const AnalyticsSummary({
    required this.projects,
    required this.simple,
    required this.average,
    required this.complex,
    required this.secondsOnline,
    required this.secondsOffline,
    required this.exports,
  });

  /// Projects counted.
  final int projects;

  /// Simple projects.
  final int simple;

  /// Average projects.
  final int average;

  /// Complex projects.
  final int complex;

  /// Total foreground seconds with a connection.
  final int secondsOnline;

  /// Total foreground seconds without one.
  final int secondsOffline;

  /// Total exports.
  final int exports;
}

/// Counts use, builds batches and sends them. Nothing is counted, built or
/// sent unless the user said yes.
class AnalyticsService {
  /// Creates the service.
  AnalyticsService({
    required AnalyticsPrefsStore prefs,
    required AnalyticsStore store,
    required AnalyticsUploader uploader,
    required Clock clock,
    required String appVersion,
    required String platform,
  })  : _prefs = prefs,
        _store = store,
        _uploader = uploader,
        _clock = clock,
        _appVersion = appVersion,
        _platform = platform;

  final AnalyticsPrefsStore _prefs;
  final AnalyticsStore _store;
  final AnalyticsUploader _uploader;
  final Clock _clock;
  final String _appVersion;
  final String _platform;

  Future<void> _tail = Future<void>.value();

  /// Runs [action] after the previous one finished, so read-modify-write
  /// cycles on the counters never overlap (an upload marking a day as sent
  /// must not swallow seconds added while it was in flight).
  Future<T> _locked<T>(Future<T> Function() action) {
    final run = _tail.then((_) => action());
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// Whether a server address is configured.
  bool get canUpload => _uploader.isConfigured;

  /// What would be sent now, as indented JSON, to show it to the user. It
  /// reads state only: nothing is marked as sent.
  Future<String> previewJson() async {
    final batch = await buildBatch(await _prefs.load());
    return const JsonEncoder.withIndent('  ').convert(batch.json);
  }

  /// Adds a slice of use to its day.
  Future<void> addUsage(UsageSlice slice) => _locked(() async {
        final all = await _store.usage();
        final day = all[slice.day] ?? const DayUsage();
        await _store.saveUsage({
          slice.day: day.plus(
            secondsOnline: slice.secondsOnline,
            secondsOffline: slice.secondsOffline,
            sessions: slice.sessions,
          ),
        });
      });

  /// Counts one [event] today.
  Future<void> addEvent(UsageEvent event) => _locked(() async {
        final today = UsageTracker.dayOf(_clock.now());
        final all = await _store.usage();
        final day = all[today] ?? const DayUsage();
        await _store.saveUsage({
          today: switch (event) {
            UsageEvent.export => day.plus(exports: 1),
            UsageEvent.zboardShare => day.plus(shares: 1),
            UsageEvent.zboardImport => day.plus(imports: 1),
          },
        });
      });

  /// Forgets every counter and record (consent withdrawn).
  Future<void> forgetAll() => _locked(_store.clear);

  /// What the person sees on the device: projects by complexity and time.
  Future<AnalyticsSummary> summary() async {
    var projects = 0, simple = 0, average = 0, complex = 0;
    for (final p in await _store.projects()) {
      final m = measureProject(p.type, p.contentJson);
      if (m == null) continue;
      projects++;
      switch (complexityOf(m.elements)) {
        case Complexity.simple:
          simple++;
        case Complexity.average:
          average++;
        case Complexity.complex:
          complex++;
      }
    }
    var on = 0, off = 0, exports = 0;
    for (final d in (await _store.usage()).values) {
      on += d.secondsOnline;
      off += d.secondsOffline;
      exports += d.exports;
    }
    return AnalyticsSummary(
      projects: projects,
      simple: simple,
      average: average,
      complex: complex,
      secondsOnline: on,
      secondsOffline: off,
      exports: exports,
    );
  }

  /// Pseudonym of a project: stable on this installation, meaningless
  /// anywhere else.
  static String projectKey(String installId, String projectId) =>
      sha256.convert(utf8.encode('$installId:$projectId')).toString().substring(0, 16);

  /// Builds what would be sent now (also used to show it to the user).
  Future<AnalyticsBatch> buildBatch(AnalyticsPrefs prefs) async {
    final today = UsageTracker.dayOf(_clock.now());
    final sentFacts = await _store.sentFacts();
    final facts = <Map<String, Object?>>[];
    final newSent = <String, String>{};
    var totalProjects = 0, totalElements = 0, totalChars = 0;
    final byBracket = <String, int>{};
    final byCategory = <String, int>{};
    for (final p in await _store.projects()) {
      final m = measureProject(p.type, p.contentJson);
      if (m == null) continue;
      totalProjects++;
      totalElements += m.elements;
      totalChars += m.textChars;
      final density = densityOf(m.elements).name;
      byBracket[density] = (byBracket[density] ?? 0) + 1;
      final category = categoryOf(p.type);
      byCategory[category] = (byCategory[category] ?? 0) + 1;
      final key = projectKey(prefs.installId, p.id);
      final sync = p.syncStatus == SyncStatus.synced ? 'online' : 'offline';
      final signature = '${m.elements}:${m.textChars}:${m.images}:$sync';
      final id = '$today|$key';
      if (sentFacts[id] == signature) continue;
      newSent[id] = signature;
      facts.add({
        'day': today,
        'projectKey': key,
        'category': category,
        'subcategory': 'general',
        'elementCount': m.elements,
        'textChars': m.textChars,
        'imageCount': m.images,
        'density': density,
        'complexity': complexityOf(m.elements).name,
        'syncState': sync,
      });
    }
    final usage = <Map<String, Object?>>[];
    final days = <String>[];
    for (final e in (await _store.usage()).entries) {
      if (!e.value.hasPending) continue;
      final d = e.value.pending;
      days.add(e.key);
      usage.add({
        'day': e.key,
        'secondsOnline': d[0],
        'secondsOffline': d[1],
        'sessions': d[2],
        'exports': d[3],
        'zboardShares': d[4],
        'zboardImports': d[5],
      });
    }
    // Same content, same id: a retry after a lost answer is recognized by the
    // server and not counted twice.
    final batchId = sha256
        .convert(utf8.encode(jsonEncode({'i': prefs.installId, 'f': facts, 'u': usage})))
        .toString()
        .substring(0, 16);
    final json = <String, Object?>{
      'schema': analyticsSchema,
      'batchId': batchId,
      'installId': prefs.installId,
      'profile': prefs.profile?.name,
      'appVersion': _appVersion,
      'platform': _platform,
      'sentAt': _clock.now().toUtc().toIso8601String(),
      // Distributive parts of the measures, taken from the current state of
      // the projects; the server divides them (algebraic) and computes the
      // median from the facts (holistic).
      'aggregates': {
        'totalProjects': totalProjects,
        'totalElements': totalElements,
        'totalTextChars': totalChars,
        'byDensity': byBracket,
        'byCategory': byCategory,
      },
      'facts': facts,
      'usage': usage,
    };
    return AnalyticsBatch(
      json: json,
      newSentFacts: newSent,
      sentDays: days,
      isEmpty: facts.isEmpty && usage.isEmpty,
    );
  }

  /// Sends what is new. With [force] it ignores the minimum interval.
  Future<Result<bool>> upload({bool force = false}) => _locked(() => _upload(force));

  Future<Result<bool>> _upload(bool force) async {
    final prefs = await _prefs.load();
    if (prefs.consent != true || !_uploader.isConfigured) {
      return const Err(AnalyticsFailure('analytics_disabled'));
    }
    final last = prefs.lastUploadAt;
    if (!force && last != null && _clock.now().difference(last) < analyticsMinInterval) {
      return const Ok(false);
    }
    final batch = await buildBatch(prefs);
    if (batch.isEmpty) {
      await _prefs.save(prefs.copyWith(lastUploadAt: _clock.now()));
      return const Ok(false);
    }
    final sent = await _uploader.send(batch.json);
    if (sent is Err<void>) return Err(sent.failure);
    // Accepted: record it so nothing is sent twice.
    final usage = await _store.usage();
    await _store.saveUsage({
      for (final day in batch.sentDays)
        if (usage[day] != null) day: usage[day]!.markedSent(),
    });
    await _store.saveSentFacts({...await _store.sentFacts(), ...batch.newSentFacts});
    await _prefs.save(prefs.copyWith(lastUploadAt: _clock.now()));
    return const Ok(true);
  }
}
