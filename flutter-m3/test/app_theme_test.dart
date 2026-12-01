import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_dual_screen/theme/app_theme.dart';

void main() {
  for (final brightness in [Brightness.dark, Brightness.light]) {
    test('M3 enabled and all 15 typography tokens are bold ($brightness)', () {
      final theme = AppTheme.make(brightness);
      expect(theme.useMaterial3, isTrue);
      final fonts = theme.textTheme;
      final variants = [
        fonts.displayLarge, fonts.displayMedium, fonts.displaySmall,
        fonts.headlineLarge, fonts.headlineMedium, fonts.headlineSmall,
        fonts.titleLarge, fonts.titleMedium, fonts.titleSmall,
        fonts.bodyLarge, fonts.bodyMedium, fonts.bodySmall,
        fonts.labelLarge, fonts.labelMedium, fonts.labelSmall,
      ];
      expect(variants, hasLength(15));
      for (final style in variants) {
        expect(style?.fontWeight?.value, greaterThanOrEqualTo(FontWeight.w700.value));
        expect(style?.fontFamily, 'Microsoft YaHei UI');
      }
    });
  }
}
