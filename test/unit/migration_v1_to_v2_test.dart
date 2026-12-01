import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';

/// Regression test: a database created by app v0.1.0 (schema v1) must upgrade
/// to the latest version keeping its projects and gaining the Notes tables.
///
/// The v1 DDL below is hand-written to match the v1 `projects` table.
void main() {
  test('v1 -> latest keeps projects and creates the newer tables', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
            CREATE TABLE projects (
              id TEXT NOT NULL PRIMARY KEY,
              title TEXT NOT NULL,
              type TEXT NOT NULL,
              description TEXT NULL,
              owner_id TEXT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER NULL,
              local_revision INTEGER NOT NULL DEFAULT 1,
              sync_status TEXT NOT NULL DEFAULT 'local'
            )''');
          raw.execute(
            "INSERT INTO projects (id, title, type, created_at, updated_at) "
            "VALUES ('p1', 'Viejo', 'canvas', 1, 1)",
          );
          raw.execute('PRAGMA user_version = 1');
        },
      ),
    );
    addTearDown(db.close);

    final projects = await db.select(db.projects).get();
    expect(projects.single.title, 'Viejo');

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final names = tables.map((r) => r.read<String>('name')).toSet();
    expect(names, containsAll(['notes', 'note_categories', 'note_tags', 'canvas_note_refs']));

    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), AppDatabase.currentSchemaVersion);
  });
}
