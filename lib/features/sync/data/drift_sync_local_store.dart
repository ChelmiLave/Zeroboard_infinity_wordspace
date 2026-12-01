import 'dart:io';

import 'package:drift/drift.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/storage/asset_storage.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/domain/project_repository.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';
import 'package:zeroboard/features/sync/domain/sync_ports.dart';

/// [SyncLocalStore] over the Drift database and the asset folder.
class DriftSyncLocalStore implements SyncLocalStore {
  /// Creates the store.
  DriftSyncLocalStore(this._db, this._storage, this._clock, this._ids);

  final AppDatabase _db;
  final AssetStorage _storage;
  final Clock _clock;
  final IdGenerator _ids;

  static const _provider = 'google_drive';

  @override
  Future<List<LocalSyncItem>> items() async {
    final projects = await _db.select(_db.projects).get();
    final meta = {for (final m in await _db.select(_db.syncMetadata).get()) m.projectId: m};
    return [
      for (final p in projects)
        LocalSyncItem(
          projectId: p.id,
          deleted: p.deletedAt != null,
          status: SyncStatus.values.asNameMap()[p.syncStatus] ?? SyncStatus.local,
          revision: p.localRevision,
          remoteFileId: meta[p.id]?.remoteFileId,
          remoteVersion: meta[p.id]?.remoteVersion,
        ),
    ];
  }

  @override
  Future<LocalSnapshot?> snapshot(String projectId) {
    return _db.transaction(() async {
      final p = await (_db.select(_db.projects)..where((t) => t.id.equals(projectId))).getSingleOrNull();
      final c = await (_db.select(_db.projectContents)..where((t) => t.projectId.equals(projectId)))
          .getSingleOrNull();
      if (p == null || c == null) return null;
      final content = c.contentJson;
      final rows = await (_db.select(_db.assets)..where((t) => t.projectId.equals(projectId))).get();
      // Images used by this project may belong to another project (conflict
      // copies share the original's files), so look the referenced ids up.
      final all = await _db.select(_db.assets).get();
      final used = [
        for (final a in all)
          if (rows.any((r) => r.id == a.id) || content.contains(a.id)) a,
      ];
      return LocalSnapshot(
        revision: p.localRevision,
        envelope: SyncEnvelope(
          id: p.id,
          title: p.title,
          type: p.type,
          description: p.description,
          createdAt: p.createdAt,
          updatedAt: p.updatedAt,
          content: content,
          contentSchemaVersion: c.schemaVersion,
          assets: [
            for (final a in used)
              EnvelopeAsset(
                id: a.id,
                mimeType: a.mimeType,
                checksum: a.checksum,
                sizeBytes: a.sizeBytes,
                extension: _extension(a.filePath),
              ),
          ],
        ),
      );
    });
  }

  static String _extension(String path) {
    final dot = path.lastIndexOf('.');
    return dot < 0 ? '' : path.substring(dot + 1);
  }

  Future<AssetRow?> _asset(String id) =>
      (_db.select(_db.assets)..where((t) => t.id.equals(id))).getSingleOrNull();

  @override
  Future<bool> hasAsset(String assetId) async {
    final row = await _asset(assetId);
    return row != null && File(_storage.absolutePath(row.filePath)).existsSync();
  }

  @override
  Future<List<int>?> assetBytes(String assetId) async {
    final row = await _asset(assetId);
    if (row == null) return null;
    final file = File(_storage.absolutePath(row.filePath));
    return file.existsSync() ? file.readAsBytes() : null;
  }

  @override
  Future<void> markSynced({
    required String projectId,
    required int revision,
    required String remoteFileId,
    required String remoteVersion,
  }) async {
    final now = _clock.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      final p = await (_db.select(_db.projects)..where((t) => t.id.equals(projectId))).getSingleOrNull();
      if (p == null) return;
      // Edited while uploading: keep it pending so the next run sends it.
      final status = p.localRevision == revision ? SyncStatus.synced : SyncStatus.pending;
      await (_db.update(_db.projects)..where((t) => t.id.equals(projectId)))
          .write(ProjectsCompanion(syncStatus: Value(status.name)));
      await _db.into(_db.syncMetadata).insertOnConflictUpdate(
            SyncMetadataCompanion.insert(
              projectId: projectId,
              provider: _provider,
              remoteFileId: remoteFileId,
              remoteVersion: Value(remoteVersion),
              lastSyncedAt: Value(now),
              lastSyncError: const Value(null),
            ),
          );
    });
  }

  @override
  Future<void> markError(String projectId) =>
      (_db.update(_db.projects)..where((t) => t.id.equals(projectId)))
          .write(ProjectsCompanion(syncStatus: Value(SyncStatus.error.name)));

  @override
  Future<void> clearLink(String projectId) async {
    await _db.transaction(() async {
      await (_db.delete(_db.syncMetadata)..where((t) => t.projectId.equals(projectId))).go();
      await (_db.update(_db.projects)..where((t) => t.id.equals(projectId)))
          .write(ProjectsCompanion(syncStatus: Value(SyncStatus.synced.name)));
    });
  }

  Future<void> _storeAssets(String projectId, SyncEnvelope e, Map<String, List<int>> bytes) async {
    for (final a in e.assets) {
      final data = bytes[a.id];
      if (data == null || await _asset(a.id) != null) continue;
      final dir = await Directory.systemTemp.createTemp('zb_sync_');
      try {
        final tmp = File('${dir.path}/${a.id}.${a.extension}');
        await tmp.writeAsBytes(data, flush: true);
        final stored = await _storage.store(
          projectId: projectId,
          assetId: a.id,
          sourcePath: tmp.path,
          extension: a.extension,
        );
        await _db.into(_db.assets).insert(AssetsCompanion.insert(
              id: a.id,
              projectId: projectId,
              filePath: stored.relativePath,
              mimeType: a.mimeType,
              checksum: stored.checksum,
              sizeBytes: stored.sizeBytes,
            ));
      } finally {
        await dir.delete(recursive: true);
      }
    }
  }

  @override
  Future<void> applyRemote({
    required SyncEnvelope envelope,
    required Map<String, List<int>> assets,
    required String remoteFileId,
    required String remoteVersion,
  }) async {
    // Project row first (assets reference it), files second.
    final now = _clock.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      final existing =
          await (_db.select(_db.projects)..where((t) => t.id.equals(envelope.id))).getSingleOrNull();
      await _db.into(_db.projects).insertOnConflictUpdate(ProjectsCompanion(
            id: Value(envelope.id),
            title: Value(envelope.title),
            type: Value(envelope.type),
            description: Value(envelope.description),
            createdAt: Value(envelope.createdAt),
            updatedAt: Value(envelope.updatedAt),
            deletedAt: const Value(null),
            localRevision: Value((existing?.localRevision ?? 0) + 1),
            syncStatus: Value(SyncStatus.synced.name),
          ));
      final content = await (_db.select(_db.projectContents)
            ..where((t) => t.projectId.equals(envelope.id)))
          .getSingleOrNull();
      if (content == null) {
        await _db.into(_db.projectContents).insert(ProjectContentsCompanion.insert(
              id: _ids.next(),
              projectId: envelope.id,
              contentJson: envelope.content,
              schemaVersion: Value(envelope.contentSchemaVersion),
              updatedAt: now,
            ));
      } else {
        await (_db.update(_db.projectContents)..where((t) => t.projectId.equals(envelope.id)))
            .write(ProjectContentsCompanion(
          contentJson: Value(envelope.content),
          schemaVersion: Value(envelope.contentSchemaVersion),
          updatedAt: Value(now),
        ));
      }
      await _db.into(_db.syncMetadata).insertOnConflictUpdate(SyncMetadataCompanion.insert(
            projectId: envelope.id,
            provider: _provider,
            remoteFileId: remoteFileId,
            remoteVersion: Value(remoteVersion),
            lastSyncedAt: Value(now),
          ));
    });
    await _storeAssets(envelope.id, envelope, assets);
  }

  @override
  Future<void> removeLocally(String projectId) async {
    final now = _clock.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      final p = await (_db.select(_db.projects)..where((t) => t.id.equals(projectId))).getSingleOrNull();
      if (p == null) return;
      await (_db.update(_db.projects)..where((t) => t.id.equals(projectId))).write(ProjectsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        localRevision: Value(p.localRevision + 1),
        syncStatus: Value(SyncStatus.synced.name),
      ));
      await (_db.delete(_db.syncMetadata)..where((t) => t.projectId.equals(projectId))).go();
    });
  }

  @override
  Future<void> importCopy({
    required SyncEnvelope envelope,
    required Map<String, List<int>> assets,
    required String copySuffix,
  }) async {
    final now = _clock.now().millisecondsSinceEpoch;
    final id = _ids.next();
    var title = '${envelope.title} $copySuffix';
    if (title.length > maxProjectTitleLength) {
      title = '${envelope.title.substring(0, maxProjectTitleLength - copySuffix.length - 1)} $copySuffix';
    }
    await _db.transaction(() async {
      await _db.into(_db.projects).insert(ProjectsCompanion.insert(
            id: id,
            title: title,
            type: envelope.type,
            createdAt: envelope.createdAt,
            updatedAt: now,
            description: Value(envelope.description),
          ));
      await _db.into(_db.projectContents).insert(ProjectContentsCompanion.insert(
            id: _ids.next(),
            projectId: id,
            contentJson: envelope.content,
            schemaVersion: Value(envelope.contentSchemaVersion),
            updatedAt: now,
          ));
    });
    // The copy points at the same image ids; the files are stored under the
    // original project, which still exists on this device.
    await _storeAssets(envelope.id, envelope, assets);
  }
}
