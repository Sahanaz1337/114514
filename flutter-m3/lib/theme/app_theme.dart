import 'package:flutter/material.dart';

class AppTheme {
  static const accent = Color(0xFF326B5E);
  static const accentSky = Color(0xFF87AD97);

  static TextStyle _weight(TextStyle? original, FontWeight weight) =>
      (original ?? const TextStyle()).copyWith(
        fontFamily: 'Microsoft YaHei UI',
        fontFamilyFallback: const ['Segoe UI Variable', 'Segoe UI', 'Arial'],
        fontWeight: weight,
        letterSpacing: -0.15,
        height: 1.28,
      );

  static TextTheme boldRoundedTypography(TextTheme base) => base.copyWith(
        displayLarge: _weight(base.displayLarge, FontWeight.w900),
        displayMedium: _weight(base.displayMedium, FontWeight.w900),
        displaySmall: _weight(base.displaySmall, FontWeight.w900),
        headlineLarge: _weight(base.headlineLarge, FontWeight.w900),
        headlineMedium: _weight(base.headlineMedium, FontWeight.w900),
        headlineSmall: _weight(base.headlineSmall, FontWeight.w900),
        titleLarge: _weight(base.titleLarge, FontWeight.w800),
        titleMedium: _weight(base.titleMedium, FontWeight.w800),
        titleSmall: _weight(base.titleSmall, FontWeight.w800),
        bodyLarge: _weight(base.bodyLarge, FontWeight.w700),
        bodyMedium: _weight(base.bodyMedium, FontWeight.w700),
        bodySmall: _weight(base.bodySmall, FontWeight.w700),
        labelLarge: _weight(base.labelLarge, FontWeight.w800),
        labelMedium: _weight(base.labelMedium, FontWeight.w800),
        labelSmall: _weight(base.labelSmall, FontWeight.w800),
      );

  static ThemeData make(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      primary: dark ? const Color(0xFF9ED2BD) : const Color(0xFF245C50),
      secondary: dark ? const Color(0xFFADCDBD) : const Color(0xFF51665B),
      surface: dark ? const Color(0xFF131B18) : const Color(0xFFFBFCF8),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      visualDensity: VisualDensity.standard,
      splashFactory: InkRipple.splashFactory,
      scaffoldBackgroundColor:
          dark ? const Color(0xFF101613) : const Color(0xFFF8FAF6),
    );
    final fonts = boldRoundedTypography(base.textTheme);
    const radius = BorderRadius.all(Radius.circular(22));
    return base.copyWith(
      textTheme: fonts,
      primaryTextTheme: boldRoundedTypography(base.primaryTextTheme),
      cardTheme: CardThemeData(
        color: dark ? const Color(0xFF1B2420) : Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(28)),
          side: BorderSide(
            color: dark ? const Color(0xFF38443D) : const Color(0xFFDDE6DD),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
          shape: const RoundedRectangleBorder(borderRadius: radius),
          textStyle: fonts.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
          shape: const RoundedRectangleBorder(borderRadius: radius),
          textStyle: fonts.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(textStyle: fonts.labelLarge),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: const OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: .45),
        thickness: 1,
      ),
      navigationRailTheme: NavigationRailThemeData(
        useIndicator: true,
        backgroundColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        labelType: NavigationRailLabelType.all,
        selectedLabelTextStyle: fonts.labelMedium?.copyWith(color: scheme.primary),
        unselectedLabelTextStyle:
            fonts.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}
