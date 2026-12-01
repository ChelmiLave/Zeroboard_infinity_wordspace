import 'package:drift/drift.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/docs_repository.dart';

/// Stores Docs content in `project_contents` and touches the project row.
class DriftDocsRepository implements DocsRepository {
  /// Creates the repository.
  DriftDocsRepository(this._db, this._clock, this._ids);

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  @override
  Future<Result<DocDocument>> load(String projectId) async {
    try {
      final row = await (_db.select(_db.projectContents)
            ..where((t) => t.projectId.equals(projectId)))
          .getSingleOrNull();
      if (row == null) return const Err(NotFoundFailure());
      return DocDocument.parse(row.contentJson, _ids.next);
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  @override
  Future<Result<void>> save(String projectId, DocDocument document) async {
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
            schemaVersion: const Value(docsSchemaVersion),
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
        return true;
      });
      return saved ? const Ok(null) : const Err(NotFoundFailure());
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }
}
