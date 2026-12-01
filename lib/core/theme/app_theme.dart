import 'package:flutter/material.dart';
import 'package:zeroboard/core/theme/zb_colors.dart';

/// Builds the Material themes from [ZbColors].
abstract final class AppTheme {
  /// Light theme.
  static ThemeData light() => _build(Brightness.light, ZbColors.light);

  /// Dark theme.
  static ThemeData dark() => _build(Brightness.dark, ZbColors.dark);

  static ThemeData _build(Brightness brightness, ZbColors c) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.accentStrong,
      onPrimary: c.onAccentStrong,
      secondary: c.violet,
      onSecondary: brightness == Brightness.light
          ? const Color(0xFFFFFFFF)
          : const Color(0xFF11151D),
      error: c.danger,
      onError: c.onDanger,
      surface: c.surface,
      onSurface: c.text,
      onSurfaceVariant: c.textSecondary,
      outline: c.border,
      outlineVariant: c.border,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.border),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        indicatorColor: c.accent.withValues(alpha: 0.2),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: c.surface,
        indicatorColor: c.accent.withValues(alpha: 0.2),
      ),
      dividerTheme: DividerThemeData(color: c.border, space: 1),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    );
  }
}
