import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/projects/presentation/widgets/state_message.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Lists notes so the user can place a reference to one on the canvas.
/// Pops with the chosen note id.
class NotePickerSheet extends ConsumerWidget {
  /// Creates the sheet.
  const NotePickerSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final notes = ref.watch(notePreviewsProvider);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  l10n.pickNoteTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            Flexible(
              child: notes.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
                error: (_, _) => StateMessage(
                  icon: Icons.error_outline,
                  title: l10n.loadError,
                ),
                data: (map) => map.isEmpty
                    ? StateMessage(
                        icon: Icons.sticky_note_2_outlined,
                        title: l10n.pickNoteEmpty,
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final entry in map.entries)
                            ListTile(
                              leading: const Icon(Icons.sticky_note_2_outlined),
                              title: Text(
                                entry.value.title.trim().isEmpty
                                    ? l10n.untitledNote
                                    : entry.value.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                entry.value.content,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.of(context).pop(entry.key),
                            ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
