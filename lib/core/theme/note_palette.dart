import 'package:flutter/material.dart';
import 'package:zeroboard/core/theme/zb_colors.dart';
import 'package:zeroboard/features/notes/domain/note.dart';

/// Colors for note palette keys. Chosen colors are user content, so they are
/// identical in light and dark themes (the theme never inverts content).
abstract final class NotePalette {
  static const _ink = Color(0xFF172033);

  static const Map<NoteColor, Color> _backgrounds = {
    NoteColor.yellow: Color(0xFFFFF1B8),
    NoteColor.mint: Color(0xFFCDEFE3),
    NoteColor.blue: Color(0xFFD3E5FB),
    NoteColor.pink: Color(0xFFFAD4E3),
    NoteColor.violet: Color(0xFFE1D8FA),
  };

  /// Fixed ARGB of a palette color, or null for [NoteColor.none]. Used by Canvas
  /// so a referenced note keeps its color in every theme.
  static int? argbOf(NoteColor color) => _backgrounds[color]?.toARGB32();

  /// Background for [color]; [NoteColor.none] follows the theme surface.
  static Color background(BuildContext context, NoteColor color) =>
      _backgrounds[color] ?? ZbColors.of(context).surface;

  /// Text color that stays readable on [background].
  static Color foreground(BuildContext context, NoteColor color) =>
      _backgrounds.containsKey(color) ? _ink : ZbColors.of(context).text;

  /// Swatch color for the picker (a visible color even for [NoteColor.none]).
  static Color swatch(BuildContext context, NoteColor color) =>
      _backgrounds[color] ?? ZbColors.of(context).border;
}
