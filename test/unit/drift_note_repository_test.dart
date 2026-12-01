import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/notes/data/drift_note_repository.dart';
import 'package:zeroboard/features/notes/domain/note.dart';

import '../support/fakes.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late DriftNoteRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FakeClock();
    repo = DriftNoteRepository(db, clock, SequentialIds());
  });

  tearDown(() => db.close());

  Note ok(Result<Note> r) => (r as Ok<Note>).value;

  test('create stores a blank note and returns it', () async {
    final n = ok(await repo.create());
    expect(n.draft, NoteDraft.empty);
    expect(n.localRevision, 1);
    expect(await repo.getById(n.id), n);
  });

  test('save persists content, color and normalized tags', () async {
    final n = ok(await repo.create());
    clock.advance(const Duration(minutes: 1));
    final saved = ok(await repo.save(
      n.id,
      const NoteDraft(
        title: 'Mates',
        content: 'Derivadas',
        color: NoteColor.mint,
        tags: ['#Examen', 'examen', 'Álgebra'],
      ),
    ));
    expect(saved.draft.tags, ['examen', 'álgebra']);
    expect(saved.draft.color, NoteColor.mint);
    expect(saved.localRevision, 2);
    expect(saved.updatedAt.isAfter(n.updatedAt), isTrue);
  });

  test('saving identical content does not bump the revision', () async {
    final n = ok(await repo.create(const NoteDraft(title: 'A')));
    final again = ok(await repo.save(n.id, const NoteDraft(title: 'A')));
    expect(again.localRevision, 1);
    expect(again.updatedAt, n.updatedAt);
  });

  test('watchNotes: newest modification first, category filter', () async {
    final cat = (await repo.createCategory('Clase') as Ok<NoteCategory>).value;
    final a = ok(await repo.create(NoteDraft(title: 'A', categoryId: cat.id)));
    clock.advance(const Duration(minutes: 1));
    final b = ok(await repo.create(const NoteDraft(title: 'B')));
    expect((await repo.watchNotes().first).map((x) => x.id), [b.id, a.id]);
    expect(
      (await repo.watchNotes(categoryId: cat.id).first).map((x) => x.id),
      [a.id],
    );
  });

  test('delete is a tombstone hidden from reads', () async {
    final n = ok(await repo.create(const NoteDraft(title: 'X')));
    expect(await repo.delete(n.id), isA<Ok<void>>());
    expect(await repo.getById(n.id), isNull);
    expect(await repo.watchNotes().first, isEmpty);
    expect((await db.select(db.notes).get()).single.deletedAt, isNotNull);
    expect(await repo.delete(n.id), isA<Err<void>>());
  });

  test('save of a missing note returns NotFound', () async {
    final r = await repo.save('nope', const NoteDraft(title: 'x'));
    expect((r as Err<Note>).failure, isA<NotFoundFailure>());
  });

  test('categories are unique case-insensitively and validated', () async {
    final a = (await repo.createCategory('  Clase ') as Ok<NoteCategory>).value;
    final b = (await repo.createCategory('clase') as Ok<NoteCategory>).value;
    expect(b.id, a.id);
    expect(a.name, 'Clase');
    expect((await repo.createCategory('  ') as Err<NoteCategory>).failure.code,
        'category_empty');
    expect(
      (await repo.createCategory('x' * 41) as Err<NoteCategory>).failure.code,
      'category_too_long',
    );
  });

  test('notes survive reopening the database file', () async {
    final dir = Directory.systemTemp.createTempSync('zb_notes');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows can keep the SQLite file locked for a moment after close.
      }
    });
    final file = File('${dir.path}/zb.sqlite');
    var d = AppDatabase(NativeDatabase(file));
    var r = DriftNoteRepository(d, FakeClock(), SequentialIds());
    ok(await r.create(const NoteDraft(title: 'Persistente', tags: ['t'])));
    await d.close();
    d = AppDatabase(NativeDatabase(file));
    addTearDown(d.close);
    r = DriftNoteRepository(d, FakeClock(), SequentialIds());
    final list = await r.watchNotes().first;
    expect(list.single.draft.title, 'Persistente');
    expect(list.single.draft.tags, ['t']);
  });
}
