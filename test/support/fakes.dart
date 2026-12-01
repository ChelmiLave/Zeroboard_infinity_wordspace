import 'dart:async';
import 'dart:math';
import 'dart:ui' show Rect;

import 'package:zeroboard/core/export/export_share_gateway.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';
import 'package:zeroboard/features/sync/domain/sync_ports.dart';
import 'package:zeroboard/core/services/image_picker_gateway.dart';
import 'package:zeroboard/core/storage/asset_storage.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/asset.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_repository.dart';
import 'package:zeroboard/features/canvas/presentation/export/canvas_exporter.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/docs_repository.dart';
import 'package:zeroboard/features/docs/presentation/export/docs_exporter.dart';
import 'package:zeroboard/features/notes/domain/note.dart';
import 'package:zeroboard/features/notes/domain/note_repository.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/domain/project_repository.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/domain/slides_repository.dart';
import 'package:zeroboard/features/slides/presentation/export/slides_exporter.dart';

/// Clock whose time only moves when the test says so.
class FakeClock implements Clock {
  FakeClock([DateTime? start]) : _now = start ?? DateTime.utc(2026, 11, 18, 12);

  DateTime _now;

  @override
  DateTime now() => _now;

  void advance(Duration d) => _now = _now.add(d);
}

/// Deterministic ids: `id-1`, `id-2`, ...
class SequentialIds implements IdGenerator {
  int _n = 0;

  @override
  String next() => 'id-${++_n}';
}

/// Seeded real generator for UUID-format checks.
Random seededRandom() => Random(42);

/// In-memory settings store.
class FakeSettingsRepository implements SettingsRepository {
  AppSettings stored = const AppSettings();

  @override
  Future<AppSettings> load() async => stored;

  @override
  Future<Result<void>> save(AppSettings settings) async {
    stored = settings;
    return const Ok(null);
  }
}

/// In-memory project repository for widget tests.
class FakeProjectRepository implements ProjectRepository {
  FakeProjectRepository(this._clock, this._ids);

  final Clock _clock;
  final IdGenerator _ids;
  final List<Project> _items = [];
  final _changes = StreamController<void>.broadcast();

  List<Project> _snapshot(ProjectType? type) {
    final list = _items
        .where((p) => p.deletedAt == null && (type == null || p.type == type))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Stream<List<Project>> watchProjects({ProjectType? type}) async* {
    yield _snapshot(type);
    await for (final _ in _changes.stream) {
      yield _snapshot(type);
    }
  }

  @override
  Future<Project?> getById(String id) async {
    for (final p in _items) {
      if (p.id == id && p.deletedAt == null) return p;
    }
    return null;
  }

  @override
  Future<Result<Project>> create({
    required String title,
    required ProjectType type,
    String? description,
  }) async {
    if (title.trim().isEmpty) return const Err(ValidationFailure('title_empty'));
    final now = _clock.now();
    final p = Project(
      id: _ids.next(),
      title: title.trim(),
      type: type,
      description: description,
      createdAt: now,
      updatedAt: now,
      localRevision: 1,
      syncStatus: SyncStatus.local,
    );
    _items.add(p);
    _changes.add(null);
    return Ok(p);
  }

  @override
  Future<Result<Project>> rename(String id, String title) async =>
      const Err(NotFoundFailure());

  @override
  Future<Result<void>> delete(String id) async => const Err(NotFoundFailure());
}

/// In-memory note repository for widget tests.
class FakeNoteRepository implements NoteRepository {
  FakeNoteRepository(this._clock, this._ids);

  final Clock _clock;
  final IdGenerator _ids;
  final Map<String, Note> _notes = {};
  final List<NoteCategory> _categories = [];
  final _changes = StreamController<void>.broadcast();

  /// Notes currently stored (including tombstoned ones).
  List<Note> get all => _notes.values.toList();

  List<Note> _live(String? categoryId) {
    final list = _notes.values
        .where((n) =>
            n.deletedAt == null &&
            (categoryId == null || n.draft.categoryId == categoryId))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Stream<List<Note>> watchNotes({String? categoryId}) async* {
    yield _live(categoryId);
    await for (final _ in _changes.stream) {
      yield _live(categoryId);
    }
  }

  @override
  Future<Note?> getById(String id) async {
    final n = _notes[id];
    return (n == null || n.deletedAt != null) ? null : n;
  }

  @override
  Future<Result<Note>> create([NoteDraft draft = NoteDraft.empty]) async {
    final now = _clock.now();
    final n = Note(
      id: _ids.next(),
      draft: draft,
      createdAt: now,
      updatedAt: now,
      localRevision: 1,
    );
    _notes[n.id] = n;
    _changes.add(null);
    return Ok(n);
  }

  @override
  Future<Result<Note>> save(String id, NoteDraft draft) async {
    final cur = await getById(id);
    if (cur == null) return const Err(NotFoundFailure());
    if (cur.draft == draft) return Ok(cur);
    final n = Note(
      id: id,
      draft: draft,
      createdAt: cur.createdAt,
      updatedAt: _clock.now(),
      localRevision: cur.localRevision + 1,
    );
    _notes[id] = n;
    _changes.add(null);
    return Ok(n);
  }

  @override
  Future<Result<void>> delete(String id) async {
    final cur = await getById(id);
    if (cur == null) return const Err(NotFoundFailure());
    _notes[id] = Note(
      id: id,
      draft: cur.draft,
      createdAt: cur.createdAt,
      updatedAt: _clock.now(),
      deletedAt: _clock.now(),
      localRevision: cur.localRevision + 1,
    );
    _changes.add(null);
    return const Ok(null);
  }

  @override
  Future<int> countReferences(String id) async => 0;

  @override
  Stream<List<NoteCategory>> watchCategories() async* {
    yield List.of(_categories);
    await for (final _ in _changes.stream) {
      yield List.of(_categories);
    }
  }

  @override
  Future<Result<NoteCategory>> createCategory(String name) async {
    final c = NoteCategory(id: _ids.next(), name: name.trim());
    _categories.add(c);
    _changes.add(null);
    return Ok(c);
  }
}

/// In-memory canvas repository for widget tests.
class FakeCanvasRepository implements CanvasRepository {
  final Map<String, CanvasDocument> docs = {};
  int saveCount = 0;

  @override
  Future<Result<CanvasDocument>> load(String projectId) async =>
      Ok(docs[projectId] ?? const CanvasDocument());

  @override
  Future<Result<void>> save(String projectId, CanvasDocument document) async {
    docs[projectId] = document;
    saveCount++;
    return const Ok(null);
  }
}

/// In-memory slides repository for tests; [failLoad]/[failSave] simulate errors.
class FakeSlidesRepository implements SlidesRepository {
  final Map<String, SlideDocument> docs = {};
  int saveCount = 0;
  Failure? failLoad;
  bool failSave = false;

  @override
  Future<Result<SlideDocument>> load(String projectId) async {
    final f = failLoad;
    if (f != null) return Err(f);
    return Ok(docs[projectId] ?? SlideDocument.blank('slide-0'));
  }

  @override
  Future<Result<void>> save(String projectId, SlideDocument document) async {
    if (failSave) return Err(StorageFailure(Exception('disk')));
    docs[projectId] = document;
    saveCount++;
    return const Ok(null);
  }
}

/// Slides exporter that records jobs instead of rendering.
class FakeSlidesExportService implements SlidesExportService {
  final List<SlidesExportJob> jobs = [];
  Failure? failWith;

  @override
  Future<Result<ExportedFile>> export(
    SlidesExportJob job, {
    void Function(double)? onProgress,
  }) async {
    jobs.add(job);
    onProgress?.call(0.5);
    final failure = failWith;
    if (failure != null) return Err(failure);
    return Ok(ExportedFile(
      path: '/tmp/${exportFileName(job.title, job.format)}',
      format: job.format,
      width: 1920,
      height: 1080,
      sizeBytes: 4096,
      reduced: false,
    ));
  }
}

/// Picker that returns a preset path (or cancels when [path] is null).
class FakeImagePickerGateway implements ImagePickerGateway {
  FakeImagePickerGateway([this.path]);

  String? path;
  int calls = 0;

  @override
  Future<Result<String?>> pickImagePath() async {
    calls++;
    return Ok(path);
  }
}

/// Asset repository that never touches the disk.
class FakeAssetRepository implements AssetRepository {
  final List<String> imported = [];

  @override
  Future<Result<Asset>> importImage({
    required String projectId,
    required String sourcePath,
  }) async {
    imported.add(sourcePath);
    return Ok(Asset(
      id: 'asset-${imported.length}',
      projectId: projectId,
      relativePath: 'assets/$projectId/x.png',
      mimeType: 'image/png',
      checksum: 'x',
      sizeBytes: 1,
    ));
  }

  @override
  Future<String?> absolutePath(String assetId) async => null;
}

/// In-memory [AssetStorage] with switchable failures.
class FakeAssetStorage implements AssetStorage {
  FakeAssetStorage({this.size = 10});

  int size;
  bool failOnStore = false;
  final Set<String> stored = {};

  @override
  Future<int> sizeOf(String path) async => size;

  @override
  Future<StoredFile> store({
    required String projectId,
    required String assetId,
    required String sourcePath,
    required String extension,
  }) async {
    if (failOnStore) throw Exception('disk full');
    final rel = 'assets/$projectId/$assetId.$extension';
    stored.add(rel);
    return (relativePath: rel, sizeBytes: size, checksum: 'sum-$assetId');
  }

  @override
  String absolutePath(String relativePath) => '/root/$relativePath';

  @override
  Future<void> delete(String relativePath) async => stored.remove(relativePath);
}


/// Records export requests and returns a canned file; never renders.
class FakeCanvasExportService implements CanvasExportService {
  /// Jobs received, in order.
  final List<CanvasExportJob> jobs = [];

  /// Failure to return instead of a file, when set.
  Failure? failWith;

  @override
  Future<Result<ExportedFile>> export(
    CanvasExportJob job, {
    void Function(double)? onProgress,
  }) async {
    jobs.add(job);
    onProgress?.call(0.5);
    final failure = failWith;
    if (failure != null) return Err(failure);
    return Ok(ExportedFile(
      path: '/tmp/${exportFileName(job.title, job.format)}',
      format: job.format,
      width: 640,
      height: 480,
      sizeBytes: 2048,
      reduced: false,
    ));
  }
}

/// Records shared files.
class FakeExportShareGateway implements ExportShareGateway {
  /// Paths shared, in order.
  final List<String> shared = [];

  @override
  Future<Result<void>> shareFile({
    required String path,
    required String mimeType,
    String? subject,
    Rect? origin,
  }) async {
    shared.add(path);
    return const Ok(null);
  }

  /// Paths saved through the picker, in order.
  final List<String> saved = [];

  /// What the fake picker answers; null simulates cancelling.
  String? savedTo = '/saved/export';

  @override
  Future<Result<String?>> saveFileAs({required String path, required String fileName}) async {
    if (savedTo != null) saved.add(path);
    return Ok(savedTo);
  }
}


/// In-memory Docs repository with switchable failures.
class FakeDocsRepository implements DocsRepository {
  final Map<String, DocDocument> docs = {};
  int saveCount = 0;
  Failure? failLoad;
  bool failSave = false;

  @override
  Future<Result<DocDocument>> load(String projectId) async {
    final f = failLoad;
    if (f != null) return Err(f);
    return Ok(docs[projectId] ?? DocDocument.blank('block-0'));
  }

  @override
  Future<Result<void>> save(String projectId, DocDocument document) async {
    if (failSave) return Err(StorageFailure(Exception('disk')));
    docs[projectId] = document;
    saveCount++;
    return const Ok(null);
  }
}

/// Docs exporter that records jobs instead of building files.
class FakeDocsExportService implements DocsExportService {
  final List<DocExportJob> jobs = [];
  Failure? failWith;

  @override
  Future<Result<DocExportedFile>> export(
    DocExportJob job, {
    void Function(double)? onProgress,
  }) async {
    jobs.add(job);
    onProgress?.call(0.5);
    final failure = failWith;
    if (failure != null) return Err(failure);
    return Ok(DocExportedFile(
      path: '/tmp/${docExportFileName(job.title, job.format)}',
      format: job.format,
      sizeBytes: 2048,
    ));
  }
}

/// Cloud auth that is already signed in (or not), without touching Google.
class FakeCloudAuth implements CloudAuth {
  FakeCloudAuth({this.account});

  SyncAccount? account;

  @override
  Future<Result<SyncAccount?>> restore() async => Ok(account);

  @override
  Future<Result<SyncAccount>> signIn() async {
    account = const SyncAccount(email: 'test@example.com');
    return Ok(account!);
  }

  @override
  Future<Result<void>> signOut() async {
    account = null;
    return const Ok(null);
  }

  @override
  Future<Result<String>> accessToken() async => const Ok('token');
}
