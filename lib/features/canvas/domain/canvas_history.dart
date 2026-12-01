import 'package:zeroboard/features/canvas/domain/canvas_element.dart';

/// Undo/redo stacks of element lists (viewport is not part of history).
final class CanvasHistory {
  /// Creates a history.
  const CanvasHistory({this.past = const [], this.future = const []});

  /// Maximum number of undo steps kept.
  static const int maxDepth = 100;

  /// Older states, last = most recent.
  final List<List<CanvasElement>> past;

  /// States undone, last = next redo.
  final List<List<CanvasElement>> future;

  /// Whether there is something to undo.
  bool get canUndo => past.isNotEmpty;

  /// Whether there is something to redo.
  bool get canRedo => future.isNotEmpty;

  /// Records [before] as a new undo step and clears redo.
  CanvasHistory push(List<CanvasElement> before) {
    final kept = past.length >= maxDepth
        ? past.sublist(past.length - maxDepth + 1)
        : past;
    return CanvasHistory(past: [...kept, before]);
  }

  /// Steps back from [current]; null when nothing to undo.
  ({CanvasHistory history, List<CanvasElement> elements})? undo(
    List<CanvasElement> current,
  ) {
    if (past.isEmpty) return null;
    return (
      history: CanvasHistory(
        past: past.sublist(0, past.length - 1),
        future: [...future, current],
      ),
      elements: past.last,
    );
  }

  /// Steps forward from [current]; null when nothing to redo.
  ({CanvasHistory history, List<CanvasElement> elements})? redo(
    List<CanvasElement> current,
  ) {
    if (future.isEmpty) return null;
    return (
      history: CanvasHistory(
        past: [...past, current],
        future: future.sublist(0, future.length - 1),
      ),
      elements: future.last,
    );
  }
}
