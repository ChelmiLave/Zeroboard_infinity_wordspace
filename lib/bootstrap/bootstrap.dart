import 'dart:io';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zeroboard/app/app.dart';
import 'package:zeroboard/core/database/app_database.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/storage/asset_storage.dart';
import 'package:zeroboard/features/settings/data/drift_settings_repository.dart';

/// Composition root: installs error handlers, opens the local database,
/// restores preferences before the first frame, then runs the app.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught: $error');
    return true;
  };

  final db = AppDatabase(driftDatabase(name: 'zeroboard'));
  final settings = await DriftSettingsRepository(db).load();
  final docs = await getApplicationDocumentsDirectory();
  final assets = LocalAssetStorage(Directory('${docs.path}/zeroboard_assets'));

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        assetStorageProvider.overrideWithValue(assets),
        initialSettingsProvider.overrideWithValue(settings),
      ],
      child: const ZeroBoardApp(),
    ),
  );
}
