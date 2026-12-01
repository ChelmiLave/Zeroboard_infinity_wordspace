import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

/// Maximum length of a project title.
const int maxProjectTitleLength = 120;

/// Single read/write path for projects. Local-first: every write is committed
/// to the device before anything else happens.
abstract interface class ProjectRepository {
  /// Live list of non-deleted projects, newest modification first.
  Stream<List<Project>> watchProjects({ProjectType? type});

  /// Returns the non-deleted project with [id], or null.
  Future<Project?> getById(String id);

  /// Creates a project (and its empty content row) in one transaction.
  Future<Result<Project>> create({
    required String title,
    required ProjectType type,
    String? description,
  });

  /// Renames a project and bumps its local revision.
  Future<Result<Project>> rename(String id, String title);

  /// Soft-deletes (tombstones) a project so the delete can be propagated.
  Future<Result<void>> delete(String id);
}
