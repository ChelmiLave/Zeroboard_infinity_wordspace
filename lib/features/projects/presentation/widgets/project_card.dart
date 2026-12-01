import 'package:flutter/material.dart';
import 'package:zeroboard/core/theme/zb_colors.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/widgets/project_preview.dart';
import 'package:zeroboard/features/projects/presentation/widgets/sync_badge.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Actions available from a card's menu.
enum ProjectMenuAction { rename, shareFile, saveFile, delete }

/// Tile summarising one project.
class ProjectCard extends StatelessWidget {
  /// Creates the card.
  const ProjectCard({
    required this.project,
    required this.onOpen,
    required this.onMenu,
    super.key,
  });

  /// Project to show.
  final Project project;

  /// Called when the card is tapped.
  final VoidCallback onOpen;

  /// Called with the chosen menu action.
  final ValueChanged<ProjectMenuAction> onMenu;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = ZbColors.of(context);
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 4, 12),
          child: Row(
            children: [
              ProjectPreview(project: project),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (project.description != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        project.description!,
                        key: Key('project-description-${project.id}'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      '${projectTypeLabel(l10n, project.type)} · '
                      '${l10n.modifiedOn(formatModified(context, project.updatedAt))}',
                      maxLines: 2,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    SyncBadge(status: project.syncStatus),
                  ],
                ),
              ),
              PopupMenuButton<ProjectMenuAction>(
                tooltip: l10n.projectActions,
                onSelected: onMenu,
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: ProjectMenuAction.rename,
                    child: Text(l10n.rename),
                  ),
                  PopupMenuItem(
                    value: ProjectMenuAction.shareFile,
                    child: Text(l10n.projectShareZboard),
                  ),
                  PopupMenuItem(
                    value: ProjectMenuAction.saveFile,
                    child: Text(l10n.projectSaveZboard),
                  ),
                  PopupMenuItem(
                    value: ProjectMenuAction.delete,
                    child: Text(l10n.delete),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
