import 'package:flutter/material.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_painter.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Draws one [Slide] scaled to the width it is given (16:9), with the same
/// painter the canvas uses. Dumb: no gestures, no state.
class SlideView extends StatelessWidget {
  /// Creates the view.
  const SlideView({
    required this.slide,
    required this.images,
    this.selectedId,
    this.editingId,
    this.viewport,
    this.pasteboard,
    super.key,
  });

  /// Slide to draw.
  final Slide slide;

  /// Image cache (slides do not hold images yet, so it stays empty).
  final CanvasImageCache images;

  /// Element drawn with the selection overlay, if any.
  final String? selectedId;

  /// Element being typed in; its text is hidden because the editor draws it.
  final String? editingId;

  /// Zoomed view of the slide; null shows the whole slide fitted to the width.
  final CanvasViewport? viewport;

  /// When set, the view fills its whole box with this color and draws the
  /// slide inside it at [viewport] (as the editor does while zooming); when
  /// null the slide fills the width.
  final Color? pasteboard;

  /// Scale from slide units to pixels for a view [width] pixels wide.
  static double scaleFor(double width) => width / slideWidth;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final direction = Directionality.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final scene = CanvasScene(
          elements: slide.elements,
          viewport: viewport ?? CanvasViewport(scale: scaleFor(width)),
          selectedIds: selectedId == null ? const {} : {selectedId!},
          marquee: null,
          editingId: editingId,
          textDirection: direction,
          accent: accent,
          notes: const {},
          noteUnavailableLabel: l10n.noteUnavailable,
          imageUnavailableLabel: l10n.imageUnavailable,
          rotateHandle: true,
        );
        final board = pasteboard;
        final vp = scene.viewport;
        if (board != null) {
          return CustomPaint(
            size: constraints.biggest,
            painter: _PagePainter(board, Color(slide.background), vp),
            foregroundPainter: CanvasPainter(
              scene,
              images,
              showGrid: false,
              paper: const Color(0x00000000),
            ),
          );
        }
        return CustomPaint(
          size: Size(width, width * slideHeight / slideWidth),
          painter: CanvasPainter(
            scene,
            images,
            showGrid: false,
            paper: Color(slide.background),
          ),
        );
      },
    );
  }
}

/// The pasteboard and, on it, the slide's paper at the current view.
class _PagePainter extends CustomPainter {
  const _PagePainter(this.board, this.paper, this.viewport);

  final Color board;
  final Color paper;
  final CanvasViewport viewport;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = board);
    final page = Rect.fromLTWH(
      viewport.dx,
      viewport.dy,
      slideWidth * viewport.scale,
      slideHeight * viewport.scale,
    );
    canvas
      ..drawRect(page.shift(const Offset(0, 2)), Paint()..color = const Color(0x22000000))
      ..drawRect(page, Paint()..color = paper)
      ..drawRect(
        page,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x33000000),
      );
  }

  @override
  bool shouldRepaint(_PagePainter old) =>
      old.board != board ||
      old.paper != paper ||
      old.viewport.scale != viewport.scale ||
      old.viewport.dx != viewport.dx ||
      old.viewport.dy != viewport.dy;
}
