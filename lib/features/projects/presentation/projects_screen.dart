import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_notifier.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/sharing/domain/zboard_service.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/projects_providers.dart';
import 'package:zeroboard/features/projects/presentation/widgets/create_project_sheet.dart';
import 'package:zeroboard/features/projects/presentation/widgets/project_card.dart';
import 'package:zeroboard/features/projects/presentation/widgets/rename_project_dialog.dart';
import 'package:zeroboard/features/projects/presentation/widgets/state_message.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Home: list, filter and create projects.
class ProjectsScreen extends ConsumerWidget {
  /// Creates the screen.
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final filter = ref.watch(projectFilterProvider);
    final projects = ref.watch(projectsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.projectsTitle),
        actions: [
          IconButton(
            key: const Key('import-zboard'),
            tooltip: l10n.importProject,
            icon: const Icon(Icons.file_open_outlined),
            onPressed: () => _import(context, ref),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        // Several tabs keep their own FAB alive; a shared Hero tag crashes
        // route transitions ("multiple heroes share the same tag").
        heroTag: null,
        onPressed: () => _showCreate(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.newProject),
      ),
      body: Column(
        children: [
          _FilterBar(selected: filter),
          Expanded(
            child: projects.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => StateMessage(
                icon: Icons.error_outline,
                title: l10n.loadError,
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(projectsProvider),
              ),
              data: (items) => items.isEmpty
                  ? _EmptyState(filtered: filter != null)
                  : _ProjectGrid(projects: items),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final bytes = await ref.read(zboardPickerProvider)();
    if (bytes == null) return;
    final result = await ref.read(zboardServiceProvider).import(bytes);
    if (result is Ok<String>) {
      ref.read(analyticsProvider.notifier).record(UsageEvent.zboardImport);
    }
    final text = switch (result) {
      Ok(:final value) => l10n.importedProject(value),
      Err(:final failure) => failureMessage(l10n, failure),
    };
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  static Future<void> _showCreate(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => const CreateProjectSheet(),
    );
  }
}

class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.selected});

  final ProjectType? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(projectFilterProvider.notifier);
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          ChoiceChip(
            label: Text(l10n.filterAll),
            selected: selected == null,
            onSelected: (_) => notifier.select(null),
          ),
          for (final t in ProjectType.values) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              avatar: Icon(projectTypeIcon(t), size: 18),
              label: Text(projectTypeLabel(l10n, t)),
              selected: selected == t,
              onSelected: (_) => notifier.select(t),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyState extends ConsumerWidget {
  const _EmptyState({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return filtered
        ? StateMessage(
            icon: Icons.filter_alt_off_outlined,
            title: l10n.emptyFilterTitle,
            body: l10n.emptyFilterBody,
            actionLabel: l10n.clearFilter,
            onAction: () => ref.read(projectFilterProvider.notifier).select(null),
          )
        : StateMessage(
            icon: Icons.folder_open_outlined,
            title: l10n.emptyProjectsTitle,
            body: l10n.emptyProjectsBody,
          );
  }
}

class _ProjectGrid extends ConsumerWidget {
  const _ProjectGrid({required this.projects});

  final List<Project> projects;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GridView.builder(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 96),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 420,
        mainAxisExtent: 128,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: projects.length,
      itemBuilder: (context, i) {
        final project = projects[i];
        return ProjectCard(
          key: ValueKey(project.id),
          project: project,
          onOpen: () => context.push('/project/${project.id}'),
          onMenu: (action) => _onMenu(context, ref, project, action),
        );
      },
    );
  }

  Future<void> _onMenu(
    BuildContext context,
    WidgetRef ref,
    Project project,
    ProjectMenuAction action,
  ) async {
    switch (action) {
      case ProjectMenuAction.rename:
        await showDialog<void>(
          context: context,
          builder: (_) => RenameProjectDialog(project: project),
        );
      case ProjectMenuAction.shareFile:
        await _exportFile(context, ref, project, share: true);
      case ProjectMenuAction.saveFile:
        await _exportFile(context, ref, project, share: false);
      case ProjectMenuAction.delete:
        await _confirmDelete(context, ref, project);
    }
  }

  /// Writes the project as a `.zboard` and shares it or lets the user pick
  /// where to save it.
  Future<void> _exportFile(
    BuildContext context,
    WidgetRef ref,
    Project project, {
    required bool share,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    void fail(Failure f) => messenger.showSnackBar(SnackBar(content: Text(failureMessage(l10n, f))));
    final packed = await ref.read(zboardServiceProvider).export(project.id);
    if (packed is Err<ZboardFile>) return fail(packed.failure);
    final file = (packed as Ok<ZboardFile>).value;
    final written = await ref.read(exportFileStoreProvider).write(file.fileName, file.bytes);
    if (written is Err<String>) return fail(written.failure);
    final path = (written as Ok<String>).value;
    final gateway = ref.read(exportShareGatewayProvider);
    if (share) {
      final r = await gateway.shareFile(
        path: path,
        mimeType: 'application/octet-stream',
        subject: project.title,
      );
      if (r is Err<void>) fail(r.failure);
    } else {
      final r = await gateway.saveFileAs(path: path, fileName: file.fileName);
      switch (r) {
        case Err(:final failure):
          fail(failure);
        case Ok(:final value):
          if (value != null) messenger.showSnackBar(SnackBar(content: Text(l10n.exportSaved)));
      }
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Project project,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.deleteProjectTitle),
        content: Text(l10n.deleteProjectBody(project.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    // null (dismissed by tapping outside / back) is treated as cancel.
    if (confirmed != true) return;
    final result = await ref.read(projectActionsProvider).delete(project.id);
    if (result is Err<void>) {
      messenger.showSnackBar(
        SnackBar(content: Text(failureMessage(l10n, result.failure))),
      );
    }
  }
}
