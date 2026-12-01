import 'package:drift/drift.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/notes/domain/note.dart';
import 'package:zeroboard/features/notes/domain/note_repository.dart';

/// Drift/SQLite implementation of [NoteRepository].
class DriftNoteRepository implements NoteRepository {
  /// Creates the repository.
  DriftNoteRepository(this._db, this._clock, this._ids);

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  @override
  Stream<List<Note>> watchNotes({String? categoryId}) {
    final query = _db.select(_db.notes)..where((t) => t.deletedAt.isNull());
    if (categoryId != null) {
      query.where((t) => t.categoryId.equals(categoryId));
    }
    query.orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    // Every tag change also updates the note row in the same transaction, so
    // watching `notes` is enough to re-emit.
    return query.watch().asyncMap(_withTags);
  }

  @override
  Future<Note?> getById(String id) async {
    final row = await _liveRow(id);
    if (row == null) return null;
    return (await _withTags([row])).single;
  }

  @override
  Future<Result<Note>> create([NoteDraft draft = NoteDraft.empty]) async {
    final now = _clock.now().millisecondsSinceEpoch;
    final id = _ids.next();
    final tags = normalizeTags(draft.tags);
    try {
      await _db.transaction(() async {
        await _db.into(_db.notes).insert(
              NotesCompanion.insert(
                id: id,
                createdAt: now,
                updatedAt: now,
                title: Value(draft.title),
                content: Value(draft.content),
                color: Value(draft.color.name),
                categoryId: Value(draft.categoryId),
              ),
            );
        await _insertTags(id, tags);
      });
      final created = await getById(id);
      return created == null ? const Err(NotFoundFailure()) : Ok(created);
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  @override
  Future<Result<Note>> save(String id, NoteDraft draft) async {
    final now = _clock.now().millisecondsSinceEpoch;
    final tags = normalizeTags(draft.tags);
    final next = draft.copyWith(tags: tags);
    try {
      final saved = await _db.transaction<Note?>(() async {
        final row = await _liveRow(id);
        if (row == null) return null;
        final current = (await _withTags([row])).single;
        if (current.draft == next) return current;
        await (_db.update(_db.notes)..where((t) => t.id.equals(id))).write(
          NotesCompanion(
            title: Value(next.title),
            content: Value(next.content),
            color: Value(next.color.name),
            categoryId: Value(next.categoryId),
            updatedAt: Value(now),
            localRevision: Value(row.localRevision + 1),
          ),
        );
        await (_db.delete(_db.noteTags)..where((t) => t.noteId.equals(id)))
            .go();
        await _insertTags(id, tags);
        return null;
      });
      if (saved != null) return Ok(saved);
      final reloaded = await getById(id);
      return reloaded == null ? const Err(NotFoundFailure()) : Ok(reloaded);
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  @override
  Future<Result<void>> delete(String id) async {
    final now = _clock.now().millisecondsSinceEpoch;
    try {
      final found = await _db.transaction(() async {
        final row = await _liveRow(id);
        if (row == null) return false;
        await (_db.update(_db.notes)..where((t) => t.id.equals(id))).write(
          NotesCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            localRevision: Value(row.localRevision + 1),
          ),
        );
        return true;
      });
      return found ? const Ok(null) : const Err(NotFoundFailure());
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  @override
  Future<int> countReferences(String id) async {
    // One row per (canvas, note); canvases in the trash do not count.
    final query = _db.select(_db.canvasNoteRefs).join([
      innerJoin(
        _db.projects,
        _db.projects.id.equalsExp(_db.canvasNoteRefs.projectId),
      ),
    ])
      ..where(
        _db.canvasNoteRefs.noteId.equals(id) & _db.projects.deletedAt.isNull(),
      );
    return (await query.get()).length;
  }

  @override
  Stream<List<NoteCategory>> watchCategories() {
    final query = _db.select(_db.noteCategories)
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return query.watch().map(
          (rows) => rows
              .map((r) => NoteCategory(id: r.id, name: r.name))
              .toList(),
        );
  }

  @override
  Future<Result<NoteCategory>> createCategory(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return const Err(ValidationFailure('category_empty'));
    if (clean.length > maxCategoryNameLength) {
      return const Err(ValidationFailure('category_too_long'));
    }
    try {
      final existing = await (_db.select(_db.noteCategories)
            ..where((t) => t.name.lower().equals(clean.toLowerCase())))
          .getSingleOrNull();
      if (existing != null) {
        return Ok(NoteCategory(id: existing.id, name: existing.name));
      }
      final id = _ids.next();
      await _db.into(_db.noteCategories).insert(
            NoteCategoriesCompanion.insert(
              id: id,
              name: clean,
              createdAt: _clock.now().millisecondsSinceEpoch,
            ),
          );
      return Ok(NoteCategory(id: id, name: clean));
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  Future<NoteRow?> _liveRow(String id) {
    return (_db.select(_db.notes)
          ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Future<void> _insertTags(String noteId, List<String> tags) async {
    if (tags.isEmpty) return;
    await _db.batch((b) {
      b.insertAll(_db.noteTags, [
        for (final t in tags) NoteTagsCompanion.insert(noteId: noteId, tag: t),
      ]);
    });
  }

  Future<List<Note>> _withTags(List<NoteRow> rows) async {
    if (rows.isEmpty) return const [];
    final ids = rows.map((r) => r.id).toList();
    final tagRows = await (_db.select(_db.noteTags)
          ..where((t) => t.noteId.isIn(ids))
          ..orderBy([(t) => OrderingTerm.asc(t.tag)]))
        .get();
    final byNote = <String, List<String>>{};
    for (final t in tagRows) {
      byNote.putIfAbsent(t.noteId, () => []).add(t.tag);
    }
    return [
      for (final r in rows)
        Note(
          id: r.id,
          draft: NoteDraft(
            title: r.title,
            content: r.content,
            color: NoteColor.values.asNameMap()[r.color] ?? NoteColor.none,
            categoryId: r.categoryId,
            tags: byNote[r.id] ?? const [],
          ),
          createdAt:
              DateTime.fromMillisecondsSinceEpoch(r.createdAt, isUtc: true),
          updatedAt:
              DateTime.fromMillisecondsSinceEpoch(r.updatedAt, isUtc: true),
          deletedAt: r.deletedAt == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(r.deletedAt!, isUtc: true),
          localRevision: r.localRevision,
        ),
    ];
  }
}
