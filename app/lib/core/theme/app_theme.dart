import 'package:flutter/material.dart';

import 'app_colors.dart';

const monoFamily = 'Menlo';

/// The type scale: every `fontSize` in the app is one of these.
abstract final class TextSize {
  static const caption = 11.0;
  static const label = 12.0;
  static const body = 13.0;
  static const title = 15.0;
  static const heading = 20.0;

  /// Only the large figures of Números.
  static const display = 28.0;
}

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  final base = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: brightness,
      surface: c.surface,
      primary: c.accent,
      // fromSeed tints the neutrals with the orange seed (field labels came out peach); pin them to the palette.
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      outline: c.borderStrong,
      outlineVariant: c.border,
    ),
    scaffoldBackgroundColor: c.canvas,
    dividerColor: c.border,
    splashFactory: NoSplash.splashFactory,
    extensions: [c],
  );
  final buttonShape = WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)));
  final neutralOverlay = WidgetStateProperty.resolveWith<Color?>(
    (states) => states.contains(WidgetState.hovered) || states.contains(WidgetState.pressed) ? c.hover : null,
  );
  return base.copyWith(
    // The accent fills only the primary action; links and secondary actions stay neutral so it keeps standing out.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: c.elevated,
        disabledForegroundColor: c.textMuted,
      ).copyWith(shape: buttonShape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.textPrimary,
        side: BorderSide(color: c.borderStrong),
      ).copyWith(shape: buttonShape, overlayColor: neutralOverlay),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: c.hover,
      side: BorderSide(color: c.borderStrong),
      labelStyle: TextStyle(fontSize: TextSize.label, color: c.textPrimary),
      showCheckmark: false,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        side: WidgetStatePropertyAll(BorderSide(color: c.borderStrong)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.hover : null),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.textPrimary : c.textSecondary,
        ),
        overlayColor: neutralOverlay,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.textPrimary,
      ).copyWith(shape: buttonShape, overlayColor: neutralOverlay),
    ),
    textTheme: base.textTheme
        .copyWith(
          titleLarge: const TextStyle(fontSize: TextSize.heading, fontWeight: FontWeight.w600),
          titleMedium: const TextStyle(fontSize: TextSize.title, fontWeight: FontWeight.w600),
          bodyMedium: const TextStyle(fontSize: TextSize.body),
          bodySmall: const TextStyle(fontSize: TextSize.caption),
          labelMedium: const TextStyle(fontSize: TextSize.label, fontWeight: FontWeight.w500),
        )
        .apply(bodyColor: c.textPrimary, displayColor: c.textPrimary),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.borderStrong),
      ),
      textStyle: TextStyle(color: c.textPrimary, fontSize: TextSize.caption),
    ),
  );
}
