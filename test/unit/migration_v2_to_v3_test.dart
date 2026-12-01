import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';

/// A v2 database (projects + Notes tables) must gain `canvas_note_refs`
/// without losing data.
void main() {
  test('v2 -> v3 creates canvas_note_refs and keeps existing rows', () async {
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
            "VALUES ('p1', 'Previo', 'canvas', 1, 1)",
          );
          raw.execute('PRAGMA user_version = 2');
        },
      ),
    );
    addTearDown(db.close);

    // Notes tables do not exist in this fixture; only the v3 step must run.
    final projects = await db.select(db.projects).get();
    expect(projects.single.title, 'Previo');

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    expect(
      tables.map((r) => r.read<String>('name')),
      contains('canvas_note_refs'),
    );
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), AppDatabase.currentSchemaVersion);
  });
}
