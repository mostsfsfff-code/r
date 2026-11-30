import 'package:flutter/material.dart';

import 'app_motion.dart';
import 'dark_mode.dart';
import 'rafiq_colors.dart';

/// Semantic colors used for live recitation feedback (aliases of the locked tokens in `rafiq_colors.dart`).
class AppColors {
  AppColors._();

  static Color get correct => RafiqColors.wordCorrectText;
  static Color get correctSoft => RafiqColors.wordCorrectBg;
  static Color get warning => RafiqColors.wordUncertainText;
  static Color get warningSoft => RafiqColors.wordUncertainBg;
  static Color get error => RafiqColors.wordErrorText;
  static Color get errorSoft => RafiqColors.wordErrorBg;
  static Color get gold => RafiqColors.goldPrimary;
  static const Color goldBright = RafiqColors.goldLight;
  static Color get emeraldDeep => RafiqColors.bgDeepEmerald;
}

/// One theme only: "Manuscript" (parchment, ink-green and antique gold), the look of the printed mushaf.
class AppTheme {
  AppTheme._();

  static ColorScheme get _scheme => ColorScheme(
    brightness: AppDarkMode.isDark ? Brightness.dark : Brightness.light,
    primary: RafiqColors.inkGreenSoft,
    onPrimary: RafiqColors.onInk,
    primaryContainer: RafiqColors.surfaceCardElevated,
    onPrimaryContainer: RafiqColors.textPrimary,
    secondary: RafiqColors.goldPrimary,
    onSecondary: RafiqColors.onGoldText,
    secondaryContainer: RafiqColors.surfaceCard,
    onSecondaryContainer: RafiqColors.textPrimary,
    error: RafiqColors.wordErrorText,
    onError: RafiqColors.surfaceCardElevated,
    surface: RafiqColors.bgDeepEmerald,
    onSurface: RafiqColors.textPrimary,
    onSurfaceVariant: RafiqColors.textSecondary,
    outline: RafiqColors.textMuted,
    outlineVariant: RafiqColors.goldHairline,
    surfaceContainer: RafiqColors.surfaceCard,
    surfaceContainerHighest: RafiqColors.surfaceCardElevated,
  );

  static ThemeData get light => _build(_scheme);

  static ThemeData get dark => _build(_scheme);

  static ThemeData _build(ColorScheme scheme) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Tajawal',
      scaffoldBackgroundColor: RafiqColors.bgDeepEmerald,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: AppPageTransitionsBuilder(),
          TargetPlatform.iOS: AppPageTransitionsBuilder(),
          TargetPlatform.linux: AppPageTransitionsBuilder(),
          TargetPlatform.macOS: AppPageTransitionsBuilder(),
          TargetPlatform.windows: AppPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: TextStyle(
          fontFamily: 'Amiri',
          fontWeight: FontWeight.w700,
          fontSize: 24,
          height: 1.35,
          color: RafiqColors.goldHeadingSolid,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: RafiqColors.goldHairline),
        ),
        color: RafiqColors.surfaceCard,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: RafiqColors.surfaceCardElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: RafiqColors.goldHairline),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: RafiqColors.surfaceCardElevated,
        side: BorderSide(color: RafiqColors.goldHairline),
        labelStyle: TextStyle(fontFamily: 'Tajawal', fontSize: 13.5, color: RafiqColors.textPrimary),
        shape: const StadiumBorder(),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: RafiqColors.inkGreenSoft,
          side: BorderSide(color: RafiqColors.inkGreenSoft, width: 1.3),
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: RafiqColors.inkGreenSoft),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: RafiqColors.surfaceCard,
        modalBackgroundColor: RafiqColors.surfaceCard,
        showDragHandle: false,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: RafiqColors.inkGreen,
        contentTextStyle: const TextStyle(fontFamily: 'Tajawal', fontSize: 15, color: RafiqColors.onInk),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: RafiqColors.goldPrimary),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color>((Set<WidgetState> st) => st.contains(WidgetState.selected) ? RafiqColors.goldLight : RafiqColors.textMuted),
        trackColor: WidgetStateProperty.resolveWith<Color>((Set<WidgetState> st) => st.contains(WidgetState.selected) ? RafiqColors.inkGreenSoft : RafiqColors.progressTrack),
        trackOutlineColor: WidgetStateProperty.all<Color>(RafiqColors.goldHairline),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: RafiqColors.inkGreenSoft,
        inactiveTrackColor: RafiqColors.progressTrack,
        thumbColor: RafiqColors.goldPrimary,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: RafiqColors.inkGreenSoft,
        linearTrackColor: RafiqColors.progressTrack,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: RafiqColors.inkGreen,
          foregroundColor: RafiqColors.onInk,
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: RafiqColors.goldPrimary)),
          textStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 70,
        backgroundColor: RafiqColors.surfaceCardElevated,
        indicatorColor: RafiqColors.goldPrimary.withValues(alpha: 0.18),
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>((Set<WidgetState> states) {
          final bool on = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            color: on ? RafiqColors.inkGreenSoft : scheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((Set<WidgetState> states) {
          return IconThemeData(
            color: states.contains(WidgetState.selected) ? RafiqColors.inkGreenSoft : scheme.onSurfaceVariant,
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: RafiqColors.surfaceCard,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: RafiqColors.goldHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: RafiqColors.goldHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: RafiqColors.inkGreenSoft, width: 1.6),
        ),
      ),
    );
  }
}
