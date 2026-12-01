import 'package:flutter/material.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_text_layout.dart';

/// Text controller that shows per-selection formatting and keeps it attached
/// to the right characters while the text is edited.
class RichTextController extends TextEditingController {
  /// Creates the controller for [element]'s text.
  RichTextController(CanvasElement element)
      : _element = element,
        chars = expandRuns(element.runs, element.text.length),
        lines = lineListStyles(element, element.text.split('\n').length),
        super(text: element.text);

  CanvasElement _element;

  /// One override per character (see [RunStyle]).
  List<RunStyle> chars;

  /// List style of every line of the text (always one entry per line).
  List<CanvasListStyle> lines;

  /// Element whose format the unstyled text follows.
  // ignore: avoid_setters_without_getters
  set element(CanvasElement e) => _element = e;

  /// Overrides as stored runs.
  List<StyleRun> get runs => compressRuns(chars);

  @override
  set value(TextEditingValue newValue) {
    if (newValue.text != text) {
      chars = remapStyles(chars, text, newValue.text);
      final count = newValue.text.split('\n').length;
      final moved = remapLineLists(lines, text, newValue.text);
      lines = [
        for (var i = 0; i < count; i++) i < moved.length ? moved[i] : CanvasListStyle.none,
      ];
    }
    super.value = newValue;
  }

  /// First and last line touched by the selection (every line when there is
  /// no valid selection yet).
  (int, int) get selectedLines {
    final s = selection;
    final count = lines.length;
    if (!s.isValid) return (0, count - 1);
    final a = lineOfOffset(text, s.start).clamp(0, count - 1);
    final b = lineOfOffset(text, s.end).clamp(0, count - 1);
    return (a, b);
  }

  /// Whether every non-blank line of the selection already has [style].
  bool linesHave(CanvasListStyle style) {
    final (a, b) = selectedLines;
    return linesHaveList(lines, text.split('\n'), a, b, style);
  }

  /// Sets [style] on the selected lines.
  void setLines(CanvasListStyle style) {
    final (a, b) = selectedLines;
    lines = withListOnLines(lines, a, b, style);
    notifyListeners();
  }

  /// Forces [attr] to [on] on the selection.
  void setAttrOnSelection(TextAttr attr, {required bool on, required bool elementValue}) {
    final s = selection;
    if (!s.isValid || s.isCollapsed) return;
    chars = withAttrOnRange(chars, s.start, s.end, attr, on, elementValue: elementValue);
    notifyListeners();
  }

  /// Drops every override of [attr] (the whole text follows the element).
  void clearAttr(TextAttr attr) {
    chars = withoutAttr(chars, attr);
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) =>
      styledSpan(_element, text, 0, text.length, chars, style ?? const TextStyle());
}

/// The text edit in progress, as seen by the format bar.
class TextEditSession {
  /// Creates a session over [controller].
  TextEditSession(this.controller);

  /// The editor's controller.
  final RichTextController controller;

  /// Whether some text is selected (not just a caret).
  bool get hasSelection {
    final s = controller.selection;
    return s.isValid && !s.isCollapsed;
  }

  /// Whether [attr] is on for the whole selection.
  bool attrOnSelection(TextAttr attr, {required bool elementValue}) {
    final s = controller.selection;
    return attrOnRange(controller.chars, s.start, s.end, attr, elementValue: elementValue);
  }

  /// Whether the selected lines (or the caret's line) have list [style].
  bool hasList(CanvasListStyle style) => controller.linesHave(style);

  /// Puts list [style] on the selected lines, or removes it when they all
  /// have it already.
  void toggleList(CanvasListStyle style) =>
      controller.setLines(controller.linesHave(style) ? CanvasListStyle.none : style);

  /// Toggles [attr] on the selection.
  void toggleOnSelection(TextAttr attr, {required bool elementValue}) {
    final on = attrOnSelection(attr, elementValue: elementValue);
    controller.setAttrOnSelection(attr, on: !on, elementValue: elementValue);
  }
}

/// Where the format bar finds the edit in progress (at most one at a time).
abstract final class TextEditSessionHub {
  /// The session of the open inline editor, or null.
  static final ValueNotifier<TextEditSession?> current = ValueNotifier(null);
}
