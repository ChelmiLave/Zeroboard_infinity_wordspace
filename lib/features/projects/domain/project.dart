/// Kind of work a project holds. Notes are a separate entity (decision D-13).
enum ProjectType { canvas, slides, document }

/// Visible sync state of a project (PRD 10.3).
enum SyncStatus { local, pending, syncing, synced, conflict, error }

/// Sync state after a local change: a synced project becomes pending again.
SyncStatus afterLocalChange(SyncStatus current) =>
    current == SyncStatus.synced ? SyncStatus.pending : current;

/// Immutable project value.
final class Project {
  /// Creates a project.
  const Project({
    required this.id,
    required this.title,
    required this.type,
    required this.createdAt,
    required this.updatedAt,
    required this.localRevision,
    required this.syncStatus,
    this.description,
    this.deletedAt,
  });

  /// Stable UUID.
  final String id;

  /// User-visible name.
  final String title;

  /// Kind of project.
  final ProjectType type;

  /// Optional description.
  final String? description;

  /// Creation instant (UTC).
  final DateTime createdAt;

  /// Last modification instant (UTC).
  final DateTime updatedAt;

  /// Tombstone instant; non-null once deleted (kept to propagate deletes).
  final DateTime? deletedAt;

  /// Monotonic local revision, incremented on every committed change.
  final int localRevision;

  /// Summarised sync state.
  final SyncStatus syncStatus;

  @override
  bool operator ==(Object other) =>
      other is Project &&
      other.id == id &&
      other.title == title &&
      other.type == type &&
      other.description == description &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.deletedAt == deletedAt &&
      other.localRevision == localRevision &&
      other.syncStatus == syncStatus;

  @override
  int get hashCode => Object.hash(id, title, type, description, createdAt,
      updatedAt, deletedAt, localRevision, syncStatus);
}
