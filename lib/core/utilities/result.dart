/// Typed failure carried by an [Err]. Carries a stable [code], never a
/// localized string, so the UI decides how to word it.
sealed class Failure {
  const Failure(this.code);

  /// Stable machine-readable identifier.
  final String code;
}

/// The user input was rejected before touching storage.
final class ValidationFailure extends Failure {
  /// Creates a validation failure with a stable [code].
  const ValidationFailure(super.code);
}

/// The requested entity does not exist (or was deleted).
final class NotFoundFailure extends Failure {
  /// Creates a not-found failure.
  const NotFoundFailure() : super('not_found');
}

/// The local database or file system failed.
final class StorageFailure extends Failure {
  /// Creates a storage failure wrapping the original [cause].
  const StorageFailure(this.cause) : super('storage');

  /// Original error, kept for logging only.
  final Object cause;
}

/// Stored content could not be read (corrupt) or is from a newer app version.
final class ContentFailure extends Failure {
  /// Creates a content failure; [code] is `content_corrupt` or `content_unsupported`.
  const ContentFailure(super.code);
}

/// Exporting a project to a file failed.
final class ExportFailure extends Failure {
  /// Creates an export failure; [code] is `export_empty`, `export_no_space`
  /// or `export_failed`.
  const ExportFailure(super.code);
}

/// Cloud sign-in or sync failed.
final class SyncFailure extends Failure {
  /// Creates a sync failure; [code] is `sync_not_signed_in`, `sync_cancelled`,
  /// `sync_auth`, `sync_network`, `sync_remote` or `sync_newer_format`.
  const SyncFailure(super.code);
}

/// A `.zboard` file could not be created or opened.
final class PackageFailure extends Failure {
  /// Creates a package failure; [code] is `package_invalid` (not a ZeroBoard
  /// file or damaged), `package_newer` (made by a newer app) or
  /// `package_too_large`.
  const PackageFailure(super.code);
}

/// Sending usage statistics failed.
final class AnalyticsFailure extends Failure {
  /// Creates a failure; [code] is `analytics_disabled` (no server address
  /// configured or consent not given), `analytics_network` or
  /// `analytics_rejected`.
  const AnalyticsFailure(super.code);
}

/// Outcome of a recoverable operation: a value or a typed [Failure].
sealed class Result<T> {
  const Result();
}

/// Successful outcome.
final class Ok<T> extends Result<T> {
  /// Wraps the successful [value].
  const Ok(this.value);

  /// The produced value.
  final T value;
}

/// Failed outcome.
final class Err<T> extends Result<T> {
  /// Wraps the [failure].
  const Err(this.failure);

  /// What went wrong.
  final Failure failure;
}
