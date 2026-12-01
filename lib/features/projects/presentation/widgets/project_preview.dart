import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/theme/zb_colors.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_painter.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_view.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Size of the preview on a project card.
const Size projectPreviewSize = Size(128, 88);

/// What a preview draws.
sealed class ProjectPreviewData {
  const ProjectPreviewData();
}

/// First slide of a deck.
final class SlidePreviewData extends ProjectPreviewData {
  /// Creates the data.
  const SlidePreviewData(this.slide);

  /// Slide shown.
  final Slide slide;
}

/// Everything on a canvas.
final class CanvasPreviewData extends ProjectPreviewData {
  /// Creates the data.
  const CanvasPreviewData(this.elements);

  /// Elements drawn, fitted to the preview.
  final List<CanvasElement> elements;
}

/// Opening lines of a document.
final class DocPreviewData extends ProjectPreviewData {
  /// Creates the data.
  const DocPreviewData(this.blocks);

  /// First text blocks.
  final List<DocBlock> blocks;
}

/// Key of a preview: it is read again when the project changes.
typedef ProjectPreviewKey = ({String id, ProjectType type, int revision});

/// Loads what a project's card shows; null when there is nothing to show yet.
final projectPreviewProvider = FutureProvider.autoDispose
    .family<ProjectPreviewData?, ProjectPreviewKey>((ref, key) async {
  switch (key.type) {
    case ProjectType.slides:
      final r = await ref.read(slidesRepositoryProvider).load(key.id);
      return r is Ok<SlideDocument> ? SlidePreviewData(r.value.slides.first) : null;
    case ProjectType.canvas:
      final r = await ref.read(canvasRepositoryProvider).load(key.id);
      return switch (r) {
        Ok(:final value) when value.elements.isNotEmpty => CanvasPreviewData(value.elements),
        _ => null,
      };
    case ProjectType.document:
      final r = await ref.read(docsRepositoryProvider).load(key.id);
      if (r is! Ok<DocDocument>) return null;
      final text = r.value.blocks.where((b) => b.isText && b.text.trim().isNotEmpty).take(8).toList();
      return text.isEmpty ? null : DocPreviewData(text);
  }
});

/// Small picture of a project for its card; falls back to the type icon while
/// loading, when the project is empty or when it cannot be read.
class ProjectPreview extends ConsumerStatefulWidget {
  /// Creates the preview.
  const ProjectPreview({required this.project, super.key});

  /// Project shown.
  final Project project;

  @override
  ConsumerState<ProjectPreview> createState() => _ProjectPreviewState();
}

class _ProjectPreviewState extends ConsumerState<ProjectPreview> {
  late final CanvasImageCache _images = CanvasImageCache(
    (id) => ref.read(assetRepositoryProvider).absolutePath(id),
  );

  @override
  void dispose() {
    _images.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final data = ref
        .watch(projectPreviewProvider((id: p.id, type: p.type, revision: p.localRevision)))
        .value;
    final c = ZbColors.of(context);
    return Semantics(
      excludeSemantics: true,
      child: Container(
        key: Key('project-preview-${p.id}'),
        width: projectPreviewSize.width,
        height: projectPreviewSize.height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.textSecondary.withValues(alpha: 0.25)),
        ),
        child: switch (data) {
          SlidePreviewData(:final slide) => Center(
              child: SizedBox(
                width: projectPreviewSize.width,
                child: SlideView(slide: slide, images: _images),
              ),
            ),
          CanvasPreviewData(:final elements) => _CanvasThumb(elements: elements, images: _images),
          DocPreviewData(:final blocks) => _DocThumb(blocks: blocks),
          null => Center(child: Icon(projectTypeIcon(p.type), color: c.accent, size: 32)),
        },
      ),
    );
  }
}

class _CanvasThumb extends StatelessWidget {
  const _CanvasThumb({required this.elements, required this.images});

  final List<CanvasElement> elements;
  final CanvasImageCache images;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final region = contentBounds(elements)?.inflate(8);
    if (region == null || region.width <= 0 || region.height <= 0) return const SizedBox.shrink();
    const box = projectPreviewSize;
    final scale = math.min(box.width / region.width, box.height / region.height);
    final viewport = CanvasViewport(
      scale: scale,
      dx: (box.width - region.width * scale) / 2 - region.left * scale,
      dy: (box.height - region.height * scale) / 2 - region.top * scale,
    );
    final scene = CanvasScene(
      elements: elements,
      viewport: viewport,
      selectedIds: const {},
      marquee: null,
      editingId: null,
      textDirection: Directionality.of(context),
      accent: Theme.of(context).colorScheme.primary,
      notes: const {},
      noteUnavailableLabel: l10n.noteUnavailable,
      imageUnavailableLabel: l10n.imageUnavailable,
    );
    return CustomPaint(
      size: box,
      painter: CanvasPainter(scene, images, showGrid: false, paper: const Color(0xFFFFFFFF)),
    );
  }
}

class _DocThumb extends StatelessWidget {
  const _DocThumb({required this.blocks});

  final List<DocBlock> blocks;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF222222);
    return ColoredBox(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 7, 8, 0),
        child: ClipRect(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final b in blocks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    b.text.trim(),
                    maxLines: headingLevel(b.kind) > 0 ? 1 : 2,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: headingLevel(b.kind) > 0 ? 8 : 5.5,
                      height: 1.15,
                      fontWeight: headingLevel(b.kind) > 0 ? FontWeight.bold : FontWeight.normal,
                      color: ink,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
