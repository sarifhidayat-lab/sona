import 'package:flutter/material.dart';

enum SonaThemeMode {
  system,
  light,
  dark,
  amoled;

  static SonaThemeMode fromName(String? value) => SonaThemeMode.values.firstWhere(
        (m) => m.name == value,
        orElse: () => SonaThemeMode.system,
      );
}

enum SonaBackgroundMode {
  artwork,
  solid,
  gradient,
  customImage;

  static SonaBackgroundMode fromName(String? value) =>
      SonaBackgroundMode.values.firstWhere(
        (m) => m.name == value,
        orElse: () => SonaBackgroundMode.artwork,
      );
}

class AppearanceConfig {
  const AppearanceConfig({
    this.themeMode = SonaThemeMode.system,
    this.accentHex = 0xFF4F8CFF,
    this.backgroundMode = SonaBackgroundMode.artwork,
    this.customImagePath,
    this.blurSigma = 36,
    this.dimOpacity = 0.62,
  });

  static const List<int> accentPresets = [
    0xFF4F8CFF, // Electric Blue
    0xFF8B5CF6, // Violet
    0xFF10B981, // Emerald
    0xFFFF6B4A, // Sunset
    0xFFEC4899, // Rose
    0xFF64748B, // Monochrome Slate
  ];

  final SonaThemeMode themeMode;
  final int accentHex;
  final SonaBackgroundMode backgroundMode;
  final String? customImagePath;
  final double blurSigma;
  final double dimOpacity;

  Color get accentColor => Color(accentHex);

  ThemeMode get flutterThemeMode => switch (themeMode) {
        SonaThemeMode.system => ThemeMode.system,
        SonaThemeMode.light => ThemeMode.light,
        SonaThemeMode.dark || SonaThemeMode.amoled => ThemeMode.dark,
      };

  AppearanceConfig copyWith({
    SonaThemeMode? themeMode,
    int? accentHex,
    SonaBackgroundMode? backgroundMode,
    String? customImagePath,
    bool clearCustomImage = false,
    double? blurSigma,
    double? dimOpacity,
  }) =>
      AppearanceConfig(
        themeMode: themeMode ?? this.themeMode,
        accentHex: accentHex ?? this.accentHex,
        backgroundMode: backgroundMode ?? this.backgroundMode,
        customImagePath:
            clearCustomImage ? null : (customImagePath ?? this.customImagePath),
        blurSigma: blurSigma ?? this.blurSigma,
        dimOpacity: dimOpacity ?? this.dimOpacity,
      );
}
