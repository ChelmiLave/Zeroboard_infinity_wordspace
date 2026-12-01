import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';

/// Whether [e] has [a] on for its whole text format (not per selection).
bool elementAttr(CanvasElement e, TextAttr a) => switch (a) {
      TextAttr.bold => e.bold,
      TextAttr.italic => e.italic,
      TextAttr.underline => e.underline,
      TextAttr.strike => e.strike,
    };

/// [e] with [a] set to [value] for all of its text: the element-wide flag is
/// set and any per-selection override of [a] is dropped.
CanvasElement withWholeAttr(CanvasElement e, TextAttr a, bool value) {
  final runs = compressRuns(withoutAttr(expandRuns(e.runs, e.text.length), a));
  return switch (a) {
    TextAttr.bold => e.copyWith(bold: value, runs: runs),
    TextAttr.italic => e.copyWith(italic: value, runs: runs),
    TextAttr.underline => e.copyWith(underline: value, runs: runs),
    TextAttr.strike => e.copyWith(strike: value, runs: runs),
  };
}

/// [e] with one list style per line ([lines]). When every line has the same
/// style it becomes the whole-text style, so the common case stays compact.
CanvasElement withLineStyles(CanvasElement e, List<CanvasListStyle> lines) {
  if (lines.isEmpty || lines.every((l) => l == lines.first)) {
    return e.copyWith(
      listStyle: lines.isEmpty ? CanvasListStyle.none : lines.first,
      lineLists: const [],
    );
  }
  return e.copyWith(listStyle: CanvasListStyle.none, lineLists: trimmedLists(lines));
}

/// [e] after typing: new [text], its character [runs] and per-line list
/// styles [lines] (each optional; omitted ones follow the text).
CanvasElement withEditedText(
  CanvasElement e,
  String text,
  List<StyleRun>? runs,
  List<CanvasListStyle>? lines,
) {
  final edited = e.copyWith(text: text, runs: runs);
  return lines == null ? edited : withLineStyles(edited, lines);
}
