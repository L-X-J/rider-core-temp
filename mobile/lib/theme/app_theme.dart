import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Celeste Gumwall. Dimensions are logical pixels, see /DESIGN.md.
abstract final class AppTokens {
  static const live = Color(0xFFA3DCCB);
  static const mint = Color(0xFFE7F5EF);
  static const ink = Color(0xFF12241F);
  static const slate = Color(0xFF45605A);
  static const tan = Color(0xFFCF965A);
  static const deepTan = Color(0xFFA86F38);
  static const rubber = Color(0xFF1D2221);
  static const paper = Color(0xFFF3F7F5);
  static const pointer = Color(0xFFC93A1E);
  // Only the illustrated sensor uses the board's two indicator colours.
  static const ledRed = Color(0xFFE43D26);
  static const ledBlue = Color(0xFF146BDE);
  static const disc = Color(0xBFF3F7F5);
  static const ruleLive = Color(0x2912241F);
  static const rule = Color(0x1F12241F);
  static const grid = Color(0x2412241F);
  static const spokeEnd = Color(0x0012241F);
  static const spoke = Color(0x8C12241F);
  static const rimEdge = Color(0x4012241F);
  static const margin = 24.0;
  static const inset = EdgeInsets.symmetric(horizontal: margin);
  static const dimensionMargin = 20.0;
  static const gap = 30.0;
  static const row = 52.0;
  static const logRow = 48.0;
  static const step = 60.0;
  static const cta = 66.0;
  static const pinned = 62.0;
  static const dialRadius = 430.0;
  static const tread = 24.0;
  static const band = 70.0;
  static const rim = 16.0;
  static const ground = 3.0;
  static const groundDetail = 4.0;
  static const chartHeight = 238.0;
  static const maxWidth = 660.0;
  // Android's default Roboto does not expose SF Pro's expanded width.
  static const androidReadingScale = 1.20;
  static const numbers = [FontFeature.tabularFigures()];

  // SF Pro uses the width axis on Apple platforms. Other platforms keep
  // their native system font and tabular numerals.
  static const _measurement = TextStyle(
    fontWeight: FontWeight.w800,
    height: 1.2,
    color: ink,
    fontFeatures: numbers,
    fontVariations: [FontVariation('wdth', 132)],
  );
  static final reading = _measurement.copyWith(
    fontSize: 104,
    letterSpacing: -4,
  );
  static final setting = _measurement.copyWith(fontSize: 84, letterSpacing: -3);
  static final stat = _measurement.copyWith(fontSize: 46, letterSpacing: -1);
  static final rowValue = _measurement.copyWith(fontSize: 34);
  static final unit = _measurement.copyWith(
    fontSize: 26,
    fontWeight: FontWeight.w600,
  );
  static final dialNumber = _measurement.copyWith(fontSize: 23);
  static const headline = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w700,
    height: 1.2,
    color: ink,
  );
  static const objectTitle = TextStyle(
    fontSize: 30,
    fontWeight: FontWeight.w700,
    height: 1.2,
    color: ink,
  );
  static const target = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1.2,
    color: ink,
  );
  static const section = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    height: 1.25,
    color: ink,
  );
  static const button = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );
  static const status = TextStyle(
    fontSize: 19,
    fontWeight: FontWeight.w500,
    height: 1.25,
    color: ink,
  );
  static const body = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w400,
    height: 1.3,
    color: ink,
  );
  static const note = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.3,
    color: ink,
  );
  static const caption = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.33,
    color: slate,
  );
  static const axis = TextStyle(
    fontSize: 13,
    height: 1.38,
    color: slate,
    fontFeatures: numbers,
  );
}

ThemeData buildAppTheme() {
  const scheme = ColorScheme.light(
    primary: AppTokens.ink,
    onPrimary: AppTokens.mint,
    secondary: AppTokens.ink,
    surface: AppTokens.mint,
    onSurface: AppTokens.ink,
    onSurfaceVariant: AppTokens.slate,
    outlineVariant: AppTokens.rule,
    surfaceTint: Colors.transparent,
    inverseSurface: AppTokens.ink,
    onInverseSurface: AppTokens.mint,
    error: AppTokens.ink,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  return base.copyWith(
    scaffoldBackgroundColor: AppTokens.mint,
    textTheme: base.textTheme.copyWith(
      headlineLarge: AppTokens.headline,
      titleLarge: AppTokens.objectTitle,
      titleMedium: AppTokens.section,
      titleSmall: AppTokens.status,
      bodyMedium: AppTokens.body,
      bodySmall: AppTokens.caption,
    ),
    dividerTheme: const DividerThemeData(
      color: AppTokens.rule,
      space: 1,
      thickness: 1,
    ),
    appBarTheme: const AppBarThemeData(
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      backgroundColor: AppTokens.live,
      foregroundColor: AppTokens.ink,
      titleTextStyle: AppTokens.status,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, AppTokens.cta),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        backgroundColor: AppTokens.ink,
        foregroundColor: AppTokens.mint,
        disabledBackgroundColor: AppTokens.rule,
        disabledForegroundColor: AppTokens.slate,
        shape: const StadiumBorder(),
        textStyle: AppTokens.button,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: AppTokens.body.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppTokens.ink,
      linearTrackColor: AppTokens.disc,
      linearMinHeight: 6,
      borderRadius: BorderRadius.all(Radius.circular(9999)),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppTokens.mint,
      titleTextStyle: AppTokens.section,
      contentTextStyle: AppTokens.body,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppTokens.ink,
      contentTextStyle: TextStyle(color: AppTokens.mint, fontSize: 16),
    ),
  );
}
