import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/inline_text_editor.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/keyboard_guard.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/presentation/slides_editor_notifier.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_view.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Touch target radius of a resize handle, in screen pixels.
const double slideHandleRadiusPx = 32;

/// How far above the top edge the rotate handle sits, in screen pixels.
const double slideRotateOffsetPx = 40;

/// Largest zoom, as a multiple of the fitted slide.
const double slideMaxZoom = 4;

/// Smallest zoom: the slide can be pulled back to half its fitted size.
const double slideMinZoom = 0.5;

/// Room left around the slide when it is fitted, and how far a zoomed slide
/// can be dragged past its edges, in pixels.
const double slidePadding = 16;

enum _Mode { none, move, resize, rotate, panView, pinch }

/// View of a slide inside a box: [zoom] (1 = the whole slide fits the box,
/// below 1 it gets smaller, above 1 it grows past the box) and [pan], the
/// screen position of the slide's top-left corner. Pure, so it can be tested.
@immutable
class SlideZoom {
  /// Creates a view.
  const SlideZoom({this.zoom = 1, this.pan = Offset.zero});

  /// Whole slide in view.
  static const SlideZoom fit = SlideZoom();

  /// Multiple of the fitted size, from [slideMinZoom] to [slideMaxZoom].
  final double zoom;

  /// Screen offset of the slide's top-left corner.
  final Offset pan;

  /// Scale that fits the whole slide in a box of [size], leaving
  /// [slidePadding] around it.
  static double fitScale(Size size) => math.max(
        0.0001,
        math.min(
          (size.width - 2 * slidePadding) / slideWidth,
          (size.height - 2 * slidePadding) / slideHeight,
        ),
      );

  /// This view for a box of [size] showing the slide at its fitted scale
  /// [fitScale]: zoom within range, the slide centered on an axis where it is
  /// smaller than the box  and kept within
  /// reach where it is larger.
  SlideZoom clamped(Size size, double fitScale) {
    final z = zoom.clamp(slideMinZoom, slideMaxZoom).toDouble();
    final scale = fitScale * z;
    double axis(double pan, double box, double slide, {required bool center}) => slide <= box
        ? (center ? (box - slide) / 2 : slidePadding)
        : pan.clamp(box - slide - slidePadding, slidePadding).toDouble();
    // Centered on both axes; the editor keeps the page area at a constant
    // size so the slide does not jump when something gets selected.
    return SlideZoom(
      zoom: z,
      pan: Offset(
        axis(pan.dx, size.width, slideWidth * scale, center: true),
        axis(pan.dy, size.height, slideHeight * scale, center: true),
      ),
    );
  }

  /// The viewport that draws the slide with this view.
  CanvasViewport viewport(double fitScale) =>
      CanvasViewport(scale: fitScale * zoom, dx: pan.dx, dy: pan.dy);

  /// This view zoomed to [newZoom] keeping the slide point under the screen
  /// point [focal] fixed, then moved by [shift].
  SlideZoom zoomedAt(Offset focal, double newZoom, double fitScale, {Offset shift = Offset.zero}) {
    final scale = fitScale * zoom;
    final wx = (focal.dx - pan.dx) / scale;
    final wy = (focal.dy - pan.dy) / scale;
    final next = fitScale * newZoom;
    return SlideZoom(
      zoom: newZoom,
      pan: Offset(focal.dx - wx * next, focal.dy - wy * next) + shift,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SlideZoom && other.zoom == zoom && other.pan == pan;

  @override
  int get hashCode => Object.hash(zoom, pan);
}

/// The editable slide: tap selects, dragging a selected element moves it and
/// dragging one of its corners resizes it. Pinching zooms and, when zoomed,
/// dragging empty space moves the view. Anything else is ignored, so touching
/// empty space never changes the slide by accident.
class SlideSurface extends ConsumerStatefulWidget {
  /// Creates the surface for the deck of [projectId].
  const SlideSurface({required this.projectId, required this.images, super.key});

  /// Project being edited.
  final String projectId;

  /// Image cache shared with the thumbnails.
  final CanvasImageCache images;

  @override
  ConsumerState<SlideSurface> createState() => _SlideSurfaceState();
}

class _SlideSurfaceState extends ConsumerState<SlideSurface> {
  _Mode _mode = _Mode.none;
  List<CanvasElement> _base = const [];
  Point2 _start = const Point2(0, 0);
  ResizeHandle? _handle;
  String? _id;

  SlideZoom _view = SlideZoom.fit;
  Size _size = Size.zero;
  double _fit = 1;

  // The zoom percentage shows only while the zoom is being changed.
  Timer? _zoomHint;
  bool _showZoom = false;

  // Where the first finger touched down (the gesture arena reports the start
  // only after the touch slop) and the view at the start of a pinch or pan.
  Offset? _downLocal;
  int _pointers = 0;
  SlideZoom _gestureView = SlideZoom.fit;
  Offset _gestureFocal = Offset.zero;

  SlidesEditorNotifier get _notifier =>
      ref.read(slidesEditorProvider(widget.projectId).notifier);

  @override
  void dispose() {
    _zoomHint?.cancel();
    super.dispose();
  }

  void _flashZoom() {
    _zoomHint?.cancel();
    if (!_showZoom) _showZoom = true;
    _zoomHint = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _showZoom = false);
    });
  }

  /// The view as drawn: [_view] kept inside the box. (Before the first change
  /// the stored view is the unclamped default, which draws centered; touches
  /// must use the same one or they land off the elements.)
  SlideZoom get _current => _view.clamped(_size, _fit);

  CanvasViewport get _vp => _current.viewport(_fit);

  Point2 _world(Offset local) => _vp.toWorld(Point2(local.dx, local.dy));

  void _setView(SlideZoom next) {
    final clamped = next.clamped(_size, _fit);
    if (clamped == _view) return;
    final zoomChanged = clamped.zoom != _view.zoom;
    setState(() {
      _view = clamped;
      if (zoomChanged) _flashZoom();
    });
  }

  void _zoomBy(double factor) {
    final center = Offset(_size.width / 2, _size.height / 2);
    final z = (_view.zoom * factor).clamp(slideMinZoom, slideMaxZoom).toDouble();
    _setView(_current.zoomedAt(center, z, _fit));
  }

  void _onTap(Offset local, SlidesEditorState s) {
    final scale = _vp.scale;
    final p = _world(local);
    final slide = s.slide;
    // Keep the current selection when the tap lands on its handles.
    final sel = s.selected;
    if (sel != null &&
        handleAt(sel, p, slideHandleRadiusPx / scale, rotateOffset: slideRotateOffsetPx / scale) != null) {
      return;
    }
    final hit = slide.hitTest(p.x, p.y, tolerance: 8 / scale);
    // A second tap on the selected element types on it, right on the slide.
    if (hit != null && hit == s.selectedId && s.selected!.hasText) {
      _notifier.startEditing(hit);
      return;
    }
    _notifier.select(hit);
  }

  void _onScaleStart(ScaleStartDetails d, SlidesEditorState s) {
    _endDrag(cancel: true);
    if (d.pointerCount >= 2) {
      _mode = _Mode.pinch;
      _gestureView = _current;
      _gestureFocal = d.localFocalPoint;
      return;
    }
    final down = _downLocal ?? d.localFocalPoint;
    _downLocal = null;
    _mode = _Mode.none;
    final sel = s.selected;
    final scale = _vp.scale;
    if (sel != null) {
      final p = _world(down);
      final handle = handleAt(sel, p, slideHandleRadiusPx / scale, rotateOffset: slideRotateOffsetPx / scale);
      if (handle != null) {
        _mode = handle == ResizeHandle.rotate ? _Mode.rotate : _Mode.resize;
        _handle = handle;
      } else if (sel.hitTest(p, 8 / scale)) {
        _mode = _Mode.move;
      }
      if (_mode != _Mode.none) {
        _id = sel.id;
        _base = s.slide.elements;
        _start = p;
        _notifier.beginGesture();
        return;
      }
    }
    if (_view.zoom > 1) {
      // Nothing to drag: move the zoomed view instead.
      _mode = _Mode.panView;
      _gestureView = _current;
      _gestureFocal = down;
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    switch (_mode) {
      case _Mode.pinch:
        final z = (_gestureView.zoom * d.scale).clamp(slideMinZoom, slideMaxZoom).toDouble();
        _setView(_gestureView.zoomedAt(
          _gestureFocal,
          z,
          _fit,
          shift: d.localFocalPoint - _gestureFocal,
        ));
      case _Mode.panView:
        _setView(SlideZoom(
          zoom: _gestureView.zoom,
          pan: _gestureView.pan + (d.localFocalPoint - _gestureFocal),
        ));
      case _Mode.move:
        final id = _id;
        if (id == null) return;
        final p = _world(d.localFocalPoint);
        final dx = p.x - _start.x;
        final dy = p.y - _start.y;
        _notifier.previewElements([
          for (final e in _base) e.id == id ? e.copyWith(x: e.x + dx, y: e.y + dy) : e,
        ]);
      case _Mode.resize:
        final id = _id;
        final handle = _handle;
        if (id == null || handle == null) return;
        final p = _world(d.localFocalPoint);
        // Free resize: width and height change independently.
        _notifier.previewElements([
          for (final e in _base) e.id == id ? resized(e, handle, p) : e,
        ]);
      case _Mode.rotate:
        final id = _id;
        if (id == null) return;
        final p = _world(d.localFocalPoint);
        _notifier.previewElements([
          for (final e in _base) e.id == id ? rotatedTo(e, p) : e,
        ]);
      case _Mode.none:
        break;
    }
  }

  void _endDrag({required bool cancel}) {
    final dragging = _mode == _Mode.move || _mode == _Mode.resize || _mode == _Mode.rotate;
    _mode = _Mode.none;
    if (!dragging) return;
    if (cancel) {
      _notifier.cancelGesture();
    } else {
      _notifier.commitGesture();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = slidesEditorProvider(widget.projectId);
    final s = ref.watch(provider).value;
    if (s == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = Size(constraints.maxWidth, constraints.maxHeight);
        _fit = SlideZoom.fitScale(_size);
        final view = _view.clamped(_size, _fit);
        final vp = view.viewport(_fit);
        final editing = s.editingId == null ? null : s.selected;
        return KeyboardDismissGuard(
          active: editing != null,
          // Closing the keyboard ends the edit and brings the options back.
          onDismissed: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: ClipRect(
            child: Stack(
              children: [
                _gestures(s, vp),
                if (editing != null)
                  InlineTextEditor(
                    key: ValueKey('slide-editor-${editing.id}'),
                    element: editing,
                    viewport: vp,
                    background: Color(s.slide.background),
                    onDone: _notifier.finishEditing,
                  )
                else ...[
                  _ZoomControls(
                    zoom: view.zoom,
                    canFit: view != SlideZoom.fit.clamped(_size, _fit),
                    onIn: () => _zoomBy(1.5),
                    onOut: () => _zoomBy(1 / 1.5),
                    onFit: () => _setView(SlideZoom.fit),
                  ),
                  if (_showZoom) _ZoomHint(zoom: view.zoom),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _gestures(SlidesEditorState s, CanvasViewport vp) => Listener(
        onPointerDown: (e) {
          if (_pointers == 0) _downLocal = e.localPosition;
          _pointers++;
        },
        onPointerUp: (_) => _pointers = math.max(0, _pointers - 1),
        onPointerCancel: (_) => _pointers = math.max(0, _pointers - 1),
        child: GestureDetector(
          key: const Key('slide-surface'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (d) => _onTap(d.localPosition, s),
          onScaleStart: (d) => _onScaleStart(d, s),
          onScaleUpdate: _onScaleUpdate,
          onScaleEnd: (_) => _endDrag(cancel: false),
          child: SlideView(
            pasteboard: Theme.of(context).colorScheme.surfaceContainerLow,
            slide: s.slide,
            images: widget.images,
            selectedId: s.selectedId,
            editingId: s.editingId,
            viewport: vp,
          ),
        ),
      );
}

/// Small zoom buttons in the bottom corner (no text, so they take little room).
class _ZoomControls extends StatelessWidget {
  const _ZoomControls({
    required this.zoom,
    required this.canFit,
    required this.onIn,
    required this.onOut,
    required this.onFit,
  });

  final double zoom;
  final bool canFit;
  final VoidCallback onIn;
  final VoidCallback onOut;
  final VoidCallback onFit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    Widget button(String key, String tip, IconData icon, VoidCallback? onTap) => IconButton(
          key: Key(key),
          tooltip: tip,
          iconSize: 20,
          visualDensity: VisualDensity.compact,
          icon: Icon(icon),
          onPressed: onTap,
        );
    return PositionedDirectional(
      end: 6,
      bottom: 6,
      child: Material(
        key: const Key('zoom-controls'),
        color: scheme.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(20),
        elevation: 1,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            button('zoom-out', l10n.slidesZoomOut, Icons.remove, zoom > slideMinZoom ? onOut : null),
            button('zoom-fit', l10n.slidesZoomFit, Icons.fit_screen, canFit ? onFit : null),
            button('zoom-in', l10n.slidesZoomIn, Icons.add, zoom < slideMaxZoom ? onIn : null),
          ],
        ),
      ),
    );
  }
}

/// Zoom percentage in the top corner, shown only while the zoom changes.
class _ZoomHint extends StatelessWidget {
  const _ZoomHint({required this.zoom});

  final double zoom;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PositionedDirectional(
      top: 8,
      start: 8,
      child: IgnorePointer(
        child: Container(
          key: const Key('zoom-hint'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: scheme.inverseSurface.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '${(zoom * 100).round()}%',
            style: TextStyle(color: scheme.onInverseSurface, fontSize: 13),
          ),
        ),
      ),
    );
  }
}
