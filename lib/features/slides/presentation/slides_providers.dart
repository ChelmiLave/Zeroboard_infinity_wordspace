import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/features/slides/presentation/export/slides_exporter.dart';

/// Renders and writes slide exports.
final slidesExportServiceProvider = Provider<SlidesExportService>(
  (ref) => SlidesExporter(
    ref.watch(exportFileStoreProvider),
    assetPath: (id) => ref.read(assetRepositoryProvider).absolutePath(id),
  ),
);
