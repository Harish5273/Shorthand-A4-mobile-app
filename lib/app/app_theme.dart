import 'package:flutter/material.dart';

/// Material 3 "Studio Desk" design system for Shorthand A4 Reader.
///
/// Uses a soft slate desk surface (`#1E2228` dark / `#E8ECF0` light) so the
/// pure white A4 sheet (`#FFFFFF`) pops with realistic elevation and soft
/// shadows. Uses 100% offline system font fallbacks tuned to match Inter /
/// Plus Jakarta Sans geometry.
class AppTheme {
  const AppTheme._();

  // Core Studio Desk Palette
  static const Color darkDesk = Color(0xFF1E2228);
  static const Color darkSurface = Color(0xFF262B34);
  static const Color darkSurfaceElevated = Color(0xFF2E3440);
  static const Color darkBorder = Color(0xFF39404E);

  static const Color lightDesk = Color(0xFFE8ECF0);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceElevated = Color(0xFFF4F6F9);
  static const Color lightBorder = Color(0xFFD5DCE4);

  // Paper & Cursor
  static const Color paperWhite = Color(0xFFFFFFFF);
  static const Color paperInk = Color(0xFF111418);
  static const Color amberCursor = Color(0xFFFFC107);
  static const Color amberDeep = Color(0xFFFFA000);
  static const Color amberLightInk = Color(0xFFB36B00);

  // Semantic accents
  static const Color visibleGreen = Color(0xFF22C55E);
  static const Color hiddenSlate = Color(0xFF64748B);
  static const Color dangerRed = Color(0xFFEF4444);

  static const List<String> _fontFallbacks = [
    'Inter',
    'Plus Jakarta Sans',
    'SF Pro Text',
    'Roboto',
    'Segoe UI',
    'sans-serif',
  ];

  static TextTheme _buildTextTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primary = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF181C22);
    final secondary =
        isDark ? const Color(0xFF9BA4B5) : const Color(0xFF566070);

    TextStyle style(
      double size,
      FontWeight weight, {
      double? height,
      double letterSpacing = -0.1,
      Color? color,
    }) {
      return TextStyle(
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
        color: color ?? primary,
        fontFamilyFallback: _fontFallbacks,
      );
    }

    return TextTheme(
      headlineLarge: style(28, FontWeight.w700, letterSpacing: -0.6),
      headlineMedium: style(22, FontWeight.w700, letterSpacing: -0.4),
      titleLarge: style(18, FontWeight.w600, letterSpacing: -0.3),
      titleMedium: style(15, FontWeight.w600, letterSpacing: -0.15),
      titleSmall: style(13, FontWeight.w600, letterSpacing: 0.0),
      bodyLarge: style(15, FontWeight.w400, height: 1.45),
      bodyMedium: style(13.5, FontWeight.w400, height: 1.4, color: secondary),
      bodySmall: style(12, FontWeight.w400, height: 1.35, color: secondary),
      labelLarge: style(14, FontWeight.w600, letterSpacing: 0.1),
      labelMedium: style(12, FontWeight.w600, letterSpacing: 0.15),
      labelSmall: style(10.5, FontWeight.w600, letterSpacing: 0.4, color: secondary),
    );
  }

  static ThemeData darkTheme() {
    final textTheme = _buildTextTheme(Brightness.dark);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: darkDesk,
      colorScheme: const ColorScheme.dark(
        primary: amberCursor,
        onPrimary: Color(0xFF1A1500),
        secondary: Color(0xFF60A5FA),
        onSecondary: Color(0xFF0A1628),
        surface: darkSurface,
        onSurface: Color(0xFFF1F5F9),
        surfaceContainerHighest: darkSurfaceElevated,
        outline: darkBorder,
        error: dangerRed,
      ),
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: Color(0xFFF1F5F9),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: darkSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: darkBorder, width: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: darkSurfaceElevated,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: const Color(0xFFF1F5F9),
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: darkSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
    );
  }

  static ThemeData lightTheme() {
    final textTheme = _buildTextTheme(Brightness.light);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: lightDesk,
      colorScheme: const ColorScheme.light(
        primary: amberDeep,
        onPrimary: Color(0xFF1E1600),
        secondary: Color(0xFF2563EB),
        onSecondary: Colors.white,
        surface: lightSurface,
        onSurface: Color(0xFF181C22),
        surfaceContainerHighest: lightSurfaceElevated,
        outline: lightBorder,
        error: dangerRed,
      ),
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: Color(0xFF181C22),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: lightSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: lightBorder, width: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF1E2228),
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: const Color(0xFFF1F5F9),
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: lightSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
    );
  }
}
