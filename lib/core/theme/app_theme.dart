import 'package:flutter/material.dart';

class AppColors {
  static const ink = Color(0xFF070B14);
  static const surface = Color(0xFF101827);
  static const surfaceRaised = Color(0xFF162235);
  static const mint = Color(0xFF42E6A4);
  static const mintStrong = Color(0xFF13B879);
  static const amber = Color(0xFFF6C453);
  static const muted = Color(0xFF9AA9BC);
}

class AppTheme {
  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.mintStrong,
      brightness: Brightness.dark,
      surface: AppColors.surface,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.ink,
      colorScheme: scheme.copyWith(
        primary: AppColors.mint,
        onPrimary: AppColors.ink,
        secondary: AppColors.amber,
        surface: AppColors.surface,
        onSurface: Colors.white,
        outline: const Color(0x3342E6A4),
      ),
      splashFactory: InkSparkle.splashFactory,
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
        indicatorColor: AppColors.mint.withOpacity(0.18),
        labelTextStyle: MaterialStateProperty.all(
            const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0x2637F0A4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.mint, width: 1.5),
        ),
      ),
      sliderTheme:
          const SliderThemeData(showValueIndicator: ShowValueIndicator.always),
    );
  }
}
