import 'dart:async';

import 'package:flutter/material.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_format.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_text_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';

/// Text controller of one text block of a document.
///
/// Its text always starts with an invisible [sentinel] character. A backspace
/// at the start of the block then deletes the sentinel instead of nothing, which
/// every keyboard reports as a text change; that is how the editor learns that
/// the user wants to join this block to the previous one. Line breaks typed or
/// pasted are reported too, so the editor can turn them into new blocks.
///
/// Everything that talks about offsets ([plain], [runs], [rangeStart]...) is
/// relative to the text *without* the sentinel.
class BlockController extends TextEditingController {
  /// Creates the controller for [block].
  BlockController(DocBlock block)
      : _base = docBaseElement(block.kind),
        chars = expandRuns(block.runs, block.text.length),
        super(text: '$sentinel${block.text}');

  /// Zero-width space that marks the start of the text.
  static const String sentinel = '​';

  CanvasElement _base;

  /// One override per character of [plain].
  List<RunStyle> chars;

  /// Called (after the current input event) when backspace was pressed at the
  /// very start of the text.
  VoidCallback? onBackspaceAtStart;

  /// Called (after the current input event) when the text holds line breaks.
  VoidCallback? onLineBreaks;

  bool _silent = false;
  bool _disposed = false;

  /// Whether the controller is being updated from the document (no change
  /// should be reported back).
  bool get isSilent => _silent;

  /// The text without the sentinel.
  String get plain => text.substring(1);

  /// Overrides as stored runs.
  List<StyleRun> get runs => compressRuns(chars);

  /// Caret (or selection end) in [plain] coordinates, or the end when none.
  int get caret {
    final s = selection;
    return s.isValid ? (s.extentOffset - 1).clamp(0, plain.length) : plain.length;
  }

  /// Uses the defaults of a block of [kind] for unstyled text.
  // ignore: avoid_setters_without_getters
  set kind(DocBlockKind kind) {
    _base = docBaseElement(kind);
    notifyListeners();
  }

  /// Replaces the content with what the document holds, without reporting it
  /// as an edit. The caret stays where it was (kept inside the new text).
  void syncFrom(DocBlock block) {
    _silent = true;
    try {
      _base = docBaseElement(block.kind);
      chars = expandRuns(block.runs, block.text.length);
      final old = selection;
      final length = block.text.length + 1;
      super.value = TextEditingValue(
        text: '$sentinel${block.text}',
        selection: old.isValid
            ? TextSelection(
                baseOffset: old.baseOffset.clamp(1, length),
                extentOffset: old.extentOffset.clamp(1, length),
              )
            : const TextSelection.collapsed(offset: -1),
      );
    } finally {
      _silent = false;
    }
  }

  /// Puts the caret at [offset] of [plain].
  void placeCaret(int offset) {
    final at = (offset + 1).clamp(1, text.length);
    selection = TextSelection.collapsed(offset: at);
  }

  @override
  set value(TextEditingValue newValue) {
    if (_silent) {
      super.value = newValue;
      return;
    }
    var next = newValue;
    var backspaceAtStart = false;
    if (!next.text.startsWith(sentinel)) {
      // The sentinel was deleted: a backspace at the start of the text when
      // the caret sat right after it and nothing else changed.
      backspaceAtStart = selection.isValid &&
          selection.isCollapsed &&
          selection.baseOffset == 1 &&
          next.text == text.substring(1);
      next = next.copyWith(
        text: '$sentinel${next.text}',
        selection: _shift(next.selection),
        composing: _shiftRange(next.composing),
      );
    }
    next = next.copyWith(selection: _clamped(next.selection, next.text.length));
    final oldPlain = text.length > 1 ? text.substring(1) : '';
    final newPlain = next.text.substring(1);
    if (oldPlain != newPlain) chars = remapStyles(chars, oldPlain, newPlain);
    super.value = next;
    if (backspaceAtStart) {
      _later(onBackspaceAtStart);
    } else if (newPlain.contains('\n')) {
      _later(onLineBreaks);
    }
  }

  void _later(VoidCallback? callback) {
    if (callback == null) return;
    // After the platform's input event is fully processed, so the editor may
    // rebuild (and dispose this field) safely.
    scheduleMicrotask(() {
      if (!_disposed) callback();
    });
  }

  TextSelection _shift(TextSelection s) => s.isValid
      ? TextSelection(
          baseOffset: s.baseOffset + 1,
          extentOffset: s.extentOffset + 1,
          affinity: s.affinity,
        )
      : s;

  TextRange _shiftRange(TextRange r) =>
      r.isValid ? TextRange(start: r.start + 1, end: r.end + 1) : r;

  TextSelection _clamped(TextSelection s, int length) => s.isValid
      ? TextSelection(
          baseOffset: s.baseOffset.clamp(1, length),
          extentOffset: s.extentOffset.clamp(1, length),
          affinity: s.affinity,
        )
      : s;

  // ---- character formatting -------------------------------------------------

  /// The part of [plain] a format change applies to: the selection, or the
  /// whole text when nothing is selected.
  (int, int) get formatRange {
    final s = selection;
    if (s.isValid && !s.isCollapsed) {
      final a = (s.start - 1).clamp(0, plain.length);
      final b = (s.end - 1).clamp(a, plain.length);
      return (a, b);
    }
    return (0, plain.length);
  }

  /// Whether the part [formatRange] has [attr] on.
  bool attrOn(TextAttr attr) {
    final (a, b) = formatRange;
    return attrOnRange(chars, a, b, attr, elementValue: elementAttr(_base, attr));
  }

  /// Turns [attr] on for [formatRange], or off when it is all on already.
  void toggleAttr(TextAttr attr) {
    final (a, b) = formatRange;
    final on = attrOnRange(chars, a, b, attr, elementValue: elementAttr(_base, attr));
    chars = withAttrOnRange(chars, a, b, attr, !on, elementValue: elementAttr(_base, attr));
    notifyListeners();
  }

  /// Size of unstyled text in this block, in points.
  double get baseSize => _base.fontSize;

  /// The font size of the part [formatRange] (null when it mixes sizes).
  double? get sizeValue {
    final (a, b) = formatRange;
    if (b <= a) return baseSize;
    final common = commonRunValue<double>(chars, a, b, (s) => s.size ?? baseSize);
    return common;
  }

  /// Makes the text of [formatRange] one step bigger or smaller (each
  /// character from its own size).
  void stepSize({required bool bigger}) {
    final (a, b) = formatRange;
    chars = mapRunStyles(chars, a, b, (s) {
      final next = steppedDocSize(s.size ?? baseSize, bigger: bigger);
      return s.withSize(next == baseSize ? null : next);
    });
    notifyListeners();
  }

  /// The text color of [formatRange] (null: default, or mixed).
  int? get colorValue {
    final (a, b) = formatRange;
    return commonRunValue<int>(chars, a, b, (s) => s.color);
  }

  /// Colors the text of [formatRange] (null returns to the default color).
  void setColor(int? argb) {
    final (a, b) = formatRange;
    chars = mapRunStyles(chars, a, b, (s) => s.withColor(argb));
    notifyListeners();
  }

  /// The marker color of [formatRange] (null: none, or mixed).
  int? get highlightValue {
    final (a, b) = formatRange;
    return commonRunValue<int>(chars, a, b, (s) => s.highlight);
  }

  /// Marks the text of [formatRange] with a background color (null removes it).
  void setHighlight(int? argb) {
    final (a, b) = formatRange;
    chars = mapRunStyles(chars, a, b, (s) => s.withHighlight(argb));
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();
    final body = plain;
    return TextSpan(
      style: base,
      children: [
        const TextSpan(text: sentinel),
        styledSpan(_base, body, 0, body.length, chars, base),
      ],
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
