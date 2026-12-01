import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/theme/note_palette.dart';
import 'package:zeroboard/features/canvas/domain/note_preview.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/export/canvas_exporter.dart';

/// Live previews of every non-deleted note, by id. A note missing from this map
/// (deleted or never existed) is shown as "unavailable" on canvases.
final notePreviewsProvider =
    StreamProvider.autoDispose<Map<String, NotePreview>>((ref) {
  return ref.watch(noteRepositoryProvider).watchNotes().map(
        (notes) => {
          for (final n in notes)
            n.id: NotePreview(
              title: n.draft.title,
              content: n.draft.content,
              colorArgb: NotePalette.argbOf(n.draft.color),
            ),
        },
      );
});

/// Decoded images for one canvas; freed when the editor closes.
final canvasImageCacheProvider =
    Provider.autoDispose.family<CanvasImageCache, String>((ref, projectId) {
  // The repository is read lazily so canvases without images never need it.
  final cache = CanvasImageCache(
    (assetId) => ref.read(assetRepositoryProvider).absolutePath(assetId),
  );
  ref.onDispose(cache.dispose);
  return cache;
});

/// Renders and writes canvas exports.
final canvasExportServiceProvider = Provider<CanvasExportService>(
  (ref) => CanvasExporter(ref.watch(exportFileStoreProvider)),
);
