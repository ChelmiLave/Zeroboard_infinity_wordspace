import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/export/export_file_store.dart';
import 'package:zeroboard/core/export/counting_share_gateway.dart';
import 'package:zeroboard/core/export/export_share_gateway.dart';
import 'package:zeroboard/core/services/image_picker_gateway.dart';
import 'package:zeroboard/core/services/incoming_file_gateway.dart';
import 'package:zeroboard/core/storage/asset_storage.dart';
import 'package:zeroboard/core/services/connectivity_gateway.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/features/analytics/data/drift_analytics_stores.dart';
import 'package:zeroboard/features/analytics/data/http_analytics_uploader.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';
import 'package:zeroboard/features/canvas/data/drift_asset_repository.dart';
import 'package:zeroboard/features/canvas/data/drift_canvas_repository.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_notifier.dart';
import 'package:zeroboard/features/canvas/domain/asset.dart';
import 'package:zeroboard/features/canvas/domain/canvas_repository.dart';
import 'package:zeroboard/features/notes/data/drift_note_repository.dart';
import 'package:zeroboard/features/docs/data/drift_docs_repository.dart';
import 'package:zeroboard/features/docs/domain/docs_repository.dart';
import 'package:zeroboard/features/slides/data/drift_slides_repository.dart';
import 'package:zeroboard/features/slides/domain/slides_repository.dart';
import 'package:zeroboard/features/notes/domain/note_repository.dart';
import 'package:zeroboard/features/projects/data/drift_project_repository.dart';
import 'package:zeroboard/features/projects/domain/project_repository.dart';
import 'package:zeroboard/features/settings/data/drift_settings_repository.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';
import 'package:zeroboard/features/sharing/data/drift_project_import_store.dart';
import 'package:zeroboard/features/sharing/domain/zboard_service.dart';
import 'package:zeroboard/features/sync/data/drift_sync_local_store.dart';
import 'package:zeroboard/features/sync/data/drive_app_data_store.dart';
import 'package:zeroboard/features/sync/data/google_cloud_auth.dart';
import 'package:zeroboard/features/sync/domain/sync_ports.dart';
import 'package:zeroboard/features/sync/domain/sync_service.dart';

/// Opened database; overridden at the composition root.
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('appDatabaseProvider not overridden'),
);

/// Settings read before the first frame; overridden at the composition root.
final initialSettingsProvider = Provider<AppSettings>(
  (ref) => throw UnimplementedError('initialSettingsProvider not overridden'),
);

/// Injected clock.
final clockProvider = Provider<Clock>((ref) => const SystemClock());

/// Injected id generator.
final idGeneratorProvider = Provider<IdGenerator>((ref) => UuidV4Generator());

/// Project repository (single write path for projects).
final projectRepositoryProvider = Provider<ProjectRepository>(
  (ref) => DriftProjectRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(clockProvider),
    ref.watch(idGeneratorProvider),
  ),
);

/// Settings repository.
final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => DriftSettingsRepository(ref.watch(appDatabaseProvider)),
);

/// Note repository (single write path for notes and categories).
final noteRepositoryProvider = Provider<NoteRepository>(
  (ref) => DriftNoteRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(clockProvider),
    ref.watch(idGeneratorProvider),
  ),
);

/// Canvas content repository.
final canvasRepositoryProvider = Provider<CanvasRepository>(
  (ref) => DriftCanvasRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(clockProvider),
  ),
);

/// Slides content repository.
final slidesRepositoryProvider = Provider<SlidesRepository>(
  (ref) => DriftSlidesRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(clockProvider),
    ref.watch(idGeneratorProvider),
  ),
);

/// Docs content repository.
final docsRepositoryProvider = Provider<DocsRepository>(
  (ref) => DriftDocsRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(clockProvider),
    ref.watch(idGeneratorProvider),
  ),
);

/// Where asset files live; overridden at the composition root.
final assetStorageProvider = Provider<AssetStorage>(
  (ref) => throw UnimplementedError('assetStorageProvider not overridden'),
);

/// Image picker; overridden at the composition root.
final imagePickerGatewayProvider = Provider<ImagePickerGateway>(
  (ref) => const DeviceImagePickerGateway(),
);

/// Asset repository (images).
final assetRepositoryProvider = Provider<AssetRepository>(
  (ref) => DriftAssetRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(assetStorageProvider),
    ref.watch(idGeneratorProvider),
  ),
);

/// Where exported files are written.
final exportFileStoreProvider = Provider<ExportFileStore>(
  (ref) => const TempExportFileStore(),
);

/// Share sheet for exported files. It counts successful exports and `.zboard`
/// shares for the (opt-in) usage statistics; the count is dropped unless the
/// user agreed.
final exportShareGatewayProvider = Provider<ExportShareGateway>(
  (ref) => CountingShareGateway(
    const DeviceExportShareGateway(),
    onEvent: (event) {
      if (ref.mounted) ref.read(analyticsProvider.notifier).record(event);
    },
  ),
);

/// Internet reachability probe.
final connectivityGatewayProvider = Provider<ConnectivityGateway>(
  (ref) => const DnsConnectivityGateway(),
);

/// Consent, profile and install id.
final analyticsPrefsStoreProvider = Provider<AnalyticsPrefsStore>(
  (ref) => DriftAnalyticsPrefsStore(ref.watch(appDatabaseProvider)),
);

/// Usage counters and project reader for the statistics.
final analyticsStoreProvider = Provider<AnalyticsStore>(
  (ref) => DriftAnalyticsStore(ref.watch(appDatabaseProvider)),
);

/// Sends batches to the configured server.
final analyticsUploaderProvider = Provider<AnalyticsUploader>(
  (ref) => HttpAnalyticsUploader(),
);

/// Version string put in each batch.
const String analyticsAppVersion = '0.1.0';

/// Counts use and builds batches.
final analyticsServiceProvider = Provider<AnalyticsService>(
  (ref) => AnalyticsService(
    prefs: ref.watch(analyticsPrefsStoreProvider),
    store: ref.watch(analyticsStoreProvider),
    uploader: ref.watch(analyticsUploaderProvider),
    clock: ref.watch(clockProvider),
    appVersion: analyticsAppVersion,
    platform: defaultTargetPlatform.name,
  ),
);

/// Google account sign-in.
final cloudAuthProvider = Provider<CloudAuth>((ref) => GoogleCloudAuth());

/// Local side of the cloud sync.
final syncLocalStoreProvider = Provider<SyncLocalStore>(
  (ref) => DriftSyncLocalStore(
    ref.watch(appDatabaseProvider),
    ref.watch(assetStorageProvider),
    ref.watch(clockProvider),
    ref.watch(idGeneratorProvider),
  ),
);

/// Remote app folder in Google Drive.
final remoteStoreProvider = Provider<RemoteStore>(
  (ref) => DriveAppDataStore(token: ref.watch(cloudAuthProvider).accessToken),
);

/// Two-way project sync.
final syncServiceProvider = Provider<SyncService>(
  (ref) => SyncService(
    remote: ref.watch(remoteStoreProvider),
    local: ref.watch(syncLocalStoreProvider),
  ),
);

/// Creates `.zboard` files and opens them as new projects.
final zboardServiceProvider = Provider<ZboardService>(
  (ref) => ZboardService(
    local: ref.watch(syncLocalStoreProvider),
    imports: DriftProjectImportStore(
      ref.watch(appDatabaseProvider),
      ref.watch(assetStorageProvider),
      ref.watch(clockProvider),
      ref.watch(idGeneratorProvider),
    ),
  ),
);

/// Opens the system file picker to choose a `.zboard`; overridden in tests.
final zboardPickerProvider = Provider<Future<List<int>?> Function()>(
  (ref) => () async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    return picked?.files.single.bytes;
  },
);

/// Files opened with the app from outside.
final incomingFileGatewayProvider = Provider<IncomingFileGateway>(
  (ref) => MethodChannelIncomingFileGateway(),
);
