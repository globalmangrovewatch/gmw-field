import 'package:material_ui/material_ui.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';

/// Material 3 ThemeData definitions for Global Mangrove Watch Field (DESIGN.md).
abstract final class GmwTheme {
  static const String _fontSans = 'Open Sans';
  static const String _fontMono = 'Space Mono';

  static const ColorScheme _lightColorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF006A65),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFF00857F),
    onPrimaryContainer: Color(0xFFFFFFFF),
    secondary: Color(0xFF12689B),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFD2F4F1),
    onSecondaryContainer: Color(0xFF003734),
    tertiary: Color(0xFF9600AC),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFFFF0FA),
    onTertiaryContainer: Color(0xFF580065),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF93000A),
    surface: Color(0xFFF7F9FF),
    surfaceDim: Color(0xFFD4DBE4),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFEDF4F3),
    surfaceContainer: Color(0xFFE4EEED),
    surfaceContainerHigh: Color(0xFFDCE7E6),
    surfaceContainerHighest: Color(0xFFD1DFDD),
    onSurface: Color(0xFF151C23),
    onSurfaceVariant: Color(0xFF3E4948),
    outline: Color(0xFF728B92),
    outlineVariant: Color(0xFFBDC9C7),
    inverseSurface: Color(0xFF2A3138),
    onInverseSurface: Color(0xFFEBF1FB),
    inversePrimary: Color(0xFF78D6CF),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
  );

  static const ColorScheme _darkColorScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF78D6CF),
    onPrimary: Color(0xFF003734),
    primaryContainer: Color(0xFF00857F),
    onPrimaryContainer: Color(0xFF050606),
    secondary: Color(0xFF44E1D9),
    onSecondary: Color(0xFF003734),
    secondaryContainer: Color(0xFF00C5BD),
    onSecondaryContainer: Color(0xFF00201E),
    tertiary: Color(0xFFFBABFF),
    onTertiary: Color(0xFF580065),
    tertiaryContainer: Color(0xFFB91FD1),
    onTertiaryContainer: Color(0xFFFFF0FA),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF0D141B),
    surfaceDim: Color(0xFF0D141B),
    surfaceBright: Color(0xFF333A41),
    surfaceContainerLowest: Color(0xFF080F15),
    surfaceContainerLow: Color(0xFF151C23),
    surfaceContainer: Color(0xFF192027),
    surfaceContainerHigh: Color(0xFF242B32),
    surfaceContainerHighest: Color(0xFF2E353D),
    onSurface: Color(0xFFDCE3ED),
    onSurfaceVariant: Color(0xFFBDC9C7),
    outline: Color(0xFF879391),
    outlineVariant: Color(0xFF3E4948),
    inverseSurface: Color(0xFFDCE3ED),
    onInverseSurface: Color(0xFF2A3138),
    inversePrimary: Color(0xFF006A65),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
  );

  static TextStyle monoMd(
    Color color, {
    FontWeight fontWeight = FontWeight.w400,
  }) {
    return TextStyle(
      fontFamily: _fontMono,
      fontSize: 13,
      fontWeight: fontWeight,
      height: 18 / 13,
      letterSpacing: 0,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static TextTheme _buildTextTheme(ColorScheme scheme) {
    final onSurface = scheme.onSurface;
    return TextTheme(
      displayMedium: TextStyle(
        fontFamily: _fontSans,
        fontSize: 36,
        fontWeight: FontWeight.w300,
        height: 42 / 36,
        letterSpacing: -0.5,
        color: onSurface,
      ),
      displaySmall: TextStyle(
        fontFamily: _fontSans,
        fontSize: 28,
        fontWeight: FontWeight.w300,
        height: 34 / 28,
        letterSpacing: -0.25,
        color: onSurface,
      ),
      headlineLarge: TextStyle(
        fontFamily: _fontSans,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 30 / 24,
        letterSpacing: -0.2,
        color: onSurface,
      ),
      headlineMedium: TextStyle(
        fontFamily: _fontSans,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 26 / 20,
        letterSpacing: 0,
        color: onSurface,
      ),
      titleLarge: TextStyle(
        fontFamily: _fontSans,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        height: 24 / 18,
        letterSpacing: 0,
        color: onSurface,
      ),
      titleMedium: TextStyle(
        fontFamily: _fontSans,
        fontSize: 16,
        fontWeight: FontWeight.w700,
        height: 22 / 16,
        letterSpacing: 0,
        color: onSurface,
      ),
      bodyLarge: TextStyle(
        fontFamily: _fontSans,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 24 / 16,
        letterSpacing: 0,
        color: onSurface,
      ),
      bodyMedium: TextStyle(
        fontFamily: _fontSans,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 20 / 14,
        letterSpacing: 0,
        color: onSurface,
      ),
      labelLarge: TextStyle(
        fontFamily: _fontSans,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 20 / 14,
        letterSpacing: 0.1,
        color: onSurface,
      ),
      labelMedium: TextStyle(
        fontFamily: _fontSans,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 16 / 12,
        letterSpacing: 0.2,
        color: onSurface,
      ),
      labelSmall: TextStyle(
        fontFamily: _fontSans,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        height: 14 / 11,
        letterSpacing: 0.25,
        color: onSurface,
      ),
    );
  }

  static ThemeData _buildTheme(ColorScheme scheme) {
    final textTheme = _buildTextTheme(scheme);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      fontFamily: _fontSans,
      textTheme: textTheme,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      extensions: const [GmwSemanticColors.standard],
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.outline;
        }),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.16),
        trackHeight: 6,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(GmwRadii.xl),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(
            GmwSpacing.touchTarget,
            GmwSpacing.touchTarget,
          ),
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(
            GmwSpacing.touchTarget,
            GmwSpacing.touchTarget,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GmwRadii.md),
        ),
      ),
    );
  }

  static ThemeData light() => _buildTheme(_lightColorScheme);
  static ThemeData dark() => _buildTheme(_darkColorScheme);
}
