import 'package:flutter/material.dart';

import '../models/appearance_config.dart';

/// F1 Automotive / Pit-Wall Telemetry visual theme.
class SonaTheme {
  static const Color accent = Color(0xFFE10600); // F1 Racing Red
  static const Color accentSecondary = Color(0xFFFF8000); // Papaya

  static const Color lightBg = Color(0xFFECEEF2); // Silverstone Titanium
  static const Color lightPanel = Color(0xFFFFFFFF);
  static const Color lightInk = Color(0xFF101216);
  static const Color lightSubtleInk = Color(0xFF555C69);

  static const Color darkBg = Color(0xFF0B0C0F); // Asphalt Tarmac
  static const Color darkPanel = Color(0xFF14161C); // Carbon Panel
  static const Color amoledBg = Color(0xFF000000);
  static const Color darkInk = Color(0xFFF5F6F8);
  static const Color darkSubtleInk = Color(0xFF8E96A4);
  static const Color gunmetalBorder = Color(0xFF2A2E38);

  static ThemeData fromConfig(
    AppearanceConfig config,
    Brightness brightness,
  ) {
    final isLight = brightness == Brightness.light;
    final isAmoled = !isLight && config.themeMode == SonaThemeMode.amoled;
    final bg = isLight ? lightBg : (isAmoled ? amoledBg : darkBg);
    final panel = isLight ? lightPanel : (isAmoled ? const Color(0xFF0B0C0F) : darkPanel);
    final ink = isLight ? lightInk : darkInk;
    final subtle = isLight ? lightSubtleInk : darkSubtleInk;
    final seed = config.accentColor;

    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      primary: seed,
      surface: bg,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bg,
      colorScheme: scheme,
      cardTheme: CardThemeData(
        color: panel.withValues(alpha: isLight ? 0.92 : 0.88),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: isLight
                ? Colors.black.withValues(alpha: 0.08)
                : gunmetalBorder,
          ),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.4,
          color: ink,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: seed,
        thumbColor: seed,
        inactiveTrackColor: isLight
            ? Colors.black.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.14),
        trackHeight: 3.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayColor: seed.withValues(alpha: 0.18),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          side: WidgetStatePropertyAll(
            BorderSide(
              color: isLight
                  ? Colors.black.withValues(alpha: 0.12)
                  : gunmetalBorder,
            ),
          ),
        ),
      ),
      textTheme: TextTheme(
        titleLarge: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w900,
          color: ink,
          letterSpacing: 0.6,
        ),
        titleMedium: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          color: ink,
          letterSpacing: 0.4,
        ),
        bodyMedium: TextStyle(
          fontSize: 12.5,
          color: subtle,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
