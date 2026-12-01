import 'package:flutter/material.dart';

/// Semantic color tokens (PRD 8.1 / 14.4). Only `lib/core/theme/` holds raw colors.
@immutable
class ZbColors extends ThemeExtension<ZbColors> {
  /// Creates a token set.
  const ZbColors({
    required this.background,
    required this.surface,
    required this.text,
    required this.textSecondary,
    required this.border,
    required this.accent,
    required this.accentStrong,
    required this.onAccentStrong,
    required this.violet,
    required this.danger,
    required this.onDanger,
  });

  /// App background.
  final Color background;

  /// Cards, sheets, bars.
  final Color surface;

  /// Primary text.
  final Color text;

  /// Secondary text.
  final Color textSecondary;

  /// Hairlines and outlines.
  final Color border;

  /// Brand turquoise for icons and highlights.
  final Color accent;

  /// Turquoise variant that meets 4.5:1 with [onAccentStrong] (filled buttons, links).
  final Color accentStrong;

  /// Foreground on [accentStrong].
  final Color onAccentStrong;

  /// Secondary brand violet.
  final Color violet;

  /// Destructive / error color.
  final Color danger;

  /// Foreground on [danger].
  final Color onDanger;

  /// Light tokens. [accentStrong] is darker than the PRD turquoise because
  /// #0F9F91 with white text is only 3.3:1 (PRD asks contrast validation).
  static const light = ZbColors(
    background: Color(0xFFF7F8FC),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF172033),
    textSecondary: Color(0xFF687386),
    border: Color(0xFFE5E8F0),
    accent: Color(0xFF0F9F91),
    accentStrong: Color(0xFF0B7F74),
    onAccentStrong: Color(0xFFFFFFFF),
    violet: Color(0xFF7C5CE6),
    danger: Color(0xFFB3261E),
    onDanger: Color(0xFFFFFFFF),
  );

  /// Dark tokens.
  static const dark = ZbColors(
    background: Color(0xFF11151D),
    surface: Color(0xFF1B2230),
    text: Color(0xFFF3F5F9),
    textSecondary: Color(0xFFA7B0C0),
    border: Color(0xFF30394A),
    accent: Color(0xFF25C7B4),
    accentStrong: Color(0xFF25C7B4),
    onAccentStrong: Color(0xFF11151D),
    violet: Color(0xFFA78BFA),
    danger: Color(0xFFF2B8B5),
    onDanger: Color(0xFF601410),
  );

  /// Reads the tokens from [context]'s theme.
  static ZbColors of(BuildContext context) {
    final ext = Theme.of(context).extension<ZbColors>();
    assert(ext != null, 'ZbColors missing from ThemeData.extensions');
    return ext ?? light;
  }

  @override
  ZbColors copyWith() => this;

  @override
  ZbColors lerp(ThemeExtension<ZbColors>? other, double t) {
    if (other is! ZbColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return ZbColors(
      background: l(background, other.background),
      surface: l(surface, other.surface),
      text: l(text, other.text),
      textSecondary: l(textSecondary, other.textSecondary),
      border: l(border, other.border),
      accent: l(accent, other.accent),
      accentStrong: l(accentStrong, other.accentStrong),
      onAccentStrong: l(onAccentStrong, other.onAccentStrong),
      violet: l(violet, other.violet),
      danger: l(danger, other.danger),
      onDanger: l(onDanger, other.onDanger),
    );
  }
}
