import 'package:flutter/material.dart';

/// Gaffer palette: pitch black, graphite, electric lime, off-white,
/// concrete, steel. One accent (lime); steel is the neutral highlight.
abstract final class GafferColors {
  static const background = Color(0xFF101311); // Pitch Black
  static const surface = Color(0xFF191E1B); // Graphite
  static const surfaceHigh = Color(0xFF232927); // Graphite lifted
  static const lime = Color(0xFFC6F36B); // Electric Lime
  static const ink = Color(0xFFF2F1E9); // Off White
  static const muted = Color(0xFF777E77); // Concrete
  static const steel = Color(0xFFB7C7D9); // Steel
  static const outline = Color(0xFF2A332E);
  static const danger = Color(0xFFE5484D);
  static const warning = Color(0xFFE8C468);
}

final ThemeData gafferTheme = _buildTheme();

ThemeData _buildTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: GafferColors.lime,
        brightness: Brightness.dark,
      ).copyWith(
        primary: GafferColors.lime,
        onPrimary: const Color(0xFF101311),
        secondary: GafferColors.steel,
        onSecondary: const Color(0xFF101311),
        surface: GafferColors.background,
        onSurface: GafferColors.ink,
        surfaceContainerLowest: GafferColors.background,
        surfaceContainerLow: GafferColors.surface,
        surfaceContainer: GafferColors.surface,
        surfaceContainerHigh: GafferColors.surfaceHigh,
        surfaceContainerHighest: GafferColors.surfaceHigh,
        outline: GafferColors.outline,
        outlineVariant: GafferColors.outline,
        error: GafferColors.danger,
        onError: Colors.white,
      );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme);

  final text = base.textTheme
      .apply(bodyColor: GafferColors.ink, displayColor: GafferColors.ink)
      .copyWith(
        displaySmall: base.textTheme.displaySmall?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.8,
        ),
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          color: GafferColors.muted,
          height: 1.45,
        ),
        labelLarge: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      );

  return base.copyWith(
    scaffoldBackgroundColor: GafferColors.background,
    textTheme: text,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: GafferColors.ink,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: GafferColors.surface,
      indicatorColor: GafferColors.lime.withValues(alpha: 0.16),
      height: 68,
      labelTextStyle: const WidgetStatePropertyAll(
        TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: GafferColors.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected)
              ? GafferColors.lime
              : GafferColors.muted,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: GafferColors.surface,
      indicatorColor: GafferColors.lime.withValues(alpha: 0.16),
      selectedIconTheme: const IconThemeData(color: GafferColors.lime),
      unselectedIconTheme: const IconThemeData(color: GafferColors.muted),
      selectedLabelTextStyle: const TextStyle(
        color: GafferColors.lime,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: const TextStyle(color: GafferColors.muted),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: GafferColors.surfaceHigh,
      contentTextStyle: TextStyle(color: GafferColors.ink),
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: const DividerThemeData(
      color: GafferColors.outline,
      space: 1,
      thickness: 1,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: GafferColors.lime,
        foregroundColor: const Color(0xFF101311),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: GafferColors.ink,
        side: const BorderSide(color: GafferColors.outline),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: GafferColors.lime),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: GafferColors.lime,
      linearTrackColor: GafferColors.surfaceHigh,
    ),
  );
}
