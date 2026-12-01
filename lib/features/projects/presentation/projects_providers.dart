import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

/// Selected type filter; null means all.
class ProjectFilterNotifier extends Notifier<ProjectType?> {
  @override
  ProjectType? build() => null;

  /// Sets the filter ([type] null clears it).
  void select(ProjectType? type) => state = type;
}

/// Type filter provider.
final projectFilterProvider =
    NotifierProvider<ProjectFilterNotifier, ProjectType?>(
  ProjectFilterNotifier.new,
);

/// Live list of projects for the current filter.
final projectsProvider = StreamProvider.autoDispose<List<Project>>((ref) {
  final type = ref.watch(projectFilterProvider);
  return ref.watch(projectRepositoryProvider).watchProjects(type: type);
});

/// One project by id (null if missing or deleted).
final projectByIdProvider =
    FutureProvider.autoDispose.family<Project?, String>((ref, id) {
  return ref.watch(projectRepositoryProvider).getById(id);
});

/// Intent methods the views call; every one goes through the repository.
class ProjectActions {
  /// Creates the actions facade.
  const ProjectActions(this._ref);

  final Ref _ref;

  /// Creates a project.
  Future<Result<Project>> create({
    required String title,
    required ProjectType type,
    String? description,
  }) =>
      _ref.read(projectRepositoryProvider).create(
            title: title,
            type: type,
            description: description,
          );

  /// Renames a project.
  Future<Result<Project>> rename(String id, String title) =>
      _ref.read(projectRepositoryProvider).rename(id, title);

  /// Deletes a project.
  Future<Result<void>> delete(String id) =>
      _ref.read(projectRepositoryProvider).delete(id);
}

/// Actions provider.
final projectActionsProvider = Provider<ProjectActions>(ProjectActions.new);
