import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/data/drift_project_repository.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/settings/data/drift_settings_repository.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

import '../support/fakes.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('zeroboard_test');
    file = File('${dir.path}/zb.sqlite');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  AppDatabase open() => AppDatabase(NativeDatabase(file));

  test('projects and settings survive closing and reopening the database',
      () async {
    var db = open();
    final repo = DriftProjectRepository(db, FakeClock(), SequentialIds());
    final created =
        await repo.create(title: 'Tesis', type: ProjectType.document);
    expect(created, isA<Ok<Project>>());
    await DriftSettingsRepository(db).save(
      const AppSettings(
        appearance: AppearanceMode.dark,
        language: LanguagePreference.es,
      ),
    );
    await db.close(); // simulates the process being killed after commit

    db = open();
    addTearDown(db.close);
    final reopened = DriftProjectRepository(db, FakeClock(), SequentialIds());
    final list = await reopened.watchProjects().first;
    expect(list.map((p) => p.title), ['Tesis']);
    final settings = await DriftSettingsRepository(db).load();
    expect(settings.appearance, AppearanceMode.dark);
    expect(settings.language, LanguagePreference.es);
  });

  test('schema version is recorded in the file', () async {
    final db = open();
    addTearDown(db.close);
    final row = await db.customSelect('PRAGMA user_version').getSingle();
    expect(row.read<int>('user_version'), AppDatabase.currentSchemaVersion);
  });
}
