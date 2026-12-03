import 'package:material_ui/material_ui.dart';

abstract final class SubberryColors {
  static const aubergine = Color(0xFF392044);
  static const berry = Color(0xFF71358C);
  static const violet = Color(0xFF8A57A1);
  static const lavender = Color(0xFFF3E8FA);
  static const lilac = Color(0xFFC9B0D5);
  static const pink = Color(0xFFF8D9EB);
  static const mint = Color(0xFFB9D8C8);
  static const canvas = Color(0xFFFFFCFF);
  static const paper = Color(0xFFFFFFFF);
  static const ink = Color(0xFF392044);
  static const muted = Color(0xFF89818B);
  static const line = Color(0xFFECE3F0);
  static const gold = Color(0xFFF0D7A6);
}

ThemeData buildSubberryTheme() {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: SubberryColors.berry,
    brightness: Brightness.light,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme.copyWith(
      primary: SubberryColors.berry,
      surface: SubberryColors.canvas,
    ),
    scaffoldBackgroundColor: SubberryColors.canvas,
    fontFamily: 'sans-serif',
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
        borderSide: const BorderSide(color: SubberryColors.berry, width: 1.4),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: SubberryColors.aubergine,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
