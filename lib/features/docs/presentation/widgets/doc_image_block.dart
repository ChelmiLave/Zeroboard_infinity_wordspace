import 'package:flutter/material.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_layout.dart';
import 'package:zeroboard/features/docs/presentation/doc_view.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// A picture of the document. Tapping it selects it (the format bar then
/// offers size, placement and delete); it takes [DocBlock.fraction] of the
/// page width and sits where [DocBlock.align] says.
class DocImageBlock extends StatelessWidget {
  /// Creates the block.
  const DocImageBlock({
    required this.block,
    required this.images,
    required this.selected,
    required this.onTap,
    required this.width,
    this.standalone = true,
    super.key,
  });

  /// The image block.
  final DocBlock block;

  /// Decoded images shared with the rest of the project.
  final CanvasImageCache images;

  /// Whether this image is the selected block.
  final bool selected;

  /// Called when the image is tapped.
  final VoidCallback onTap;

  /// Width of the picture, in pixels.
  final double width;

  /// Whether the picture sits on a line of its own and is placed by its
  /// alignment (otherwise the page places it beside the text that wraps).
  final bool standalone;

  AlignmentGeometry get _alignment => switch (block.align) {
        CanvasTextAlign.start || CanvasTextAlign.justify => AlignmentDirectional.centerStart,
        CanvasTextAlign.center => Alignment.center,
        CanvasTextAlign.end => AlignmentDirectional.centerEnd,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final picture = Semantics(
      image: true,
      selected: selected,
      label: l10n.docsImageBlock,
      child: GestureDetector(
        key: Key('doc-image-${block.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: width,
          decoration: BoxDecoration(
            border: Border.all(
              color: selected ? scheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: AspectRatio(
            aspectRatio: block.aspect,
            child: ListenableBuilder(
              listenable: images,
              builder: (context, _) {
                final image = images.imageFor(block.assetId);
                if (image != null) {
                  return RawImage(image: image, fit: BoxFit.contain);
                }
                if (images.hasFailed(block.assetId)) {
                  return ColoredBox(
                    color: const Color(0xFFEEEEEE),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.broken_image_outlined, color: docInk),
                          Text(
                            l10n.imageUnavailable,
                            style: const TextStyle(color: docInk, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return const Center(child: CircularProgressIndicator());
              },
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: docImagePadding / 2),
      child: standalone ? Align(alignment: _alignment, child: picture) : picture,
    );
  }
}
