import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/projects/data/drift_project_repository.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/slides/data/drift_slides_repository.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';

import '../support/fakes.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late DriftSlidesRepository slides;
  late DriftProjectRepository projects;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FakeClock();
    final ids = SequentialIds();
    slides = DriftSlidesRepository(db, clock, ids);
    projects = DriftProjectRepository(db, clock, ids);
  });

  tearDown(() => db.close());

  Future<Project> newDeck() async =>
      ((await projects.create(title: 'Clase', type: ProjectType.slides)) as Ok<Project>).value;

  const element = CanvasElement(
    id: 'e1', kind: ElementKind.text, x: 10, y: 20, w: 800, h: 120, text: 'Hola', fontSize: 80);

  test('a new project loads as one blank slide', () async {
    final p = await newDeck();
    final doc = (await slides.load(p.id) as Ok<SlideDocument>).value;
    expect(doc.slides, hasLength(1));
    expect(doc.slides.single.elements, isEmpty);
  });

  test('save then load round-trips the deck', () async {
    final p = await newDeck();
    const deck = SlideDocument(slides: [
      Slide(id: 'a', background: 0xFF111111, elements: [element]),
      Slide(id: 'b'),
    ]);
    await slides.save(p.id, deck);
    final loaded = (await slides.load(p.id) as Ok<SlideDocument>).value;
    expect(loaded.slides.map((s) => s.id), ['a', 'b']);
    expect(loaded.slides.first.elements, [element]);
    expect(loaded.slides.first.background, 0xFF111111);
  });

  test('save bumps revision and modification date and marks sync pending', () async {
    final p = await newDeck();
    await (db.update(db.projects)..where((t) => t.id.equals(p.id)))
        .write(const ProjectsCompanion(syncStatus: Value('synced')));
    clock.advance(const Duration(minutes: 3));
    await slides.save(p.id, SlideDocument.blank('a'));
    final after = (await projects.getById(p.id))!;
    expect(after.localRevision, p.localRevision + 1);
    expect(after.updatedAt.isAfter(p.updatedAt), isTrue);
    expect(after.syncStatus, isNot(SyncStatus.synced));
  });

  test('corrupt stored content is an error and stays untouched', () async {
    final p = await newDeck();
    await (db.update(db.projectContents)..where((t) => t.projectId.equals(p.id)))
        .write(const ProjectContentsCompanion(contentJson: Value('{broken')));
    final r = await slides.load(p.id);
    expect((r as Err).failure, isA<ContentFailure>());
    final row = await (db.select(db.projectContents)
          ..where((t) => t.projectId.equals(p.id)))
        .getSingle();
    expect(row.contentJson, '{broken');
  });

  test('saving a missing or deleted project is NotFound', () async {
    final r = await slides.save('nope', SlideDocument.blank('a'));
    expect((r as Err).failure, isA<NotFoundFailure>());
  });
}
