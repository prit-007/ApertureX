import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import 'design_tokens.dart';

/// Central Material 3 theming for ApertureX (ADR 0011).
///
/// Keeps the **dynamic accent** (wallpaper `primary`/`secondary`/`tertiary`) but
/// forces **neutral greys** for every surface role, so grading a photo against
/// the UI never tints the user's perception. Every component theme is defined
/// here so screens and sheets never hardcode colours, shapes or motion.
class AppTheme {
  const AppTheme._();

  static const Color seed = Color(0xFFE2A44F);

  static ThemeData light([ColorScheme? dynamic]) => _build(
    _neutralize(
      dynamic ??
          ColorScheme.fromSeed(
            seedColor: seed,
            primary: const Color(0xFFA66D1B),
            onPrimary: const Color(0xFFFFFFFF),
          ),
      Brightness.light,
    ),
    Brightness.light,
  );

  static ThemeData dark([ColorScheme? dynamic]) => _build(
    _neutralize(
      dynamic ??
          ColorScheme.fromSeed(
            seedColor: seed,
            brightness: Brightness.dark,
            primary: seed,
            onPrimary: const Color(0xFF17120A),
          ),
      Brightness.dark,
    ),
    Brightness.dark,
  );

  static ThemeData _build(ColorScheme scheme, Brightness brightness) {
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);
    final text = base.textTheme;

    const controlShape = RoundedRectangleBorder(borderRadius: Radii.mdAll);
    const buttonShape = RoundedRectangleBorder(borderRadius: Radii.pillAll);

    return base.copyWith(
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: ZoomPageTransitionsBuilder(),
          TargetPlatform.windows: ZoomPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        modalBackgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outlineVariant,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: Radii.xlAll),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.14),
        thumbColor: scheme.onSurface,
        overlayColor: scheme.primary.withValues(alpha: 0.14),
        trackHeight: 2.5,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 6.5,
          elevation: 0,
          pressedElevation: 0,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return scheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return scheme.outlineVariant;
        }),
        trackOutlineWidth: const WidgetStatePropertyAll(1.0),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: const RoundedRectangleBorder(borderRadius: Radii.xsAll),
        side: BorderSide(color: scheme.outline, width: 1.25),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return Colors.transparent;
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        selectedColor: scheme.primary.withValues(alpha: 0.22),
        secondarySelectedColor: scheme.primary.withValues(alpha: 0.22),
        labelStyle: text.labelMedium?.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: text.labelMedium?.copyWith(
          color: scheme.primary,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide(color: scheme.outlineVariant),
        shape: const RoundedRectangleBorder(borderRadius: Radii.pillAll),
        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: Insets.xs),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.primary.withValues(alpha: 0.22);
            }
            return scheme.surfaceContainerHigh;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.primary;
            }
            return scheme.onSurfaceVariant;
          }),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: Radii.mdAll),
          ),
          side: WidgetStatePropertyAll(
            BorderSide(color: scheme.outlineVariant),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Insets.md,
          vertical: Insets.md,
        ),
        border: const OutlineInputBorder(
          borderRadius: Radii.mdAll,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: Radii.mdAll,
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: Radii.mdAll,
          borderSide: BorderSide(color: scheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: buttonShape),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: controlShape),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
      textTheme: text.copyWith(
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        labelLarge: text.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  /// Overrides only the neutral surface roles; the accent roles are untouched.
  static ColorScheme _neutralize(ColorScheme s, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return s.copyWith(
      surface: dark ? const Color(0xFF0E0E0F) : const Color(0xFFF4F2ED),
      onSurface: dark ? const Color(0xFFECEAE4) : const Color(0xFF181715),
      onSurfaceVariant: dark
          ? const Color(0xFFA19D94)
          : const Color(0xFF5A5750),
      surfaceContainerLowest: dark
          ? const Color(0xFF080809)
          : const Color(0xFFFFFFFF),
      surfaceContainerLow: dark
          ? const Color(0xFF151517)
          : const Color(0xFFECE9E2),
      surfaceContainer: dark
          ? const Color(0xFF19191B)
          : const Color(0xFFE4E0D8),
      surfaceContainerHigh: dark
          ? const Color(0xFF212124)
          : const Color(0xFFDDD8CF),
      surfaceContainerHighest: dark
          ? const Color(0xFF2A2A2E)
          : const Color(0xFFD4CFC5),
      outline: dark ? const Color(0xFF3E3E44) : const Color(0xFFB5B0A6),
      outlineVariant: dark ? const Color(0xFF2C2C32) : const Color(0xFFCCC7BD),
    );
  }
}
