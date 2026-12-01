import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/storage/asset_storage.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/data/drift_asset_repository.dart';
import 'package:zeroboard/features/canvas/domain/asset.dart';
import 'package:zeroboard/features/projects/data/drift_project_repository.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

import '../support/fakes.dart';

void main() {
  group('DriftAssetRepository', () {
    late AppDatabase db;
    late FakeAssetStorage storage;
    late DriftAssetRepository repo;
    late String projectId;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      storage = FakeAssetStorage();
      repo = DriftAssetRepository(db, storage, SequentialIds());
      final projects = DriftProjectRepository(db, FakeClock(), SequentialIds());
      projectId = ((await projects.create(
        title: 'Lienzo',
        type: ProjectType.canvas,
      )) as Ok<Project>)
          .value
          .id;
    });

    tearDown(() => db.close());

    test('imports an image: file stored, row inserted, path resolvable', () async {
      final r = await repo.importImage(
        projectId: projectId,
        sourcePath: '/tmp/Foto.JPG',
      );
      final asset = (r as Ok<Asset>).value;
      expect(asset.mimeType, 'image/jpeg');
      expect(storage.stored, contains(asset.relativePath));
      expect((await db.select(db.assets).get()), hasLength(1));
      expect(await repo.absolutePath(asset.id), '/root/${asset.relativePath}');
    });

    test('unknown asset id resolves to null', () async {
      expect(await repo.absolutePath('nope'), isNull);
    });

    test('unsupported extension is rejected before copying', () async {
      final r = await repo.importImage(projectId: projectId, sourcePath: '/tmp/a.exe');
      expect(((r as Err<Asset>).failure).code, 'asset_unsupported');
      expect(storage.stored, isEmpty);
    });

    test('too large file is rejected before copying', () async {
      storage.size = maxAssetBytes + 1;
      final r = await repo.importImage(projectId: projectId, sourcePath: '/tmp/a.png');
      expect(((r as Err<Asset>).failure).code, 'asset_too_large');
      expect(storage.stored, isEmpty);
      expect(await db.select(db.assets).get(), isEmpty);
    });

    test('storage failure is a StorageFailure and leaves no row', () async {
      storage.failOnStore = true;
      final r = await repo.importImage(projectId: projectId, sourcePath: '/tmp/a.png');
      expect((r as Err<Asset>).failure, isA<StorageFailure>());
      expect(await db.select(db.assets).get(), isEmpty);
    });

    test('a database failure removes the copied file', () async {
      // The repository's first generated id is 'id-1'; occupy it so the
      // insert violates the primary key after the file was copied.
      await db.into(db.assets).insert(AssetsCompanion.insert(
            id: 'id-1',
            projectId: projectId,
            filePath: 'other.png',
            mimeType: 'image/png',
            checksum: 'x',
            sizeBytes: 1,
          ));
      final r = await repo.importImage(projectId: projectId, sourcePath: '/tmp/a.png');
      expect(r, isA<Err<Asset>>());
      expect(storage.stored, isEmpty);
      expect(await db.select(db.assets).get(), hasLength(1));
    });
  });

  group('LocalAssetStorage', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('zb_assets_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('stores a copy with a SHA-256 checksum, then deletes it', () async {
      final source = File('${tmp.path}/in.png')..writeAsStringSync('abc');
      final storage = LocalAssetStorage(Directory('${tmp.path}/root'));

      expect(await storage.sizeOf(source.path), 3);
      final stored = await storage.store(
        projectId: 'p',
        assetId: 'a',
        sourcePath: source.path,
        extension: 'png',
      );
      expect(stored.relativePath, 'assets/p/a.png');
      expect(stored.sizeBytes, 3);
      expect(
        stored.checksum,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      final abs = storage.absolutePath(stored.relativePath);
      expect(File(abs).existsSync(), isTrue);
      expect(source.existsSync(), isTrue, reason: 'original must be untouched');

      await storage.delete(stored.relativePath);
      expect(File(abs).existsSync(), isFalse);
      await storage.delete(stored.relativePath); // idempotent
    });
  });
}
