import 'package:flutter/material.dart';

class AppColors {
  static const ink = Color(0xFF080F13);
  static const surface = Color(0xFF101C23);
  static const surfaceRaised = Color(0xFF172731);
  static const mint = Color(0xFF5AF1AF);
  static const mintStrong = Color(0xFF13B879);
  static const amber = Color(0xFFF8CA68);
  static const muted = Color(0xFFAFBFC9);
  static const line = Color(0xFF29404A);
  static const field = Color(0xFF142B29);
  static const fieldOutline = Color(0xFF335D50);
}

class AppTheme {
  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.mintStrong,
      brightness: Brightness.dark,
      surface: AppColors.surface,
    );
    final standardShape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    const tapTarget = Size(48, 48);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.ink,
      colorScheme: scheme.copyWith(
        primary: AppColors.mint,
        onPrimary: AppColors.ink,
        secondary: AppColors.amber,
        onSecondary: AppColors.ink,
        secondaryContainer: AppColors.field,
        onSecondaryContainer: AppColors.mint,
        surface: AppColors.surface,
        onSurface: const Color(0xFFF5F9F7),
        onSurfaceVariant: AppColors.muted,
        outline: const Color(0xFF879CA7),
        outlineVariant: AppColors.line,
      ),
      splashFactory: InkRipple.splashFactory,
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStateProperty.all(tapTarget),
          shape: WidgetStateProperty.all(standardShape),
          textStyle: WidgetStateProperty.all(
            const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: tapTarget,
          shape: standardShape,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.mint,
        linearTrackColor: AppColors.line,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.ink,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
            fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.mint.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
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
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.mint, width: 1.5),
        ),
      ),
      sliderTheme:
          const SliderThemeData(showValueIndicator: ShowValueIndicator.onDrag),
    );
  }
}
