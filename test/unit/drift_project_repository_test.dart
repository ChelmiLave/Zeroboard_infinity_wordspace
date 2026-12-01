import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/data/drift_project_repository.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

import '../support/fakes.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late DriftProjectRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FakeClock();
    repo = DriftProjectRepository(db, clock, SequentialIds());
  });

  tearDown(() => db.close());

  Project ok(Result<Project> r) => (r as Ok<Project>).value;

  test('create stores project and its empty content row together', () async {
    final p = ok(await repo.create(title: '  Biología  ', type: ProjectType.canvas));
    expect(p.title, 'Biología');
    expect(p.localRevision, 1);
    expect(p.syncStatus, SyncStatus.local);
    final content = await db.select(db.projectContents).get();
    expect(content, hasLength(1));
    expect(content.single.projectId, p.id);
    expect(content.single.contentJson, '{}');
  });

  test('rejects empty and over-long titles with typed failures', () async {
    final empty = await repo.create(title: '   ', type: ProjectType.slides);
    expect((empty as Err<Project>).failure.code, 'title_empty');
    final long = await repo.create(title: 'x' * 121, type: ProjectType.slides);
    expect((long as Err<Project>).failure.code, 'title_too_long');
    expect(await db.select(db.projects).get(), isEmpty);
  });

  test('watchProjects orders by last modification, newest first', () async {
    final a = ok(await repo.create(title: 'A', type: ProjectType.canvas));
    clock.advance(const Duration(minutes: 1));
    final b = ok(await repo.create(title: 'B', type: ProjectType.document));
    clock.advance(const Duration(minutes: 1));
    await repo.rename(a.id, 'A2');
    final list = await repo.watchProjects().first;
    expect(list.map((p) => p.id), [a.id, b.id]);
  });

  test('type filter only returns that type', () async {
    await repo.create(title: 'A', type: ProjectType.canvas);
    await repo.create(title: 'B', type: ProjectType.document);
    final docs = await repo.watchProjects(type: ProjectType.document).first;
    expect(docs.map((p) => p.title), ['B']);
  });

  test('rename bumps revision and updatedAt', () async {
    final p = ok(await repo.create(title: 'Old', type: ProjectType.canvas));
    clock.advance(const Duration(hours: 1));
    final r = ok(await repo.rename(p.id, 'New'));
    expect(r.title, 'New');
    expect(r.localRevision, 2);
    expect(r.updatedAt.isAfter(p.updatedAt), isTrue);
  });

  test('rename of unknown id returns NotFound', () async {
    final r = await repo.rename('nope', 'X');
    expect((r as Err<Project>).failure, isA<NotFoundFailure>());
  });

  test('delete is a tombstone: hidden from lists, row kept', () async {
    final p = ok(await repo.create(title: 'Gone', type: ProjectType.canvas));
    expect(await repo.delete(p.id), isA<Ok<void>>());
    expect(await repo.watchProjects().first, isEmpty);
    expect(await repo.getById(p.id), isNull);
    final rows = await db.select(db.projects).get();
    expect(rows.single.deletedAt, isNotNull);
    expect(await repo.delete(p.id), isA<Err<void>>());
  });

  test('foreign keys are enforced', () async {
    await db.customSelect('SELECT 1').get(); // force open + beforeOpen
    final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(fk.read<int>('foreign_keys'), 1);
  });
}
