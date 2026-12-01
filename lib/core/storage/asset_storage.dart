import 'dart:io';

import 'package:crypto/crypto.dart';

/// Result of storing a file.
typedef StoredFile = ({String relativePath, int sizeBytes, String checksum});

/// Where binary assets live on disk. Injected so the repository is testable.
abstract interface class AssetStorage {
  /// Size in bytes of the file at [path].
  Future<int> sizeOf(String path);

  /// Copies [sourcePath] into app storage for [projectId]/[assetId].
  Future<StoredFile> store({
    required String projectId,
    required String assetId,
    required String sourcePath,
    required String extension,
  });

  /// Absolute path for a [relativePath] returned by [store].
  String absolutePath(String relativePath);

  /// Deletes a stored file (used to roll back a failed import).
  Future<void> delete(String relativePath);
}

/// [AssetStorage] on the device file system under [root].
class LocalAssetStorage implements AssetStorage {
  /// Creates storage rooted at [root].
  const LocalAssetStorage(this.root);

  /// Directory holding all assets.
  final Directory root;

  @override
  Future<int> sizeOf(String path) => File(path).length();

  @override
  Future<StoredFile> store({
    required String projectId,
    required String assetId,
    required String sourcePath,
    required String extension,
  }) async {
    final relative = 'assets/$projectId/$assetId.$extension';
    final target = File('${root.path}/$relative');
    await target.parent.create(recursive: true);
    final copied = await File(sourcePath).copy(target.path);
    final digest = await sha256.bind(copied.openRead()).first;
    return (
      relativePath: relative,
      sizeBytes: await copied.length(),
      checksum: digest.toString(),
    );
  }

  @override
  String absolutePath(String relativePath) => '${root.path}/$relativePath';

  @override
  Future<void> delete(String relativePath) async {
    final f = File(absolutePath(relativePath));
    if (f.existsSync()) await f.delete();
  }
}
