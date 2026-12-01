import 'dart:convert';

import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';

/// Newest envelope format this app can read.
const int syncEnvelopeFormat = 1;

/// Signed-in cloud account.
final class SyncAccount {
  /// Creates an account value.
  const SyncAccount({required this.email, this.displayName});

  /// Account e-mail.
  final String email;

  /// Name shown by Google, if any.
  final String? displayName;
}

/// One image a project depends on.
final class EnvelopeAsset {
  /// Creates the reference.
  const EnvelopeAsset({
    required this.id,
    required this.mimeType,
    required this.checksum,
    required this.sizeBytes,
    required this.extension,
  });

  /// Asset id (also its remote file name suffix).
  final String id;

  /// MIME type.
  final String mimeType;

  /// SHA-256 of the file.
  final String checksum;

  /// Size in bytes.
  final int sizeBytes;

  /// File extension without dot.
  final String extension;

  /// JSON form.
  Map<String, Object?> toJson() => {
        'id': id,
        'mime': mimeType,
        'sum': checksum,
        'size': sizeBytes,
        'ext': extension,
      };

  /// Parses [j]; null when malformed.
  static EnvelopeAsset? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final mime = j['mime'];
    final sum = j['sum'];
    final size = j['size'];
    final ext = j['ext'];
    if (id is! String || mime is! String || sum is! String || size is! int || ext is! String) {
      return null;
    }
    return EnvelopeAsset(id: id, mimeType: mime, checksum: sum, sizeBytes: size, extension: ext);
  }
}

/// Everything that travels to the cloud for one project: metadata, content and
/// the list of images (the image files are separate remote files).
final class SyncEnvelope {
  /// Creates an envelope.
  const SyncEnvelope({
    required this.id,
    required this.title,
    required this.type,
    required this.createdAt,
    required this.updatedAt,
    required this.content,
    required this.contentSchemaVersion,
    this.description,
    this.assets = const [],
    this.format = syncEnvelopeFormat,
  });

  /// Project id.
  final String id;

  /// Title.
  final String title;

  /// Project type name (`canvas`, `slides`, `document`).
  final String type;

  /// Optional description.
  final String? description;

  /// Creation instant, ms since epoch UTC.
  final int createdAt;

  /// Last change, ms since epoch UTC.
  final int updatedAt;

  /// Content JSON exactly as stored locally.
  final String content;

  /// Schema version of [content].
  final int contentSchemaVersion;

  /// Images used.
  final List<EnvelopeAsset> assets;

  /// Envelope format.
  final int format;

  /// Whether this app knows the project type.
  bool get hasKnownType => ProjectType.values.any((t) => t.name == type);

  /// Encodes to bytes for upload.
  List<int> toBytes() => utf8.encode(jsonEncode(toJson()));

  /// JSON form.
  Map<String, Object?> toJson() => {
        'format': format,
        'id': id,
        'title': title,
        'type': type,
        'description': description,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'schema': contentSchemaVersion,
        'content': content,
        'assets': [for (final a in assets) a.toJson()],
      };

  /// Decodes downloaded bytes; a newer format gives `sync_newer_format`,
  /// anything unreadable `sync_remote`.
  static Result<SyncEnvelope> parse(List<int> bytes) {
    try {
      return fromJson(jsonDecode(utf8.decode(bytes)));
    } on FormatException {
      return const Err(SyncFailure('sync_remote'));
    }
  }

  /// Reads the JSON form; same failures as [parse].
  static Result<SyncEnvelope> fromJson(Object? j) {
    {
      if (j is! Map) return const Err(SyncFailure('sync_remote'));
      final format = j['format'];
      if (format is! int) return const Err(SyncFailure('sync_remote'));
      if (format > syncEnvelopeFormat) return const Err(SyncFailure('sync_newer_format'));
      final id = j['id'];
      final title = j['title'];
      final type = j['type'];
      final created = j['createdAt'];
      final updated = j['updatedAt'];
      final schema = j['schema'];
      final content = j['content'];
      if (id is! String ||
          title is! String ||
          type is! String ||
          created is! int ||
          updated is! int ||
          schema is! int ||
          content is! String) {
        return const Err(SyncFailure('sync_remote'));
      }
      final rawAssets = j['assets'];
      final assets = <EnvelopeAsset>[
        if (rawAssets is List)
          for (final a in rawAssets)
            if (EnvelopeAsset.fromJson(a) case final parsed?) parsed,
      ];
      final description = j['description'];
      return Ok(SyncEnvelope(
        id: id,
        title: title,
        type: type,
        description: description is String ? description : null,
        createdAt: created,
        updatedAt: updated,
        content: content,
        contentSchemaVersion: schema,
        assets: assets,
        format: format,
      ));
    }
  }
}

/// A file in the remote app folder.
final class RemoteEntry {
  /// Creates an entry.
  const RemoteEntry({required this.fileId, required this.name, required this.version});

  /// Remote file id.
  final String fileId;

  /// File name (`p_<projectId>.json` or `a_<assetId>`).
  final String name;

  /// Opaque version that changes whenever the file changes.
  final String version;
}

/// Local view of one project for the planner.
final class LocalSyncItem {
  /// Creates the view.
  const LocalSyncItem({
    required this.projectId,
    required this.deleted,
    required this.status,
    required this.revision,
    this.remoteFileId,
    this.remoteVersion,
  });

  /// Project id.
  final String projectId;

  /// Whether the project is tombstoned.
  final bool deleted;

  /// Local sync status.
  final SyncStatus status;

  /// Local revision.
  final int revision;

  /// Remote file linked at the last sync, if any.
  final String? remoteFileId;

  /// Remote version seen at the last sync, if any.
  final String? remoteVersion;

  /// Whether there are local changes not yet in the cloud.
  bool get dirty => status != SyncStatus.synced;

  /// Whether a previous sync linked this project to a remote file.
  bool get linked => remoteVersion != null;
}

/// What to do for one project.
enum SyncAction {
  /// Nothing to do.
  none,

  /// Send the local project to the cloud.
  upload,

  /// Bring the cloud version down.
  download,

  /// Delete the remote file (project deleted here).
  deleteRemote,

  /// Delete the local project (deleted elsewhere, no local edits).
  deleteLocal,

  /// Both sides changed: keep the cloud version as a copy, then upload ours.
  conflict,
}

/// Decides what to do for one project. Pure: no side effects. The rules never
/// discard a change that exists on only one side.
SyncAction planSync({LocalSyncItem? local, RemoteEntry? remote}) {
  if (local == null) {
    return remote == null ? SyncAction.none : SyncAction.download;
  }
  if (remote == null) {
    if (!local.linked) {
      // Never reached the cloud.
      return local.deleted ? SyncAction.none : SyncAction.upload;
    }
    // It was in the cloud and is gone now.
    if (local.deleted) return SyncAction.none;
    return local.dirty ? SyncAction.upload : SyncAction.deleteLocal;
  }
  final remoteChanged = !local.linked || local.remoteVersion != remote.version;
  if (!remoteChanged) {
    if (local.deleted) return SyncAction.deleteRemote;
    return local.dirty ? SyncAction.upload : SyncAction.none;
  }
  if (!local.dirty) return SyncAction.download;
  // Edited here and changed in the cloud. A deletion here loses to the edit
  // made elsewhere; two edits keep both.
  return local.deleted ? SyncAction.download : SyncAction.conflict;
}

/// Counters of one sync run.
final class SyncReport {
  /// Creates a report.
  const SyncReport({
    this.uploaded = 0,
    this.downloaded = 0,
    this.deleted = 0,
    this.conflicts = 0,
    this.failed = 0,
  });

  /// Projects sent.
  final int uploaded;

  /// Projects received.
  final int downloaded;

  /// Projects deleted on either side.
  final int deleted;

  /// Projects whose cloud version was kept as a copy.
  final int conflicts;

  /// Projects that could not be synced (they stay pending).
  final int failed;

  /// Whether nothing changed anywhere.
  bool get isEmpty => uploaded + downloaded + deleted + conflicts + failed == 0;
}
