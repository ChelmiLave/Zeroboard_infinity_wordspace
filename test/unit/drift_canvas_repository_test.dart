import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/data/drift_canvas_repository.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/projects/data/drift_project_repository.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

import '../support/fakes.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late DriftCanvasRepository canvas;
  late DriftProjectRepository projects;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FakeClock();
    canvas = DriftCanvasRepository(db, clock);
    projects = DriftProjectRepository(db, clock, SequentialIds());
  });

  tearDown(() => db.close());

  Future<Project> newCanvasProject() async =>
      ((await projects.create(title: 'Mapa', type: ProjectType.canvas)) as Ok<Project>).value;

  const element = CanvasElement(
    id: 'e1', kind: ElementKind.rectangle, x: 5, y: 6, w: 70, h: 40, fill: 0xFF3B82F6);

  test('a new project loads as an empty canvas', () async {
    final p = await newCanvasProject();
    final r = await canvas.load(p.id);
    expect((r as Ok<CanvasDocument>).value.elements, isEmpty);
  });

  test('save then load round-trips the document', () async {
    final p = await newCanvasProject();
    await canvas.save(p.id, const CanvasDocument(elements: [element]));
    final loaded = (await canvas.load(p.id) as Ok<CanvasDocument>).value;
    expect(loaded.elements, [element]);
  });

  test('save bumps the project revision and modification date', () async {
    final p = await newCanvasProject();
    clock.advance(const Duration(minutes: 5));
    await canvas.save(p.id, const CanvasDocument(elements: [element]));
    final after = (await projects.getById(p.id))!;
    expect(after.localRevision, p.localRevision + 1);
    expect(after.updatedAt.isAfter(p.updatedAt), isTrue);
  });

  test('saving a synced project makes it pending again', () async {
    final p = await newCanvasProject();
    await (db.update(db.projects)..where((t) => t.id.equals(p.id)))
        .write(const ProjectsCompanion(syncStatus: Value('synced')));
    await canvas.save(p.id, const CanvasDocument(elements: [element]));
    expect((await projects.getById(p.id))!.syncStatus, SyncStatus.pending);
  });

  test('saving for a missing or deleted project is NotFound', () async {
    expect(
      ((await canvas.save('nope', const CanvasDocument())) as Err<void>).failure,
      isA<NotFoundFailure>(),
    );
    final p = await newCanvasProject();
    await projects.delete(p.id);
    expect(await canvas.save(p.id, const CanvasDocument()), isA<Err<void>>());
  });

  test('corrupt stored content is an error and is left untouched', () async {
    final p = await newCanvasProject();
    await (db.update(db.projectContents)..where((t) => t.projectId.equals(p.id)))
        .write(const ProjectContentsCompanion(contentJson: Value('{broken')));
    final r = await canvas.load(p.id);
    expect((r as Err<CanvasDocument>).failure.code, 'content_corrupt');
    final row = await db.select(db.projectContents).getSingle();
    expect(row.contentJson, '{broken');
  });
}
