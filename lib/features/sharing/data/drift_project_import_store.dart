import 'dart:io';

import 'package:drift/drift.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/storage/asset_storage.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/features/projects/domain/project_repository.dart';
import 'package:zeroboard/features/sharing/domain/zboard_package.dart';
import 'package:zeroboard/features/sharing/domain/zboard_service.dart';

/// [ProjectImportStore] over the Drift database and the asset folder.
class DriftProjectImportStore implements ProjectImportStore {
  /// Creates the store.
  DriftProjectImportStore(this._db, this._storage, this._clock, this._ids);

  final AppDatabase _db;
  final AssetStorage _storage;
  final Clock _clock;
  final IdGenerator _ids;

  @override
  Future<String> importProject(ZboardPackage package) async {
    final e = package.envelope;
    final id = _ids.next();
    final now = _clock.now().millisecondsSinceEpoch;
    final title = e.title.trim().isEmpty
        ? 'Proyecto'
        : (e.title.length > maxProjectTitleLength ? e.title.substring(0, maxProjectTitleLength) : e.title);
    await _db.transaction(() async {
      await _db.into(_db.projects).insert(ProjectsCompanion.insert(
            id: id,
            title: title,
            type: e.type,
            createdAt: now,
            updatedAt: now,
            description: Value(e.description),
          ));
      await _db.into(_db.projectContents).insert(ProjectContentsCompanion.insert(
            id: _ids.next(),
            projectId: id,
            contentJson: e.content,
            schemaVersion: Value(e.contentSchemaVersion),
            updatedAt: now,
          ));
    });
    // Images keep their ids (the content refers to them). One that already
    // exists on this device is the same file, so it is reused.
    for (final a in e.assets) {
      final data = package.assets[a.id];
      if (data == null) continue;
      final exists =
          await (_db.select(_db.assets)..where((t) => t.id.equals(a.id))).getSingleOrNull();
      if (exists != null) continue;
      final dir = await Directory.systemTemp.createTemp('zb_import_');
      try {
        final tmp = File('${dir.path}/${a.id}.${a.extension}');
        await tmp.writeAsBytes(data, flush: true);
        final stored = await _storage.store(
          projectId: id,
          assetId: a.id,
          sourcePath: tmp.path,
          extension: a.extension,
        );
        await _db.into(_db.assets).insert(AssetsCompanion.insert(
              id: a.id,
              projectId: id,
              filePath: stored.relativePath,
              mimeType: a.mimeType,
              checksum: stored.checksum,
              sizeBytes: stored.sizeBytes,
            ));
      } finally {
        await dir.delete(recursive: true);
      }
    }
    return title;
  }
}
