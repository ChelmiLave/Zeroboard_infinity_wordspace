import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/features/settings/data/drift_settings_repository.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

void main() {
  test('defaults to automatic theme and system language', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final s = await DriftSettingsRepository(db).load();
    expect(s, const AppSettings());
  });

  test('save then load round-trips; invalid stored values fall back', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DriftSettingsRepository(db);
    await repo.save(const AppSettings(appearance: AppearanceMode.light));
    expect((await repo.load()).appearance, AppearanceMode.light);
    await db.into(db.appSettingsEntries).insertOnConflictUpdate(
          AppSettingsEntriesCompanion.insert(key: 'appearance', value: 'neon'),
        );
    expect((await repo.load()).appearance, AppearanceMode.system);
  });
}
