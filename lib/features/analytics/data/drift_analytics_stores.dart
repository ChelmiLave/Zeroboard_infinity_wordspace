import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/features/analytics/domain/analytics_models.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

const _installIdKey = 'an_install_id';
const _consentKey = 'an_consent';
const _profileKey = 'an_profile';
const _lastUploadKey = 'an_last_upload';
const _usageKey = 'an_usage';
const _sentKey = 'an_sent';

/// Days kept in the counters after everything in them was sent.
const int _keepSentDays = 45;

/// Keeps both stores in the `app_settings` key/value table, so analytics
/// needs no schema change and no migration.
Future<String?> _get(AppDatabase db, String key) async {
  final row = await (db.select(db.appSettingsEntries)..where((t) => t.key.equals(key)))
      .getSingleOrNull();
  return row?.value;
}

Future<void> _put(AppDatabase db, String key, String value) => db
    .into(db.appSettingsEntries)
    .insertOnConflictUpdate(AppSettingsEntriesCompanion.insert(key: key, value: value));

Future<void> _remove(AppDatabase db, String key) =>
    (db.delete(db.appSettingsEntries)..where((t) => t.key.equals(key))).go();

/// Random 128-bit hex id, created once per installation.
String newInstallId([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Consent, profile and install id, in `app_settings`.
class DriftAnalyticsPrefsStore implements AnalyticsPrefsStore {
  /// Creates the store.
  DriftAnalyticsPrefsStore(this._db);

  final AppDatabase _db;

  @override
  Future<AnalyticsPrefs> load() async {
    var id = await _get(_db, _installIdKey);
    if (id == null || id.isEmpty) {
      id = newInstallId();
      await _put(_db, _installIdKey, id);
    }
    final consent = await _get(_db, _consentKey);
    final profile = await _get(_db, _profileKey);
    final last = await _get(_db, _lastUploadKey);
    return AnalyticsPrefs(
      installId: id,
      consent: switch (consent) {
        'true' => true,
        'false' => false,
        _ => null,
      },
      profile: UsageProfile.values.asNameMap()[profile],
      lastUploadAt: last == null ? null : DateTime.tryParse(last)?.toUtc(),
    );
  }

  @override
  Future<void> save(AnalyticsPrefs prefs) => _db.transaction(() async {
        await _put(_db, _installIdKey, prefs.installId);
        final consent = prefs.consent;
        if (consent == null) {
          await _remove(_db, _consentKey);
        } else {
          await _put(_db, _consentKey, consent.toString());
        }
        final profile = prefs.profile;
        if (profile == null) {
          await _remove(_db, _profileKey);
        } else {
          await _put(_db, _profileKey, profile.name);
        }
        final last = prefs.lastUploadAt;
        if (last != null) await _put(_db, _lastUploadKey, last.toUtc().toIso8601String());
      });
}

/// Counters, sent-facts record and a read-only view of the projects.
class DriftAnalyticsStore implements AnalyticsStore {
  /// Creates the store.
  DriftAnalyticsStore(this._db);

  final AppDatabase _db;

  @override
  Future<Map<String, DayUsage>> usage() async {
    final raw = await _get(_db, _usageKey);
    if (raw == null) return {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in map.entries)
          e.key: DayUsage(
            secondsOnline: _int(e.value, 0, 0),
            secondsOffline: _int(e.value, 0, 1),
            sessions: _int(e.value, 0, 2),
            exports: _int(e.value, 0, 3),
            shares: _int(e.value, 0, 4),
            imports: _int(e.value, 0, 5),
            sent: [for (var i = 0; i < 6; i++) _int(e.value, 1, i)],
          ),
      };
    } on Object {
      // A damaged record only loses statistics, never user data.
      return {};
    }
  }

  static int _int(Object? day, int part, int i) {
    final lists = (day as Map<String, dynamic>)['v'] as List<dynamic>;
    final sent = day['s'] as List<dynamic>;
    final v = (part == 0 ? lists : sent)[i];
    return v is int ? v : 0;
  }

  @override
  Future<void> saveUsage(Map<String, DayUsage> days) async {
    final all = {...await usage(), ...days};
    final cutoff = DateTime.now().toUtc().subtract(const Duration(days: _keepSentDays));
    all.removeWhere((day, d) {
      final at = DateTime.tryParse(day);
      return !d.hasPending && at != null && at.isBefore(cutoff);
    });
    await _put(
      _db,
      _usageKey,
      jsonEncode({
        for (final e in all.entries) e.key: {'v': e.value.values, 's': e.value.sent},
      }),
    );
  }

  @override
  Future<List<ProjectSnapshot>> projects() async {
    final query = _db.select(_db.projects).join([
      innerJoin(_db.projectContents, _db.projectContents.projectId.equalsExp(_db.projects.id)),
    ])
      ..where(_db.projects.deletedAt.isNull());
    final rows = await query.get();
    final out = <ProjectSnapshot>[];
    for (final r in rows) {
      final p = r.readTable(_db.projects);
      final c = r.readTable(_db.projectContents);
      final type = ProjectType.values.asNameMap()[p.type];
      final sync = SyncStatus.values.asNameMap()[p.syncStatus];
      if (type == null || sync == null) continue;
      out.add(ProjectSnapshot(id: p.id, type: type, syncStatus: sync, contentJson: c.contentJson));
    }
    return out;
  }

  @override
  Future<Map<String, String>> sentFacts() async {
    final raw = await _get(_db, _sentKey);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));
    } on Object {
      return {};
    }
  }

  @override
  Future<void> saveSentFacts(Map<String, String> sent) {
    // Only the last few days matter: a fact is keyed by day, so older keys can
    // never match again.
    final keep = <String, String>{};
    final cutoff = DateTime.now().toUtc().subtract(const Duration(days: 3));
    for (final e in sent.entries) {
      final at = DateTime.tryParse(e.key.split('|').first);
      if (at == null || !at.isBefore(cutoff)) keep[e.key] = e.value;
    }
    return _put(_db, _sentKey, jsonEncode(keep));
  }

  @override
  Future<void> clear() => _db.transaction(() async {
        await _remove(_db, _usageKey);
        await _remove(_db, _sentKey);
        await _remove(_db, _lastUploadKey);
      });
}
