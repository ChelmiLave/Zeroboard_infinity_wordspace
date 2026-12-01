import 'package:drift/drift.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/domain/project_repository.dart';

/// Drift/SQLite implementation of [ProjectRepository].
class DriftProjectRepository implements ProjectRepository {
  /// Creates the repository.
  DriftProjectRepository(this._db, this._clock, this._ids);

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  @override
  Stream<List<Project>> watchProjects({ProjectType? type}) {
    final query = _db.select(_db.projects)
      ..where((t) => t.deletedAt.isNull());
    if (type != null) {
      query.where((t) => t.type.equals(type.name));
    }
    query.orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    return query.watch().map((rows) => rows.map(_toDomain).toList());
  }

  @override
  Future<Project?> getById(String id) async {
    final row = await _liveRow(id);
    return row == null ? null : _toDomain(row);
  }

  @override
  Future<Result<Project>> create({
    required String title,
    required ProjectType type,
    String? description,
  }) async {
    final invalid = _validateTitle(title);
    if (invalid != null) return Err(invalid);
    final now = _clock.now().millisecondsSinceEpoch;
    final cleanDescription = description?.trim();
    final id = _ids.next();
    try {
      final row = await _db.transaction(() async {
        await _db.into(_db.projects).insert(
              ProjectsCompanion.insert(
                id: id,
                title: title.trim(),
                type: type.name,
                createdAt: now,
                updatedAt: now,
                description: Value(
                  (cleanDescription == null || cleanDescription.isEmpty)
                      ? null
                      : cleanDescription,
                ),
              ),
            );
        await _db.into(_db.projectContents).insert(
              ProjectContentsCompanion.insert(
                id: _ids.next(),
                projectId: id,
                contentJson: '{}',
                updatedAt: now,
              ),
            );
        return (_db.select(_db.projects)..where((t) => t.id.equals(id)))
            .getSingle();
      });
      return Ok(_toDomain(row));
    } on Exception catch (e) {
      // Boundary: any driver/sqlite failure becomes a typed value.
      return Err(StorageFailure(e));
    }
  }

  @override
  Future<Result<Project>> rename(String id, String title) async {
    final invalid = _validateTitle(title);
    if (invalid != null) return Err(invalid);
    final now = _clock.now().millisecondsSinceEpoch;
    try {
      final updated = await _db.transaction(() async {
        final row = await _liveRow(id);
        if (row == null) return null;
        await (_db.update(_db.projects)..where((t) => t.id.equals(id))).write(
          ProjectsCompanion(
            title: Value(title.trim()),
            updatedAt: Value(now),
            localRevision: Value(row.localRevision + 1),
            syncStatus: Value(_afterLocalChange(row.syncStatus)),
          ),
        );
        return (_db.select(_db.projects)..where((t) => t.id.equals(id)))
            .getSingle();
      });
      return updated == null
          ? const Err(NotFoundFailure())
          : Ok(_toDomain(updated));
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  @override
  Future<Result<void>> delete(String id) async {
    final now = _clock.now().millisecondsSinceEpoch;
    try {
      final found = await _db.transaction(() async {
        final row = await _liveRow(id);
        if (row == null) return false;
        await (_db.update(_db.projects)..where((t) => t.id.equals(id))).write(
          ProjectsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            localRevision: Value(row.localRevision + 1),
            syncStatus: Value(_afterLocalChange(row.syncStatus)),
          ),
        );
        return true;
      });
      return found ? const Ok(null) : const Err(NotFoundFailure());
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  Future<ProjectRow?> _liveRow(String id) {
    return (_db.select(_db.projects)
          ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
        .getSingleOrNull();
  }

  static ValidationFailure? _validateTitle(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return const ValidationFailure('title_empty');
    if (trimmed.length > maxProjectTitleLength) {
      return const ValidationFailure('title_too_long');
    }
    return null;
  }

  /// A change to an already-synced project makes it pending again.
  static String _afterLocalChange(String current) =>
      current == SyncStatus.synced.name ? SyncStatus.pending.name : current;

  static Project _toDomain(ProjectRow r) => Project(
        id: r.id,
        title: r.title,
        type: ProjectType.values.byName(r.type),
        description: r.description,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt, isUtc: true),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt, isUtc: true),
        deletedAt: r.deletedAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(r.deletedAt!, isUtc: true),
        localRevision: r.localRevision,
        syncStatus: SyncStatus.values.byName(r.syncStatus),
      );
}
