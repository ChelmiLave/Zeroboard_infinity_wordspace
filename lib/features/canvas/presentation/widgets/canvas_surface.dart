import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/domain/note_preview.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_notifier.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_painter.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/inline_text_editor.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/keyboard_guard.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

enum _Mode { none, panZoom, move, resize, create, marquee }

/// Touch, mouse and stylus contact, also while the S Pen button is held (the
/// default filter would drop those pointers, as they report extra buttons).
bool _acceptButtons(int buttons) =>
    (buttons & (kPrimaryButton | kPrimaryStylusButton | kSecondaryStylusButton)) != 0;

/// Scale recognizer that can refuse a pointer before it joins the gesture;
/// used to ignore a resting palm while the stylus is writing.
class _PalmScaleRecognizer extends ScaleGestureRecognizer {
  _PalmScaleRecognizer({required this.reject})
      : super(
          dragStartBehavior: DragStartBehavior.down,
          allowedButtonsFilter: _acceptButtons,
        );

  final bool Function(PointerDownEvent event) reject;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      !reject(event) && super.isPointerAllowed(event);
}

/// Tap recognizer with the same palm rejection.
class _PalmTapRecognizer extends TapGestureRecognizer {
  _PalmTapRecognizer({required this.reject}) : super(allowedButtonsFilter: _acceptButtons);

  final bool Function(PointerDownEvent event) reject;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      !reject(event) && super.isPointerAllowed(event);
}

/// Touch surface: translates gestures into notifier intents. One finger acts
/// on objects (select/move/resize/draw) or pans empty space; two fingers always
/// pan and zoom, so navigating never edits by accident.
class CanvasSurface extends ConsumerStatefulWidget {
  /// Creates the surface for [projectId].
  const CanvasSurface({
    required this.projectId,
    super.key,
  });

  /// Project being edited.
  final String projectId;

  @override
  ConsumerState<CanvasSurface> createState() => _CanvasSurfaceState();
}

class _CanvasSurfaceState extends ConsumerState<CanvasSurface> {
  _Mode _mode = _Mode.none;
  ResizeHandle? _handle;
  double _lastScale = 1;
  String? _lastTapId;
  DateTime? _lastTapAt;
  Offset _lastTapPos = Offset.zero;

  /// Device and buttons of the pointer that started the current gesture.
  PointerDeviceKind _downKind = PointerDeviceKind.touch;
  int _downButtons = 0;

  /// Last time a stylus touched or hovered the surface.
  DateTime? _stylusActiveAt;

  /// A touch this soon after the pen was last seen is a resting palm.
  static const Duration _palmWindow = Duration(milliseconds: 900);

  /// Two taps on the same element this close in time and space edit its text.
  static const Duration _doubleTapWindow = Duration(milliseconds: 350);
  static const double _doubleTapSlop = 30;

  /// Touch target for handles, in screen pixels.
  static const double _handleRadiusPx = 30;

  /// Pointer that is drawing a freehand stroke right now (raw events, so the
  /// stroke starts at the very first contact), and every pointer that is down.
  int? _rawPointer;
  final Set<int> _pointers = {};

  /// Where the first finger of the current gesture touched down. The gesture
  /// arena only reports the start after the touch slop, so object hit tests
  /// use this point instead of the (already moved) focal point.
  Offset? _downLocal;

  /// Move gestures follow the finger from where it touched down: the total
  /// travel is applied, so the touch slop is not lost.
  Offset _moveFrom = Offset.zero;
  Offset _moveApplied = Offset.zero;

  /// Handle touch radius in screen pixels for [e]: smaller on small elements,
  /// so their body can still be grabbed to move them.
  double _handleRadiusFor(CanvasElement e, double scale) {
    if (e.isLine) return _handleRadiusPx;
    final shortSide = math.min(e.w.abs(), e.h.abs()) * scale;
    return (0.4 * shortSide).clamp(14, _handleRadiusPx).toDouble();
  }

  void _cancelRawStroke() {
    if (_rawPointer == null) return;
    _rawPointer = null;
    _notifier.cancelGesture();
  }

  /// Starts a freehand stroke on the first contact, before the gesture arena
  /// decides anything, so the beginning of the stroke is never lost.
  void _tryStartRawStroke(PointerDownEvent e) {
    final s = _state;
    if (s == null || _rawPointer != null) return;
    if (s.tool != CanvasTool.pen && s.tool != CanvasTool.arrow) return;
    if (_pointers.length > 1) return; // a second finger means navigating
    final stylus = _isStylus(e.kind);
    if (stylus && (e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton)) != 0) {
      return; // pen button held: the canvas moves instead
    }
    if (!stylus && s.stylusSeen && !s.fingerDraws) return; // a finger pans
    if (_rejectTouch(e)) return;
    final started = _notifier.beginStroke(
      _world(e.localPosition),
      arrow: s.tool == CanvasTool.arrow,
      stylus: stylus,
    );
    if (started) _rawPointer = e.pointer;
  }

  static bool _isStylus(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.stylus || kind == PointerDeviceKind.invertedStylus;

  void _markStylus() {
    _stylusActiveAt = DateTime.now();
    final s = _state;
    if (s != null && !s.stylusSeen) _notifier.stylusDetected();
  }

  /// Whether a finger is not allowed to draw or tap right now: the editor has
  /// seen a stylus, a freehand tool is active and the pen is writing or in range.
  bool _rejectTouch(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return false;
    final s = _state;
    if (s == null || !s.stylusSeen || s.fingerDraws) return false;
    if (s.tool != CanvasTool.pen && s.tool != CanvasTool.arrow) return false;
    final at = _stylusActiveAt;
    return at != null && DateTime.now().difference(at) < _palmWindow;
  }

  bool get _barrelButton =>
      (_downButtons & (kPrimaryStylusButton | kSecondaryStylusButton)) != 0;

  CanvasEditorNotifier get _notifier =>
      ref.read(canvasEditorProvider(widget.projectId).notifier);

  CanvasEditorState? get _state =>
      ref.read(canvasEditorProvider(widget.projectId)).value;

  Point2 _world(Offset local) {
    final vp = _state!.doc.viewport;
    return vp.toWorld(Point2(local.dx, local.dy));
  }

  void _onScaleStart(ScaleStartDetails d) {
    final s = _state;
    if (s == null) return;
    _lastScale = 1;
    _handle = null;
    if (_rawPointer != null && d.pointerCount < 2) {
      _mode = _Mode.none; // a raw pointer is drawing; nothing else to do
      return;
    }
    if (d.pointerCount >= 2) {
      _cancelRawStroke();
      _mode = _Mode.panZoom;
      return;
    }
    final down = _downLocal ?? d.localFocalPoint;
    final p = _world(down);
    final kind = shapeKindOf(s.tool);
    final stylus = _isStylus(_downKind);
    if (stylus && _barrelButton) {
      _mode = _Mode.panZoom; // pen button held: move the canvas, never draw
      return;
    }
    switch (s.tool) {
      case CanvasTool.select:
      case CanvasTool.multi:
        _startSelectGesture(s, p);
        _moveFrom = down;
        _moveApplied = Offset.zero;
      case CanvasTool.pen:
      case CanvasTool.arrow:
        // Strokes are drawn from raw pointer events (see _tryStartRawStroke);
        // reaching this point means the pointer navigates instead.
        _mode = _Mode.panZoom;
      case CanvasTool.text:
        _mode = _Mode.panZoom; // dragging pans, tapping places
      case CanvasTool.rectangle:
      case CanvasTool.roundedRect:
      case CanvasTool.ellipse:
      case CanvasTool.diamond:
      case CanvasTool.parallelogram:
      case CanvasTool.triangle:
      case CanvasTool.hexagon:
      case CanvasTool.line:
      case CanvasTool.lineArrow:
        _mode = kind != null &&
                _notifier.beginCreate(kind, p, arrowHead: s.tool == CanvasTool.lineArrow)
            ? _Mode.create
            : _Mode.panZoom;
    }
  }

  /// Select / multi-select. Order of intent: a resize handle; a drag that
  /// starts on something already selected moves the selection (even if other
  /// elements are in front of it); otherwise the multi tool drags a rectangle
  /// and the select tool pans. Nothing unselected is ever moved by a drag: tap
  /// first to select, then drag.
  void _startSelectGesture(CanvasEditorState s, Point2 p) {
    final multi = s.tool == CanvasTool.multi;
    final scale = s.doc.viewport.scale;
    final only = s.selected;
    ResizeHandle? handle;
    if (only != null) {
      handle = handleAt(only, p, _handleRadiusFor(only, scale) / scale);
    } else if (s.selectedIds.length > 1) {
      // Several elements (or a group): corner handles scale them together.
      final box = selectionBounds(s.doc.elements, s.selectedIds);
      if (box != null) {
        handle = selectionHandleAt(box.inflate(4 / scale), p, _handleRadiusPx / scale);
      }
    }
    if (handle != null) {
      _handle = handle;
      _mode = _Mode.resize;
      _notifier.beginGesture();
      return;
    }
    if (s.selection.any((e) => e.hitTest(p, 8 / scale))) {
      _mode = _Mode.move;
      _notifier.beginGesture();
      return;
    }
    if (multi) {
      _mode = _Mode.marquee;
      _notifier.beginMarquee(p, additive: true);
      return;
    }
    _mode = _Mode.panZoom;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final s = _state;
    if (s == null) return;
    if (d.pointerCount >= 2 && _mode != _Mode.panZoom) {
      // A second finger landed: abandon the object edit and navigate instead.
      _rawPointer = null;
      _notifier.cancelGesture();
      _mode = _Mode.panZoom;
      _lastScale = d.scale;
    }
    switch (_mode) {
      case _Mode.panZoom:
        _notifier.panBy(d.focalPointDelta.dx, d.focalPointDelta.dy);
        if (d.pointerCount >= 2 && _lastScale > 0) {
          final factor = d.scale / _lastScale;
          _notifier.zoomAt(Point2(d.localFocalPoint.dx, d.localFocalPoint.dy), factor);
          _lastScale = d.scale;
        }
      case _Mode.move:
        final scale = s.doc.viewport.scale;
        final total = d.localFocalPoint - _moveFrom;
        final step = total - _moveApplied;
        _moveApplied = total;
        _notifier.moveSelectedBy(step.dx / scale, step.dy / scale);
      case _Mode.resize:
        final h = _handle;
        if (h != null) {
          final at = _world(d.localFocalPoint);
          if (s.selectedIds.length > 1) {
            _notifier.resizeSelection(h, at);
          } else {
            _notifier.resizeSelected(h, at);
          }
        }
      case _Mode.create:
        _notifier.updateCreate(_world(d.localFocalPoint));
      case _Mode.marquee:
        _notifier.updateMarquee(_world(d.localFocalPoint));
      case _Mode.none:
        break;
    }
  }

  void _onScaleEnd(ScaleEndDetails d) {
    switch (_mode) {
      case _Mode.move:
      case _Mode.resize:
        _notifier.commitGesture();
      case _Mode.create:
        _notifier.commitCreate();
      case _Mode.marquee:
        _notifier.endMarquee();
      case _Mode.panZoom:
      case _Mode.none:
        break;
    }
    _mode = _Mode.none;
    _handle = null;
  }

  bool _isDoubleTap(String id, Offset position) {
    final now = DateTime.now();
    final at = _lastTapAt;
    final isDouble = _lastTapId == id &&
        at != null &&
        now.difference(at) < _doubleTapWindow &&
        (position - _lastTapPos).distance < _doubleTapSlop;
    _lastTapId = isDouble ? null : id;
    _lastTapAt = isDouble ? null : now;
    _lastTapPos = position;
    return isDouble;
  }

  void _onTapUp(TapUpDetails d) {
    final s = _state;
    if (s == null) return;
    final p = _world(d.localPosition);
    final hit = s.doc.hitTest(p, tolerance: 8 / s.doc.viewport.scale);
    switch (s.tool) {
      case CanvasTool.select:
        _notifier.select(hit);
        if (hit == null) {
          _lastTapId = null;
        } else if (_isDoubleTap(hit, d.localPosition)) {
          _notifier.startEditing(hit); // double tap: type right on the canvas
        }
      case CanvasTool.multi:
        if (hit != null) _notifier.toggleSelect(hit);
      case CanvasTool.pen:
      case CanvasTool.arrow:
        break; // strokes are drawn by dragging
      case CanvasTool.text:
        final target = hit == null ? null : s.doc.byId(hit);
        if (target != null && target.hasText) {
          _notifier.startEditing(target.id);
        } else {
          _notifier.placeAndEdit(ElementKind.text, p);
        }
      case CanvasTool.rectangle:
      case CanvasTool.roundedRect:
      case CanvasTool.ellipse:
      case CanvasTool.diamond:
      case CanvasTool.parallelogram:
      case CanvasTool.triangle:
      case CanvasTool.hexagon:
      case CanvasTool.line:
      case CanvasTool.lineArrow:
        final kind = shapeKindOf(s.tool);
        if (kind != null) {
          _notifier.place(kind, p, arrowHead: s.tool == CanvasTool.lineArrow);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(canvasEditorProvider(widget.projectId)).value;
    if (state == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final notes = ref.watch(notePreviewsProvider).value ?? const <String, NotePreview>{};
    final images = ref.watch(canvasImageCacheProvider(widget.projectId));
    final scene = CanvasScene(
      elements: state.doc.elements,
      viewport: state.doc.viewport,
      selectedIds: state.selectedIds,
      marquee: state.marquee,
      editingId: state.editingId,
      textDirection: Directionality.of(context),
      accent: Theme.of(context).colorScheme.primary,
      notes: notes,
      noteUnavailableLabel: l10n.noteUnavailable,
      imageUnavailableLabel: l10n.imageUnavailable,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Remembered so "Insert" can place things at the visible center.
        _notifier.setViewSize(constraints.maxWidth, constraints.maxHeight);
        final editing = state.editingId == null ? null : state.doc.byId(state.editingId);
        return KeyboardDismissGuard(
          active: editing != null,
          // Closing the keyboard ends the edit, which brings the style
          // options back.
          onDismissed: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Stack(
            children: [
              Positioned.fill(child: _gestures(scene, images)),
              if (editing != null)
                InlineTextEditor(
                  key: ValueKey('editor-${editing.id}'),
                  element: editing,
                  viewport: state.doc.viewport,
                  onDone: _notifier.finishEditing,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _gestures(CanvasScene scene, CanvasImageCache images) {
    return Listener(
      onPointerDown: (e) {
        _downKind = e.kind;
        _downButtons = e.buttons;
        if (_isStylus(e.kind)) _markStylus();
        if (_pointers.isEmpty) _downLocal = e.localPosition;
        _pointers.add(e.pointer);
        _tryStartRawStroke(e);
      },
      onPointerMove: (e) {
        if (_isStylus(e.kind)) _stylusActiveAt = DateTime.now();
        if (e.pointer == _rawPointer) _notifier.extendStroke(_world(e.localPosition));
      },
      onPointerUp: (e) {
        if (_isStylus(e.kind)) _stylusActiveAt = DateTime.now();
        _pointers.remove(e.pointer);
        if (e.pointer == _rawPointer) {
          _rawPointer = null;
          _notifier.commitStroke();
        }
      },
      onPointerCancel: (e) {
        _pointers.remove(e.pointer);
        if (e.pointer == _rawPointer) _cancelRawStroke();
      },
      onPointerHover: (e) {
        if (_isStylus(e.kind)) _markStylus();
      },
      child: RawGestureDetector(
        key: const Key('canvas-surface'),
        behavior: HitTestBehavior.opaque,
        gestures: {
          _PalmTapRecognizer: GestureRecognizerFactoryWithHandlers<_PalmTapRecognizer>(
            () => _PalmTapRecognizer(reject: _rejectTouch),
            (r) => r.onTapUp = _onTapUp,
          ),
          _PalmScaleRecognizer: GestureRecognizerFactoryWithHandlers<_PalmScaleRecognizer>(
            () => _PalmScaleRecognizer(reject: _rejectTouch),
            (r) => r
              ..onStart = _onScaleStart
              ..onUpdate = _onScaleUpdate
              ..onEnd = _onScaleEnd,
          ),
        },
        child: ClipRect(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: CanvasPainter(scene, images),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    );
  }
}
