import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Localized label for a [ProjectType].
String projectTypeLabel(AppLocalizations l10n, ProjectType type) =>
    switch (type) {
      ProjectType.canvas => l10n.typeCanvas,
      ProjectType.slides => l10n.typeSlides,
      ProjectType.document => l10n.typeDocument,
    };

/// Icon for a [ProjectType].
IconData projectTypeIcon(ProjectType type) => switch (type) {
      ProjectType.canvas => Icons.dashboard_customize_outlined,
      ProjectType.slides => Icons.slideshow_outlined,
      ProjectType.document => Icons.description_outlined,
    };

/// Localized label for a [SyncStatus].
String syncStatusLabel(AppLocalizations l10n, SyncStatus s) => switch (s) {
      SyncStatus.local => l10n.syncLocal,
      SyncStatus.pending => l10n.syncPending,
      SyncStatus.syncing => l10n.syncSyncing,
      SyncStatus.synced => l10n.syncSynced,
      SyncStatus.conflict => l10n.syncConflict,
      SyncStatus.error => l10n.syncError,
    };

/// Icon for a [SyncStatus] (shape carries meaning, not color alone).
IconData syncStatusIcon(SyncStatus s) => switch (s) {
      SyncStatus.local => Icons.phone_android,
      SyncStatus.pending => Icons.schedule,
      SyncStatus.syncing => Icons.sync,
      SyncStatus.synced => Icons.cloud_done_outlined,
      SyncStatus.conflict => Icons.warning_amber_rounded,
      SyncStatus.error => Icons.error_outline,
    };

/// User-facing wording for a [Failure] code.
String failureMessage(AppLocalizations l10n, Failure failure) =>
    switch (failure) {
      ValidationFailure(code: 'title_empty') => l10n.errTitleEmpty,
      ValidationFailure(code: 'title_too_long') => l10n.errTitleTooLong,
      ValidationFailure(code: 'asset_too_large') => l10n.errAssetTooLarge,
      ValidationFailure(code: 'asset_unsupported') => l10n.errAssetUnsupported,
      ValidationFailure() => l10n.errGeneric,
      NotFoundFailure() => l10n.errNotFound,
      ContentFailure(code: 'content_unsupported') => l10n.errContentNewer,
      ContentFailure() => l10n.errContentCorrupt,
      StorageFailure() => l10n.errGeneric,
      ExportFailure(code: 'export_empty') => l10n.exportEmpty,
      ExportFailure(code: 'export_no_space') => l10n.errExportNoSpace,
      ExportFailure() => l10n.errExportFailed,
      PackageFailure(code: 'package_newer') => l10n.errPackageNewer,
      PackageFailure(code: 'package_too_large') => l10n.errPackageTooLarge,
      PackageFailure() => l10n.errPackageInvalid,
      SyncFailure(code: 'sync_not_signed_in') => l10n.errSyncNotSignedIn,
      SyncFailure(code: 'sync_auth') => l10n.errSyncAuth,
      SyncFailure(code: 'sync_network') => l10n.errSyncNetwork,
      SyncFailure(code: 'sync_newer_format') => l10n.errSyncNewer,
      SyncFailure() => l10n.errSyncRemote,
      AnalyticsFailure(code: 'analytics_network') => l10n.errAnalyticsNetwork,
      AnalyticsFailure() => l10n.errAnalyticsRejected,
    };

/// Formats a modification date for the current locale.
String formatModified(BuildContext context, DateTime utc) {
  final locale = Localizations.localeOf(context).toString();
  return DateFormat.yMMMd(locale).add_Hm().format(utc.toLocal());
}
