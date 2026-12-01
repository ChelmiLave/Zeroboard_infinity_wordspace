import 'package:drift/drift.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_repository.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

/// Stores Canvas content in `project_content` and touches the project row.
class DriftCanvasRepository implements CanvasRepository {
  /// Creates the repository.
  DriftCanvasRepository(this._db, this._clock);

  final AppDatabase _db;
  final Clock _clock;

  @override
  Future<Result<CanvasDocument>> load(String projectId) async {
    try {
      final row = await (_db.select(_db.projectContents)
            ..where((t) => t.projectId.equals(projectId)))
          .getSingleOrNull();
      if (row == null) return const Err(NotFoundFailure());
      return CanvasDocument.parse(row.contentJson);
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  @override
  Future<Result<void>> save(String projectId, CanvasDocument document) async {
    final now = _clock.now().millisecondsSinceEpoch;
    final json = document.toJsonString();
    try {
      final saved = await _db.transaction(() async {
        final project = await (_db.select(_db.projects)
              ..where((t) => t.id.equals(projectId) & t.deletedAt.isNull()))
            .getSingleOrNull();
        if (project == null) return false;
        final affected = await (_db.update(_db.projectContents)
              ..where((t) => t.projectId.equals(projectId)))
            .write(
          ProjectContentsCompanion(
            contentJson: Value(json),
            schemaVersion: const Value(canvasSchemaVersion),
            updatedAt: Value(now),
          ),
        );
        if (affected == 0) return false;
        final status = SyncStatus.values.asNameMap()[project.syncStatus] ??
            SyncStatus.local;
        await (_db.update(_db.projects)..where((t) => t.id.equals(projectId)))
            .write(
          ProjectsCompanion(
            updatedAt: Value(now),
            localRevision: Value(project.localRevision + 1),
            syncStatus: Value(afterLocalChange(status).name),
          ),
        );
        // Keep the canvas -> note reference index in step with the content.
        await (_db.delete(_db.canvasNoteRefs)
              ..where((t) => t.projectId.equals(projectId)))
            .go();
        final noteIds = document.noteIds;
        if (noteIds.isNotEmpty) {
          await _db.batch((b) {
            b.insertAll(_db.canvasNoteRefs, [
              for (final id in noteIds)
                CanvasNoteRefsCompanion.insert(projectId: projectId, noteId: id),
            ]);
          });
        }
        return true;
      });
      return saved ? const Ok(null) : const Err(NotFoundFailure());
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }
}
