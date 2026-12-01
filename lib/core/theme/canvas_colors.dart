import 'package:flutter/painting.dart';

/// Colors of the canvas surface and the element palette. The paper is white in
/// both themes so saved element colors always keep their meaning and exports
/// look identical regardless of the app theme (PRD 14.4).
abstract final class CanvasColors {
  /// Canvas paper.
  static const Color paper = Color(0xFFFFFFFF);

  /// Grid dots on the paper.
  static const Color grid = Color(0xFFD9DEE8);

  /// Selectable element colors (ARGB), in display order.
  static const List<int> palette = [
    0xFF172033, // black
    0xFF9AA3B2, // gray
    0xFFE5484D, // red
    0xFFF5A524, // orange
    0xFFFFD60A, // yellow
    0xFF3DA35D, // green
    0xFF0F9F91, // teal
    0xFF3B82F6, // blue
    0xFF7C5CE6, // violet
    0xFFFFFFFF, // white
  ];
}
