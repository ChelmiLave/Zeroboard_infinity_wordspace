import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/features/docs/presentation/export/docs_exporter.dart';

/// Builds and writes document exports.
final docsExportServiceProvider = Provider<DocsExportService>(
  (ref) => DocsExporter(
    ref.watch(exportFileStoreProvider),
    assetPath: (id) => ref.read(assetRepositoryProvider).absolutePath(id),
  ),
);
