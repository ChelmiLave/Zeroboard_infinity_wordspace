import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';
import 'package:zeroboard/features/sync/domain/sync_ports.dart';

/// Remote file name of a project.
String projectFileName(String projectId) => 'p_$projectId.json';

/// Remote file name of an image.
String assetFileName(String assetId) => 'a_$assetId';

/// Thrown inside a run to carry a typed failure out of a helper.
final class _Abort implements Exception {
  const _Abort(this.failure);
  final Failure failure;
}

/// Two-way sync of all projects with the cloud folder. One project at a time,
/// so a failure in one never blocks the others, and no change is ever dropped
/// silently: when both sides changed, the cloud version is kept as a copy.
class SyncService {
  /// Creates the service.
  SyncService({required RemoteStore remote, required SyncLocalStore local})
      : _remote = remote,
        _local = local;

  final RemoteStore _remote;
  final SyncLocalStore _local;

  /// Runs one sync. [copySuffix] is appended to the title of conflict copies.
  Future<Result<SyncReport>> run({required String copySuffix}) async {
    var uploaded = 0, downloaded = 0, deleted = 0, conflicts = 0, failed = 0;
    try {
      final entries = _ok(await _remote.list());
      final remoteProjects = <String, RemoteEntry>{};
      final remoteAssets = <String, RemoteEntry>{};
      for (final e in entries) {
        if (e.name.startsWith('p_') && e.name.endsWith('.json')) {
          remoteProjects[e.name.substring(2, e.name.length - 5)] = e;
        } else if (e.name.startsWith('a_')) {
          remoteAssets[e.name.substring(2)] = e;
        }
      }
      final locals = {for (final i in await _local.items()) i.projectId: i};
      for (final id in {...locals.keys, ...remoteProjects.keys}) {
        final local = locals[id];
        final remote = remoteProjects[id];
        final action = planSync(local: local, remote: remote);
        try {
          switch (action) {
            case SyncAction.none:
              break;
            case SyncAction.upload:
              await _upload(id, remote, remoteAssets);
              uploaded++;
            case SyncAction.download:
              await _download(remote!, remoteAssets);
              downloaded++;
            case SyncAction.deleteRemote:
              _ok(await _remote.delete(remote!.fileId));
              await _local.clearLink(id);
              deleted++;
            case SyncAction.deleteLocal:
              await _local.removeLocally(id);
              deleted++;
            case SyncAction.conflict:
              await _keepRemoteCopy(remote!, copySuffix, remoteAssets);
              await _upload(id, remote, remoteAssets);
              conflicts++;
              uploaded++;
          }
        } on _Abort catch (a) {
          final code = a.failure.code;
          // Without a session or network nothing else can succeed either.
          if (code == 'sync_auth' || code == 'sync_network') rethrow;
          failed++;
          await _flag(id);
        } on Exception {
          failed++;
          await _flag(id);
        }
      }
      return Ok(SyncReport(
        uploaded: uploaded,
        downloaded: downloaded,
        deleted: deleted,
        conflicts: conflicts,
        failed: failed,
      ));
    } on _Abort catch (a) {
      return Err(a.failure);
    }
  }

  Future<void> _flag(String id) async {
    try {
      await _local.markError(id);
    } on Exception {
      // The project simply keeps its previous (still pending) state.
    }
  }

  T _ok<T>(Result<T> r) => switch (r) {
        Ok(:final value) => value,
        Err(:final failure) => throw _Abort(failure),
      };

  Future<void> _upload(String id, RemoteEntry? remote, Map<String, RemoteEntry> remoteAssets) async {
    final snap = await _local.snapshot(id);
    if (snap == null) return;
    for (final a in snap.envelope.assets) {
      if (remoteAssets.containsKey(a.id)) continue;
      final bytes = await _local.assetBytes(a.id);
      // A missing local file is skipped: the project still syncs and the
      // image shows as unavailable, as it already does on this device.
      if (bytes == null) continue;
      remoteAssets[a.id] = _ok(await _remote.upload(
        name: assetFileName(a.id),
        bytes: bytes,
        mimeType: a.mimeType,
      ));
    }
    final sent = _ok(await _remote.upload(
      name: projectFileName(id),
      bytes: snap.envelope.toBytes(),
      mimeType: 'application/json',
      fileId: remote?.fileId,
    ));
    await _local.markSynced(
      projectId: id,
      revision: snap.revision,
      remoteFileId: sent.fileId,
      remoteVersion: sent.version,
    );
  }

  Future<(SyncEnvelope, Map<String, List<int>>)> _fetch(
    RemoteEntry remote,
    Map<String, RemoteEntry> remoteAssets,
  ) async {
    final envelope = _ok(SyncEnvelope.parse(_ok(await _remote.download(remote.fileId))));
    if (!envelope.hasKnownType) throw const _Abort(SyncFailure('sync_newer_format'));
    final images = <String, List<int>>{};
    for (final a in envelope.assets) {
      if (await _local.hasAsset(a.id)) continue;
      final entry = remoteAssets[a.id];
      if (entry == null) continue;
      images[a.id] = _ok(await _remote.download(entry.fileId));
    }
    return (envelope, images);
  }

  Future<void> _download(RemoteEntry remote, Map<String, RemoteEntry> remoteAssets) async {
    final (envelope, images) = await _fetch(remote, remoteAssets);
    await _local.applyRemote(
      envelope: envelope,
      assets: images,
      remoteFileId: remote.fileId,
      remoteVersion: remote.version,
    );
  }

  Future<void> _keepRemoteCopy(
    RemoteEntry remote,
    String suffix,
    Map<String, RemoteEntry> remoteAssets,
  ) async {
    final (envelope, images) = await _fetch(remote, remoteAssets);
    await _local.importCopy(envelope: envelope, assets: images, copySuffix: suffix);
  }
}
