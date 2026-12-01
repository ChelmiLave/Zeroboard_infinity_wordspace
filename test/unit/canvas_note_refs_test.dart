import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/data/drift_canvas_repository.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/notes/data/drift_note_repository.dart';
import 'package:zeroboard/features/projects/data/drift_project_repository.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

import '../support/fakes.dart';

CanvasElement _ref(String id, String noteId) => CanvasElement(
      id: id,
      kind: ElementKind.noteRef,
      x: 0,
      y: 0,
      w: 220,
      h: 140,
      noteId: noteId,
    );

void main() {
  late AppDatabase db;
  late DriftCanvasRepository canvas;
  late DriftProjectRepository projects;
  late DriftNoteRepository notes;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    final clock = FakeClock();
    final ids = SequentialIds();
    canvas = DriftCanvasRepository(db, clock);
    projects = DriftProjectRepository(db, clock, ids);
    notes = DriftNoteRepository(db, clock, ids);
  });

  tearDown(() => db.close());

  Future<String> newCanvas() async =>
      ((await projects.create(title: 'C', type: ProjectType.canvas)) as Ok<Project>)
          .value
          .id;

  Future<List<String>> refs(String projectId) async => (await (db.select(db.canvasNoteRefs)
            ..where((t) => t.projectId.equals(projectId)))
          .get())
      .map((r) => r.noteId)
      .toList()
    ..sort();

  test('saving records each distinct referenced note once', () async {
    final p = await newCanvas();
    await canvas.save(
      p,
      CanvasDocument(elements: [_ref('a', 'n1'), _ref('b', 'n1'), _ref('c', 'n2')]),
    );
    expect(await refs(p), ['n1', 'n2']);
  });

  test('saving replaces the previous set of references', () async {
    final p = await newCanvas();
    await canvas.save(p, CanvasDocument(elements: [_ref('a', 'n1'), _ref('c', 'n2')]));
    await canvas.save(p, CanvasDocument(elements: [_ref('c', 'n2')]));
    expect(await refs(p), ['n2']);
    await canvas.save(p, const CanvasDocument());
    expect(await refs(p), isEmpty);
  });

  test('countReferences counts canvases, ignoring deleted projects', () async {
    final n = ((await notes.create()) as Ok<dynamic>).value.id as String;
    final p1 = await newCanvas();
    final p2 = await newCanvas();
    await canvas.save(p1, CanvasDocument(elements: [_ref('a', n)]));
    await canvas.save(p2, CanvasDocument(elements: [_ref('a', n)]));
    expect(await notes.countReferences(n), 2);

    await projects.delete(p2);
    expect(await notes.countReferences(n), 1);
    expect(await notes.countReferences('other'), 0);
  });

  test('deleting a note keeps the reference (dangling is handled by the UI)', () async {
    final n = ((await notes.create()) as Ok<dynamic>).value.id as String;
    final p = await newCanvas();
    await canvas.save(p, CanvasDocument(elements: [_ref('a', n)]));
    await notes.delete(n);
    expect(await refs(p), [n]);
  });
}
