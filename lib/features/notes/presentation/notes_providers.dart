import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/notes/domain/note.dart';

/// Search text and category filter of the notes list.
final class NoteFilter {
  /// Creates a filter.
  const NoteFilter({this.query = '', this.categoryId});

  /// Free-text query (title, body, tags).
  final String query;

  /// Selected category, or null for all.
  final String? categoryId;

  /// Whether any filter is active.
  bool get isActive => query.trim().isNotEmpty || categoryId != null;

  @override
  bool operator ==(Object other) =>
      other is NoteFilter &&
      other.query == query &&
      other.categoryId == categoryId;

  @override
  int get hashCode => Object.hash(query, categoryId);
}

/// Owns the notes list filter.
class NoteFilterNotifier extends Notifier<NoteFilter> {
  @override
  NoteFilter build() => const NoteFilter();

  /// Sets the search text.
  void setQuery(String query) =>
      state = NoteFilter(query: query, categoryId: state.categoryId);

  /// Sets the category (null = all).
  void setCategory(String? id) =>
      state = NoteFilter(query: state.query, categoryId: id);

  /// Clears both.
  void clear() => state = const NoteFilter();
}

/// Filter provider.
final noteFilterProvider =
    NotifierProvider<NoteFilterNotifier, NoteFilter>(NoteFilterNotifier.new);

/// Notes for the current filter, newest modification first.
final notesProvider = StreamProvider.autoDispose<List<Note>>((ref) {
  final filter = ref.watch(noteFilterProvider);
  return ref
      .watch(noteRepositoryProvider)
      .watchNotes(categoryId: filter.categoryId)
      .map((all) => filter.query.trim().isEmpty
          ? all
          : all.where((n) => n.matches(filter.query)).toList());
});

/// All categories.
final noteCategoriesProvider =
    StreamProvider.autoDispose<List<NoteCategory>>((ref) {
  return ref.watch(noteRepositoryProvider).watchCategories();
});

/// Intents that are not part of one note's editor.
class NoteActions {
  /// Creates the facade.
  const NoteActions(this._ref);

  final Ref _ref;

  /// Creates a blank note.
  Future<Result<Note>> create() => _ref.read(noteRepositoryProvider).create();

  /// Creates (or finds) a category.
  Future<Result<NoteCategory>> createCategory(String name) =>
      _ref.read(noteRepositoryProvider).createCategory(name);

  /// Canvas references to a note.
  Future<int> countReferences(String id) =>
      _ref.read(noteRepositoryProvider).countReferences(id);
}

/// Actions provider.
final noteActionsProvider = Provider<NoteActions>(NoteActions.new);
