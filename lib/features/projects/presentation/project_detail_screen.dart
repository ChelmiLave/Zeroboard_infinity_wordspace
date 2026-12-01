import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/theme/zb_colors.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_screen.dart';
import 'package:zeroboard/features/docs/presentation/docs_editor_screen.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/projects_providers.dart';
import 'package:zeroboard/features/projects/presentation/widgets/state_message.dart';
import 'package:zeroboard/features/projects/presentation/widgets/sync_badge.dart';
import 'package:zeroboard/features/slides/presentation/slides_editor_screen.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Opens the editor of the project (Canvas, Slides, Docs); Notes open elsewhere.
class ProjectDetailScreen extends ConsumerWidget {
  /// Creates the screen for [projectId].
  const ProjectDetailScreen({required this.projectId, super.key});

  /// Identity comes from the route path, never from state.
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final project = ref.watch(projectByIdProvider(projectId));
    final loaded = project.value;
    if (loaded != null && loaded.type == ProjectType.canvas) {
      return CanvasEditorScreen(projectId: loaded.id, title: loaded.title);
    }
    if (loaded != null && loaded.type == ProjectType.slides) {
      return SlidesEditorScreen(projectId: loaded.id, title: loaded.title);
    }
    if (loaded != null && loaded.type == ProjectType.document) {
      return DocsEditorScreen(projectId: loaded.id, title: loaded.title);
    }
    return Scaffold(
      appBar: AppBar(title: Text(project.value?.title ?? '')),
      body: project.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => StateMessage(
          icon: Icons.error_outline,
          title: l10n.loadError,
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(projectByIdProvider(projectId)),
        ),
        data: (p) => p == null
            ? StateMessage(icon: Icons.search_off, title: l10n.errNotFound)
            : _Body(project: p),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.project});

  final Project project;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = ZbColors.of(context);
    final typeLabel = projectTypeLabel(l10n, project.type);
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(projectTypeIcon(project.type), size: 64, color: c.accent),
                const SizedBox(height: 16),
                Text(l10n.editorComingSoonTitle,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(l10n.editorComingSoonBody(typeLabel),
                    textAlign: TextAlign.center),
                const SizedBox(height: 16),
                Text(l10n.savedLocally,
                    style: TextStyle(color: c.textSecondary)),
                const SizedBox(height: 8),
                SyncBadge(status: project.syncStatus),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
