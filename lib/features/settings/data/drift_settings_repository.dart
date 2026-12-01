import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

/// Stores settings in the `app_settings` table.
class DriftSettingsRepository implements SettingsRepository {
  /// Creates the repository.
  DriftSettingsRepository(this._db);

  final AppDatabase _db;

  static const _appearanceKey = 'appearance';
  static const _languageKey = 'language';
  static const _autoSyncKey = 'auto_sync';

  @override
  Future<AppSettings> load() async {
    final rows = await _db.select(_db.appSettingsEntries).get();
    final map = {for (final r in rows) r.key: r.value};
    return AppSettings(
      appearance: AppearanceMode.values.asNameMap()[map[_appearanceKey]] ??
          AppearanceMode.system,
      language: LanguagePreference.values.asNameMap()[map[_languageKey]] ??
          LanguagePreference.system,
      autoSync: map[_autoSyncKey] != 'false',
    );
  }

  @override
  Future<Result<void>> save(AppSettings settings) async {
    try {
      await _db.transaction(() async {
        await _put(_appearanceKey, settings.appearance.name);
        await _put(_languageKey, settings.language.name);
        await _put(_autoSyncKey, settings.autoSync.toString());
      });
      return const Ok(null);
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  Future<void> _put(String key, String value) {
    return _db.into(_db.appSettingsEntries).insertOnConflictUpdate(
          AppSettingsEntriesCompanion.insert(key: key, value: value),
        );
  }
}
