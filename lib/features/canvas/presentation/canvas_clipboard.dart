import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';

/// Elements copied with "Copy". Lives for the whole app session, so they can
/// be pasted into another canvas too.
final class CanvasClipboardState {
  /// Creates the clipboard contents.
  const CanvasClipboardState({this.elements = const [], this.pastes = 0});

  /// Copied elements, back to front.
  final List<CanvasElement> elements;

  /// How many times this copy was pasted (each paste is offset a bit more).
  final int pastes;

  /// Whether there is anything to paste.
  bool get isEmpty => elements.isEmpty;
}

/// Owns the clipboard.
class CanvasClipboardNotifier extends Notifier<CanvasClipboardState> {
  @override
  CanvasClipboardState build() => const CanvasClipboardState();

  /// Replaces the clipboard with [elements].
  void copy(List<CanvasElement> elements) =>
      state = CanvasClipboardState(elements: List.unmodifiable(elements));

  /// Records one more paste of the current contents.
  void markPasted() =>
      state = CanvasClipboardState(elements: state.elements, pastes: state.pastes + 1);
}

/// Clipboard provider.
final canvasClipboardProvider =
    NotifierProvider<CanvasClipboardNotifier, CanvasClipboardState>(
  CanvasClipboardNotifier.new,
);
