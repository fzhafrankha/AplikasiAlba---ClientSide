import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const surface = Color(0xFFFBF7EE);
  static const primary = Color(0xFF12A8A0);
  static const accent = Color(0xFFFF6B57);
  static const warning = Color(0xFFF2B33D);
  static const ink = Color(0xFF1F2A2E);

  /// Darker primary: the brand turquoise fails AA behind white text.
  static const primaryStrong = Color(0xFF0B6F6A);
}

abstract final class AppRadius {
  static const card = 24.0;
  static const field = 20.0;
}

abstract final class AppSpace {
  static const s = 8.0;
  static const m = 16.0;
  static const l = 24.0;
  static const xl = 40.0;
  static const formWidth = 420.0;
  static const emptyIcon = 72.0;
  static const wordmarkWidth = 320.0;
}

abstract final class Breakpoints {
  static const wide = 840.0;
  static const maxContent = 1120.0;
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.primary, surface: AppColors.surface).copyWith(
    primary: AppColors.primaryStrong,
    onSurface: AppColors.ink,
    tertiary: AppColors.accent,
  );
  OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: color),
      );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.surface,
    cardTheme: CardThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.card)),
    ),
    chipTheme: const ChipThemeData(shape: StadiumBorder()),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: border(scheme.outlineVariant),
      enabledBorder: border(scheme.outlineVariant),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(48, 48))),
  );
}
