import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_range.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/domain/docs_repository.dart';

/// Thrown (as the provider error) when the stored document cannot be opened.
class DocsLoadError implements Exception {
  /// Wraps the [failure] that prevented loading.
  const DocsLoadError(this.failure);

  /// Why loading failed.
  final Failure failure;
}

/// Most undo steps kept.
const int docsHistoryLimit = 100;

/// Typing within this time of the last keystroke in the same block is one
/// undo step.
const Duration docsTypingWindow = Duration(seconds: 1);

/// Asks the block [blockId] to take the keyboard focus with the caret at
/// [offset]. [seq] makes each request unique so it is acted on once.
final class DocFocusRequest {
  /// Creates a request.
  const DocFocusRequest(this.blockId, this.offset, this.seq);

  /// Block that should get the focus.
  final String blockId;

  /// Caret position inside its text.
  final int offset;

  /// Distinguishes this request from earlier ones for the same block.
  final int seq;
}

/// State of one open document.
final class DocsEditorState {
  /// Creates the state.
  const DocsEditorState({
    required this.doc,
    required this.status,
    this.focusedId,
    this.focusRequest,
    this.canUndo = false,
    this.canRedo = false,
    this.range,
  });

  /// Text selected across paragraphs, or null when the user is not selecting.
  final DocRange? range;

  /// The document.
  final DocDocument doc;

  /// Autosave state.
  final SaveStatus status;

  /// Block the user is working in (text caret or selected image).
  final String? focusedId;

  /// Pending request to move the focus, if any.
  final DocFocusRequest? focusRequest;

  /// Whether undo does something.
  final bool canUndo;

  /// Whether redo does something.
  final bool canRedo;

  /// The focused block, or null.
  DocBlock? get focused {
    final id = focusedId;
    if (id == null) return null;
    for (final b in doc.blocks) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// Copy with replaced fields.
  DocsEditorState copyWith({
    DocDocument? doc,
    SaveStatus? status,
    String? focusedId,
    bool clearFocus = false,
    DocFocusRequest? focusRequest,
    bool clearRequest = false,
    bool? canUndo,
    bool? canRedo,
    DocRange? range,
    bool clearRange = false,
  }) =>
      DocsEditorState(
        doc: doc ?? this.doc,
        status: status ?? this.status,
        focusedId: clearFocus ? null : (focusedId ?? this.focusedId),
        focusRequest: clearRequest ? null : (focusRequest ?? this.focusRequest),
        canUndo: canUndo ?? this.canUndo,
        canRedo: canRedo ?? this.canRedo,
        range: clearRange ? null : (range ?? this.range),
      );
}

/// ViewModel of the Docs editor: owns the document, undo/redo and autosave.
class DocsEditorNotifier extends AsyncNotifier<DocsEditorState> {
  /// Creates the notifier for [projectId].
  DocsEditorNotifier(this.projectId);

  /// Project being edited.
  final String projectId;

  /// Autosave delay after the last edit.
  static const Duration debounce = Duration(milliseconds: 800);

  late DocsRepository _repo;
  late DocDocument _doc;
  final List<DocDocument> _undo = [];
  final List<DocDocument> _redo = [];
  String? _lastKey;
  DateTime? _lastAt;
  int _seq = 0;
  Timer? _timer;
  Future<void> _queue = Future.value();
  bool _dirty = false;
  bool _closed = false;
  bool _disposed = false;

  @override
  Future<DocsEditorState> build() async {
    _repo = ref.read(docsRepositoryProvider);
    ref.onDispose(_onDispose);
    final result = await _repo.load(projectId);
    switch (result) {
      case Ok(:final value):
        _doc = value;
        return DocsEditorState(doc: value, status: SaveStatus.saved);
      case Err(:final failure):
        // Never save over content we could not read.
        _closed = true;
        throw DocsLoadError(failure);
    }
  }

  DocsEditorState? get _current => state.value;

  // ---- focus -----------------------------------------------------------------

  /// Records that the user is working in block [id] (null: none).
  void focus(String? id) {
    final s = _current;
    if (s == null || (s.focusedId == id && s.range == null)) return;
    _emit(id == null
        ? s.copyWith(clearFocus: true, clearRange: true)
        : s.copyWith(focusedId: id, clearRange: true));
  }

  /// Moves the caret to the end of the last block (to a fresh paragraph when
  /// the last block is an image).
  void focusEnd() {
    final s = _current;
    if (s == null) return;
    final last = s.doc.blocks.last;
    if (!last.isText) {
      if (s.doc.blocks.length >= maxDocBlocks) return;
      final fresh = DocBlock(id: ref.read(idGeneratorProvider).next());
      _commit(
        s.doc.copyWith(blocks: [...s.doc.blocks, fresh]),
        request: _request(fresh.id, 0),
        clearRange: true,
      );
    } else {
      _emit(s.copyWith(focusRequest: _request(last.id, last.text.length), clearRange: true));
    }
  }

  /// Marks the focus request [seq] as handled so a block built later does not
  /// act on it again.
  void clearFocusRequest(int seq) {
    final s = _current;
    if (s == null || s.focusRequest?.seq != seq) return;
    _emit(s.copyWith(clearRequest: true));
  }

  DocFocusRequest _request(String id, int offset) => DocFocusRequest(id, offset, ++_seq);

  // ---- text ----------------------------------------------------------------------

  /// Stores the text and character styles of block [id]. Typing in the same
  /// block within [docsTypingWindow] is one undo step.
  void updateText(String id, String text, List<StyleRun> runs) {
    final s = _current;
    if (s == null) return;
    final i = s.doc.indexOf(id);
    if (i < 0) return;
    final old = s.doc.blocks[i];
    if (!old.isText || (old.text == text && _sameRuns(old.runs, runs))) return;
    _commit(_replace(s.doc, i, old.copyWith(text: text, runs: runs)), key: 'text:$id');
  }

  /// Splits block [id] at the line breaks of [text] (its new text, as typed or
  /// pasted) with the caret at [cursor]. Enter on an empty list item ends the
  /// list instead of adding another item.
  void splitAtNewlines(String id, String text, List<StyleRun> runs, int cursor) {
    final s = _current;
    if (s == null) return;
    final i = s.doc.indexOf(id);
    if (i < 0) return;
    final old = s.doc.blocks[i];
    if (!old.isText) return;
    if (old.text.isEmpty && old.list != CanvasListStyle.none && text.replaceAll('\n', '').isEmpty) {
      _commit(_replace(s.doc, i, old.copyWith(list: CanvasListStyle.none)), request: _request(id, 0));
      return;
    }
    final ids = ref.read(idGeneratorProvider);
    final room = maxDocBlocks - s.doc.blocks.length;
    final parts = splitAtBreaks(old, text, runs, cursor, ids.next);
    if (parts.blocks.length - 1 > room) {
      // No room for more blocks: keep the text on one line.
      updateText(id, text.replaceAll('\n', ' '), runs);
      return;
    }
    final blocks = [...s.doc.blocks]..replaceRange(i, i + 1, parts.blocks);
    final target = parts.blocks[parts.cursorBlock];
    _commit(s.doc.copyWith(blocks: blocks), request: _request(target.id, parts.cursorOffset));
  }

  /// Backspace at the start of block [id]: first drops its heading/quote or
  /// list marker, then joins it to the block before (or selects that block
  /// when it is an image).
  void mergeWithPrevious(String id) {
    final s = _current;
    if (s == null) return;
    final i = s.doc.indexOf(id);
    if (i < 0) return;
    final cur = s.doc.blocks[i];
    if (!cur.isText) return;
    if (cur.list != CanvasListStyle.none) {
      _commit(_replace(s.doc, i, cur.copyWith(list: CanvasListStyle.none)));
      return;
    }
    if (cur.kind != DocBlockKind.paragraph) {
      _commit(_replace(s.doc, i, cur.copyWith(kind: DocBlockKind.paragraph)));
      return;
    }
    if (i == 0) return;
    final prev = s.doc.blocks[i - 1];
    if (!prev.isText) {
      if (cur.text.isEmpty) {
        final blocks = [...s.doc.blocks]..removeAt(i);
        _commit(s.doc.copyWith(blocks: blocks), focusId: prev.id);
      } else {
        _emit(s.copyWith(focusedId: prev.id));
      }
      return;
    }
    final merged = mergeBlocks(prev, cur);
    final blocks = [...s.doc.blocks]
      ..removeAt(i)
      ..[i - 1] = merged;
    _commit(s.doc.copyWith(blocks: blocks), request: _request(prev.id, prev.text.length));
  }

  // ---- block format -----------------------------------------------------------------

  /// Makes block [id] a paragraph, heading or quote.
  void setKind(String id, DocBlockKind kind) => _editBlock(id, (b) => b.copyWith(kind: kind));

  /// Sets the alignment of block [id] (the placement of an image).
  void setAlign(String id, CanvasTextAlign align) => _editBlock(id, (b) => b.copyWith(align: align));

  /// Sets the list style of text block [id].
  void setList(String id, CanvasListStyle list) => _editBlock(id, (b) => b.copyWith(list: list));

  void _editBlock(String id, DocBlock Function(DocBlock) change) {
    final s = _current;
    if (s == null) return;
    final i = s.doc.indexOf(id);
    if (i < 0) return;
    final old = s.doc.blocks[i];
    final next = change(old);
    if (next == old || (!old.isText && next.kind != old.kind)) return;
    _commit(_replace(s.doc, i, next));
  }

  // ---- selection across paragraphs --------------------------------------------------

  /// Selects [range] (null ends the selection).
  void selectRange(DocRange? range) {
    final s = _current;
    if (s == null || s.range == range) return;
    _emit(range == null ? s.copyWith(clearRange: true) : s.copyWith(range: range));
  }

  /// Selects all the text of the document.
  void selectAll() => selectRange(allText(_current?.doc.blocks ?? const []));

  /// The text of the selection, one paragraph per line ('' with none).
  String selectedText() {
    final s = _current;
    final r = s?.range;
    return s == null || r == null ? '' : rangeText(s.doc.blocks, r);
  }

  /// Turns [attr] (bold, italic...) on for the selection, or off when the
  /// whole selection has it already.
  void rangeToggleAttr(TextAttr attr) {
    final s = _current;
    final r = s?.range;
    if (s == null || r == null) return;
    final on = !rangeAttrOn(s.doc.blocks, r, attr);
    _commit(s.doc.copyWith(blocks: rangeWithAttr(s.doc.blocks, r, attr, on: on)));
  }

  /// Steps the font size of the selected text one size up or down.
  void rangeStepSize({required bool bigger}) => _rangeStyle(
        (style, block) {
          final base = docBaseElement(block.kind).fontSize;
          final next = steppedDocSize(style.size ?? base, bigger: bigger);
          return style.withSize(next == base ? null : next);
        },
      );

  /// Colors the selected text (null: the default color).
  void rangeSetColor(int? argb) => _rangeStyle((style, _) => style.withColor(argb));

  /// Marks the selected text with a background color (null removes it).
  void rangeSetHighlight(int? argb) => _rangeStyle((style, _) => style.withHighlight(argb));

  void _rangeStyle(RunStyle Function(RunStyle style, DocBlock block) change) {
    final s = _current;
    final r = s?.range;
    if (s == null || r == null) return;
    final blocks = rangeMapStyles(s.doc.blocks, r, change);
    if (listEquals(blocks, s.doc.blocks)) return;
    _commit(s.doc.copyWith(blocks: blocks));
  }

  void _rangeMap(DocBlock Function(DocBlock) change) {
    final s = _current;
    final r = s?.range;
    if (s == null || r == null) return;
    final blocks = rangeMapBlocks(s.doc.blocks, r, change);
    if (listEquals(blocks, s.doc.blocks)) return;
    _commit(s.doc.copyWith(blocks: blocks));
  }

  /// Sets the alignment of every paragraph the selection touches.
  void rangeSetAlign(CanvasTextAlign align) => _rangeMap((b) => b.copyWith(align: align));

  /// Sets the list style of every paragraph the selection touches.
  void rangeSetList(CanvasListStyle list) => _rangeMap((b) => b.copyWith(list: list));

  /// Makes every paragraph the selection touches a paragraph, heading or quote.
  void rangeSetKind(DocBlockKind kind) => _rangeMap((b) => b.copyWith(kind: kind));

  /// Sets the line spacing of every paragraph the selection touches (null
  /// follows the document's).
  void rangeSetLineSpacing(double? spacing) => _rangeMap(
        (b) => spacing == null ? b.copyWith(clearLineSpacing: true) : b.copyWith(lineSpacing: spacing),
      );

  /// Deletes the selected text (joining what is before and after it) and puts
  /// the caret where it was.
  void deleteRange() {
    final s = _current;
    final r = s?.range;
    if (s == null || r == null) return;
    final cut = cutRange(s.doc.blocks, r);
    if (cut == null) return;
    _commit(
      s.doc.copyWith(blocks: cut.blocks),
      request: _request(cut.caretId, cut.caretOffset),
      clearRange: true,
    );
  }

  /// Replaces the selected text with [typed] (what was typed or pasted over
  /// it). Line breaks in [typed] start new paragraphs. One undo step.
  void replaceRange(String typed) {
    final s = _current;
    final r = s?.range;
    if (s == null || r == null) return;
    final cut = cutRange(s.doc.blocks, r);
    if (cut == null) return;
    final at = cut.blocks.indexWhere((b) => b.id == cut.caretId);
    if (at < 0) return;
    final block = cut.blocks[at];
    final text = block.text.substring(0, cut.caretOffset) + typed + block.text.substring(cut.caretOffset);
    final parts = splitAtBreaks(
      block,
      text,
      remapRuns(block.runs, block.text, text),
      cut.caretOffset + typed.length,
      ref.read(idGeneratorProvider).next,
    );
    final blocks = [...cut.blocks.sublist(0, at), ...parts.blocks, ...cut.blocks.sublist(at + 1)];
    if (blocks.length > maxDocBlocks) return;
    _commit(
      s.doc.copyWith(blocks: blocks),
      request: _request(parts.blocks[parts.cursorBlock].id, parts.cursorOffset),
      clearRange: true,
    );
  }

  /// Ends the selection and puts the caret in block [id] at [offset].
  void placeCaret(String id, int offset) {
    final s = _current;
    if (s == null) return;
    _emit(s.copyWith(clearRange: true, focusedId: id, focusRequest: _request(id, offset)));
  }

  // ---- images ---------------------------------------------------------------------------

  /// Adds the image [assetId] (width over height [aspect]) after the block in
  /// focus, followed by a paragraph to keep typing in. Returns its id, or
  /// null at the block limit.
  String? insertImage(String assetId, double aspect) => _insertObject(
        (id) => DocBlock(
          id: id,
          kind: DocBlockKind.image,
          assetId: assetId,
          aspect: aspect > 0.05 && aspect < 20 ? aspect : 1.5,
          fraction: 0.6,
          align: CanvasTextAlign.center,
        ),
      );

  /// Adds a page break after the block in focus (and a paragraph after it to
  /// type in). Returns its id, or null at the block limit.
  String? insertPageBreak() =>
      _insertObject((id) => DocBlock(id: id, kind: DocBlockKind.pageBreak));

  /// Adds a table of contents titled [title] after the block in focus.
  /// Returns its id, or null at the block limit.
  String? insertToc(String title) =>
      _insertObject((id) => DocBlock(id: id, kind: DocBlockKind.toc, text: title));

  String? _insertObject(DocBlock Function(String id) make) {
    final s = _current;
    if (s == null || s.doc.blocks.length + 2 > maxDocBlocks) return null;
    final ids = ref.read(idGeneratorProvider);
    final at = s.focusedId == null ? s.doc.blocks.length : s.doc.indexOf(s.focusedId!) + 1;
    final index = at < 0 ? s.doc.blocks.length : at;
    final object = make(ids.next());
    final blocks = [...s.doc.blocks];
    final needsTail = index >= blocks.length || !blocks[index].isText;
    final tail = needsTail ? DocBlock(id: ids.next()) : blocks[index];
    blocks.insert(index, object);
    if (needsTail) blocks.insert(index + 1, tail);
    _commit(s.doc.copyWith(blocks: blocks), request: _request(tail.id, 0));
    return object.id;
  }

  /// Sets the line spacing of block [id]; null follows the document's.
  void setLineSpacing(String id, double? spacing) => _editBlock(
        id,
        (b) => b.isText
            ? (spacing == null
                ? b.copyWith(clearLineSpacing: true)
                : b.copyWith(lineSpacing: spacing))
            : b,
      );

  /// Makes the text flow around image [id] (or not). A centred image cannot
  /// wrap, so turning wrapping on moves it to the start edge.
  void setImageWrap(String id, {required bool wrap}) => _editBlock(
        id,
        (b) => !b.isImage
            ? b
            : b.copyWith(
                wrap: wrap,
                align: wrap && b.align == CanvasTextAlign.center ? CanvasTextAlign.start : b.align,
              ),
      );

  /// Replaces the page layout, header, footer and page-number settings.
  void setSettings(DocSettings settings) {
    final s = _current;
    if (s == null || s.doc.settings == settings) return;
    _commit(s.doc.copyWith(settings: settings), key: 'settings');
  }

  /// Sets the share of the page width image [id] takes (clamped).
  void setImageFraction(String id, double fraction) => _editBlock(
        id,
        (b) => b.isImage
            ? b.copyWith(fraction: fraction.clamp(minImageFraction, maxImageFraction).toDouble())
            : b,
      );

  /// Removes block [id]; the document always keeps at least one block.
  void deleteBlock(String id) {
    final s = _current;
    if (s == null) return;
    final i = s.doc.indexOf(id);
    if (i < 0) return;
    final blocks = [...s.doc.blocks]..removeAt(i);
    if (blocks.isEmpty) blocks.add(DocBlock(id: ref.read(idGeneratorProvider).next()));
    final near = blocks[(i > 0 ? i - 1 : 0).clamp(0, blocks.length - 1)];
    _commit(
      s.doc.copyWith(blocks: blocks),
      request: _request(near.id, near.isText ? near.text.length : 0),
      focusId: near.id,
    );
  }

  // ---- history ----------------------------------------------------------------------------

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

  void _restore(DocsEditorState s, DocDocument doc) {
    _lastKey = null;
    final stillThere = s.focusedId != null && doc.indexOf(s.focusedId!) >= 0;
    _markDirty(s.copyWith(
      doc: doc,
      clearFocus: !stillThere,
      clearRange: true,
      canUndo: _undo.isNotEmpty,
      canRedo: _redo.isNotEmpty,
    ));
  }

  // ---- helpers ------------------------------------------------------------------------------

  DocDocument _replace(DocDocument doc, int i, DocBlock block) => doc.copyWith(
        blocks: [for (var k = 0; k < doc.blocks.length; k++) k == i ? block : doc.blocks[k]],
      );

  bool _sameRuns(List<StyleRun> a, List<StyleRun> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _commit(
    DocDocument doc, {
    String? key,
    DocFocusRequest? request,
    String? focusId,
    bool clearRange = false,
  }) {
    final s = _current;
    if (s == null) return;
    final now = ref.read(clockProvider).now();
    final joins = key != null &&
        key == _lastKey &&
        _lastAt != null &&
        now.difference(_lastAt!) < docsTypingWindow;
    if (!joins) _pushUndo(s.doc);
    _lastKey = key;
    _lastAt = now;
    _markDirty(s.copyWith(
      doc: doc,
      focusRequest: request,
      focusedId: focusId ?? request?.blockId,
      clearRange: clearRange,
      canUndo: true,
      canRedo: false,
    ));
  }

  void _pushUndo(DocDocument doc) {
    _undo.add(doc);
    if (_undo.length > docsHistoryLimit) _undo.removeAt(0);
    _redo.clear();
  }

  // ---- autosave -------------------------------------------------------------------------------

  /// Persists pending edits now (also used to retry after an error).
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    _queue = _queue.then((_) => _persist());
    return _queue;
  }

  void _markDirty(DocsEditorState next) {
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

  void _emit(DocsEditorState next) {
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
final docsEditorProvider = AsyncNotifierProvider.autoDispose
    .family<DocsEditorNotifier, DocsEditorState, String>(
  DocsEditorNotifier.new,
  // Unreadable content does not heal by itself: the screen offers a manual retry.
  retry: (_, _) => null,
);
