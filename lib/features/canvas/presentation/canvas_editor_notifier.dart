import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/clock.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_format.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_history.dart';
import 'package:zeroboard/features/canvas/domain/canvas_ops.dart';
import 'package:zeroboard/features/canvas/domain/canvas_repository.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/domain/canvas_stroke.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_clipboard.dart';

/// Active tool of the toolbar. `pen` draws freehand strokes, `arrow` draws a
/// freehand stroke ending in an arrow head (the free-form connector),
/// `lineArrow` a straight arrow, `multi` selects several elements. The rest
/// (`rectangle` ... `lineArrow`) are the entries of the shapes menu.
enum CanvasTool {
  select,
  text,
  pen,
  arrow,
  multi,
  rectangle,
  roundedRect,
  ellipse,
  diamond,
  parallelogram,
  triangle,
  hexagon,
  line,
  lineArrow,
}

/// Tools grouped under the shapes button, in menu order.
const List<CanvasTool> shapeTools = [
  CanvasTool.rectangle,
  CanvasTool.roundedRect,
  CanvasTool.ellipse,
  CanvasTool.diamond,
  CanvasTool.parallelogram,
  CanvasTool.triangle,
  CanvasTool.hexagon,
  CanvasTool.line,
  CanvasTool.lineArrow,
  CanvasTool.arrow,
];

/// Element kind a drag/tap with [tool] creates, or null if it is not a
/// shape tool (`arrow` is freehand and `pen`/`select`/... create no shape).
ElementKind? shapeKindOf(CanvasTool tool) => switch (tool) {
      CanvasTool.rectangle => ElementKind.rectangle,
      CanvasTool.roundedRect => ElementKind.roundedRect,
      CanvasTool.ellipse => ElementKind.ellipse,
      CanvasTool.diamond => ElementKind.diamond,
      CanvasTool.parallelogram => ElementKind.parallelogram,
      CanvasTool.triangle => ElementKind.triangle,
      CanvasTool.hexagon => ElementKind.hexagon,
      CanvasTool.line || CanvasTool.lineArrow => ElementKind.line,
      CanvasTool.select ||
      CanvasTool.text ||
      CanvasTool.pen ||
      CanvasTool.arrow ||
      CanvasTool.multi =>
        null,
    };

/// Thrown (as the provider error) when the stored content cannot be opened.
class CanvasLoadError implements Exception {
  /// Wraps the [failure] that prevented loading.
  const CanvasLoadError(this.failure);

  /// Why loading failed.
  final Failure failure;
}

/// State of one open canvas.
final class CanvasEditorState {
  /// Creates the state.
  const CanvasEditorState({
    required this.doc,
    required this.tool,
    required this.canUndo,
    required this.canRedo,
    required this.status,
    this.selectedIds = const {},
    this.marquee,
    this.editingId,
    this.lastShape = CanvasTool.rectangle,
    this.stylusSeen = false,
    this.fingerDraws = false,
  });

  /// Current document (including transient gesture changes).
  final CanvasDocument doc;

  /// Ids of the selected elements (a group is always selected whole).
  final Set<String> selectedIds;

  /// Selection rectangle being dragged (world), if any.
  final Rect2? marquee;

  /// Element whose text is being typed directly on the canvas, if any.
  final String? editingId;

  /// Last tool picked from the shapes menu (shown on the shapes button).
  final CanvasTool lastShape;

  /// Whether a stylus (S Pen...) touched or hovered this canvas. From then on
  /// freehand tools ignore resting palms and a finger pans instead of drawing.
  final bool stylusSeen;

  /// Lets a finger draw with the freehand tools even after a stylus was seen.
  final bool fingerDraws;

  /// Active tool.
  final CanvasTool tool;

  /// Whether undo is available.
  final bool canUndo;

  /// Whether redo is available.
  final bool canRedo;

  /// Autosave status.
  final SaveStatus status;

  /// The only selected element, or null when none or several are selected.
  String? get selectedId => selectedIds.length == 1 ? selectedIds.first : null;

  /// The only selected element, if it still exists.
  CanvasElement? get selected => doc.byId(selectedId);

  /// Selected elements, back to front.
  List<CanvasElement> get selection => [
        for (final e in doc.elements)
          if (selectedIds.contains(e.id)) e,
      ];

  /// Returns a modified copy.
  CanvasEditorState copyWith({
    CanvasDocument? doc,
    Set<String>? selectedIds,
    bool clearSelection = false,
    CanvasTool? tool,
    bool? canUndo,
    bool? canRedo,
    SaveStatus? status,
    Rect2? marquee,
    bool clearMarquee = false,
    String? editingId,
    bool clearEditing = false,
    CanvasTool? lastShape,
    bool? stylusSeen,
    bool? fingerDraws,
  }) =>
      CanvasEditorState(
        doc: doc ?? this.doc,
        selectedIds: clearSelection ? const {} : (selectedIds ?? this.selectedIds),
        tool: tool ?? this.tool,
        canUndo: canUndo ?? this.canUndo,
        canRedo: canRedo ?? this.canRedo,
        status: status ?? this.status,
        marquee: clearMarquee ? null : (marquee ?? this.marquee),
        editingId: clearEditing ? null : (editingId ?? this.editingId),
        lastShape: lastShape ?? this.lastShape,
        stylusSeen: stylusSeen ?? this.stylusSeen,
        fingerDraws: fingerDraws ?? this.fingerDraws,
      );
}

/// Owns one canvas: edits, gestures, undo/redo and debounced autosave.
///
/// Gestures change the document transiently (no history, no save) between
/// [beginGesture] and [commitGesture]; one commit = one undo step.
class CanvasEditorNotifier extends AsyncNotifier<CanvasEditorState> {
  /// Creates the notifier for [projectId].
  CanvasEditorNotifier(this.projectId);

  /// Identity from the route path.
  final String projectId;

  /// Quiet period after the last committed edit before saving.
  static const debounce = Duration(milliseconds: 800);

  late CanvasRepository _repo;
  late IdGenerator _ids;
  CanvasDocument _doc = const CanvasDocument();
  CanvasHistory _history = const CanvasHistory();
  List<CanvasElement>? _gestureBase;
  bool _gestureChanged = false;
  Point2? _createStart;
  String? _createId;
  ElementKind? _createKind;
  bool _createArrow = false;
  bool _textPlacement = false;
  String? _strokeId;
  bool _strokeArrow = false;
  bool _strokeStylus = false;
  final List<Point2> _strokePoints = [];
  Point2? _marqueeStart;
  Set<String> _marqueeBase = const {};
  double _viewWidth = 0;
  double _viewHeight = 0;
  bool _dirty = false;
  bool _closed = false;
  bool _disposed = false;
  Timer? _timer;
  Future<void> _queue = Future<void>.value();

  @override
  Future<CanvasEditorState> build() async {
    _repo = ref.read(canvasRepositoryProvider);
    _ids = ref.read(idGeneratorProvider);
    ref.onDispose(_onDispose);
    final result = await _repo.load(projectId);
    switch (result) {
      case Ok(:final value):
        _doc = value;
        return CanvasEditorState(
          doc: value,
          tool: CanvasTool.select,
          canUndo: false,
          canRedo: false,
          status: SaveStatus.saved,
        );
      case Err(:final failure):
        // Never save over content we could not read.
        _closed = true;
        throw CanvasLoadError(failure);
    }
  }

  // ---- tools & selection -------------------------------------------------

  /// Picks the active tool.
  void setTool(CanvasTool tool) {
    final s = _current;
    if (s == null) return;
    _emit(s.copyWith(
      tool: tool,
      lastShape: shapeTools.contains(tool) ? tool : null,
    ));
  }

  /// Records that a stylus is in use on this canvas (idempotent).
  void stylusDetected() {
    final s = _current;
    if (s == null || s.stylusSeen) return;
    _emit(s.copyWith(stylusSeen: true));
  }

  /// Lets a finger draw with the freehand tools (see [CanvasEditorState.fingerDraws]).
  void setFingerDraws({required bool value}) {
    final s = _current;
    if (s == null || s.fingerDraws == value) return;
    _emit(s.copyWith(fingerDraws: value));
  }

  /// Selects [id] and the rest of its group (null clears the selection).
  void select(String? id) {
    final s = _current;
    if (s == null) return;
    _emit(id == null
        ? s.copyWith(clearSelection: true)
        : s.copyWith(selectedIds: expandToGroups(s.doc.elements, {id})));
  }

  /// Adds [id] (and its group) to the selection, or removes it if selected.
  void toggleSelect(String id) {
    final s = _current;
    if (s == null) return;
    final members = expandToGroups(s.doc.elements, {id});
    final next = s.selectedIds.contains(id)
        ? s.selectedIds.difference(members)
        : {...s.selectedIds, ...members};
    _emit(s.copyWith(selectedIds: next));
  }

  /// Selects every element.
  void selectAll() {
    final s = _current;
    if (s == null) return;
    _emit(s.copyWith(selectedIds: {for (final e in s.doc.elements) e.id}));
  }

  // ---- viewport (does not mark the document dirty) ------------------------

  /// Remembers the size of the drawing area (not part of the state).
  void setViewSize(double width, double height) {
    _viewWidth = width;
    _viewHeight = height;
  }

  /// Size of the drawing area as last reported by the surface.
  ({double width, double height}) get viewSize => (width: _viewWidth, height: _viewHeight);

  /// World point at the center of the visible area.
  Point2 viewCenterWorld() {
    final s = _current;
    if (s == null) return const Point2(0, 0);
    return s.doc.viewport.toWorld(Point2(_viewWidth / 2, _viewHeight / 2));
  }

  /// Pans by a screen-space delta.
  void panBy(double dx, double dy) {
    final s = _current;
    if (s == null) return;
    _emit(s.copyWith(doc: s.doc.copyWith(viewport: s.doc.viewport.panned(dx, dy))));
  }

  /// Zooms by [factor] around the screen point [focal].
  void zoomAt(Point2 focal, double factor) {
    final s = _current;
    if (s == null) return;
    _emit(s.copyWith(
      doc: s.doc.copyWith(viewport: s.doc.viewport.zoomedAt(focal, factor)),
    ));
  }

  /// Returns to 100% zoom at the origin.
  void resetView() {
    final s = _current;
    if (s == null) return;
    _emit(s.copyWith(doc: s.doc.copyWith(viewport: const CanvasViewport())));
  }

  // ---- committed edits ----------------------------------------------------

  /// Places a default-size element centered on [center]. Returns its id, or
  /// null when the element limit was reached.
  String? place(
    ElementKind kind,
    Point2 center, {
    String text = '',
    String? assetId,
    String? noteId,
    double? width,
    double? height,
    bool arrowHead = false,
  }) {
    final s = _current;
    if (s == null || s.doc.elements.length >= maxCanvasElements) return null;
    final hasText = kind == ElementKind.text || kind == ElementKind.sticky;
    var element = defaultElement(kind, _ids.next(), center).copyWith(
      text: hasText ? text : null,
      assetId: assetId,
      noteId: noteId,
      arrowHead: arrowHead ? true : null,
    );
    if (width != null && height != null) {
      element = element.copyWith(
        x: center.x - width / 2,
        y: center.y - height / 2,
        w: width,
        h: height,
      );
    }
    _commit([...s.doc.elements, element], select: {element.id}, tool: CanvasTool.select);
    return element.id;
  }

  /// Applies [change] to every selected element as one undo step.
  void updateSelected(CanvasElement Function(CanvasElement e) change) {
    final s = _current;
    if (s == null || s.selectedIds.isEmpty) return;
    _commit([
      for (final e in s.doc.elements) s.selectedIds.contains(e.id) ? change(e) : e,
    ]);
  }

  /// Deletes the selected elements.
  void deleteSelected() {
    final s = _current;
    if (s == null || s.selectedIds.isEmpty) return;
    _commit(
      [for (final e in s.doc.elements) if (!s.selectedIds.contains(e.id)) e],
      clearSelection: true,
    );
  }

  /// Duplicates the selected elements, offset a little, and selects the
  /// copies. Returns false when the element limit would be exceeded.
  bool duplicateSelected() {
    final s = _current;
    if (s == null || s.selectedIds.isEmpty) return true;
    if (s.doc.elements.length + s.selectedIds.length > maxCanvasElements) return false;
    final r = duplicated(s.doc.elements, s.selectedIds, _ids.next);
    _commit(r.all, select: r.newIds);
    return true;
  }

  /// Moves the selection to the top of the stack.
  void bringToFront() => reorderSelected(ReorderMode.toFront);

  /// Moves the selection to the bottom of the stack.
  void sendToBack() => reorderSelected(ReorderMode.toBack);

  /// Moves the selection one step up or down, or to an end of the stack.
  void reorderSelected(ReorderMode mode) {
    final s = _current;
    if (s == null || s.selectedIds.isEmpty) return;
    _commit(reordered(s.doc.elements, s.selectedIds, mode));
  }

  /// Groups the selected elements (two or more) into one.
  void groupSelected() {
    final s = _current;
    if (s == null || s.selectedIds.length < 2) return;
    _commit(grouped(s.doc.elements, s.selectedIds, _ids.next()));
  }

  /// Dissolves the groups of the selected elements.
  void ungroupSelected() {
    final s = _current;
    if (s == null || s.selectedIds.isEmpty) return;
    _commit(ungrouped(s.doc.elements, s.selectedIds));
  }

  /// Copies the selected elements to the clipboard.
  void copySelected() {
    final s = _current;
    if (s == null || s.selectedIds.isEmpty) return;
    ref.read(canvasClipboardProvider.notifier).copy(s.selection);
  }

  /// Pastes the clipboard (offset a little more each time) and selects the
  /// copies. Returns false when the element limit would be exceeded.
  bool pasteClipboard() {
    final s = _current;
    final clip = ref.read(canvasClipboardProvider);
    if (s == null || clip.isEmpty) return true;
    if (s.doc.elements.length + clip.elements.length > maxCanvasElements) return false;
    final step = 24.0 * (clip.pastes + 1);
    final copies = pastedCopies(clip.elements, _ids.next, dx: step, dy: step);
    ref.read(canvasClipboardProvider.notifier).markPasted();
    _commit([...s.doc.elements, ...copies], select: {for (final c in copies) c.id});
    return true;
  }

  // ---- text typed on the canvas ------------------------------------------

  /// Places an empty text box or sticky note at [center] and starts typing in
  /// it. Nothing is stored (nor an undo step recorded) unless text is typed.
  /// Returns null at the element limit.
  String? placeAndEdit(ElementKind kind, Point2 center) {
    final s = _current;
    if (s == null || s.doc.elements.length >= maxCanvasElements) return null;
    beginGesture();
    final element = defaultElement(kind, _ids.next(), center);
    _gestureChanged = true;
    _textPlacement = true;
    _emit(s.copyWith(
      doc: s.doc.copyWith(elements: [...s.doc.elements, element]),
      selectedIds: {element.id},
      editingId: element.id,
      tool: CanvasTool.select,
    ));
    return element.id;
  }

  /// Starts typing in the text of element [id] (ignored if it has no text).
  void startEditing(String id) {
    final s = _current;
    final e = s?.doc.byId(id);
    if (s == null || e == null || !e.hasText) return;
    _emit(s.copyWith(selectedIds: {id}, editingId: id));
  }

  /// Ends typing and stores [text] as one undo step. A blank text box that was
  /// just placed is discarded.
  void finishEditing(
    String text, [
    List<StyleRun>? runs,
    List<CanvasListStyle>? lines,
  ]) {
    final s = _current;
    final id = s?.editingId;
    if (s == null || id == null) return;
    if (_textPlacement) {
      _textPlacement = false;
      if (text.trim().isEmpty) {
        cancelGesture();
      } else {
        _emit(s.copyWith(doc: s.doc.copyWith(elements: _withText(s, id, text, runs, lines))));
        commitGesture();
      }
    } else {
      final e = s.doc.byId(id);
      if (e != null && withEditedText(e, text, runs, lines) != e) {
        _commit(_withText(s, id, text, runs, lines));
      }
    }
    final after = _current;
    if (after != null) _emit(after.copyWith(clearEditing: true));
  }

  List<CanvasElement> _withText(
    CanvasEditorState s,
    String id,
    String text,
    List<StyleRun>? runs,
    List<CanvasListStyle>? lines,
  ) =>
      [
        for (final e in s.doc.elements)
          e.id == id ? withEditedText(e, text, runs, lines) : e,
      ];

  // ---- gestures -----------------------------------------------------------

  /// Starts a transient edit; pair with [commitGesture] or [cancelGesture].
  void beginGesture() {
    final s = _current;
    if (s == null) return;
    _gestureBase = s.doc.elements;
    _gestureChanged = false;
  }

  /// Moves every selected element by a world-space delta (transient).
  void moveSelectedBy(double dx, double dy) =>
      _transformSelected((e) => moved(e, dx, dy));

  /// Resizes the only selected element by dragging [handle] to [p]
  /// (transient). Ignored when several elements are selected.
  void resizeSelected(ResizeHandle handle, Point2 p) {
    if (_current?.selectedId == null) return;
    _transformSelected((e) => resized(e, handle, p));
  }

  /// Scales a multi-selection (or a group) by dragging a corner [handle] of
  /// its bounding box to [p] (transient). Proportional, anchored on the
  /// opposite corner; computed from the state before the gesture began.
  void resizeSelection(ResizeHandle handle, Point2 p) {
    final s = _current;
    final base = _gestureBase;
    if (s == null || base == null || s.selectedIds.length < 2) return;
    final box = selectionBounds(base, s.selectedIds);
    if (box == null) return;
    _gestureChanged = true;
    _emit(s.copyWith(
      doc: s.doc.copyWith(
        elements: scaledSelection(base, s.selectedIds, box, handle, p),
      ),
    ));
  }

  void _transformSelected(CanvasElement Function(CanvasElement e) f) {
    final s = _current;
    if (s == null || s.selectedIds.isEmpty || _gestureBase == null) return;
    _gestureChanged = true;
    _emit(s.copyWith(
      doc: s.doc.copyWith(elements: [
        for (final e in s.doc.elements) s.selectedIds.contains(e.id) ? f(e) : e,
      ]),
    ));
  }

  /// Starts drawing a shape/line at [start]. Returns false at the limit.
  bool beginCreate(ElementKind kind, Point2 start, {bool arrowHead = false}) {
    final s = _current;
    if (s == null || s.doc.elements.length >= maxCanvasElements) return false;
    beginGesture();
    _createArrow = arrowHead;
    _createKind = kind;
    _createStart = start;
    _createId = _ids.next();
    _gestureChanged = true;
    _emit(s.copyWith(
      doc: s.doc.copyWith(elements: [
        ...s.doc.elements,
        elementFromDrag(kind, _createId!, start, start).copyWith(arrowHead: arrowHead ? true : null),
      ]),
      selectedIds: {_createId!},
    ));
    return true;
  }

  /// Updates the element being drawn to end at [p].
  void updateCreate(Point2 p) {
    final s = _current;
    final id = _createId;
    final start = _createStart;
    final kind = _createKind;
    if (s == null || id == null || start == null || kind == null) return;
    final drawn = elementFromDrag(kind, id, start, p)
        .copyWith(arrowHead: _createArrow ? true : null);
    _emit(s.copyWith(
      doc: s.doc.copyWith(elements: [
        for (final e in s.doc.elements) e.id == id ? drawn : e,
      ]),
    ));
  }

  /// Finishes drawing; an accidental tiny drag is discarded.
  void commitCreate() {
    final s = _current;
    final id = _createId;
    _createId = null;
    _createStart = null;
    _createKind = null;
    if (s == null || id == null) return;
    final drawn = s.doc.byId(id);
    if (drawn == null || isNegligible(drawn)) {
      cancelGesture();
      return;
    }
    commitGesture();
    final after = _current;
    if (after != null) _emit(after.copyWith(tool: CanvasTool.select));
  }

  /// Starts a freehand stroke at [start]; [arrow] ends it with an arrow head.
  /// Returns false at the element limit.
  bool beginStroke(Point2 start, {required bool arrow, bool stylus = false}) {
    final s = _current;
    if (s == null || s.doc.elements.length >= maxCanvasElements) return false;
    beginGesture();
    _strokeId = _ids.next();
    _strokeArrow = arrow;
    _strokeStylus = stylus;
    _strokePoints
      ..clear()
      ..add(start);
    _gestureChanged = true;
    _emit(s.copyWith(
      doc: s.doc.copyWith(elements: [...s.doc.elements, _strokeElement(_strokePoints)]),
      clearSelection: true,
    ));
    return true;
  }

  /// Adds [p] to the stroke being drawn (tiny steps are skipped).
  void extendStroke(Point2 p) {
    final s = _current;
    if (s == null || _strokeId == null || _strokePoints.isEmpty) return;
    if (_strokePoints.length >= maxStrokePoints) {
      _compactStroke(s.doc.viewport.scale);
      if (_strokePoints.length >= maxStrokePoints) return;
    }
    final step = strokeStepFor(stylus: _strokeStylus, scale: s.doc.viewport.scale);
    if (distanceBetween(_strokePoints.last, p) < step) return;
    _strokePoints.add(p);
    _replaceStroke(s, _strokePoints);
  }

  /// Finishes the stroke: simplified and stored as one undo step. An
  /// accidental touch is discarded.
  void commitStroke() {
    final s = _current;
    final id = _strokeId;
    if (s == null || id == null) return;
    if (_strokeStylus && _strokePoints.length == 1) {
      // A tap with the pen is a dot (a period, an i-dot), not an accident.
      final p = _strokePoints.first;
      _strokePoints.add(Point2(p.x + 0.5, p.y));
    } else if (isStrokeNegligible(_strokePoints)) {
      cancelGesture();
      return;
    }
    final simple = simplifyStroke(
      _strokePoints,
      strokeToleranceFor(stylus: _strokeStylus, scale: s.doc.viewport.scale),
    );
    _replaceStroke(s, simple);
    _strokeId = null;
    _strokePoints.clear();
    commitGesture();
  }

  /// Frees room in a very long stroke by simplifying it a little more each
  /// round, so writing never stops halfway.
  void _compactStroke(double scale) {
    var epsilon = strokeToleranceFor(stylus: _strokeStylus, scale: scale);
    var simple = _strokePoints;
    while (simple.length > maxStrokePoints * 0.8 && epsilon < 50) {
      epsilon *= 2;
      simple = simplifyStroke(_strokePoints, epsilon);
    }
    if (!identical(simple, _strokePoints)) {
      final copy = List<Point2>.of(simple);
      _strokePoints
        ..clear()
        ..addAll(copy);
    }
  }

  CanvasElement _strokeElement(List<Point2> points) => strokeElement(
        id: _strokeId!,
        points: points,
        arrowHead: _strokeArrow,
      );

  void _replaceStroke(CanvasEditorState s, List<Point2> points) {
    final drawn = _strokeElement(points);
    _emit(s.copyWith(
      doc: s.doc.copyWith(elements: [
        for (final e in s.doc.elements) e.id == drawn.id ? drawn : e,
      ]),
    ));
  }

  /// Starts a selection rectangle at [start]; [additive] keeps the current
  /// selection and adds to it.
  void beginMarquee(Point2 start, {required bool additive}) {
    final s = _current;
    if (s == null) return;
    _marqueeStart = start;
    _marqueeBase = additive ? s.selectedIds : const {};
    _emit(s.copyWith(
      marquee: Rect2(start.x, start.y, start.x, start.y),
      selectedIds: _marqueeBase,
    ));
  }

  /// Grows the selection rectangle to [p] and selects what it touches.
  void updateMarquee(Point2 p) {
    final s = _current;
    final a = _marqueeStart;
    if (s == null || a == null) return;
    final area = Rect2(
      math.min(a.x, p.x),
      math.min(a.y, p.y),
      math.max(a.x, p.x),
      math.max(a.y, p.y),
    );
    final hit = idsInRect(s.doc.elements, area);
    _emit(s.copyWith(
      marquee: area,
      selectedIds: expandToGroups(s.doc.elements, {..._marqueeBase, ...hit}),
    ));
  }

  /// Ends the selection rectangle, keeping the selection it made.
  void endMarquee() {
    final s = _current;
    _marqueeStart = null;
    _marqueeBase = const {};
    if (s == null || s.marquee == null) return;
    _emit(s.copyWith(clearMarquee: true));
  }

  /// Ends a transient edit, recording one undo step if anything changed.
  void commitGesture() {
    final base = _gestureBase;
    _gestureBase = null;
    final s = _current;
    if (base == null || s == null || !_gestureChanged) return;
    _gestureChanged = false;
    _history = _history.push(base);
    _markDirty(s.copyWith(canUndo: true, canRedo: false));
  }

  /// Reverts a transient edit.
  void cancelGesture() {
    final base = _gestureBase;
    _gestureBase = null;
    _gestureChanged = false;
    _createId = null;
    _createStart = null;
    _createKind = null;
    _strokeId = null;
    _strokePoints.clear();
    _marqueeStart = null;
    _textPlacement = false;
    final s = _current;
    if (s == null) return;
    if (base == null) {
      if (s.marquee != null) _emit(s.copyWith(clearMarquee: true));
      return;
    }
    final ids = {for (final e in base) e.id};
    _emit(s.copyWith(
      doc: s.doc.copyWith(elements: base),
      selectedIds: s.selectedIds.where(ids.contains).toSet(),
      clearMarquee: true,
    ));
  }

  // ---- history ------------------------------------------------------------

  /// Undoes the last committed edit.
  void undo() {
    final s = _current;
    final r = s == null ? null : _history.undo(s.doc.elements);
    if (s == null || r == null) return;
    _history = r.history;
    _applyHistory(s, r.elements);
  }

  /// Redoes the last undone edit.
  void redo() {
    final s = _current;
    final r = s == null ? null : _history.redo(s.doc.elements);
    if (s == null || r == null) return;
    _history = r.history;
    _applyHistory(s, r.elements);
  }

  void _applyHistory(CanvasEditorState s, List<CanvasElement> elements) {
    final ids = {for (final e in elements) e.id};
    _markDirty(s.copyWith(
      doc: s.doc.copyWith(elements: elements),
      selectedIds: s.selectedIds.where(ids.contains).toSet(),
      canUndo: _history.canUndo,
      canRedo: _history.canRedo,
    ));
  }

  // ---- autosave -----------------------------------------------------------

  /// Persists pending edits now (also used to retry after an error).
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    _queue = _queue.then((_) => _persist());
    return _queue;
  }

  void _commit(
    List<CanvasElement> elements, {
    Set<String>? select,
    bool clearSelection = false,
    CanvasTool? tool,
  }) {
    final s = _current;
    if (s == null || identical(elements, s.doc.elements)) return;
    _history = _history.push(s.doc.elements);
    _markDirty(s.copyWith(
      doc: s.doc.copyWith(elements: elements),
      selectedIds: select,
      clearSelection: clearSelection,
      tool: tool,
      canUndo: true,
      canRedo: false,
    ));
  }

  void _markDirty(CanvasEditorState next) {
    _dirty = true;
    _emit(next.copyWith(status: SaveStatus.dirty));
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(flush()));
  }

  Future<void> _persist() async {
    if (!_dirty || _closed) return;
    final doc = _doc;
    _dirty = false;
    _setStatus(SaveStatus.saving);
    final result = await _repo.save(projectId, doc);
    switch (result) {
      case Ok():
        _setStatus(_dirty ? SaveStatus.dirty : SaveStatus.saved);
      case Err():
        _dirty = true;
        _setStatus(SaveStatus.error);
    }
  }

  CanvasEditorState? get _current => state.value;

  void _emit(CanvasEditorState next) {
    if (_disposed) return;
    _doc = next.doc;
    state = AsyncData(next);
  }

  void _setStatus(SaveStatus status) {
    final s = state.value;
    if (_disposed || s == null) return;
    state = AsyncData(s.copyWith(status: status));
  }

  void _onDispose() {
    _disposed = true;
    _timer?.cancel();
    if (!_closed && _dirty) {
      unawaited(_queue.then((_) => _repo.save(projectId, _doc)));
    }
  }
}

/// Editor provider, keyed by project id.
final canvasEditorProvider = AsyncNotifierProvider.autoDispose
    .family<CanvasEditorNotifier, CanvasEditorState, String>(
  CanvasEditorNotifier.new,
  // Unreadable content does not heal by itself: the screen offers a manual retry.
  retry: (_, _) => null,
);
