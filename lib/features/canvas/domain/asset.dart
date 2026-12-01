import 'package:zeroboard/core/utilities/result.dart';

/// Largest accepted asset (PRD D-07 placeholder: validate by measurement).
const int maxAssetBytes = 25 * 1024 * 1024;

/// A binary resource stored on disk and referenced from the database.
final class Asset {
  /// Creates an asset.
  const Asset({
    required this.id,
    required this.projectId,
    required this.relativePath,
    required this.mimeType,
    required this.checksum,
    required this.sizeBytes,
  });

  /// Stable UUID, referenced by image elements.
  final String id;

  /// Owning project.
  final String projectId;

  /// Path relative to the asset root.
  final String relativePath;

  /// MIME type.
  final String mimeType;

  /// SHA-256 of the content.
  final String checksum;

  /// Size in bytes.
  final int sizeBytes;
}

/// Imports and resolves image assets.
abstract interface class AssetRepository {
  /// Copies the image at [sourcePath] into the project's storage. Fails with a
  /// `ValidationFailure` (`asset_too_large` / `asset_unsupported`) before
  /// copying anything.
  Future<Result<Asset>> importImage({
    required String projectId,
    required String sourcePath,
  });

  /// Absolute file path of an asset, or null if unknown.
  Future<String?> absolutePath(String assetId);
}
