import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';

/// Cloud account sign-in. Injected so tests never touch Google.
abstract interface class CloudAuth {
  /// Silently restores a previous sign-in; null when there is none.
  Future<Result<SyncAccount?>> restore();

  /// Shows the account chooser and asks for access to the app folder.
  Future<Result<SyncAccount>> signIn();

  /// Forgets the account on this device.
  Future<Result<void>> signOut();

  /// A valid OAuth access token for the app folder.
  Future<Result<String>> accessToken();
}

/// Remote app folder holding project files.
abstract interface class RemoteStore {
  /// Lists every file of the folder.
  Future<Result<List<RemoteEntry>>> list();

  /// Downloads a file.
  Future<Result<List<int>>> download(String fileId);

  /// Creates a file, or replaces [fileId] when given.
  Future<Result<RemoteEntry>> upload({
    required String name,
    required List<int> bytes,
    required String mimeType,
    String? fileId,
  });

  /// Deletes a file.
  Future<Result<void>> delete(String fileId);
}

/// A project as stored locally, with the revision it was read at.
final class LocalSnapshot {
  /// Creates a snapshot.
  const LocalSnapshot({required this.envelope, required this.revision});

  /// Project data.
  final SyncEnvelope envelope;

  /// Local revision at read time.
  final int revision;
}

/// Local side of the sync. Methods throw on storage errors; the service turns
/// that into a per-project failure.
abstract interface class SyncLocalStore {
  /// Every project, tombstoned ones included, with its remote link.
  Future<List<LocalSyncItem>> items();

  /// Reads a project; null when it does not exist.
  Future<LocalSnapshot?> snapshot(String projectId);

  /// Whether the image file is on this device.
  Future<bool> hasAsset(String assetId);

  /// Bytes of a local image, or null.
  Future<List<int>?> assetBytes(String assetId);

  /// Records a successful sync. The project is marked synced only if it was
  /// not edited since [revision]; otherwise it stays pending.
  Future<void> markSynced({
    required String projectId,
    required int revision,
    required String remoteFileId,
    required String remoteVersion,
  });

  /// Flags a project whose sync failed.
  Future<void> markError(String projectId);

  /// Forgets the remote link (after the remote file was deleted).
  Future<void> clearLink(String projectId);

  /// Creates or replaces a project with the cloud version.
  Future<void> applyRemote({
    required SyncEnvelope envelope,
    required Map<String, List<int>> assets,
    required String remoteFileId,
    required String remoteVersion,
  });

  /// Tombstones a project because it was deleted elsewhere.
  Future<void> removeLocally(String projectId);

  /// Stores the cloud version as a new project named with [copySuffix].
  Future<void> importCopy({
    required SyncEnvelope envelope,
    required Map<String, List<int>> assets,
    required String copySuffix,
  });
}
