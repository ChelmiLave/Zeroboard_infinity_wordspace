import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/storage/asset_storage.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/asset.dart';

/// Stores image files via [AssetStorage] and their metadata in `assets`.
class DriftAssetRepository implements AssetRepository {
  /// Creates the repository.
  DriftAssetRepository(this._db, this._storage, this._ids);

  final AppDatabase _db;
  final AssetStorage _storage;
  final IdGenerator _ids;

  static const _mimeByExtension = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'gif': 'image/gif',
  };

  @override
  Future<Result<Asset>> importImage({
    required String projectId,
    required String sourcePath,
  }) async {
    final dot = sourcePath.lastIndexOf('.');
    final extension =
        dot < 0 ? '' : sourcePath.substring(dot + 1).toLowerCase();
    final mime = _mimeByExtension[extension];
    if (mime == null) return const Err(ValidationFailure('asset_unsupported'));

    StoredFile? stored;
    final id = _ids.next();
    try {
      final size = await _storage.sizeOf(sourcePath);
      if (size > maxAssetBytes) {
        return const Err(ValidationFailure('asset_too_large'));
      }
      stored = await _storage.store(
        projectId: projectId,
        assetId: id,
        sourcePath: sourcePath,
        extension: extension,
      );
      await _db.into(_db.assets).insert(
            AssetsCompanion.insert(
              id: id,
              projectId: projectId,
              filePath: stored.relativePath,
              mimeType: mime,
              checksum: stored.checksum,
              sizeBytes: stored.sizeBytes,
            ),
          );
      return Ok(Asset(
        id: id,
        projectId: projectId,
        relativePath: stored.relativePath,
        mimeType: mime,
        checksum: stored.checksum,
        sizeBytes: stored.sizeBytes,
      ));
    } on Exception catch (e) {
      // Do not leave a file without a database row.
      if (stored != null) {
        try {
          await _storage.delete(stored.relativePath);
        } on Exception {
          // Best effort; an orphan file is harmless and swept by future cleanup.
        }
      }
      return Err(StorageFailure(e));
    }
  }

  @override
  Future<String?> absolutePath(String assetId) async {
    final row = await (_db.select(_db.assets)
          ..where((t) => t.id.equals(assetId)))
        .getSingleOrNull();
    return row == null ? null : _storage.absolutePath(row.filePath);
  }
}
