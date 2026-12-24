import 'package:flutter/material.dart';

import '../models/appearance_config.dart';

class SonaTheme {
  static const Color accent = Color(0xFF4F8CFF);
  static const Color accentSecondary = Color(0xFF8B5CF6);

  static const Color lightBg = Color(0xFFF2F4F8);
  static const Color lightInk = Color(0xFF111318);
  static const Color lightSubtleInk = Color(0xFF5D6472);

  static const Color darkBg = Color(0xFF090A0F);
  static const Color amoledBg = Color(0xFF000000);
  static const Color darkInk = Color(0xFFF4F5F8);
  static const Color darkSubtleInk = Color(0xFF9AA1B2);

  static ThemeData fromConfig(
    AppearanceConfig config,
    Brightness brightness,
  ) {
    final isLight = brightness == Brightness.light;
    final isAmoled = !isLight && config.themeMode == SonaThemeMode.amoled;
    final bg = isLight ? lightBg : (isAmoled ? amoledBg : darkBg);
    final ink = isLight ? lightInk : darkInk;
    final subtle = isLight ? lightSubtleInk : darkSubtleInk;
    final seed = config.accentColor;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seed,
        brightness: brightness,
        surface: bg,
      ),
      textTheme: TextTheme(
        titleLarge: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: ink,
          letterSpacing: -0.4,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        bodyMedium: TextStyle(fontSize: 13, color: subtle),
      ),
    );
  }
}
