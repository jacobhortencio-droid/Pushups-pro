import 'package:flutter/material.dart';

/// High contrast training palette. Keep semantic danger/rest colors distinct
/// from the editorial accents used for actions and progress.
class AppColors {
  static const ink = Color(0xFF101014);
  static const surface = Color(0xFF1A1A21);
  static const surfaceRaised = Color(0xFF24242E);
  static const mint = Color(0xFFE2FA65); // Volt: primary action.
  static const mintStrong = Color(0xFFA68CEF); // Orchid: supporting data.
  static const violet = Color(0xFFCFC0FF);
  static const amber = Color(0xFFFFD286);
  static const muted = Color(0xFFBCBCC8);
  static const line = Color(0xFF353541);
  static const field = Color(0xFF2A223F);
  static const fieldOutline = Color(0xFF4F4269);
  static const text = Color(0xFFF8F7FB);
  static const danger = Color(0xFFFFA8AD);
}

class AppTheme {
  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.mintStrong,
      brightness: Brightness.dark,
    ).copyWith(
      primary: AppColors.mint,
      onPrimary: AppColors.ink,
      primaryContainer: const Color(0xFF354111),
      onPrimaryContainer: AppColors.mint,
      secondary: AppColors.violet,
      onSecondary: AppColors.ink,
      secondaryContainer: AppColors.field,
      onSecondaryContainer: AppColors.violet,
      tertiary: AppColors.amber,
      onTertiary: AppColors.ink,
      surface: AppColors.surface,
      surfaceContainerLowest: AppColors.ink,
      surfaceContainerLow: const Color(0xFF19191F),
      surfaceContainer: AppColors.surfaceRaised,
      surfaceContainerHigh: const Color(0xFF2C2B36),
      surfaceContainerHighest: const Color(0xFF343342),
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.muted,
      outline: const Color(0xFF8B8B9C),
      outlineVariant: AppColors.line,
      error: AppColors.danger,
    );
    final capsule = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
    );
    final type = base.textTheme;
    return base.copyWith(
      scaffoldBackgroundColor: AppColors.ink,
      splashFactory: InkRipple.splashFactory,
      textTheme: type.copyWith(
        displaySmall: type.displaySmall?.copyWith(
          fontWeight: FontWeight.w900,
          letterSpacing: -1.6,
          height: 1.04,
        ),
        headlineSmall: type.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.7,
        ),
        titleLarge: type.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.55,
        ),
        titleMedium: type.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        bodyLarge: type.bodyLarge?.copyWith(height: 1.35),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 50)),
          shape: WidgetStatePropertyAll(capsule),
          textStyle: WidgetStatePropertyAll(
            type.labelLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 50),
          shape: capsule,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppColors.line),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.mint,
        linearTrackColor: AppColors.line,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.ink,
        foregroundColor: AppColors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: type.titleLarge?.copyWith(
          fontWeight: FontWeight.w900,
          letterSpacing: -0.7,
          color: AppColors.text,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surfaceRaised,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.mint,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppColors.ink
                : AppColors.muted,
            size: 23,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => type.labelSmall?.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: states.contains(WidgetState.selected)
                ? AppColors.mint
                : AppColors.muted,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: AppColors.mint, width: 1.5),
        ),
      ),
      sliderTheme:
          const SliderThemeData(showValueIndicator: ShowValueIndicator.onDrag),
    );
  }
}
