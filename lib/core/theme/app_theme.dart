import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../design_tokens/app_colors.dart';
import '../design_tokens/app_sizes.dart';
import '../design_tokens/app_typography.dart';

/// Ruway theme — dark only. The stage is a night place.
ThemeData buildRuwayTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: AppTypography.inter,
  );

  const scheme = ColorScheme.dark(
    primary: AppColors.gilt,
    onPrimary: AppColors.stageInk,
    secondary: AppColors.pastelRose,
    onSecondary: AppColors.stageInk,
    surface: AppColors.stageInkRaised,
    onSurface: AppColors.parchment,
    error: AppColors.error,
    onError: AppColors.stageInk,
    outline: AppColors.border,
  );

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.stageInk,
    canvasColor: AppColors.stageInk,
    dividerTheme: const DividerThemeData(
      color: AppColors.hairline,
      thickness: 1,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: AppColors.parchment,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: AppTypography.playfair,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: AppColors.parchment,
      ),
    ),
    textTheme: const TextTheme(
      displayLarge: AppTypography.displayLarge,
      displayMedium: AppTypography.displayMedium,
      displaySmall: AppTypography.displaySmall,
      headlineMedium: AppTypography.headlineMedium,
      headlineSmall: AppTypography.headlineSmall,
      bodyLarge: AppTypography.bodyLarge,
      bodyMedium: AppTypography.bodyMedium,
      bodySmall: AppTypography.bodySmall,
      labelLarge: AppTypography.labelLarge,
      labelMedium: AppTypography.labelMedium,
    ),
    cardTheme: CardThemeData(
      color: AppColors.stageInkRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: const BorderSide(color: AppColors.hairline),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.gilt,
        foregroundColor: AppColors.stageInk,
        textStyle: AppTypography.labelLarge,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: 14,
        ),
        shape: const StadiumBorder(),
        elevation: 0,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.parchment,
        textStyle: AppTypography.labelLarge,
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.parchment,
        textStyle: AppTypography.labelLarge,
        side: const BorderSide(color: AppColors.border),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: 14,
        ),
        shape: const StadiumBorder(),
      ),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: AppColors.stageInkAlt,
      selectedColor: AppColors.gilt,
      labelStyle: TextStyle(
        fontFamily: AppTypography.inter,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.parchment,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: AppTypography.inter,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.stageInk,
      ),
      side: BorderSide(color: AppColors.border),
      shape: StadiumBorder(),
      showCheckmark: false,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: AppColors.gilt,
      thumbColor: AppColors.gilt,
      inactiveTrackColor: AppColors.track,
      overlayColor: AppColors.gilt.withValues(alpha: 0.16),
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.stageInkRaised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.stageInkRaised,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: AppTypography.playfair,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: AppColors.parchment,
      ),
      contentTextStyle: TextStyle(
        fontFamily: AppTypography.inter,
        fontSize: 15,
        height: 1.5,
        color: AppColors.parchmentMuted,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppRadius.lg)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.stageInkAlt,
      contentTextStyle: TextStyle(
        fontFamily: AppTypography.inter,
        fontSize: 14,
        color: AppColors.parchment,
      ),
      behavior: SnackBarBehavior.floating,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.gilt,
      linearTrackColor: AppColors.stageInkAlt,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: AppColors.parchmentMuted,
      textColor: AppColors.parchment,
      subtitleTextStyle: TextStyle(
        fontFamily: AppTypography.inter,
        fontSize: 13,
        color: AppColors.muted,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.stageInkAlt,
      hintStyle: const TextStyle(
        fontFamily: AppTypography.inter,
        fontSize: 15,
        color: AppColors.muted,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.gilt),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
