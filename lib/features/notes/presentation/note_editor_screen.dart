import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:zeroboard/core/theme/note_palette.dart';
import 'package:zeroboard/core/theme/zb_colors.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/notes/presentation/note_editor_notifier.dart';
import 'package:zeroboard/features/notes/presentation/notes_providers.dart';
import 'package:zeroboard/features/notes/presentation/widgets/note_options_panel.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/widgets/state_message.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Editor for one note with visible autosave.
class NoteEditorScreen extends ConsumerStatefulWidget {
  /// Creates the editor for [noteId].
  const NoteEditorScreen({required this.noteId, super.key});

  /// Identity from the route path.
  final String noteId;

  @override
  ConsumerState<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends ConsumerState<NoteEditorScreen>
    with WidgetsBindingObserver {
  TextEditingController? _title;
  TextEditingController? _content;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _title?.dispose();
    _content?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Flush when the app may be killed in the background.
    if (state != AppLifecycleState.resumed) {
      unawaited(ref.read(noteEditorProvider(widget.noteId).notifier).flush());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(noteEditorProvider(widget.noteId));
    return async.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(),
        body: StateMessage(
          icon: Icons.error_outline,
          title: l10n.loadError,
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(noteEditorProvider(widget.noteId)),
        ),
      ),
      data: (s) {
        if (s.note == null) {
          return Scaffold(
            appBar: AppBar(),
            body: StateMessage(icon: Icons.search_off, title: l10n.errNotFound),
          );
        }
        _title ??= TextEditingController(text: s.draft.title);
        _content ??= TextEditingController(text: s.draft.content);
        return _EditorBody(
          noteId: widget.noteId,
          title: _title!,
          content: _content!,
        );
      },
    );
  }
}

class _EditorBody extends ConsumerWidget {
  const _EditorBody({
    required this.noteId,
    required this.title,
    required this.content,
  });

  final String noteId;
  final TextEditingController title;
  final TextEditingController content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = noteEditorProvider(noteId);
    final notifier = ref.read(provider.notifier);
    final draft = ref.watch(provider.select((a) => a.value?.draft));
    if (draft == null) return const SizedBox.shrink();
    final bg = NotePalette.background(context, draft.color);
    final fg = NotePalette.foreground(context, draft.color);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.editNote),
        actions: [
          _SaveIndicator(noteId: noteId),
          IconButton(
            tooltip: l10n.delete,
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(context, ref),
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ZbColors.of(context).border),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        TextField(
                          key: const Key('note-title'),
                          controller: title,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(color: fg),
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            hintText: l10n.noteTitleHint,
                            hintStyle: TextStyle(color: fg.withValues(alpha: 0.6)),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                          onChanged: (v) =>
                              notifier.edit((d) => d.copyWith(title: v)),
                        ),
                        TextField(
                          key: const Key('note-content'),
                          controller: content,
                          style: Theme.of(context)
                              .textTheme
                              .bodyLarge
                              ?.copyWith(color: fg),
                          minLines: 8,
                          maxLines: null,
                          keyboardType: TextInputType.multiline,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: l10n.noteBodyHint,
                            hintStyle: TextStyle(color: fg.withValues(alpha: 0.6)),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                          onChanged: (v) =>
                              notifier.edit((d) => d.copyWith(content: v)),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                NoteOptionsPanel(draft: draft, onChanged: notifier.edit),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final provider = noteEditorProvider(noteId);
    final draft = ref.read(provider).value?.draft;
    final name = (draft == null || draft.title.trim().isEmpty)
        ? l10n.untitledNote
        : draft.title;
    final refs = await ref.read(noteActionsProvider).countReferences(noteId);
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.deleteNoteTitle),
        content: Text(
          refs > 0
              ? l10n.deleteNoteReferencedBody(name, refs)
              : l10n.deleteNoteBody(name),
        ),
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
    if (confirmed != true) return;
    final result = await ref.read(provider.notifier).deleteNote();
    switch (result) {
      case Ok():
        router.pop();
      case Err(:final failure):
        messenger.showSnackBar(
          SnackBar(content: Text(failureMessage(l10n, failure))),
        );
    }
  }
}

class _SaveIndicator extends ConsumerWidget {
  const _SaveIndicator({required this.noteId});

  final String noteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = noteEditorProvider(noteId);
    final status = ref.watch(provider.select((a) => a.value?.status));
    if (status == null) return const SizedBox.shrink();
    final (icon, label) = switch (status) {
      SaveStatus.saved => (Icons.check_circle_outline, l10n.noteSaved),
      SaveStatus.dirty => (Icons.edit_note, l10n.noteSaving),
      SaveStatus.saving => (Icons.sync, l10n.noteSaving),
      SaveStatus.error => (Icons.error_outline, l10n.noteSaveError),
    };
    return Semantics(
      liveRegion: true,
      label: label,
      child: IconButton(
        tooltip: label,
        icon: Icon(
          icon,
          color: status == SaveStatus.error
              ? Theme.of(context).colorScheme.error
              : null,
        ),
        onPressed: status == SaveStatus.error
            ? () => unawaited(ref.read(provider.notifier).flush())
            : null,
      ),
    );
  }
}
