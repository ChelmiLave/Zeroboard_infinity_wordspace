import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/notes/domain/note.dart';

/// Single read/write path for notes, categories and tags.
abstract interface class NoteRepository {
  /// Live non-deleted notes, newest modification first. [categoryId] filters
  /// by category; text search is derived by callers with [Note.matches].
  Stream<List<Note>> watchNotes({String? categoryId});

  /// Returns the non-deleted note, or null.
  Future<Note?> getById(String id);

  /// Creates a note from [draft] (default: blank).
  Future<Result<Note>> create([NoteDraft draft = NoteDraft.empty]);

  /// Persists [draft] as the new content of note [id]. A no-op save (same
  /// content) does not bump the revision.
  Future<Result<Note>> save(String id, NoteDraft draft);

  /// Soft-deletes (tombstones) the note.
  Future<Result<void>> delete(String id);

  /// Number of (non-deleted) canvases that reference the note.
  Future<int> countReferences(String id);

  /// Live categories ordered by name.
  Stream<List<NoteCategory>> watchCategories();

  /// Creates a category, or returns the existing one with the same name
  /// (case-insensitive).
  Future<Result<NoteCategory>> createCategory(String name);
}
