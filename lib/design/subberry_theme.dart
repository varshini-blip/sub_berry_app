import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

abstract final class SubberryColors {
  static const accent = Color(0xFF2563EB);
  static const action = Color(0xFF2563EB);
  static const selection = Color(0xFFEFF6FF);
  static const selectionBorder = Color(0xFFBFDBFE);
  static const canvas = Color(0xFFFFFFFF);
  static const paper = Color(0xFFFFFFFF);
  static const surface = Color(0xFFF7F8FA);
  static const ink = Color(0xFF171717);
  static const muted = Color(0xFF64748B);
  static const line = Color(0xFFE5E7EB);
  static const success = Color(0xFF16A34A);
  static const successSurface = Color(0xFFF0FDF4);
  static const error = Color(0xFFDC2626);
  static const errorSurface = Color(0xFFFEF2F2);
}

abstract final class SubberryStyles {
  static const pageInset = 20.0;
  static const floatingNavigationClearance = 96.0;
  static const cardRadius = 12.0;
  static const controlRadius = 12.0;
  static const cardShadow = <BoxShadow>[];
  static const cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(cardRadius)),
    side: BorderSide(color: SubberryColors.line),
  );
  static const card = BoxDecoration(
    color: SubberryColors.paper,
    borderRadius: BorderRadius.all(Radius.circular(cardRadius)),
    border: Border.fromBorderSide(BorderSide(color: SubberryColors.line)),
  );
  static const bottomBar = BoxDecoration(
    color: SubberryColors.paper,
    border: Border(top: BorderSide(color: SubberryColors.line)),
  );
}

ThemeData buildSubberryTheme() {
  // Prefer Inter for the neutral, compact product UI. Platforms without an
  // installed Inter face fall back to their native sans-serif.
  const fontFamily = 'Inter';
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: SubberryColors.accent,
    brightness: Brightness.light,
  );
  const fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(
      Radius.circular(SubberryStyles.controlRadius),
    ),
    borderSide: BorderSide(color: SubberryColors.line),
  );
  const buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(
      Radius.circular(SubberryStyles.controlRadius),
    ),
  );
  const buttonText = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme.copyWith(
      primary: SubberryColors.accent,
      onPrimary: SubberryColors.paper,
      primaryContainer: SubberryColors.selection,
      onPrimaryContainer: SubberryColors.action,
      secondary: SubberryColors.action,
      onSecondary: SubberryColors.paper,
      secondaryContainer: SubberryColors.selection,
      onSecondaryContainer: SubberryColors.action,
      tertiary: SubberryColors.muted,
      tertiaryContainer: SubberryColors.surface,
      onTertiaryContainer: SubberryColors.ink,
      error: SubberryColors.error,
      onError: SubberryColors.paper,
      errorContainer: SubberryColors.errorSurface,
      onErrorContainer: SubberryColors.error,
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
      shadow: SubberryColors.ink,
      surfaceTint: Colors.transparent,
    ),
    scaffoldBackgroundColor: SubberryColors.canvas,
    appBarTheme: const AppBarThemeData(
      backgroundColor: SubberryColors.canvas,
      foregroundColor: SubberryColors.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
    ),
    cardTheme: const CardThemeData(
      color: SubberryColors.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: SubberryStyles.cardShape,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: SubberryColors.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: SubberryColors.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      dragHandleColor: SubberryColors.selectionBorder,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SubberryColors.accent,
        foregroundColor: SubberryColors.paper,
        minimumSize: const Size(0, 48),
        textStyle: buttonText,
        shape: buttonShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: SubberryColors.action,
        backgroundColor: SubberryColors.paper,
        minimumSize: const Size(0, 48),
        textStyle: buttonText,
        shape: buttonShape,
        side: const BorderSide(color: SubberryColors.line),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: SubberryColors.action,
        textStyle: buttonText,
        shape: buttonShape,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: SubberryColors.line,
      thickness: 1,
    ),
    iconTheme: const IconThemeData(color: SubberryColors.action, size: 22),
    listTileTheme: const ListTileThemeData(
      iconColor: SubberryColors.action,
      textColor: SubberryColors.ink,
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: SubberryColors.paper,
      selectedColor: SubberryColors.selection,
      secondarySelectedColor: SubberryColors.selection,
      checkmarkColor: SubberryColors.action,
      side: BorderSide(color: SubberryColors.line),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    ),
    badgeTheme: const BadgeThemeData(
      backgroundColor: SubberryColors.action,
      textColor: SubberryColors.paper,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: SubberryColors.paper,
      surfaceTintColor: Colors.transparent,
      indicatorColor: SubberryColors.selection,
      height: 68,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontFamily: fontFamily,
          color: selected ? SubberryColors.action : SubberryColors.muted,
          fontSize: 11,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected)
              ? SubberryColors.action
              : SubberryColors.muted,
        ),
      ),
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
            ? SubberryColors.paper
            : null,
      ),
    ),
    fontFamily: fontFamily,
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        color: SubberryColors.ink,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -.45,
        height: 1.25,
      ),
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
      bodySmall: TextStyle(
        color: SubberryColors.muted,
        fontSize: 12,
        height: 1.4,
      ),
      labelLarge: TextStyle(
        color: SubberryColors.ink,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SubberryColors.surface,
      hintStyle: const TextStyle(color: SubberryColors.muted, fontSize: 14),
      floatingLabelStyle: const TextStyle(color: SubberryColors.action),
      constraints: const BoxConstraints(minHeight: 48),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: const BorderSide(color: SubberryColors.action, width: 1.4),
      ),
      errorBorder: fieldBorder.copyWith(
        borderSide: const BorderSide(color: SubberryColors.error),
      ),
      focusedErrorBorder: fieldBorder.copyWith(
        borderSide: const BorderSide(color: SubberryColors.error, width: 1.4),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: SubberryColors.paper,
      contentTextStyle: const TextStyle(color: SubberryColors.ink),
      actionTextColor: SubberryColors.action,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: SubberryColors.line),
      ),
    ),
  );
}
