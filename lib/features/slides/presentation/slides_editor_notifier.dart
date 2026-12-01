import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_format.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/domain/slide_templates.dart';
import 'package:zeroboard/features/slides/domain/slides_repository.dart';

/// Thrown (as the provider error) when the stored deck cannot be opened.
class SlidesLoadError implements Exception {
  /// Wraps the [failure] that prevented loading.
  const SlidesLoadError(this.failure);

  /// Why loading failed.
  final Failure failure;
}

/// Most undo steps kept.
const int slidesHistoryLimit = 100;

/// State of one open deck.
final class SlidesEditorState {
  /// Creates the state.
  const SlidesEditorState({
    required this.doc,
    required this.index,
    required this.status,
    this.selectedId,
    this.editingId,
    this.canUndo = false,
    this.canRedo = false,
  });

  /// The deck.
  final SlideDocument doc;

  /// Index of the slide being edited.
  final int index;

  /// Selected element of the current slide, if any.
  final String? selectedId;

  /// Element whose text is being typed right on the slide, if any.
  final String? editingId;

  /// Autosave state.
  final SaveStatus status;

  /// Whether [SlidesEditorNotifier.undo] does something.
  final bool canUndo;

  /// Whether [SlidesEditorNotifier.redo] does something.
  final bool canRedo;

  /// The slide being edited.
  Slide get slide => doc.slides[index];

  /// The selected element, or null.
  CanvasElement? get selected {
    final id = selectedId;
    if (id == null) return null;
    for (final e in slide.elements) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Returns a copy with replaced fields.
  SlidesEditorState copyWith({
    SlideDocument? doc,
    int? index,
    String? selectedId,
    String? editingId,
    bool clearSelection = false,
    bool clearEditing = false,
    SaveStatus? status,
    bool? canUndo,
    bool? canRedo,
  }) =>
      SlidesEditorState(
        doc: doc ?? this.doc,
        index: index ?? this.index,
        selectedId: clearSelection ? null : (selectedId ?? this.selectedId),
        // Clearing the selection (or changing slide) also ends any text edit.
        editingId: (clearSelection || clearEditing) ? null : (editingId ?? this.editingId),
        status: status ?? this.status,
        canUndo: canUndo ?? this.canUndo,
        canRedo: canRedo ?? this.canRedo,
      );
}

/// ViewModel of the Slides editor: owns the deck, undo/redo and autosave.
class SlidesEditorNotifier extends AsyncNotifier<SlidesEditorState> {
  /// Creates the notifier for [projectId].
  SlidesEditorNotifier(this.projectId);

  /// Project being edited.
  final String projectId;

  /// Autosave delay after the last edit.
  static const Duration debounce = Duration(milliseconds: 800);

  late SlidesRepository _repo;
  late SlideDocument _doc;
  final List<SlideDocument> _undo = [];
  final List<SlideDocument> _redo = [];
  SlideDocument? _gestureBase;
  Timer? _timer;
  Future<void> _queue = Future.value();
  bool _dirty = false;
  bool _closed = false;
  bool _disposed = false;

  @override
  Future<SlidesEditorState> build() async {
    _repo = ref.read(slidesRepositoryProvider);
    ref.onDispose(_onDispose);
    final result = await _repo.load(projectId);
    switch (result) {
      case Ok(:final value):
        _doc = value;
        return SlidesEditorState(doc: value, index: 0, status: SaveStatus.saved);
      case Err(:final failure):
        // Never save over content we could not read.
        _closed = true;
        throw SlidesLoadError(failure);
    }
  }

  SlidesEditorState? get _current => state.value;

  // ---- navigation & selection --------------------------------------------

  /// Shows slide [i] (clamped) and clears the selection.
  void goTo(int i) {
    final s = _current;
    if (s == null) return;
    final target = i.clamp(0, s.doc.slides.length - 1);
    _emit(s.copyWith(index: target, clearSelection: true));
  }

  /// Selects element [id] of the current slide, or clears with null.
  void select(String? id) {
    final s = _current;
    if (s == null || s.selectedId == id) return;
    _emit(id == null ? s.copyWith(clearSelection: true) : s.copyWith(selectedId: id));
  }

  // ---- inline text editing -------------------------------------------------

  /// Starts typing the text of element [id] directly on the slide. Does
  /// nothing for elements that cannot hold text.
  void startEditing(String id) {
    final s = _current;
    if (s == null) return;
    final e = s.slide.elements.where((x) => x.id == id).firstOrNull;
    if (e == null || !e.hasText) return;
    _emit(s.copyWith(selectedId: id, editingId: id));
  }

  /// Ends the text edit started by [startEditing], storing [text]. An empty
  /// free text is removed so the slide never keeps invisible boxes.
  void finishEditing(
    String text, [
    List<StyleRun>? runs,
    List<CanvasListStyle>? lines,
  ]) {
    final s = _current;
    final id = s?.editingId;
    if (s == null || id == null) return;
    final e = s.slide.elements.where((x) => x.id == id).firstOrNull;
    if (e == null) {
      _emit(s.copyWith(clearSelection: true));
    } else if (text.trim().isEmpty && e.kind == ElementKind.text) {
      deleteSelected();
    } else if (withEditedText(e, text, runs, lines) != e) {
      _editElement(id, (x) => withEditedText(x, text, runs, lines));
      final after = _current;
      if (after != null) _emit(after.copyWith(clearEditing: true));
    } else {
      _emit(s.copyWith(clearEditing: true));
    }
  }

  // ---- slides --------------------------------------------------------------

  /// Adds a blank slide after the current one. Returns false at the limit.
  bool addSlide() {
    final s = _current;
    if (s == null || s.doc.slides.length >= maxSlides) return false;
    final slide = Slide(id: ref.read(idGeneratorProvider).next());
    final slides = [...s.doc.slides]..insert(s.index + 1, slide);
    _commitDoc(s.doc.copyWith(slides: slides), index: s.index + 1);
    return true;
  }

  /// Adds a slide arranged as [layout] after the current one, with the current
  /// slide's background. Returns false at the limit.
  bool addSlideWithLayout(SlideLayout layout, SlideTexts texts, {int? accent}) {
    final s = _current;
    if (s == null || s.doc.slides.length >= maxSlides) return false;
    final ids = ref.read(idGeneratorProvider);
    final background = s.slide.background;
    final slide = Slide(
      id: ids.next(),
      background: background,
      elements: buildLayout(layout, texts, background, ids.next,
          accent: accent ?? 0xFF2F6FDE),
    );
    final slides = [...s.doc.slides]..insert(s.index + 1, slide);
    _commitDoc(s.doc.copyWith(slides: slides), index: s.index + 1);
    return true;
  }

  /// Restyles the whole deck with [theme] as one undo step.
  void applyTheme(SlideTheme theme) {
    final s = _current;
    if (s == null) return;
    _commitDoc(themedDeck(s.doc, theme));
  }

  /// Adds the image [assetId] (natural size [width] x [height]) centered and
  /// scaled to fit the slide. Returns its id, or null at the element limit.
  String? addImage(String assetId, double width, double height) {
    final s = _current;
    if (s == null || s.slide.elements.length >= maxSlideElements) return null;
    const maxW = 1100.0;
    const maxH = 700.0;
    final k = (width > 0 && height > 0)
        ? (maxW / width < maxH / height ? maxW / width : maxH / height)
        : 1.0;
    final w = width > 0 ? width * k : 600.0;
    final h = height > 0 ? height * k : 400.0;
    final id = ref.read(idGeneratorProvider).next();
    final e = CanvasElement(
      id: id,
      kind: ElementKind.image,
      x: (slideWidth - w) / 2,
      y: (slideHeight - h) / 2,
      w: w,
      h: h,
      assetId: assetId,
    );
    _replaceSlide(s, s.slide.copyWith(elements: [...s.slide.elements, e]), select: id);
    return id;
  }

  /// Duplicates the current slide right after it. Returns false at the limit.
  bool duplicateSlide() {
    final s = _current;
    if (s == null || s.doc.slides.length >= maxSlides) return false;
    final copy = slideDuplicated(s.slide, ref.read(idGeneratorProvider).next);
    final slides = [...s.doc.slides]..insert(s.index + 1, copy);
    _commitDoc(s.doc.copyWith(slides: slides), index: s.index + 1);
    return true;
  }

  /// Deletes the current slide (a deck always keeps at least one).
  bool deleteSlide() {
    final s = _current;
    if (s == null || s.doc.slides.length <= 1) return false;
    final slides = [...s.doc.slides]..removeAt(s.index);
    _commitDoc(
      s.doc.copyWith(slides: slides),
      index: s.index.clamp(0, slides.length - 1),
    );
    return true;
  }

  /// Moves the current slide by [delta] positions (negative = earlier).
  void moveSlide(int delta) {
    final s = _current;
    if (s == null) return;
    final to = (s.index + delta).clamp(0, s.doc.slides.length - 1);
    if (to == s.index) return;
    _commitDoc(
      s.doc.copyWith(slides: slidesMoved(s.doc.slides, s.index, to)),
      index: to,
    );
  }

  /// Sets the background of the current slide.
  void setBackground(int argb) {
    final s = _current;
    if (s == null || s.slide.background == argb) return;
    _replaceSlide(s, s.slide.copyWith(background: argb));
  }

  // ---- elements -------------------------------------------------------------

  /// Adds an element of [kind] centered on the slide and selects it. Returns
  /// its id, or null at the per-slide limit.
  String? addElement(ElementKind kind) {
    final s = _current;
    if (s == null || s.slide.elements.length >= maxSlideElements) return null;
    final id = ref.read(idGeneratorProvider).next();
    final e = _newElement(id, kind, s.slide.elements.length);
    _replaceSlide(s, s.slide.copyWith(elements: [...s.slide.elements, e]), select: id);
    if (kind == ElementKind.text) startEditing(id); // type right away, on the slide
    return id;
  }

  /// Replaces the text of element [id].
  void setText(String id, String text) =>
      _editElement(id, (e) => e.copyWith(text: text));

  /// Applies [change] (text format, list style...) to the selected element as
  /// one undo step.
  void updateSelected(CanvasElement Function(CanvasElement e) change) {
    final id = _current?.selectedId;
    if (id != null) _editElement(id, change);
  }

  /// Sets the fill of the selected element.
  void setFill(int argb) {
    final id = _current?.selectedId;
    if (id != null) _editElement(id, (e) => e.copyWith(fill: argb));
  }

  /// Sets the outline color of the selected element.
  void setStroke(int argb) {
    final id = _current?.selectedId;
    if (id != null) _editElement(id, (e) => e.copyWith(stroke: argb));
  }

  /// Sets the outline width (0: none) of the selected element.
  void setStrokeWidth(double width) {
    final id = _current?.selectedId;
    if (id != null) _editElement(id, (e) => e.copyWith(strokeWidth: width.clamp(0, 40).toDouble()));
  }

  /// Turns the selected element by [degrees] clockwise (when it can turn).
  void rotateSelected(double degrees) {
    final id = _current?.selectedId;
    if (id == null) return;
    _editElement(id, (e) {
      if (!e.canRotate) return e;
      final turned = (e.rotation + degrees) % 360;
      return e.copyWith(rotation: turned < 0 ? turned + 360 : turned);
    });
  }

  /// Sets the text color of the selected element.
  void setTextColor(int argb) {
    final id = _current?.selectedId;
    if (id != null) _editElement(id, (e) => e.copyWith(textColor: argb));
  }

  /// Changes the font size of the selected element by [delta] (6..400).
  void changeFontSize(double delta) {
    final id = _current?.selectedId;
    if (id == null) return;
    _editElement(
      id,
      (e) => e.copyWith(fontSize: (e.fontSize + delta).clamp(6, 400).toDouble()),
    );
  }

  /// Deletes the selected element.
  void deleteSelected() {
    final s = _current;
    final id = s?.selectedId;
    if (s == null || id == null) return;
    _replaceSlide(
      s,
      s.slide.copyWith(elements: [
        for (final e in s.slide.elements)
          if (e.id != id) e,
      ]),
      clearSelection: true,
    );
  }

  /// Brings the selected element in front of every other one.
  void bringToFront() => _reorder(ReorderMode.toFront);

  /// Sends the selected element behind every other one.
  void sendToBack() => _reorder(ReorderMode.toBack);

  void _reorder(ReorderMode mode) {
    final s = _current;
    final id = s?.selectedId;
    if (s == null || id == null) return;
    final next = reordered(s.slide.elements, {id}, mode);
    if (identical(next, s.slide.elements)) return;
    _replaceSlide(s, s.slide.copyWith(elements: next));
  }

  // ---- transient gestures (move / resize) ------------------------------------

  /// Starts a gesture; [previewElements] changes are one undo step.
  void beginGesture() {
    final s = _current;
    if (s == null) return;
    _gestureBase = s.doc;
  }

  /// Shows [elements] on the current slide without recording history.
  void previewElements(List<CanvasElement> elements) {
    final s = _current;
    if (s == null) return;
    final doc = _withSlide(s, s.slide.copyWith(elements: elements));
    _emit(s.copyWith(doc: doc));
  }

  /// Ends the gesture, recording one undo step when something changed.
  void commitGesture() {
    final s = _current;
    final base = _gestureBase;
    _gestureBase = null;
    if (s == null || base == null || identical(base, s.doc)) return;
    _pushUndo(base);
    _markDirty(s.copyWith(canUndo: true, canRedo: false));
  }

  /// Drops the gesture, restoring the deck as it was.
  void cancelGesture() {
    final s = _current;
    final base = _gestureBase;
    _gestureBase = null;
    if (s == null || base == null) return;
    _emit(s.copyWith(doc: base));
  }

  // ---- history ----------------------------------------------------------------

  /// Undoes the last committed edit.
  void undo() {
    final s = _current;
    if (s == null || _undo.isEmpty) return;
    _redo.add(s.doc);
    _restore(s, _undo.removeLast());
  }

  /// Redoes the last undone edit.
  void redo() {
    final s = _current;
    if (s == null || _redo.isEmpty) return;
    _undo.add(s.doc);
    _restore(s, _redo.removeLast());
  }

  void _restore(SlidesEditorState s, SlideDocument doc) {
    _markDirty(s.copyWith(
      doc: doc,
      index: s.index.clamp(0, doc.slides.length - 1),
      clearSelection: true,
      canUndo: _undo.isNotEmpty,
      canRedo: _redo.isNotEmpty,
    ));
  }

  // ---- helpers ------------------------------------------------------------------

  CanvasElement _newElement(String id, ElementKind kind, int count) {
    final offset = (count % 6) * 40.0;
    switch (kind) {
      case ElementKind.text:
        return CanvasElement(
          id: id,
          kind: kind,
          x: 360 + offset,
          y: 400 + offset,
          w: 1200,
          h: 200,
          text: '',
          fontSize: 96,
          textAlign: CanvasTextAlign.center,
        );
      default:
        return CanvasElement(
          id: id,
          kind: kind,
          x: 660 + offset,
          y: 340 + offset,
          w: 600,
          h: 400,
          fill: 0xFFDCE8FF,
          strokeWidth: 4,
          fontSize: 56,
          textAlign: CanvasTextAlign.center,
        );
    }
  }

  void _editElement(String id, CanvasElement Function(CanvasElement) change) {
    final s = _current;
    if (s == null) return;
    final list = [
      for (final e in s.slide.elements) e.id == id ? change(e) : e,
    ];
    _replaceSlide(s, s.slide.copyWith(elements: list));
  }

  SlideDocument _withSlide(SlidesEditorState s, Slide slide) => s.doc.copyWith(
        slides: [
          for (var i = 0; i < s.doc.slides.length; i++) i == s.index ? slide : s.doc.slides[i],
        ],
      );

  void _replaceSlide(
    SlidesEditorState s,
    Slide slide, {
    String? select,
    bool clearSelection = false,
  }) =>
      _commitDoc(
        _withSlide(s, slide),
        select: select,
        clearSelection: clearSelection,
      );

  void _commitDoc(
    SlideDocument doc, {
    int? index,
    String? select,
    bool clearSelection = false,
  }) {
    final s = _current;
    if (s == null) return;
    _pushUndo(s.doc);
    _markDirty(s.copyWith(
      doc: doc,
      index: index,
      selectedId: select,
      clearSelection: clearSelection || index != null,
      canUndo: true,
      canRedo: false,
    ));
  }

  void _pushUndo(SlideDocument doc) {
    _undo.add(doc);
    if (_undo.length > slidesHistoryLimit) _undo.removeAt(0);
    _redo.clear();
  }

  // ---- autosave -------------------------------------------------------------------

  /// Persists pending edits now (also used to retry after an error).
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    _queue = _queue.then((_) => _persist());
    return _queue;
  }

  void _markDirty(SlidesEditorState next) {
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

  void _emit(SlidesEditorState next) {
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
final slidesEditorProvider = AsyncNotifierProvider.autoDispose
    .family<SlidesEditorNotifier, SlidesEditorState, String>(
  SlidesEditorNotifier.new,
  // Unreadable content does not heal by itself: the screen offers a manual retry.
  retry: (_, _) => null,
);
