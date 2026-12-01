import 'package:drift/drift.dart';

part 'app_database.g.dart';

/// `projects` table (PRD 10).
@DataClassName('ProjectRow')
@TableIndex(name: 'idx_projects_updated_at', columns: {#updatedAt})
@TableIndex(name: 'idx_projects_type', columns: {#type})
class Projects extends Table {
  @override
  String get tableName => 'projects';

  TextColumn get id => text()();
  TextColumn get title => text().withLength(min: 1, max: 120)();
  TextColumn get type => text()();
  TextColumn get description => text().nullable()();
  TextColumn get ownerId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get localRevision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus => text().withDefault(const Constant('local'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// `project_content` table: structured content as versioned JSON.
@DataClassName('ProjectContentRow')
class ProjectContents extends Table {
  @override
  String get tableName => 'project_content';

  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id)();
  TextColumn get contentJson => text()();
  IntColumn get schemaVersion => integer().withDefault(const Constant(1))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// `assets` table: binaries live on disk, only references live here.
@DataClassName('AssetRow')
@TableIndex(name: 'idx_assets_project_id', columns: {#projectId})
class Assets extends Table {
  @override
  String get tableName => 'assets';

  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id)();
  TextColumn get filePath => text()();
  TextColumn get mimeType => text()();
  TextColumn get checksum => text()();
  IntColumn get sizeBytes => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// `sync_queue` table: persistent pending remote operations (unused until phase 4).
@DataClassName('SyncQueueRow')
@TableIndex(name: 'idx_sync_queue_status', columns: {#status, #nextAttemptAt})
class SyncQueue extends Table {
  @override
  String get tableName => 'sync_queue';

  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id)();
  TextColumn get operation => text()();
  TextColumn get payloadReference => text().nullable()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get nextAttemptAt => integer().nullable()();
  TextColumn get status => text().withDefault(const Constant('pending'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// `sync_metadata` table: remote link per project (unused until phase 4).
@DataClassName('SyncMetadataRow')
class SyncMetadata extends Table {
  @override
  String get tableName => 'sync_metadata';

  TextColumn get projectId => text().references(Projects, #id)();
  TextColumn get provider => text()();
  TextColumn get remoteFileId => text()();
  TextColumn get remoteVersion => text().nullable()();
  TextColumn get remoteChecksum => text().nullable()();
  IntColumn get lastSyncedAt => integer().nullable()();
  TextColumn get lastSyncError => text().nullable()();

  @override
  Set<Column> get primaryKey => {projectId};
}

/// `app_settings` key/value table for device preferences.
@DataClassName('AppSettingRow')
class AppSettingsEntries extends Table {
  @override
  String get tableName => 'app_settings';

  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// `note_categories` table: user-defined note categories.
@DataClassName('NoteCategoryRow')
class NoteCategories extends Table {
  @override
  String get tableName => 'note_categories';

  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 40)();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// `notes` table: independent notes (decision D-13). Canvas will reference
/// them by `id`, never copy their content.
@DataClassName('NoteRow')
@TableIndex(name: 'idx_notes_updated_at', columns: {#updatedAt})
class Notes extends Table {
  @override
  String get tableName => 'notes';

  TextColumn get id => text()();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get content => text().withDefault(const Constant(''))();
  TextColumn get color => text().withDefault(const Constant('none'))();
  TextColumn get categoryId =>
      text().nullable().references(NoteCategories, #id)();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get localRevision => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};
}

/// `note_tags` table: one row per (note, tag).
@DataClassName('NoteTagRow')
class NoteTags extends Table {
  @override
  String get tableName => 'note_tags';

  TextColumn get noteId => text().references(Notes, #id)();
  TextColumn get tag => text()();

  @override
  Set<Column> get primaryKey => {noteId, tag};
}

/// `canvas_note_refs` table: which notes each canvas references (by id, never a
/// copy). `note_id` has no foreign key on purpose: a reference may dangle and
/// the canvas then shows a controlled "unavailable" state.
@DataClassName('CanvasNoteRefRow')
@TableIndex(name: 'idx_canvas_note_refs_note_id', columns: {#noteId})
class CanvasNoteRefs extends Table {
  @override
  String get tableName => 'canvas_note_refs';

  TextColumn get projectId => text().references(Projects, #id)();
  TextColumn get noteId => text()();

  @override
  Set<Column> get primaryKey => {projectId, noteId};
}

/// Local SQLite database. Only `lib/**/data/` and bootstrap may import this.
@DriftDatabase(
  tables: [
    Projects,
    ProjectContents,
    Assets,
    SyncQueue,
    SyncMetadata,
    AppSettingsEntries,
    NoteCategories,
    Notes,
    NoteTags,
    CanvasNoteRefs,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Opens the database on [executor].
  AppDatabase(super.executor);

  /// Bump together with a forward-only step in [migration].
  static const int currentSchemaVersion = 3;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          // Forward-only steps, one `if (from < N)` per version.
          if (from < 2) {
            // v2: Notes module.
            await m.createTable(noteCategories);
            await m.createTable(notes);
            await m.createTable(noteTags);
            await m.createIndex(idxNotesUpdatedAt);
          }
          if (from < 3) {
            // v3: canvas -> note references.
            await m.createTable(canvasNoteRefs);
            await m.createIndex(idxCanvasNoteRefsNoteId);
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}
