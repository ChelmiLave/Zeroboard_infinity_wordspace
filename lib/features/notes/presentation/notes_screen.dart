import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/notes/domain/note.dart';
import 'package:zeroboard/features/notes/presentation/notes_providers.dart';
import 'package:zeroboard/features/notes/presentation/widgets/note_card.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/widgets/state_message.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Notes list with search and category filter.
class NotesScreen extends ConsumerWidget {
  /// Creates the screen.
  const NotesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final filter = ref.watch(noteFilterProvider);
    final notes = ref.watch(notesProvider);
    final categories = ref.watch(noteCategoriesProvider).value ?? const [];
    final names = {for (final c in categories) c.id: c.name};
    return Scaffold(
      appBar: AppBar(title: Text(l10n.notesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        // Several tabs keep their own FAB alive; a shared Hero tag crashes
        // route transitions ("multiple heroes share the same tag").
        heroTag: null,
        onPressed: () => _create(context, ref),
        icon: const Icon(Icons.add),
        label: Text(l10n.newNote),
      ),
      body: Column(
        children: [
          const _SearchField(),
          _CategoryBar(categories: categories, selectedId: filter.categoryId),
          Expanded(
            child: notes.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => StateMessage(
                icon: Icons.error_outline,
                title: l10n.loadError,
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(notesProvider),
              ),
              data: (items) => items.isEmpty
                  ? _Empty(filtered: filter.isActive)
                  : _NoteGrid(notes: items, categoryNames: names),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref.read(noteActionsProvider).create();
    switch (result) {
      case Ok(:final value):
        unawaited(router.push<void>('/notes/${value.id}'));
      case Err(:final failure):
        messenger.showSnackBar(
          SnackBar(content: Text(failureMessage(l10n, failure))),
        );
    }
  }
}

class _SearchField extends ConsumerStatefulWidget {
  const _SearchField();

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: TextField(
        controller: _controller,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: l10n.searchNotes,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (_, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: l10n.clearFilter,
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _controller.clear();
                      ref.read(noteFilterProvider.notifier).setQuery('');
                    },
                  ),
          ),
          isDense: true,
        ),
        onChanged: ref.read(noteFilterProvider.notifier).setQuery,
      ),
    );
  }
}

class _CategoryBar extends ConsumerWidget {
  const _CategoryBar({required this.categories, required this.selectedId});

  final List<NoteCategory> categories;
  final String? selectedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(noteFilterProvider.notifier);
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        children: [
          ChoiceChip(
            label: Text(l10n.filterAll),
            selected: selectedId == null,
            onSelected: (_) => notifier.setCategory(null),
          ),
          for (final c in categories) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(c.name),
              selected: selectedId == c.id,
              onSelected: (_) => notifier.setCategory(c.id),
            ),
          ],
        ],
      ),
    );
  }
}

class _Empty extends ConsumerWidget {
  const _Empty({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return filtered
        ? StateMessage(
            icon: Icons.search_off,
            title: l10n.emptyNotesSearchTitle,
            body: l10n.emptyNotesSearchBody,
            actionLabel: l10n.clearFilter,
            onAction: () => ref.read(noteFilterProvider.notifier).clear(),
          )
        : StateMessage(
            icon: Icons.sticky_note_2_outlined,
            title: l10n.emptyNotesTitle,
            body: l10n.emptyNotesBody,
          );
  }
}

class _NoteGrid extends StatelessWidget {
  const _NoteGrid({required this.notes, required this.categoryNames});

  final List<Note> notes;
  final Map<String, String> categoryNames;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 96),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 320,
        mainAxisExtent: 180,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: notes.length,
      itemBuilder: (context, i) {
        final note = notes[i];
        return NoteCard(
          key: ValueKey(note.id),
          note: note,
          categoryName: categoryNames[note.draft.categoryId],
          onOpen: () => context.push('/notes/${note.id}'),
        );
      },
    );
  }
}
