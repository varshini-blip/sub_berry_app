import 'package:material_ui/material_ui.dart';

abstract final class SubberryColors {
  static const accent = Color(0xFF00B14F);
  static const action = Color(0xFF006F33);
  static const selection = Color(0xFFEAF7EF);
  static const selectionBorder = Color(0xFFBBDDC8);
  static const canvas = Color(0xFFFAFAFA);
  static const paper = Color(0xFFFFFFFF);
  static const surface = Color(0xFFF5F5F5);
  static const ink = Color(0xFF000000);
  static const muted = Color(0xFF424242);
  static const line = Color(0xFFE4E4E4);
}

ThemeData buildSubberryTheme() {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: SubberryColors.accent,
    brightness: Brightness.light,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme.copyWith(
      primary: SubberryColors.accent,
      onPrimary: SubberryColors.ink,
      primaryContainer: SubberryColors.selection,
      onPrimaryContainer: SubberryColors.ink,
      secondary: SubberryColors.action,
      onSecondary: SubberryColors.paper,
      secondaryContainer: SubberryColors.selection,
      onSecondaryContainer: SubberryColors.ink,
      tertiary: SubberryColors.muted,
      tertiaryContainer: SubberryColors.surface,
      onTertiaryContainer: SubberryColors.ink,
      error: SubberryColors.ink,
      onError: SubberryColors.paper,
      errorContainer: SubberryColors.surface,
      onErrorContainer: SubberryColors.ink,
      surface: SubberryColors.paper,
      onSurface: SubberryColors.ink,
      onSurfaceVariant: SubberryColors.muted,
      surfaceDim: SubberryColors.surface,
      surfaceBright: SubberryColors.paper,
      surfaceContainerLowest: SubberryColors.paper,
      surfaceContainerLow: SubberryColors.canvas,
      surfaceContainer: SubberryColors.surface,
      surfaceContainerHigh: SubberryColors.surface,
      surfaceContainerHighest: SubberryColors.surface,
      outline: SubberryColors.muted,
      outlineVariant: SubberryColors.line,
    ),
    scaffoldBackgroundColor: SubberryColors.canvas,
    appBarTheme: const AppBarThemeData(
      backgroundColor: SubberryColors.paper,
      foregroundColor: SubberryColors.ink,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: SubberryColors.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: SubberryColors.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: SubberryColors.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: SubberryColors.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SubberryColors.accent,
        foregroundColor: SubberryColors.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: SubberryColors.action,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: const BorderSide(color: SubberryColors.action),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: SubberryColors.action),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) &&
                !states.contains(WidgetState.disabled)
            ? SubberryColors.accent
            : null,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) &&
                !states.contains(WidgetState.disabled)
            ? SubberryColors.ink
            : null,
      ),
    ),
    fontFamily: 'Poppins',
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        color: SubberryColors.ink,
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.2,
        height: 1.12,
      ),
      headlineMedium: TextStyle(
        color: SubberryColors.ink,
        fontSize: 25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
      ),
      titleLarge: TextStyle(
        color: SubberryColors.ink,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
      ),
      titleMedium: TextStyle(
        color: SubberryColors.ink,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: TextStyle(
        color: SubberryColors.ink,
        fontSize: 15,
        height: 1.5,
      ),
      bodyMedium: TextStyle(
        color: SubberryColors.muted,
        fontSize: 13,
        height: 1.45,
      ),
      labelLarge: TextStyle(
        color: SubberryColors.ink,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SubberryColors.paper,
      hintStyle: const TextStyle(color: SubberryColors.muted, fontSize: 14),
      floatingLabelStyle: const TextStyle(color: SubberryColors.ink),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SubberryColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SubberryColors.action, width: 1.4),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: SubberryColors.paper,
      contentTextStyle: const TextStyle(color: SubberryColors.ink),
      actionTextColor: SubberryColors.action,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: SubberryColors.line),
      ),
    ),
  );
}
