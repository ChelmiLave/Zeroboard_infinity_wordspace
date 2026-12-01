import 'package:flutter/material.dart';
import 'package:zeroboard/core/theme/note_palette.dart';
import 'package:zeroboard/features/notes/domain/note.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Summary tile for a note in the list.
class NoteCard extends StatelessWidget {
  /// Creates the card.
  const NoteCard({
    required this.note,
    required this.onOpen,
    this.categoryName,
    super.key,
  });

  /// Note to show.
  final Note note;

  /// Resolved category name, if any.
  final String? categoryName;

  /// Called when tapped.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final fg = NotePalette.foreground(context, note.draft.color);
    final title =
        note.draft.title.trim().isEmpty ? l10n.untitledNote : note.draft.title;
    final meta = [
      ?categoryName,
      for (final t in note.draft.tags) '#$t',
    ].join('  ');
    return Card(
      color: NotePalette.background(context, note.draft.color),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(color: fg),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Text(
                  note.draft.content,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: fg),
                ),
              ),
              if (meta.isNotEmpty)
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(color: fg),
                ),
              Text(
                formatModified(context, note.updatedAt),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: fg.withValues(alpha: 0.8)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
